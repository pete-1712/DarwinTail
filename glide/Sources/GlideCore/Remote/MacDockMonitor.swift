import AppKit
import ApplicationServices
import CoreGraphics
import CryptoKit
import Darwin
import Foundation

public struct DockAppEntry: Codable, Sendable, Equatable {
    public var bundleId: String
    public var name: String
    public var path: String
    public var category: String
    public var isAccessory: Bool
    public var running: Bool
    public var active: Bool
    public var pid: Int32?
    public var recentRank: Int?
    public var iconVer: String
}

public struct DockWindowInfo: Codable, Sendable, Equatable {
    public var index: Int
    public var title: String
    public var minimized: Bool
    public var frame: ScreenRect?
}

public struct CachedAppIcon: Sendable {
    public var data: Data
    public var etag: String
}

/// Manages macOS installed-app inventory, secure cached PNG icons, running/recent Dock state,
/// pinned favorites/folders, and per-app `AXWindows` inspection.
public final class MacDockMonitor: @unchecked Sendable {
    public static let shared = MacDockMonitor()

    public static let defaultPinnedBundleIDs: [String] = [
        "com.apple.finder",
        "com.apple.Safari",
        "com.apple.Terminal",
        "com.apple.TextEdit",
        "com.apple.systempreferences",
    ]

    public static let defaultFolders: [(id: String, name: String)] = [
        ("downloads", "Downloads"),
        ("desktop", "Desktop"),
        ("documents", "Documents"),
    ]

    private let lock = NSLock()
    private let iconCache = NSCache<NSString, NSData>()
    private let etagCache = NSCache<NSString, NSString>()
    private var inventoryCache: (entries: [DockAppEntry], ts: CFAbsoluteTime) = ([], 0)
    private var recentBundleIDs: [String] = []
    private var pinnedBundleIDs: [String] = MacDockMonitor.defaultPinnedBundleIDs
    private var observing = false
    private var workspaceTokens: [NSObjectProtocol] = []
    private var onChange: (@Sendable () -> Void)?
    private var debounceWork: DispatchWorkItem?
    private let recentURL: URL
    private let pinsURL: URL

    public init(storageDirectory: URL? = nil) {
        let dir = storageDirectory ?? {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            return appSupport.appendingPathComponent("Glide", isDirectory: true)
        }()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        _ = chmod(dir.path, 0o700)
        self.recentURL = dir.appendingPathComponent("recent-apps.json")
        self.pinsURL = dir.appendingPathComponent("dock-pins.json")
        self.iconCache.countLimit = 200
        self.iconCache.totalCostLimit = 12 * 1024 * 1024 // ~12 MB cap
        self.etagCache.countLimit = 200
        loadPersistedState()
    }

    // MARK: - Pure Validation & Lookup Helpers

    public static func isSafeBundleID(_ raw: String) -> Bool {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.count <= 160 else { return false }
        if s.contains("/") || s.contains("\\") || s.contains("..") || s.contains("\0") {
            return false
        }
        return s.unicodeScalars.allSatisfy { sc in
            let v = sc.value
            return (v >= 0x30 && v <= 0x39) // 0-9
                || (v >= 0x41 && v <= 0x5A) // A-Z
                || (v >= 0x61 && v <= 0x7A) // a-z
                || v == 0x2E || v == 0x2D || v == 0x5F || v == 0x20 // . - _ space
        }
    }

    public static func resolveAppEntry(bundleId: String, in entries: [DockAppEntry]) -> DockAppEntry? {
        guard isSafeBundleID(bundleId) else { return nil }
        return entries.first(where: { $0.bundleId == bundleId })
    }

    public static func computeETag(for data: Data) -> String {
        let digest = SHA256.hash(data: data)
        let hex = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        return "\"icon-\(hex)\""
    }

    // MARK: - Observation Lifecycle

