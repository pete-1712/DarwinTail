import CryptoKit
import Darwin
import Foundation

public struct DeckSnapshot: Sendable, Equatable {
    public var config: DeckStoreConfig
    public var etag: String
    public var fileURL: URL

    public init(config: DeckStoreConfig, etag: String, fileURL: URL) {
        self.config = config
        self.etag = etag
        self.fileURL = fileURL
    }
}

public enum DeckSaveResult: Sendable, Equatable {
    case saved(DeckSnapshot)
    case conflict(serverRevision: Int, serverEtag: String, serverConfig: DeckStoreConfig)
    case tooLarge(bytes: Int, maxBytes: Int)
    case invalid(DeckValidationError)
}

/// Atomic, POSIX `0o600` persistence for `deck.json` with SHA-256 ETag, optimistic concurrency
/// (`baseRevision`), corrupt-file quarantine, preset reset with `.bak` backup, and a debounced
/// `DispatchSource` watcher that re-arms cleanly across atomic editor renames.
public actor DeckStore {
    public let baseDirectory: URL
    public let deckURL: URL
    public let backupURL: URL
    public let limits: DeckLimits

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    private struct FileStamp: Equatable {
        let mtimeSec: Int
        let mtimeNsec: Int
        let size: Int64
    }

    private var cachedConfig: DeckStoreConfig?
    private var cachedEtag: String?
    private var cachedStamp: FileStamp?

    private var watchSource: DispatchSourceFileSystemObject?
    private var watchFD: Int32 = -1
    private var debounceTask: Task<Void, Never>?
    private var onExternalChange: (@Sendable (DeckSnapshot) -> Void)?
    private let watchQueue = DispatchQueue(label: "com.glide.deckstore.watch", qos: .utility)

    public init(baseDirectory: URL? = nil, limits: DeckLimits = .default) {
        let dir = baseDirectory ?? {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            return appSupport.appendingPathComponent("Glide", isDirectory: true)
        }()
        self.baseDirectory = dir
        self.deckURL = dir.appendingPathComponent("deck.json")
        self.backupURL = dir.appendingPathComponent("deck.json.bak")
        self.limits = limits
        self.encoder = DeckStoreConfig.makeEncoder()
        self.decoder = DeckStoreConfig.makeDecoder()
        try? Self.ensurePrivateDirectory(at: dir)
    }

    deinit {
        debounceTask?.cancel()
        watchSource?.cancel()
    }

    // MARK: - Hashing & Stamps

    public static func computeETag(for data: Data) -> String {
        let digest = SHA256.hash(data: data)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "\"sha256:\(hex)\""
    }

    private static func fileStamp(for url: URL) -> FileStamp? {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return nil }
        return FileStamp(mtimeSec: st.st_mtimespec.tv_sec, mtimeNsec: st.st_mtimespec.tv_nsec, size: st.st_size)
    }

    private static func ensurePrivateDirectory(at url: URL) throws {
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        _ = chmod(url.path, 0o700)
    }

    private static func readNoFollow(at url: URL, maxBytes: Int) throws -> Data? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW)
        if fd < 0 {
            if errno == ENOENT { return nil }
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(errno),
                userInfo: [NSLocalizedDescriptionKey: "Failed to open \(url.lastPathComponent) safely (errno \(errno))."]
            )
        }
        defer { close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0 else {
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(errno),
                userInfo: [NSLocalizedDescriptionKey: "fstat failed for \(url.lastPathComponent) (errno \(errno))."]
            )
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(EINVAL),
                userInfo: [NSLocalizedDescriptionKey: "\(url.lastPathComponent) is not a regular file."]
            )
        }

        var data = Data()
        let chunkSize = 16_384
        var buffer = [UInt8](repeating: 0, count: chunkSize)
        while true {
            let n = Darwin.read(fd, &buffer, chunkSize)
            if n < 0 {
                if errno == EINTR { continue }
                throw NSError(
                    domain: NSPOSIXErrorDomain,
                    code: Int(errno),
                    userInfo: [NSLocalizedDescriptionKey: "read failed for \(url.lastPathComponent) (errno \(errno))."]
                )
            }
            if n == 0 { break }
            data.append(buffer, count: n)
            if data.count > maxBytes {
                throw DeckValidationError.tooLarge(bytes: data.count, maxBytes: maxBytes)
            }
        }
        return data
    }

    private func writePrivate(_ data: Data, to url: URL) throws {
        let dir = url.deletingLastPathComponent()
        try Self.ensurePrivateDirectory(at: dir)
        let tmpURL = dir.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        let fd = open(tmpURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else {
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(errno),
                userInfo: [NSLocalizedDescriptionKey: "Failed to create private temp file (errno \(errno))."]
            )
        }
        var writeError: Int32 = 0
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var total = 0
            while total < rawBuf.count {
                let n = Darwin.write(fd, base.advanced(by: total), rawBuf.count - total)
                if n < 0 {
                    if errno == EINTR { continue }
                    writeError = errno
                    break
                }
                if n == 0 {
                    writeError = EIO
                    break
                }
                total += n
            }
        }
        let closeRC = close(fd)
        if writeError != 0 || closeRC != 0 {
            unlink(tmpURL.path)
            let code = writeError != 0 ? writeError : errno
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(code),
                userInfo: [NSLocalizedDescriptionKey: "Failed to write private temp file (errno \(code))."]
            )
        }
        if rename(tmpURL.path, url.path) != 0 {
            let code = errno
            unlink(tmpURL.path)
            throw NSError(
                domain: NSPOSIXErrorDomain,
                code: Int(code),
                userInfo: [NSLocalizedDescriptionKey: "Failed to atomically replace \(url.lastPathComponent) (errno \(code))."]
            )
        }
    }

    private func makeSnapshot(config: DeckStoreConfig, data: Data? = nil) -> DeckSnapshot {
        let payload = data ?? ((try? encoder.encode(config)) ?? Data())
        return DeckSnapshot(config: config, etag: Self.computeETag(for: payload), fileURL: deckURL)
    }

    // MARK: - Load / Save / Reset

    /// Loads `deck.json` using `FileStamp` caching. If `deck.json` exists and fails JSON decoding,
    /// moves it aside to `deck.corrupt-<unixTs>.json`, logs a warning, and returns `defaultConfig()`.
    public func load() -> DeckSnapshot {
        let stamp = Self.fileStamp(for: deckURL)
        if let cached = cachedConfig, let cachedEtag, stamp == cachedStamp {
            return DeckSnapshot(config: cached, etag: cachedEtag, fileURL: deckURL)
        }

        do {
            if let data = try Self.readNoFollow(at: deckURL, maxBytes: limits.maxBytes) {
                let decoded = try decoder.decode(DeckStoreConfig.self, from: data)
                try decoded.validate(limits: limits)
                let etag = Self.computeETag(for: data)
                cachedConfig = decoded
                cachedEtag = etag
                cachedStamp = stamp
                return DeckSnapshot(config: decoded, etag: etag, fileURL: deckURL)
            }
        } catch {
            let ts = Int(Date().timeIntervalSince1970)
            var quarantineURL = baseDirectory.appendingPathComponent("deck.corrupt-\(ts).json")
            if FileManager.default.fileExists(atPath: quarantineURL.path) {
                quarantineURL = baseDirectory.appendingPathComponent("deck.corrupt-\(ts)-\(Int.random(in: 100...999)).json")
            }
            do {
                try FileManager.default.moveItem(at: deckURL, to: quarantineURL)
                fputs("WARN [DeckStore]: Corrupt or invalid deck.json quarantined to \(quarantineURL.lastPathComponent): \(error)\n", stderr)
            } catch {
                fputs("WARN [DeckStore]: Corrupt or invalid deck.json could not be moved: \(error)\n", stderr)
            }
            let fallback = DeckStoreConfig.defaultConfig()
            let encoded = (try? encoder.encode(fallback)) ?? Data()
            let etag = Self.computeETag(for: encoded)
            cachedConfig = fallback
            cachedEtag = etag
            cachedStamp = nil
            return DeckSnapshot(config: fallback, etag: etag, fileURL: deckURL)
        }

        let fallback = DeckStoreConfig.defaultConfig()
        let encoded = (try? encoder.encode(fallback)) ?? Data()
        let etag = Self.computeETag(for: encoded)
        cachedConfig = fallback
        cachedEtag = etag
        cachedStamp = nil
        return DeckSnapshot(config: fallback, etag: etag, fileURL: deckURL)
    }

    /// Saves a validated deck configuration with optimistic concurrency against `baseRevision`.
    /// Bumps `revision += 1`, stamps `updatedAt`, persists atomically (`0o600`), and updates cache stamp.
    public func save(config rawConfig: DeckStoreConfig, baseRevision: Int? = nil) throws -> DeckSaveResult {
        let current = load()
        if let baseRevision, baseRevision != current.config.revision {
            return .conflict(
                serverRevision: current.config.revision,
                serverEtag: current.etag,
                serverConfig: current.config
            )
        }

        var next = rawConfig
        next.schemaVersion = DeckStoreConfig.currentSchemaVersion
        next.revision = current.config.revision + 1
        next.updatedAt = Date()

        do {
            try next.validate(limits: limits)
        } catch let err as DeckValidationError {
            if case .tooLarge(let bytes, let maxBytes) = err {
                return .tooLarge(bytes: bytes, maxBytes: maxBytes)
            }
            return .invalid(err)
        }

        let data = try encoder.encode(next)
        if data.count > limits.maxBytes {
            return .tooLarge(bytes: data.count, maxBytes: limits.maxBytes)
        }

        try writePrivate(data, to: deckURL)
        let etag = Self.computeETag(for: data)
        cachedConfig = next
        cachedEtag = etag
        cachedStamp = Self.fileStamp(for: deckURL)
        return .saved(DeckSnapshot(config: next, etag: etag, fileURL: deckURL))
    }

    /// Resets either one starter preset page (`"coding"`, `"windows"`, `"media"`) or `"all"`.
    /// Writes a `.bak` backup of the previous `deck.json` if one exists on disk, then bumps `revision`.
    public func resetPresets(presetId: String) throws -> DeckSnapshot {
        let current = load()
        if let existing = try? Self.readNoFollow(at: deckURL, maxBytes: max(limits.maxBytes, 1_048_576)) {
            try? writePrivate(existing, to: backupURL)
        }

        let now = Date()
        let key = presetId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var next: DeckStoreConfig

        if key == "all" {
            next = DeckStoreConfig.defaultConfig(now: now)
        } else {
            guard let replacement = DeckStoreConfig.presetPage(id: key, now: now) else {
                throw DeckValidationError.invalidActionParameter(
                    widgetId: "preset",
                    detail: "Unknown presetId '\(presetId)' (expected coding, windows, media, or all)."
                )
            }
            next = current.config
            if next.profiles.isEmpty {
                next = DeckStoreConfig.defaultConfig(now: now)
            } else {
                let profileIdx = next.profiles.firstIndex(where: { $0.id == next.activeProfileId }) ?? 0
                if let pageIdx = next.profiles[profileIdx].pages.firstIndex(where: { $0.id == replacement.id }) {
                    next.profiles[profileIdx].pages[pageIdx] = replacement
                } else {
                    next.profiles[profileIdx].pages.append(replacement)
                }
            }
        }

        next.schemaVersion = DeckStoreConfig.currentSchemaVersion
        next.revision = current.config.revision + 1
        next.updatedAt = now

        try next.validate(limits: limits)
        let data = try encoder.encode(next)
        try writePrivate(data, to: deckURL)
        let etag = Self.computeETag(for: data)
        cachedConfig = next
        cachedEtag = etag
        cachedStamp = Self.fileStamp(for: deckURL)
        return DeckSnapshot(config: next, etag: etag, fileURL: deckURL)
    }

    // MARK: - External File Watcher

    /// Watches `deck.json` for external edits with a `200 ms` debounce, ignoring self-writes
    /// via `FileStamp` and re-arming automatically on atomic `.rename`/`.delete` replacement.
    public func startWatching(onChange: @escaping @Sendable (DeckSnapshot) -> Void) {
        self.onExternalChange = onChange
        armWatcher()
    }

    public func stopWatching() {
        onExternalChange = nil
        debounceTask?.cancel()
        debounceTask = nil
        if let src = watchSource {
            src.cancel()
            watchSource = nil
        }
        watchFD = -1
    }

    private func armWatcher() {
        if let src = watchSource {
            src.cancel()
            watchSource = nil
        }
        watchFD = -1

        let targetPath: String
        if FileManager.default.fileExists(atPath: deckURL.path) {
            targetPath = deckURL.path
        } else {
            // Watch parent directory until deck.json is created.
            targetPath = baseDirectory.path
        }

        let fd = open(targetPath, O_EVTONLY)
        guard fd >= 0 else { return }
        watchFD = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .attrib, .extend],
            queue: watchQueue
        )

        source.setEventHandler { [weak self] in
            let flags = source.data
            let shouldRearm = flags.contains(.rename) || flags.contains(.delete)
            Task { [weak self] in
                await self?.handleWatchEvent(rearm: shouldRearm)
            }
        }

        source.setCancelHandler {
            close(fd)
        }

        watchSource = source
        source.resume()
    }

    private func handleWatchEvent(rearm: Bool) {
        if rearm {
            // Re-arm immediately after atomic rename and let the 200 ms debounce coalesce rapid writes.
            armWatcher()
        }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            await self?.reloadIfExternallyModified()
        }
    }

    private func reloadIfExternallyModified() {
        let currentStamp = Self.fileStamp(for: deckURL)
        if currentStamp == cachedStamp {
            return
        }
        // If we were watching the parent dir and deck.json just appeared, switch to watching the file directly.
        if watchSource != nil, currentStamp != nil {
            armWatcher()
        }
        let snap = load()
        onExternalChange?(snap)
    }
}