    public func startObserving(onChange: @escaping @Sendable () -> Void) {
        lock.withLock {
            self.onChange = onChange
            guard !observing else { return }
            observing = true
            let nc = NSWorkspace.shared.notificationCenter
            let names: [Notification.Name] = [
                NSWorkspace.didActivateApplicationNotification,
                NSWorkspace.didLaunchApplicationNotification,
                NSWorkspace.didTerminateApplicationNotification,
            ]
            for name in names {
                let tok = nc.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                    guard let self else { return }
                    if name == NSWorkspace.didActivateApplicationNotification || name == NSWorkspace.didLaunchApplicationNotification,
                       let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                       app.activationPolicy == .regular,
                       let bid = app.bundleIdentifier,
                       Self.isSafeBundleID(bid) {
                        self.recordRecent(bundleId: bid)
                    }
                    self.scheduleNotify()
                }
                workspaceTokens.append(tok)
            }
        }
    }

    public func stopObserving() {
        lock.withLock {
            guard observing else { return }
            observing = false
            onChange = nil
            debounceWork?.cancel()
            debounceWork = nil
            let nc = NSWorkspace.shared.notificationCenter
            for tok in workspaceTokens { nc.removeObserver(tok) }
            workspaceTokens.removeAll()
        }
    }

    private func scheduleNotify() {
        let cb: (@Sendable () -> Void)? = lock.withLock {
            debounceWork?.cancel()
            let callback = onChange
            let item = DispatchWorkItem {
                callback?()
            }
            debounceWork = item
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.1, execute: item)
            return nil
        }
        _ = cb
    }

    public func recordRecent(bundleId: String) {
        guard Self.isSafeBundleID(bundleId) else { return }
        let snapshot: [String]? = lock.withLock {
            recentBundleIDs.removeAll { $0 == bundleId }
            recentBundleIDs.insert(bundleId, at: 0)
            if recentBundleIDs.count > 24 {
                recentBundleIDs = Array(recentBundleIDs.prefix(24))
            }
            return recentBundleIDs
        }
        if let snapshot {
            persistJSON(snapshot, to: recentURL)
        }
    }

    public func togglePin(bundleId: String) -> Bool {
        guard Self.isSafeBundleID(bundleId) else { return false }
        let (isPinned, snapshot) = lock.withLock { () -> (Bool, [String]) in
            if let idx = pinnedBundleIDs.firstIndex(of: bundleId) {
                pinnedBundleIDs.remove(at: idx)
                return (false, pinnedBundleIDs)
            } else {
                pinnedBundleIDs.append(bundleId)
                return (true, pinnedBundleIDs)
            }
        }
        persistJSON(snapshot, to: pinsURL)
        scheduleNotify()
        return isPinned
    }

    // MARK: - App Inventory

    public func discoverApps(forceRefresh: Bool = false) -> [DockAppEntry] {
        let now = CFAbsoluteTimeGetCurrent()
        let baseEntries: [DockAppEntry]
        if !forceRefresh, let cached = lock.withLock({ (now - inventoryCache.ts < 60 && !inventoryCache.entries.isEmpty) ? inventoryCache.entries : nil }) {
            baseEntries = cached
        } else {
            let scanned = scanInstalledApplications()
            lock.withLock { inventoryCache = (scanned, now) }
            baseEntries = scanned
        }

        // Overlay live running/frontmost/recent metadata on top of cached static scan.
        let runningApps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var runningByBID: [String: NSRunningApplication] = [:]
        for app in runningApps {
            if let bid = app.bundleIdentifier {
                runningByBID[bid] = app
            }
        }
        let recents = lock.withLock { recentBundleIDs }
        var rankByBID: [String: Int] = [:]
        for (idx, bid) in recents.enumerated() {
            rankByBID[bid] = idx
        }

        var merged: [DockAppEntry] = baseEntries.map { entry in
            var copy = entry
            if let run = runningByBID.removeValue(forKey: entry.bundleId) {
                copy.running = true
                copy.pid = run.processIdentifier
                copy.active = (run.processIdentifier == frontPID)
            } else {
                copy.running = false
                copy.pid = nil
                copy.active = false
            }
            copy.recentRank = rankByBID[entry.bundleId]
            return copy
        }

        // Include running `.regular` apps outside standard `/Applications` scan roots (e.g., dev builds).
        for (bid, run) in runningByBID {
            guard Self.isSafeBundleID(bid), let path = run.bundleURL?.path else { continue }
            merged.append(DockAppEntry(
                bundleId: bid,
                name: run.localizedName ?? bid,
                path: path,
                category: "running",
                isAccessory: false,
                running: true,
                active: run.processIdentifier == frontPID,
                pid: run.processIdentifier,
                recentRank: rankByBID[bid],
                iconVer: "1"
            ))
        }

        return merged.sorted { a, b in
            a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    private func scanInstalledApplications() -> [DockAppEntry] {
        let fm = FileManager.default
        let homeApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        let roots: [URL] = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
            URL(fileURLWithPath: "/System/Cryptexes/App/System/Applications", isDirectory: true),
            homeApps,
        ]
        var seen: Set<String> = []
        var out: [DockAppEntry] = []

        for root in roots {
            guard fm.fileExists(atPath: root.path) else { continue }
            guard let items = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
                continue
            }
            for item in items {
                if item.pathExtension.lowercased() == "app" {
                    if let entry = buildEntry(from: item), !seen.contains(entry.bundleId) {
                        seen.insert(entry.bundleId)
                        out.append(entry)
                    }
                } else {
                    // Depth-2 scan for subfolders inside /Applications (e.g., Utilities, Setapp).
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: item.path, isDirectory: &isDir), isDir.boolValue,
                       let subItems = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                        for sub in subItems where sub.pathExtension.lowercased() == "app" {
                            if let entry = buildEntry(from: sub), !seen.contains(entry.bundleId) {
                                seen.insert(entry.bundleId)
                                out.append(entry)
                            }
                        }
                    }
                }
            }
        }
        return out
    }

    private func buildEntry(from rawURL: URL) -> DockAppEntry? {
        let url = rawURL.resolvingSymlinksInPath()
        guard let bundle = Bundle(url: url),
              let bid = bundle.bundleIdentifier,
              Self.isSafeBundleID(bid) else {
            return nil
        }
        let info = bundle.infoDictionary ?? [:]
        let name = (info["CFBundleDisplayName"] as? String)
            ?? (info["CFBundleName"] as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let rawCat = (info["LSApplicationCategoryType"] as? String) ?? ""
        let category: String
        if url.path.contains("/Utilities/") || rawCat.contains("utilities") {
            category = "utilities"
        } else {
            category = "app"
        }
        let isAccessory = (info["LSUIElement"] as? Bool) == true || (info["LSUIElement"] as? String) == "1"
        let modTime = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)
        let iconVer = modTime.map { String(Int($0.timeIntervalSince1970)) } ?? "1"
        return DockAppEntry(
            bundleId: bid,
            name: name,
            path: url.path,
            category: category,
            isAccessory: isAccessory,
            running: false,
            active: false,
            pid: nil,
            recentRank: nil,
            iconVer: iconVer
        )
    }

    // MARK: - Secure Icon Rendering & Caching

    public func iconPNG(forBundleID bundleId: String, size rawSize: Int = 96) -> CachedAppIcon? {
        guard Self.isSafeBundleID(bundleId) else { return nil }
        let size = max(32, min(256, rawSize))
        let cacheKey = "\(bundleId)@\(size)" as NSString
        if let cachedData = iconCache.object(forKey: cacheKey),
           let cachedTag = etagCache.object(forKey: cacheKey) {
            return CachedAppIcon(data: cachedData as Data, etag: cachedTag as String)
        }

        // Strict allowlist lookup: ONLY serve icons for discovered installed/running app bundles.
        let apps = discoverApps(forceRefresh: false)
        guard let entry = Self.resolveAppEntry(bundleId: bundleId, in: apps) else {
            return nil
        }

        let image = NSWorkspace.shared.icon(forFile: entry.path)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: size,
            pixelsHigh: size,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = NSSize(width: size, height: size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: size, height: size), from: .zero, operation: .copy, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()

        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        let etag = Self.computeETag(for: png)
        iconCache.setObject(png as NSData, forKey: cacheKey, cost: png.count)
        etagCache.setObject(etag as NSString, forKey: cacheKey)
        return CachedAppIcon(data: png, etag: etag)
    }

    // MARK: - Dock State Payload

    public func dockStatePayload() -> [String: Any] {
        let apps = discoverApps(forceRefresh: false)
        let byBID = Dictionary(uniqueKeysWithValues: apps.map { ($0.bundleId, $0) })
        let (pins, recents) = lock.withLock { (pinnedBundleIDs, recentBundleIDs) }

        let pinnedEntries: [[String: Any]] = pins.compactMap { bid in
            guard let e = byBID[bid] else { return nil }
            return entryDict(e)
        }
        let runningEntries: [[String: Any]] = apps
            .filter { $0.running }
            .sorted { ($0.active ? 0 : 1, $0.recentRank ?? 999) < ($1.active ? 0 : 1, $1.recentRank ?? 999) }
            .map(entryDict)
        let recentEntries: [[String: Any]] = recents.compactMap { bid in
            guard let e = byBID[bid], !e.running else { return nil }
            return entryDict(e)
        }.prefix(8).map { $0 }
        let folders: [[String: Any]] = Self.defaultFolders.map { ["id": $0.id, "name": $0.name] }

        return [
            "type": "dock_state",
            "ts": Int64(Date().timeIntervalSince1970 * 1000),
            "pinned": pinnedEntries,
            "running": runningEntries,
            "recent": recentEntries,
            "folders": folders,
        ]
    }

    private func entryDict(_ e: DockAppEntry) -> [String: Any] {
        [
            "bundleId": e.bundleId,
            "name": e.name,
            "category": e.category,
            "isAccessory": e.isAccessory,
            "running": e.running,
            "active": e.active,
            "pid": e.pid.map { $0 as Any } ?? NSNull(),
            "recentRank": e.recentRank.map { $0 as Any } ?? NSNull(),
            "iconVer": e.iconVer,
        ]
    }

    // MARK: - Window Inspection & App Actions

    public func windows(forPID pid: Int32) -> [DockWindowInfo] {
        guard pid > 0, AXIsProcessTrusted() else { return [] }
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.15)
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &raw) == .success,
              let wins = raw as? [AXUIElement] else {
            return []
        }
        return wins.enumerated().prefix(20).map { idx, win in
            let title = (AccessibilityReader.copyString(win, attr: kAXTitleAttribute as CFString) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let minimized = AccessibilityReader.copyBool(win, attr: kAXMinimizedAttribute as CFString) ?? false
            let frame = AccessibilityReader.copyFrame(win)
            return DockWindowInfo(
                index: idx,
                title: title.isEmpty ? "Window \(idx + 1)" : title,
                minimized: minimized,
                frame: frame
            )
        }
    }

    public func performAction(
        action rawAction: String,
        bundleId: String?,
        name: String?,
        pid: Int32?,
        windowIndex: Int?,
        force: Bool = false
    ) -> (ok: Bool, message: String) {
        let act = rawAction.lowercased()
        switch act {
        case "open", "focus", "focus_or_open":
            if let bid = bundleId, Self.isSafeBundleID(bid) {
                if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bid }) {
                    running.unhide()
                    running.activate(options: [.activateAllWindows])
                    recordRecent(bundleId: bid)
                    return (true, "Focused \(running.localizedName ?? name ?? bid).")
                }
                if let entry = Self.resolveAppEntry(bundleId: bid, in: discoverApps(forceRefresh: false)) {
                    let ok = NSWorkspace.shared.open(URL(fileURLWithPath: entry.path))
                    if ok { recordRecent(bundleId: bid) }
                    return (ok, ok ? "Opened \(entry.name)." : "Failed to open \(entry.name).")
                }
            }
            if let name, !name.isEmpty {
                return MacOSBridge.openApp(name)
            }
            return (false, "Missing app bundleId or name.")

        case "raise_window":
            guard let targetPID = resolvedPID(pid: pid, bundleId: bundleId), AXIsProcessTrusted() else {
                return (false, "Cannot inspect windows (missing PID or AX permission).")
            }
            let appEl = AXUIElementCreateApplication(targetPID)
            AXUIElementSetMessagingTimeout(appEl, 0.15)
            var raw: CFTypeRef?
            guard AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &raw) == .success,
                  let wins = raw as? [AXUIElement],
                  let idx = windowIndex, idx >= 0, idx < wins.count else {
                return (false, "Target window not found.")
            }
            let win = wins[idx]
            AXUIElementSetAttributeValue(win, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            let err = AXUIElementPerformAction(win, kAXRaiseAction as CFString)
            NSRunningApplication(processIdentifier: targetPID)?.activate(options: [.activateAllWindows])
            return (err == .success, err == .success ? "Raised window." : "AXRaise failed (\(err.rawValue)).")

        case "hide":
            guard let targetPID = resolvedPID(pid: pid, bundleId: bundleId),
                  let app = NSRunningApplication(processIdentifier: targetPID) else {
                return (false, "App is not running.")
            }
            let ok = app.hide()
            return (ok, ok ? "Hid \(app.localizedName ?? "app")." : "Failed to hide app.")

        case "quit", "force_quit":
            guard let targetPID = resolvedPID(pid: pid, bundleId: bundleId),
                  let app = NSRunningApplication(processIdentifier: targetPID) else {
                return (false, "App is not running.")
            }
            let ok = (force || act == "force_quit") ? app.forceTerminate() : app.terminate()
            return (ok, ok ? "Sent quit to \(app.localizedName ?? "app")." : "Failed to quit app.")

        case "pin":
            guard let bid = bundleId, Self.isSafeBundleID(bid) else {
                return (false, "Invalid bundleId.")
            }
            let pinned = togglePin(bundleId: bid)
            return (true, pinned ? "Pinned to Dock." : "Unpinned from Dock.")

        case "reveal":
            guard let bid = bundleId,
                  let entry = Self.resolveAppEntry(bundleId: bid, in: discoverApps(forceRefresh: false)) else {
                return (false, "App not found in inventory.")
            }
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: entry.path)])
            return (true, "Revealed \(entry.name) in Finder.")

        default:
            return (false, "Unsupported Dock action '\(rawAction)'.")
        }
    }

    private func resolvedPID(pid: Int32?, bundleId: String?) -> Int32? {
        let selfPID = ProcessInfo.processInfo.processIdentifier
        if let pid, pid > 0 {
            guard pid != selfPID,
                  let app = NSRunningApplication(processIdentifier: pid),
                  app.activationPolicy == .regular,
                  !app.isTerminated else {
                return nil
            }
            return pid
        }
        if let bid = bundleId, Self.isSafeBundleID(bid) {
            return NSWorkspace.shared.runningApplications.first(where: {
                $0.bundleIdentifier == bid &&
                $0.activationPolicy == .regular &&
                $0.processIdentifier != selfPID &&
                !$0.isTerminated
            })?.processIdentifier
        }
        return nil
    }

    // MARK: - Persistence

    private func loadPersistedState() {
        let dec = JSONDecoder()
        if let d = try? Data(contentsOf: recentURL),
           let list = try? dec.decode([String].self, from: d) {
            recentBundleIDs = list.filter(Self.isSafeBundleID)
        }
        if let d = try? Data(contentsOf: pinsURL),
           let list = try? dec.decode([String].self, from: d) {
            pinnedBundleIDs = list.filter(Self.isSafeBundleID)
        }
    }

    private func persistJSON<T: Encodable>(_ obj: T, to url: URL) {
        guard let data = try? JSONEncoder().encode(obj) else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        _ = chmod(dir.path, 0o700)
        let tmpURL = dir.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        let fd = open(tmpURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { return }
        var writeOK = true
        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var total = 0
            while total < rawBuf.count {
                let n = Darwin.write(fd, base.advanced(by: total), rawBuf.count - total)
                if n < 0 {
                    if errno == EINTR { continue }
                    writeOK = false
                    break
                }
                if n == 0 {
                    writeOK = false
                    break
                }
                total += n
            }
        }
        close(fd)
        if writeOK {
            if rename(tmpURL.path, url.path) != 0 {
                unlink(tmpURL.path)
            }
        } else {
            unlink(tmpURL.path)
        }
    }
}
