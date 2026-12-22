import AppKit
import ApplicationServices
import CoreGraphics
import CoreVideo
import Darwin
import FluidAudio
import Foundation
import Network
import Security

public enum RemoteMirrorTier: String, Codable, Sendable {
    case video
    case paused
    case stats
    case control
    case deck

    /// Parses active mirror tier strings and coerces legacy `"tiles"` / `"semantic"` / `"feed"` to `.video`.
    public static func parse(_ raw: String?) -> RemoteMirrorTier? {
        guard let normalized = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !normalized.isEmpty else { return nil }
        switch normalized {
        case "video", "feed", "tiles", "semantic":
            return .video
        case "paused":
            return .paused
        case "stats":
            return .stats
        case "control":
            return .control
        case "deck":
            return .deck
        default:
            return nil
        }
    }

    public static func normalizeConfigTier(_ raw: String?) -> String {
        switch parse(raw) {
        case .paused: return "paused"
        case .stats: return "stats"
        case .control: return "control"
        case .deck: return "deck"
        case .video, .none: return "video"
        }
    }
}

public enum RemoteVoiceMode: String, Codable, Sendable {
    case auto
    case dictate
    case agent

    /// Dictate-first spine: coerces legacy `auto`/`agent` mode requests to `.dictate`.
    public static func coerceDictateFirst(_ raw: String? = nil) -> RemoteVoiceMode {
        .dictate
    }
}

/// Decoded binary audio frame from the remote client (`0x10` legacy or `0x12` sequenced).
public enum RemoteAudioFrame: Equatable, Sendable {
    case legacy(pcm: Data)
    case sequenced(seq: UInt32, pcm: Data)

    /// Parses `0x10` + raw PCM16 LE or `0x12` + `seq: UInt32 BE` + raw PCM16 LE.
    /// Returns `nil` for unknown types or truncated `0x12` headers (`count < 5`).
    public static func parse(_ data: Data) -> RemoteAudioFrame? {
        guard let first = data.first else { return nil }
        if first == RemoteBinaryType.clientPCM16.rawValue {
            return .legacy(pcm: Data(data.dropFirst()))
        }
        if first == RemoteBinaryType.clientPCM16Seq.rawValue {
            guard data.count >= 5 else { return nil }
            let start = data.startIndex
            let seq: UInt32 =
                (UInt32(data[start + 1]) << 24)
                | (UInt32(data[start + 2]) << 16)
                | (UInt32(data[start + 3]) << 8)
                | UInt32(data[start + 4])
            return .sequenced(seq: seq, pcm: Data(data.dropFirst(5)))
        }
        return nil
    }
}

/// Pure, bounded per-session tracker for unlimited streaming dictation:
/// tracks `sessionId`, monotonic `segId`, duplicate-`seq` dropping, periodic ACK cadence,
/// and reconnect `audio_resume` state without buffering raw audio.
public struct RemoteAudioSessionTracker: Sendable, Equatable {
    public static let defaultAckEveryChunks = 25

    public private(set) var active = false
    public private(set) var sessionId: String = ""
    public private(set) var numericSessionID: UInt64 = 0
    public private(set) var generation: UInt64 = 0
    public private(set) var segId: Int = 1
    public private(set) var hasAckedSeq = false
    public private(set) var lastAckedSeq: UInt32 = 0
    public private(set) var hasCommittedSeq = false
    public private(set) var lastCommittedSeq: UInt32 = 0
    public private(set) var chunksSinceAck = 0
    public private(set) var lastPartialText = ""
    public private(set) var lastPartialSentAt: Double = 0
    public let ackEveryChunks: Int

    public init(ackEveryChunks: Int = RemoteAudioSessionTracker.defaultAckEveryChunks) {
        self.ackEveryChunks = max(1, ackEveryChunks)
    }

    /// JSON-friendly ACK value (`-1` when no sequenced chunk has been durably committed yet).
    /// Only committed segments advance this watermark so reconnects never drop uncommitted audio.
    public var ackSeqValue: Int64 {
        hasCommittedSeq ? Int64(lastCommittedSeq) : -1
    }

    public mutating func start(sessionId rawID: String?, numericSessionID: UInt64) -> String {
        let trimmed = rawID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolved = trimmed.isEmpty ? UUID().uuidString : trimmed
        self.active = true
        self.sessionId = resolved
        self.numericSessionID = numericSessionID
        self.generation &+= 1
        self.segId = 1
        self.hasAckedSeq = false
        self.lastAckedSeq = 0
        self.hasCommittedSeq = false
        self.lastCommittedSeq = 0
        self.chunksSinceAck = 0
        self.lastPartialText = ""
        self.lastPartialSentAt = 0
        return resolved
    }

    /// Restores metadata for a matching `audio_resume` session from the last durably committed watermark
    /// so any uncommitted audio chunks from the dropped socket are safely replayed without loss.
    public mutating func resumeFrom(
        sessionId: String,
        numericSessionID: UInt64,
        segId: Int,
        hasAckedSeq: Bool,
        lastAckedSeq: UInt32
    ) {
        self.active = true
        self.sessionId = sessionId
        self.numericSessionID = numericSessionID
        self.generation &+= 1
        self.segId = max(1, segId)
        self.hasAckedSeq = hasAckedSeq
        self.lastAckedSeq = lastAckedSeq
        self.hasCommittedSeq = hasAckedSeq
        self.lastCommittedSeq = lastAckedSeq
        self.chunksSinceAck = 0
        self.lastPartialText = ""
        self.lastPartialSentAt = 0
    }

    public struct IngestDecision: Equatable, Sendable {
        public let accepted: Bool
        public let shouldEmitPeriodicAck: Bool
        public let ackSeqValue: Int64
        public let receivedSeq: UInt32?
    }

    /// Validates an incoming chunk (deduping `0x12` frames where `seq <= lastAckedSeq`).
    /// Emitted `ackSeqValue` stays pinned to `lastCommittedSeq` until a segment commit advances it.
    public mutating func acceptFrame(_ frame: RemoteAudioFrame) -> IngestDecision {
        guard active else {
            return IngestDecision(accepted: false, shouldEmitPeriodicAck: false, ackSeqValue: ackSeqValue, receivedSeq: nil)
        }
        switch frame {
        case .legacy:
            return IngestDecision(accepted: true, shouldEmitPeriodicAck: false, ackSeqValue: ackSeqValue, receivedSeq: nil)
        case .sequenced(let seq, _):
            if hasAckedSeq && seq <= lastAckedSeq {
                return IngestDecision(accepted: false, shouldEmitPeriodicAck: false, ackSeqValue: ackSeqValue, receivedSeq: nil)
            }
            hasAckedSeq = true
            lastAckedSeq = seq
            chunksSinceAck += 1
            let emitAck = chunksSinceAck >= ackEveryChunks
            if emitAck { chunksSinceAck = 0 }
            return IngestDecision(accepted: true, shouldEmitPeriodicAck: emitAck, ackSeqValue: ackSeqValue, receivedSeq: seq)
        }
    }

    public mutating func shouldEmitPartial(text: String, now: Double, minIntervalSec: Double = 0.25) -> Bool {
        guard !text.isEmpty else { return false }
        if text != lastPartialText || (now - lastPartialSentAt) >= minIntervalSec {
            lastPartialText = text
            lastPartialSentAt = now
            return true
        }
        return false
    }

    /// Returns the `segId` for the segment being committed, advances `segId`, and promotes the durable
    /// `lastCommittedSeq` watermark strictly up to `upToSeq` (or `lastAckedSeq` when `nil` on `audio_end`).
    public mutating func advanceSegmentAfterCommit(upToSeq: UInt32? = nil) -> Int {
        let committed = segId
        segId += 1
        if let target = upToSeq {
            if !hasCommittedSeq || target > lastCommittedSeq {
                hasCommittedSeq = true
                lastCommittedSeq = target
            }
        } else if hasAckedSeq {
            if !hasCommittedSeq || lastAckedSeq > lastCommittedSeq {
                hasCommittedSeq = true
                lastCommittedSeq = lastAckedSeq
            }
        }
        lastPartialText = ""
        lastPartialSentAt = 0
        return committed
    }

    public mutating func resetPartialThrottle() {
        lastPartialText = ""
        lastPartialSentAt = 0
    }

    public mutating func markFinishing() {
        active = false
        chunksSinceAck = 0
    }

    public mutating func stop() {
        active = false
        generation &+= 1
        chunksSinceAck = 0
        lastPartialText = ""
        lastPartialSentAt = 0
    }
}

/// Strictly FIFO async task queue used to serialize all `ParakeetUnifiedSTT` operations per client
/// so rapid bursts of audio chunks and `audio_end` barriers never reorder or race.
public final class RemoteFIFOSerialQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var tail: Task<Void, Never>?
    private var pendingCount = 0

    public init() {}

    public func enqueue(_ operation: @escaping @Sendable () async -> Void) {
        lock.withLock {
            pendingCount += 1
            let prev = tail
            let next = Task { [weak self] in
                if let prev { await prev.value }
                await operation()
                self?.lock.withLock {
                    if let s = self { s.pendingCount = max(0, s.pendingCount - 1) }
                }
            }
            tail = next
        }
    }

    /// Suspends until every operation enqueued before this call has finished.
    public func drain() async {
        let current = lock.withLock { tail }
        if let current {
            await current.value
        }
    }

    public var inFlightCount: Int {
        lock.withLock { pendingCount }
    }
}

/// Deterministic helper for focus_state inspection and auto/dictate/agent routing.
public enum RemoteFocusInspector {
    public struct FocusProbe: Equatable, Sendable {
        public var pid: Int32
        public var appName: String
        public var bundleId: String?
        public var windowTitle: String
        public var hasFocus: Bool
        public var isEditable: Bool
        public var isSecure: Bool
        public var role: String
        public var label: String

        public init(
            pid: Int32,
            appName: String,
            bundleId: String? = nil,
            windowTitle: String,
            hasFocus: Bool,
            isEditable: Bool,
            isSecure: Bool,
            role: String,
            label: String
        ) {
            self.pid = pid
            self.appName = appName
            self.bundleId = bundleId
            self.windowTitle = windowTitle
            self.hasFocus = hasFocus
            self.isEditable = isEditable
            self.isSecure = isSecure
            self.role = role
            self.label = label
        }

        public var fingerprint: String {
            "\(pid)|\(appName)|\(bundleId ?? "")|\(windowTitle)|\(hasFocus)|\(isEditable)|\(isSecure)|\(role)|\(label)"
        }

        public func toPayload() -> [String: Any] {
            var dict: [String: Any] = [
                "type": "focus_state",
                "hasFocus": hasFocus,
                "isEditable": isEditable,
                "isSecure": isSecure,
                "role": role,
                "label": label,
                "appName": appName,
                "windowTitle": windowTitle,
            ]
            if let bundleId {
                dict["bundleId"] = bundleId
            }
            return dict
        }
    }

    private static let editableRoles: Set<String> = [
        "AXTextField", "AXTextArea", "AXSearchField", "AXComboBox", "AXSecureTextField"
    ]

    nonisolated(unsafe) private static let focusProbeAttrs: CFArray = [
        kAXRoleAttribute,
        kAXSubroleAttribute,
        kAXTitleAttribute,
        kAXDescriptionAttribute,
        "AXPlaceholderValue",
        kAXHelpAttribute,
    ] as CFArray

    public static let dictationBlockedSecureMessage = "Dictation blocked: focused field is secure."

    public static func makeDictateHelloFields() -> [String: Any] {
        [
            "sttModel": "parakeet-unified",
            "voiceMode": RemoteVoiceMode.dictate.rawValue,
            "unlimitedDictation": true,
        ]
    }

    /// In Dictate-first mode, typing is always allowed unless the focused field is secure.
    public static func shouldAllowDictationTyping(isSecure: Bool) -> Bool {
        !isSecure
    }

    public static func isEditableRole(_ role: String) -> Bool {
        editableRoles.contains(role)
    }

    public static func shouldDictate(voiceMode: RemoteVoiceMode, isEditable: Bool, isSecure: Bool) -> Bool {
        switch voiceMode {
        case .dictate:
            return !isSecure
        case .agent:
            return false
        case .auto:
            return isEditable && !isSecure
        }
    }

    public static func focusChanged(from previousFingerprint: String, to probe: FocusProbe) -> Bool {
        probe.fingerprint != previousFingerprint
    }

    /// Lightweight focus-only probe — reads frontmost app and `kAXFocusedUIElementAttribute`
    /// without walking the full AX tree. Returns `nil` when AX trust is absent or screen is locked.
    public static func probeFrontmostFocus(screenLocked: Bool = MacPowerMonitor.shared.snapshot().screenLocked) -> FocusProbe? {
        guard !screenLocked, AXIsProcessTrusted() else { return nil }
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let pid = app.processIdentifier
        guard pid > 0 else { return nil }
        let appName = app.localizedName ?? "App"
        let bundleId = app.bundleIdentifier

        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.15)

        let focusedWin = AccessibilityReader.copyElement(appEl, attr: kAXFocusedWindowAttribute as CFString)
            ?? AccessibilityReader.copyElement(appEl, attr: kAXMainWindowAttribute as CFString)
        let windowTitle = focusedWin.flatMap {
            AccessibilityReader.copyString($0, attr: kAXTitleAttribute as CFString)
        } ?? ""

        guard let focused = AccessibilityReader.copyElement(appEl, attr: kAXFocusedUIElementAttribute as CFString) else {
            return FocusProbe(
                pid: pid,
                appName: appName,
                bundleId: bundleId,
                windowTitle: windowTitle,
                hasFocus: false,
                isEditable: false,
                isSecure: false,
                role: "",
                label: ""
            )
        }

        let attrs = AccessibilityReader.copyMultiple(focused, attrs: focusProbeAttrs)
        let rawRole = (attrs[0] as? String) ?? ""
        let subrole = (attrs[1] as? String) ?? ""
        let isSecure: Bool
        if rawRole.isEmpty && subrole.isEmpty {
            isSecure = AccessibilityReader.isSecure(focused)
        } else {
            isSecure = rawRole == "AXSecureTextField" || subrole == "AXSecureTextField"
        }
        let role = isSecure ? "AXSecureTextField" : rawRole
        let isEditable = isEditableRole(role)
        let title = (attrs[2] as? String) ?? ""
        let desc = (attrs[3] as? String) ?? ""
        let placeholder = (attrs[4] as? String) ?? ""
        let help = (attrs[5] as? String) ?? ""
        let label = [title, desc, placeholder, help]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? ""

        return FocusProbe(
            pid: pid,
            appName: appName,
            bundleId: bundleId,
            windowTitle: windowTitle,
            hasFocus: true,
            isEditable: isEditable,
            isSecure: isSecure,
            role: role,
            label: String(label.prefix(80))
        )
    }

    public static func buildFocusPayload(from snapshot: ScreenSnapshot) -> [String: Any] {
        guard let focused = snapshot.elements.first(where: { $0.isFocused }) else {
            return [
                "type": "focus_state",
                "hasFocus": false,
                "isEditable": false,
                "isSecure": false,
                "role": "",
                "label": "",
                "appName": snapshot.appName,
                "windowTitle": snapshot.windowTitle,
            ]
        }
        let isSecure = focused.isSecure || focused.role == "AXSecureTextField"
        let isEditable = isEditableRole(focused.role)
        return [
            "type": "focus_state",
            "hasFocus": true,
            "isEditable": isEditable,
            "isSecure": isSecure,
            "role": focused.role,
            "label": String(focused.label.prefix(80)),
            "appName": snapshot.appName,
            "windowTitle": snapshot.windowTitle,
        ]
    }
}

public struct RemoteServerStatus: Codable, Sendable {
    public var running: Bool
    public var bindHost: String
    public var port: Int
    public var localURL: String
    public var connectedClients: Int
    public var tokenConfigured: Bool
    public var keepAwakeActive: Bool
    public var macState: MacAvailabilityState
}

/// Optional `Network.framework` (`NWListener`) single-port HTTP + WebSocket server.
/// Strictly binds to `127.0.0.1` / `::1` (for `tailscale serve`) or a Tailscale CGNAT/ULA IP (`100.64.0.0/10`, `fd7a:115c:a1e0::/48`).
/// Serves the embedded mobile PWA, direct VideoToolbox H.264/HEVC Feed,
/// live 16 kHz PCM unlimited streaming dictation over WebSocket, SafetyGate approvals, and an instant Stop kill switch.
public final class RemoteServer: @unchecked Sendable {
    public enum ServerError: Error, LocalizedError {
        case disallowedBindHost(String)
        case invalidPort(Int)

        public var errorDescription: String? {
            switch self {
            case .disallowedBindHost(let h):
                return "Refused to bind to '\(h)'. Only 127.0.0.1, ::1, or a Tailscale IP (100.64.0.0/10) is allowed."
            case .invalidPort(let p):
                return "Invalid port \(p). Expected 1024...65535."
            }
        }
    }

    private let dispatcher: DaemonDispatcher
    public let deckStore: DeckStore
    public let deckEngine: DeckEngine
    private let sessions = RemoteSessionStore(persistence: .keychain())
    private let powerMonitor: MacPowerMonitor
    private let videoEncoder = VideoToolboxEncoder()
    private let videoABR = VideoABRController()
    private let queue = DispatchQueue(label: "dev.glide.remote.net", qos: .userInteractive)
    private let videoControlQueue = DispatchQueue(label: "dev.glide.remote.videoctl", qos: .utility)
    private let axQueue = DispatchQueue(label: "dev.glide.remote.ax", qos: .userInitiated)
    private let lock = NSLock()
    private var focusProbeScheduled = false
    private var focusProbeDirty = false

    private var listener: NWListener?
    private var bindHost = "127.0.0.1"
    private var port = 7842
    private var overrideToken: String?
    private var clients: [UUID: RemoteWSClient] = [:]
    private var screenSubID: UUID?
    private var powerSubID: UUID?
    private var axSubID: UUID?
    private var activeDisplayBounds = ScreenRect(x: 0, y: 0, width: 1440, height: 900)
    private var focusTimerTask: Task<Void, Never>?
    private var sysStatsTimerTask: Task<Void, Never>?
    private var ccTimerTask: Task<Void, Never>?
    private var lastCCStateFingerprint = ""
    private var bioChallenges: [String: CFAbsoluteTime] = [:]
    private var workflowRecording = false
    private var recordedWorkflowSteps: [String] = []
    private var nextDictationNumericID: UInt64 = 1
    private var recentDictationMeta: RemoteDictationResumeMeta?
    private var activeHTTPConnections = 0
    private static let maxHTTPConnections = 32
    private static let maxWSClients = 8
    private static let httpReadTimeoutSeconds: TimeInterval = 10.0
    private static let approvalTTL: CFAbsoluteTime = 60.0
    private static let maxPendingApprovals = 32
    private var pendingApprovals: [String: PendingApproval] = [:]
    public let hostId: String = RemoteServer.loadOrCreateHostID()

    private struct PendingApproval {
        let id: String
        let clientId: UUID
        let kind: String
        let fingerprint: String
        let expiresAt: CFAbsoluteTime
    }

    private final class HTTPConnGuard: @unchecked Sendable {
        private let lock = NSLock()
        private var released = false
        private let onRelease: @Sendable () -> Void

        init(onRelease: @escaping @Sendable () -> Void) {
            self.onRelease = onRelease
        }

        func release() {
            let shouldFire = lock.withLock { () -> Bool in
                guard !released else { return false }
                released = true
                return true
            }
            if shouldFire { onRelease() }
        }
    }

    private static func restrictivenessRank(_ mode: DelegationMode) -> Int {
        switch mode {
        case .guide: return 5
        case .dryRun: return 4
        case .review: return 3
        case .assist: return 2
        case .background: return 1
        case .drive: return 0
        }
    }

    private static func stricterMode(_ a: DelegationMode, _ b: DelegationMode) -> DelegationMode {
        restrictivenessRank(a) >= restrictivenessRank(b) ? a : b
    }

    private func issuePendingApproval(clientId: UUID, kind: String, fingerprint: String) -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            return ""
        }
        let id = Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let now = CFAbsoluteTimeGetCurrent()
        lock.withLock {
            pendingApprovals = pendingApprovals.filter { $0.value.expiresAt > now }
            while pendingApprovals.count >= Self.maxPendingApprovals,
                  let oldestKey = pendingApprovals.min(by: { $0.value.expiresAt < $1.value.expiresAt })?.key {
                pendingApprovals.removeValue(forKey: oldestKey)
            }
            pendingApprovals[id] = PendingApproval(
                id: id,
                clientId: clientId,
                kind: kind,
                fingerprint: fingerprint,
                expiresAt: now + Self.approvalTTL
            )
        }
        return id
    }

    private func consumePendingApproval(id: String, clientId: UUID, kind: String, fingerprint: String) -> Bool {
        guard !id.isEmpty else { return false }
        let now = CFAbsoluteTimeGetCurrent()
        return lock.withLock {
            pendingApprovals = pendingApprovals.filter { $0.value.expiresAt > now }
            guard let entry = pendingApprovals[id] else { return false }
            guard entry.clientId == clientId,
                  entry.kind == kind,
                  entry.fingerprint == fingerprint,
                  entry.expiresAt > now else {
                return false
            }
            pendingApprovals.removeValue(forKey: id)
            return true
        }
    }

    private func consumePendingDSLByCommand(_ command: String, clientId: UUID) -> Bool {
        let now = CFAbsoluteTimeGetCurrent()
        return lock.withLock {
            pendingApprovals = pendingApprovals.filter { $0.value.expiresAt > now }
            guard let matchKey = pendingApprovals.first(where: {
                $0.value.clientId == clientId && $0.value.kind == "dsl" && $0.value.fingerprint == command && $0.value.expiresAt > now
            })?.key else {
                return false
            }
            pendingApprovals.removeValue(forKey: matchKey)
            return true
        }
    }

    private static func valueFingerprint(_ value: Any?) -> String {
        guard let value, !(value is NSNull) else { return "nil" }
        if JSONSerialization.isValidJSONObject([value]),
           let d = try? JSONSerialization.data(withJSONObject: [value], options: [.sortedKeys]),
           let s = String(data: d, encoding: .utf8) {
            return s
        }
        return String(describing: value)
    }

    private static func ccActionFingerprint(module: String, action: String, value: Any?) -> String {
        "cc|\(module.lowercased())|\(action.lowercased())|\(valueFingerprint(value))"
    }

    private static func dockActionFingerprint(
        action: String,
        bundleId: String?,
        name: String?,
        pid: Int32?,
        windowIndex: Int?,
        layout: String?,
        force: Bool
    ) -> String {
        "dock|\(action.lowercased())|\(bundleId ?? "")|\(name ?? "")|\(pid.map(String.init) ?? "")|\(windowIndex.map(String.init) ?? "")|\(layout ?? "")|\(force)"
    }

    private static func deckActionFingerprint(widgetId: String?, slot: String, phase: String, action: DeckAction) -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let actionJSON = (try? enc.encode(action)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        return "deck|\(widgetId ?? "")|\(slot.lowercased())|\(phase.lowercased())|\(actionJSON)"
    }

    private struct RemoteDictationResumeMeta: @unchecked Sendable {
        let sessionId: String
        let segId: Int
        let hasAckedSeq: Bool
        let lastAckedSeq: UInt32
        let dictationSession: DictationSession?
        let expiresAt: Date
    }

    private func allocateDictationNumericID() -> UInt64 {
        lock.withLock {
            let id = nextDictationNumericID
            nextDictationNumericID &+= 1
            if nextDictationNumericID == 0 { nextDictationNumericID = 1 }
            return id
        }
    }

    private func saveRecentDictationMeta(
        sessionId: String,
        segId: Int,
        hasAckedSeq: Bool,
        lastAckedSeq: UInt32,
        dictationSession: DictationSession?
    ) {
        guard !sessionId.isEmpty else { return }
        let meta = RemoteDictationResumeMeta(
            sessionId: sessionId,
            segId: segId,
            hasAckedSeq: hasAckedSeq,
            lastAckedSeq: lastAckedSeq,
            dictationSession: dictationSession,
            expiresAt: Date().addingTimeInterval(120)
        )
        lock.withLock { recentDictationMeta = meta }
    }

    private func takeRecentDictationMeta(matching sessionId: String) -> RemoteDictationResumeMeta? {
        lock.withLock {
            guard let meta = recentDictationMeta else { return nil }
            guard meta.expiresAt > Date() else {
                recentDictationMeta = nil
                return nil
            }
            guard meta.sessionId == sessionId else { return nil }
            recentDictationMeta = nil
            return meta
        }
    }

    private func clearRecentDictationMeta(matching sessionId: String) {
        lock.withLock {
            if recentDictationMeta?.sessionId == sessionId {
                recentDictationMeta = nil
            }
        }
    }

    /// Stable per-Mac identifier exposed on `/api/me` and `hello` so USB `127.0.0.1:7842`
    /// clients isolate cookies and icon caches when plugged into a different Mac.
    public static func loadOrCreateHostID() -> String {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = appSupport.appendingPathComponent("Glide", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("host-id")
        if let existing = try? String(contentsOf: url, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !existing.isEmpty {
            return existing
        }
        let fresh = UUID().uuidString.lowercased()
        try? fresh.write(to: url, atomically: true, encoding: .utf8)
        return fresh
    }

    public func issueBiometricChallenge() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            return ""
        }
        let nonce = Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let now = CFAbsoluteTimeGetCurrent()
        lock.withLock {
            bioChallenges = bioChallenges.filter { now - $0.value < 60 }
            bioChallenges[nonce] = now
        }
        return nonce
    }

    public func consumeBiometricChallenge(_ nonce: String) -> Bool {
        let now = CFAbsoluteTimeGetCurrent()
        return lock.withLock {
            guard let issued = bioChallenges.removeValue(forKey: nonce) else { return false }
            return (now - issued) < 60
        }
    }
    private var lastFocusFingerprint = ""
    private var activeVideoCodec: RemoteVideoCodec = .h264
    private var activeVideoBitrate: Int = 1_500_000
    private var activeVideoMaxWidth: Int32 = 1280
    private var lastABRTickTime: CFAbsoluteTime = 0

    public init(dispatcher: DaemonDispatcher, powerMonitor: MacPowerMonitor = .shared, overrideToken: String? = nil) {
        self.dispatcher = dispatcher
        self.deckStore = DeckStore(baseDirectory: dispatcher.engine.store.baseDirectory)
        self.deckEngine = DeckEngine(engine: dispatcher.engine)
        self.powerMonitor = powerMonitor
        self.overrideToken = overrideToken
        self.videoEncoder.setPacketHandler { [weak self] packet in
            self?.broadcastVideoPacket(packet)
        }
    }

    public func deckFileURL() async -> URL {
        deckStore.deckURL
    }

    public func reloadDeck() async -> DeckSnapshot {
        let snap = await deckStore.load()
        broadcastDeckState(snap)
        return snap
    }

    public func resetDeck(presetId: String) async throws -> DeckSnapshot {
        let snap = try await deckStore.resetPresets(presetId: presetId)
        broadcastDeckState(snap)
        return snap
    }

    public func status() -> RemoteServerStatus {
        let (running, host, p, count) = lock.withLock { (listener != nil, bindHost, port, clients.count) }
        let snap = powerMonitor.snapshot()
        let tokenSet = (overrideToken != nil) || (RemoteAuth.currentToken() != nil)
        return RemoteServerStatus(
            running: running,
            bindHost: host,
            port: p,
            localURL: "http://\(host):\(p)",
            connectedClients: count,
            tokenConfigured: tokenSet,
            keepAwakeActive: snap.keepAwakeActive,
            macState: snap.state
        )
    }

    public func start(bindHost rawHost: String = "127.0.0.1", port rawPort: Int = 7842) throws {
        let trimmed = rawHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard RemoteAuth.isAllowedBindHost(trimmed) else {
            throw ServerError.disallowedBindHost(trimmed)
        }
        guard (1024...65535).contains(rawPort), let nwPort = NWEndpoint.Port(rawValue: UInt16(rawPort)) else {
            throw ServerError.invalidPort(rawPort)
        }
        let normalizedHost = trimmed.lowercased() == "localhost" ? "127.0.0.1" : trimmed

        stop()
        if overrideToken == nil {
            _ = RemoteAuth.getOrCreateToken()
        }

        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 20
        let params = NWParameters(tls: nil, tcp: tcp)
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(normalizedHost), port: nwPort)

        let newListener = try NWListener(using: params)
        newListener.newConnectionHandler = { [weak self] conn in
            self?.handleNewConnection(conn)
        }
        newListener.start(queue: queue)

        lock.withLock {
            listener = newListener
            bindHost = normalizedHost
            port = rawPort
        }

        powerMonitor.startObserving()
        let pID = powerMonitor.addListener { [weak self] snap in
            self?.handlePowerChange(snap)
        }
        Task { @MainActor in
            AXLiveCache.shared.startObserving()
        }
        let aID = AXLiveCache.shared.addInvalidationListener { [weak self] kind in
            self?.handleAXChange(kind)
        }
        lock.withLock {
            powerSubID = pID
            axSubID = aID
        }
        let ds = self.deckStore
        Task {
            await ds.startWatching { [weak self] snap in
                self?.broadcastDeckState(snap)
            }
        }
    }

    public func stop() {
        let (oldListener, oldClients, oldScreenSub, oldPowerSub, oldAXSub, oldTimer, oldSysStats, oldCCTimer) = lock.withLock {
            let l = listener; listener = nil
            let c = Array(clients.values); clients.removeAll()
            let s = screenSubID; screenSubID = nil
            let p = powerSubID; powerSubID = nil
            let a = axSubID; axSubID = nil
            let t = focusTimerTask; focusTimerTask = nil
            let st = sysStatsTimerTask; sysStatsTimerTask = nil
            let cc = ccTimerTask; ccTimerTask = nil
            lastCCStateFingerprint = ""
            lastFocusFingerprint = ""
            focusProbeScheduled = false
            focusProbeDirty = false
            pendingApprovals.removeAll()
            return (l, c, s, p, a, t, st, cc)
        }
        oldTimer?.cancel()
        oldSysStats?.cancel()
        oldCCTimer?.cancel()
        let ds = self.deckStore
        let de = self.deckEngine
        Task {
            await ds.stopWatching()
            await de.cancelAll()
            await de.releaseAllHeldModifiers()
        }
        MacControlCenterBridge.shared.stopObserving()
        MacDockMonitor.shared.stopObserving()
        MacAudioStreamer.shared.stop()
        if let a = oldAXSub { AXLiveCache.shared.removeInvalidationListener(a) }
        if let p = oldPowerSub { powerMonitor.removeListener(p) }
        if let s = oldScreenSub { ScreenStreamCache.shared.removeSubscriber(s) }
        videoEncoder.invalidate()
        for client in oldClients {
            cancelDictationOnClose(for: client)
            client.close()
        }
        oldListener?.cancel()
        powerMonitor.setActiveClientCount(0)
        VirtualDisplayManager.shared.disable()
    }

    public func rotateTokenAndDisconnect() -> String {
        let fresh = RemoteAuth.rotateToken()
        let oldClients = lock.withLock { () -> [RemoteWSClient] in
            let c = Array(clients.values)
            clients.removeAll()
            pendingApprovals.removeAll()
            return c
        }
        for c in oldClients {
            c.sendJSON(["type": "error", "message": "Pairing token rotated."])
            c.close()
        }
        powerMonitor.setActiveClientCount(0)
        Task { await sessions.revokeAll() }
        reconcileCapture()
        return fresh
    }

    // MARK: - Connection lifecycle

    private func handleNewConnection(_ conn: NWConnection) {
        let accepted = lock.withLock { () -> Bool in
            guard activeHTTPConnections < Self.maxHTTPConnections else { return false }
            activeHTTPConnections += 1
            return true
        }
        guard accepted else {
            conn.cancel()
            return
        }
        let connGuard = HTTPConnGuard { [weak self] in
            self?.lock.withLock {
                if let s = self { s.activeHTTPConnections = max(0, s.activeHTTPConnections - 1) }
            }
        }
        conn.stateUpdateHandler = { state in
            switch state {
            case .failed, .cancelled:
                connGuard.release()
            default:
                break
            }
        }
        conn.start(queue: queue)
        let peerIP = Self.extractPeerIP(from: conn.currentPath?.remoteEndpoint ?? conn.endpoint)
        let timeoutBox = HTTPReadTimeout()
        readHTTPRequest(conn: conn, accumulated: Data(), peer: peerIP, connGuard: connGuard, timeout: timeoutBox)
    }

    private final class HTTPReadTimeout: @unchecked Sendable {
        private let lock = NSLock()
        private var item: DispatchWorkItem?

        func reset(on queue: DispatchQueue, after seconds: TimeInterval, action: @escaping @Sendable () -> Void) {
            let newItem = DispatchWorkItem(block: action)
            let old = lock.withLock { () -> DispatchWorkItem? in
                let prev = item
                item = newItem
                return prev
            }
            old?.cancel()
            queue.asyncAfter(deadline: .now() + seconds, execute: newItem)
        }

        func cancel() {
            let old = lock.withLock { () -> DispatchWorkItem? in
                let prev = item
                item = nil
                return prev
            }
            old?.cancel()
        }
    }

    private static func extractPeerIP(from endpoint: NWEndpoint?) -> String {
        guard let endpoint else { return "unknown" }
        if case .hostPort(let host, _) = endpoint {
            switch host {
            case .ipv4(let addr):
                var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                let raw = addr.rawValue
                let str = raw.withUnsafeBytes { ptr -> String? in
                    guard let base = ptr.baseAddress,
                          inet_ntop(AF_INET, base, &buf, socklen_t(buf.count)) != nil else { return nil }
                    return String(cString: buf)
                }
                return str ?? "unknown"
            case .ipv6(let addr):
                var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                let raw = addr.rawValue
                let str = raw.withUnsafeBytes { ptr -> String? in
                    guard let base = ptr.baseAddress,
                          inet_ntop(AF_INET6, base, &buf, socklen_t(buf.count)) != nil else { return nil }
                    return String(cString: buf)
                }
                return str ?? "unknown"
            case .name(let name, _):
                return name.lowercased()
            @unknown default:
                return "unknown"
            }
        }
        return "unknown"
    }

    private func isLoopbackBound() -> Bool {
        let h = lock.withLock { bindHost }.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return h == "127.0.0.1" || h == "::1" || h == "localhost"
    }

    private static func normalizeHostToken(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !s.isEmpty,
              !s.contains(where: { $0.isWhitespace || $0 == "/" || $0 == "@" || $0 == "\\" || $0 == "?" || $0 == "#" }) else {
            return nil
        }
        if s.hasPrefix("[") {
            guard let close = s.firstIndex(of: "]") else { return nil }
            let inside = String(s[s.index(after: s.startIndex)..<close])
            let rest = s[s.index(after: close)...]
            if !rest.isEmpty {
                guard rest.hasPrefix(":") else { return nil }
                let portPart = rest.dropFirst()
                guard !portPart.isEmpty, portPart.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { return nil }
            }
            s = inside
        } else if let firstColon = s.firstIndex(of: ":"), firstColon == s.lastIndex(of: ":") {
            let portPart = s[s.index(after: firstColon)...]
            guard !portPart.isEmpty, portPart.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { return nil }
            s = String(s[..<firstColon])
        }
        while s.hasSuffix(".") { s.removeLast() }
        return s.isEmpty ? nil : s
    }

    private func isAllowedHostHeader(_ rawHost: String?) -> Bool {
        guard let rawHost, let host = Self.normalizeHostToken(rawHost) else { return false }
        let listenerHost = Self.normalizeHostToken(lock.withLock { bindHost }) ?? "127.0.0.1"
        if host == "127.0.0.1" || host == "localhost" || host == "::1" || host == listenerHost {
            return true
        }
        if let dns = TailscaleHelper.statusCached().dnsName,
           let normDNS = Self.normalizeHostToken(dns),
           host == normDNS {
            return true
        }
        return false
    }

    private func isOriginMatchingHost(_ req: RemoteHTTPRequest) -> Bool {
        guard let rawOrigin = req.header("origin")?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawOrigin.isEmpty else {
            return true
        }
        if rawOrigin.lowercased() == "null" { return false }
        guard let comps = URLComponents(string: rawOrigin),
              let scheme = comps.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let originHostRaw = comps.host,
              let originHost = Self.normalizeHostToken(originHostRaw),
              let reqHost = Self.normalizeHostToken(req.header("host") ?? "") else {
            return false
        }
        return originHost == reqHost
    }

    private func isJSONContentType(_ req: RemoteHTTPRequest) -> Bool {
        guard let rawCT = req.header("content-type") else { return false }
        let mediaType = rawCT.split(separator: ";", maxSplits: 1).first?
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return mediaType == "application/json"
    }

    private func readHTTPRequest(conn: NWConnection, accumulated: Data, peer: String, connGuard: HTTPConnGuard, timeout: HTTPReadTimeout) {
        timeout.reset(on: queue, after: Self.httpReadTimeoutSeconds) {
            connGuard.release()
            conn.cancel()
        }
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else {
                timeout.cancel()
                connGuard.release()
                conn.cancel()
                return
            }
            var buffer = accumulated
            if let data, !data.isEmpty {
                buffer.append(data)
            }
            if RemoteHTTPCodec.isPayloadTooLarge(buffer) {
                timeout.cancel()
                let resp = RemoteHTTPCodec.response(
                    status: 413,
                    body: jsonBytes(["error": "Payload too large."])
                )
                self.sendAndClose(conn, resp)
                return
            }
            if let badReason = RemoteHTTPCodec.hasBadFraming(buffer) {
                timeout.cancel()
                let resp = RemoteHTTPCodec.response(
                    status: 400,
                    body: jsonBytes(["error": badReason])
                )
                self.sendAndClose(conn, resp)
                return
            }
            if let parsed = RemoteHTTPCodec.parse(buffer) {
                timeout.cancel()
                let req = parsed.request
                Task {
                    await self.dispatchHTTP(req, conn: conn, peer: peer, connGuard: connGuard)
                }
                return
            }
            if isComplete || error != nil {
                timeout.cancel()
                connGuard.release()
                conn.cancel()
                return
            }
            self.readHTTPRequest(conn: conn, accumulated: buffer, peer: peer, connGuard: connGuard, timeout: timeout)
        }
    }

    private func expectedPairingToken() -> String {
        overrideToken ?? RemoteAuth.getOrCreateToken()
    }

    private func identity(from req: RemoteHTTPRequest, peer: String, trustProxyHeaders: Bool) -> RemoteIdentity {
        RemoteIdentity(
            tailscaleLogin: trustProxyHeaders ? req.header("tailscale-user-login") : nil,
            tailscaleName: trustProxyHeaders ? req.header("tailscale-user-name") : nil,
            peerDescription: peer
        )
    }

    private func bearerToken(from req: RemoteHTTPRequest) -> String? {
        guard let auth = req.header("authorization") else { return nil }
        if auth.lowercased().hasPrefix("bearer ") {
            return String(auth.dropFirst(7)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    private func authenticatedIdentity(
        from req: RemoteHTTPRequest,
        identity ident: RemoteIdentity,
        cfg: GlideConfig,
        peerKey: String
    ) async -> RemoteIdentity? {
        if let cookieOK = await sessions.validateSession(
            cookieHeader: req.header("cookie"),
            identity: ident,
            allowlist: cfg.remoteAllowedUsers
        ) {
            return cookieOK
        }
        if let tok = bearerToken(from: req),
           case .authorized(let id) = await sessions.authenticate(
               presentedToken: tok,
               expectedToken: expectedPairingToken(),
               identity: ident,
               allowlist: cfg.remoteAllowedUsers,
               peerKey: peerKey
           ) {
            return id
        }
        return nil
    }

    private func dispatchHTTP(_ req: RemoteHTTPRequest, conn: NWConnection, peer: String, connGuard: HTTPConnGuard) async {
        // Block any request arriving through Tailscale Funnel (public internet exposure).
        if let funnel = req.header("tailscale-funnel-request")?.trimmingCharacters(in: .whitespacesAndNewlines),
           !funnel.isEmpty {
            sendJSONHTTP(conn, status: 403, obj: ["error": "Tailscale Funnel requests are forbidden."])
            return
        }
        // Validate Host header against explicit allowlist to prevent DNS rebinding.
        guard isAllowedHostHeader(req.header("host")) else {
            sendJSONHTTP(conn, status: 403, obj: ["error": "Disallowed Host header."])
            return
        }

        let cfg = await dispatcher.engine.store.loadConfig()
        let trustProxy = isLoopbackBound()
        let ident = identity(from: req, peer: peer, trustProxyHeaders: trustProxy)
        let isHTTPS = trustProxy && (req.header("x-forwarded-proto")?.lowercased() == "https")
        let peerKey = peer

        // Public PWA static shell (no screen data, no secrets).
        if req.method == "GET" {
            switch req.path {
            case "/", "/index.html":
                let resp = RemoteHTTPCodec.response(status: 200, contentType: "text/html; charset=utf-8", body: Data(RemotePWA.indexHTML.utf8))
                sendAndClose(conn, resp)
                return
            case "/manifest.webmanifest":
                let resp = RemoteHTTPCodec.response(status: 200, contentType: "application/manifest+json", body: Data(RemotePWA.manifestJSON.utf8))
                sendAndClose(conn, resp)
                return
            case "/icon.svg":
                let resp = RemoteHTTPCodec.response(status: 200, contentType: "image/svg+xml", body: Data(RemotePWA.iconSVG.utf8))
                sendAndClose(conn, resp)
                return
            case "/icon-192.png":
                let resp = RemoteHTTPCodec.response(status: 200, contentType: "image/png", body: RemotePWA.icon192PNG)
                sendAndClose(conn, resp)
                return
            case "/icon-512.png":
                let resp = RemoteHTTPCodec.response(status: 200, contentType: "image/png", body: RemotePWA.icon512PNG)
                sendAndClose(conn, resp)
                return
            case "/healthz":
                sendJSONHTTP(conn, status: 200, obj: ["ok": true])
                return
            default:
                break
            }
        }

        if req.method == "GET" && req.path == "/api/apps" {
            guard await authenticatedIdentity(from: req, identity: ident, cfg: cfg, peerKey: peerKey) != nil else {
                sendJSONHTTP(conn, status: 401, obj: ["error": "Unauthorized"])
                return
            }
            let forceRefresh = (req.queryItem("refresh") == "1" || req.queryItem("refresh") == "true")
            let apps = MacDockMonitor.shared.discoverApps(forceRefresh: forceRefresh)
            let items: [[String: Any]] = apps.map { e in
                [
                    "bundleId": e.bundleId,
                    "name": e.name,
                    "path": e.path,
                    "category": e.category,
                    "isAccessory": e.isAccessory,
                    "running": e.running,
                    "active": e.active,
                    "pid": e.pid.map { $0 as Any } ?? NSNull(),
                    "recentRank": e.recentRank.map { $0 as Any } ?? NSNull(),
                    "iconVer": e.iconVer,
                ]
            }
            sendJSONHTTP(conn, status: 200, obj: ["apps": items, "count": items.count])
            return
        }

        if req.method == "GET" && req.path == "/api/app-icon" {
            guard await authenticatedIdentity(from: req, identity: ident, cfg: cfg, peerKey: peerKey) != nil else {
                sendJSONHTTP(conn, status: 401, obj: ["error": "Unauthorized"])
                return
            }
            guard let bundleId = req.queryItem("bundleId"), MacDockMonitor.isSafeBundleID(bundleId) else {
                sendJSONHTTP(conn, status: 400, obj: ["error": "Invalid or missing bundleId."])
                return
            }
            let rawSize = Int(req.queryItem("size") ?? "96") ?? 96
            guard let icon = MacDockMonitor.shared.iconPNG(forBundleID: bundleId, size: rawSize) else {
                sendJSONHTTP(conn, status: 404, obj: ["error": "App icon not found."])
                return
            }
            if RemoteHTTPCodec.matchesETag(header: req.header("if-none-match"), etag: icon.etag) {
                let resp = RemoteHTTPCodec.response(
                    status: 304,
                    cacheControl: "private, max-age=86400",
                    extraHeaders: [("ETag", icon.etag)]
                )
                sendAndClose(conn, resp)
                return
            }
            let resp = RemoteHTTPCodec.response(
                status: 200,
                contentType: "image/png",
                cacheControl: "private, max-age=86400",
                extraHeaders: [("ETag", icon.etag)],
                body: icon.data
            )
            sendAndClose(conn, resp)
            return
        }

        if req.method == "GET" && req.path == "/api/deck" {
            guard await authenticatedIdentity(from: req, identity: ident, cfg: cfg, peerKey: peerKey) != nil else {
                sendJSONHTTP(conn, status: 401, obj: ["error": "Unauthorized"])
                return
            }
            let snap = await deckStore.load()
            if RemoteHTTPCodec.matchesETag(header: req.header("if-none-match"), etag: snap.etag) {
                let resp = RemoteHTTPCodec.response(
                    status: 304,
                    cacheControl: "no-store",
                    extraHeaders: [("ETag", snap.etag)]
                )
                sendAndClose(conn, resp)
                return
            }
            let body = (try? DeckStoreConfig.makeEncoder().encode(snap.config)) ?? Data("{}".utf8)
            let resp = RemoteHTTPCodec.response(
                status: 200,
                contentType: "application/json; charset=utf-8",
                cacheControl: "no-store",
                extraHeaders: [("ETag", snap.etag)],
                body: body
            )
            sendAndClose(conn, resp)
            return
        }

        if req.method == "PUT" && req.path == "/api/deck" {
            guard isOriginMatchingHost(req) else {
                sendJSONHTTP(conn, status: 403, obj: ["error": "Cross-origin request rejected."])
                return
            }
            guard isJSONContentType(req) else {
                sendJSONHTTP(conn, status: 415, obj: ["error": "Content-Type must be application/json."])
                return
            }
            guard await authenticatedIdentity(from: req, identity: ident, cfg: cfg, peerKey: peerKey) != nil else {
                sendJSONHTTP(conn, status: 401, obj: ["error": "Unauthorized"])
                return
            }
            if req.body.count > 131_072 {
                let resp = RemoteHTTPCodec.response(
                    status: 413,
                    cacheControl: "no-store",
                    body: jsonBytes(["error": "Deck payload too large (max 131072 bytes).", "maxBytes": 131_072])
                )
                sendAndClose(conn, resp)
                return
            }
            let current = await deckStore.load()
            if let ifMatch = req.header("if-match"), !ifMatch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               !RemoteHTTPCodec.matchesETag(header: ifMatch, etag: current.etag) {
                let serverState = deckStatePayload(from: current)
                let resp = RemoteHTTPCodec.response(
                    status: 409,
                    statusText: "Conflict",
                    cacheControl: "no-store",
                    extraHeaders: [("ETag", current.etag)],
                    body: jsonBytes([
                        "error": "Deck revision conflict.",
                        "conflict": true,
                        "status": 409,
                        "serverRevision": current.config.revision,
                        "serverEtag": current.etag,
                        "serverState": serverState,
                    ])
                )
                sendAndClose(conn, resp)
                return
            }
            guard let rawObj = (try? JSONSerialization.jsonObject(with: req.body)) as? [String: Any] else {
                sendJSONHTTP(conn, status: 400, obj: ["error": "Invalid JSON body."])
                return
            }
            let baseRev = rawObj["baseRevision"] as? Int
            let configData: Data
            if let nested = rawObj["config"], let d = try? JSONSerialization.data(withJSONObject: nested) {
                configData = d
            } else {
                configData = req.body
            }
            let decoded: DeckStoreConfig
            do {
                decoded = try DeckStoreConfig.makeDecoder().decode(DeckStoreConfig.self, from: configData)
            } catch {
                sendJSONHTTP(conn, status: 400, obj: ["error": "Invalid deck config: \(error.localizedDescription)"])
                return
            }
            do {
                let saveRes = try await deckStore.save(config: decoded, baseRevision: baseRev)
                switch saveRes {
                case .saved(let snap):
                    broadcastDeckState(snap)
                    let body = (try? DeckStoreConfig.makeEncoder().encode(snap.config)) ?? Data("{}".utf8)
                    let resp = RemoteHTTPCodec.response(
                        status: 200,
                        contentType: "application/json; charset=utf-8",
                        cacheControl: "no-store",
                        extraHeaders: [("ETag", snap.etag)],
                        body: body
                    )
                    sendAndClose(conn, resp)
                case .conflict(let serverRev, let serverEtag, let serverCfg):
                    let serverSnap = DeckSnapshot(config: serverCfg, etag: serverEtag, fileURL: current.fileURL)
                    let resp = RemoteHTTPCodec.response(
                        status: 409,
                        statusText: "Conflict",
                        cacheControl: "no-store",
                        extraHeaders: [("ETag", serverEtag)],
                        body: jsonBytes([
                            "error": "Deck revision conflict.",
                            "conflict": true,
                            "status": 409,
                            "serverRevision": serverRev,
                            "serverEtag": serverEtag,
                            "serverState": deckStatePayload(from: serverSnap),
                        ])
                    )
                    sendAndClose(conn, resp)
                case .tooLarge(let bytes, let maxBytes):
                    let resp = RemoteHTTPCodec.response(
                        status: 413,
                        cacheControl: "no-store",
                        body: jsonBytes(["error": "Deck config is \(bytes) bytes (max \(maxBytes)).", "bytes": bytes, "maxBytes": maxBytes])
                    )
                    sendAndClose(conn, resp)
                case .invalid(let err):
                    sendJSONHTTP(conn, status: 400, obj: ["error": err.localizedDescription])
                }
            } catch {
                sendJSONHTTP(conn, status: 400, obj: ["error": error.localizedDescription])
            }
            return
        }

        if req.method == "GET" && req.path == "/api/bio-challenge" {
            guard isOriginMatchingHost(req) else {
                sendJSONHTTP(conn, status: 403, obj: ["error": "Cross-origin request rejected."])
                return
            }
            guard await authenticatedIdentity(from: req, identity: ident, cfg: cfg, peerKey: peerKey) != nil else {
                sendJSONHTTP(conn, status: 401, obj: ["error": "Unauthorized"])
                return
            }
            // WebAuthn/biometric verification is not active in this build; do not issue usable challenges over HTTP.
            sendJSONHTTP(conn, status: 501, obj: ["error": "Biometric verification is not active."])
            return
        }

        if req.method == "GET" && req.path == "/api/me" {
            let cookieOK = await sessions.validateSession(cookieHeader: req.header("cookie"), identity: ident, allowlist: cfg.remoteAllowedUsers)
            var authed = cookieOK
            if authed == nil, let tok = bearerToken(from: req) {
                if case .authorized(let id) = await sessions.authenticate(
                    presentedToken: tok, expectedToken: expectedPairingToken(),
                    identity: ident, allowlist: cfg.remoteAllowedUsers, peerKey: peerKey
                ) {
                    authed = id
                }
            }
            if let authed {
                let snap = powerMonitor.snapshot()
                let ts = TailscaleHelper.statusCached()
                let bodyObj: [String: Any] = [
                    "authenticated": true,
                    "hostId": hostId,
                    "login": authed.tailscaleLogin.map { $0 as Any } ?? NSNull(),
                    "name": authed.tailscaleName.map { $0 as Any } ?? NSNull(),
                    "macState": snap.state.rawValue,
                    "defaultTier": cfg.remoteDefaultTier,
                    "vncURL": ts.vncURL.map { $0 as Any } ?? NSNull(),
                    "tailscalePeers": ts.peers.prefix(8).map {
                        ["hostName": $0.hostName, "relay": $0.relay, "direct": $0.direct, "online": $0.online]
                    },
                ]
                sendJSONHTTP(conn, status: 200, obj: bodyObj)
            } else {
                sendJSONHTTP(conn, status: 200, obj: ["authenticated": false, "hostId": hostId])
            }
            return
        }

        if req.method == "POST" && req.path == "/api/pair" {
            guard isOriginMatchingHost(req) else {
                sendJSONHTTP(conn, status: 403, obj: ["error": "Cross-origin request rejected."])
                return
            }
            guard isJSONContentType(req) else {
                sendJSONHTTP(conn, status: 415, obj: ["error": "Content-Type must be application/json."])
                return
            }
            let bodyJSON = (try? JSONSerialization.jsonObject(with: req.body)) as? [String: Any]
            let token = (bodyJSON?["token"] as? String) ?? bearerToken(from: req)
            let res = await sessions.authenticate(
                presentedToken: token,
                expectedToken: expectedPairingToken(),
                identity: ident,
                allowlist: cfg.remoteAllowedUsers,
                peerKey: peerKey
            )
            switch res {
            case .authorized(let verified):
                let sid = await sessions.issueSession(for: verified)
                var cookie = "glide_sid=\(sid); HttpOnly; SameSite=Strict; Path=/; Max-Age=43200"
                if isHTTPS { cookie += "; Secure" }
                let pairObj: [String: Any] = ["ok": true, "login": verified.tailscaleLogin.map { $0 as Any } ?? NSNull()]
                let payload = jsonBytes(pairObj)
                let resp = RemoteHTTPCodec.response(status: 200, extraHeaders: [("Set-Cookie", cookie)], body: payload)
                sendAndClose(conn, resp)
            case .unauthorized(let msg):
                sendJSONHTTP(conn, status: 401, obj: ["ok": false, "error": msg])
            case .rateLimited(let secs):
                let payload = jsonBytes(["ok": false, "error": "Too many attempts. Retry in \(secs)s."])
                let resp = RemoteHTTPCodec.response(status: 429, extraHeaders: [("Retry-After", "\(secs)")], body: payload)
                sendAndClose(conn, resp)
            }
            return
        }

        if req.method == "POST" && req.path == "/api/logout" {
            guard isOriginMatchingHost(req) else {
                sendJSONHTTP(conn, status: 403, obj: ["error": "Cross-origin request rejected."])
                return
            }
            _ = await sessions.revoke(cookieHeader: req.header("cookie"))
            var clearCookie = "glide_sid=; HttpOnly; SameSite=Strict; Path=/; Max-Age=0"
            if isHTTPS { clearCookie += "; Secure" }
            let resp = RemoteHTTPCodec.response(
                status: 200,
                extraHeaders: [("Set-Cookie", clearCookie)],
                body: jsonBytes(["ok": true])
            )
            sendAndClose(conn, resp)
            return
        }

        if req.method == "GET" && req.path == "/ws" {
            guard isOriginMatchingHost(req) else {
                sendJSONHTTP(conn, status: 403, obj: ["error": "Cross-origin WebSocket upgrade rejected."])
                return
            }
            guard req.header("upgrade")?.lowercased() == "websocket",
                  let wsKey = req.header("sec-websocket-key"), !wsKey.isEmpty else {
                sendJSONHTTP(conn, status: 400, obj: ["error": "Expected WebSocket upgrade."])
                return
            }
            var authed = await sessions.validateSession(cookieHeader: req.header("cookie"), identity: ident, allowlist: cfg.remoteAllowedUsers)
            if authed == nil {
                let presented = bearerToken(from: req)
                switch await sessions.authenticate(
                    presentedToken: presented, expectedToken: expectedPairingToken(),
                    identity: ident, allowlist: cfg.remoteAllowedUsers, peerKey: peerKey
                ) {
                case .authorized(let id):
                    authed = id
                case .unauthorized(let msg):
                    sendJSONHTTP(conn, status: 401, obj: ["error": msg])
                    return
                case .rateLimited(let secs):
                    sendJSONHTTP(conn, status: 429, obj: ["error": "Retry in \(secs)s."])
                    return
                }
            }
            guard let verified = authed else {
                sendJSONHTTP(conn, status: 401, obj: ["error": "Unauthorized"])
                return
            }
            let wsFull = lock.withLock { clients.count >= Self.maxWSClients }
            guard !wsFull else {
                sendJSONHTTP(conn, status: 429, obj: ["error": "Too many connected WebSocket clients."])
                return
            }

            let accept = RemoteHTTPCodec.websocketAcceptKey(for: wsKey)
            let upgrade = RemoteHTTPCodec.websocketUpgradeResponse(acceptKey: accept)
            let initialTier = RemoteMirrorTier.parse(cfg.remoteDefaultTier) ?? .video

            let client = RemoteWSClient(conn: conn, identity: verified, tier: initialTier)
            client.onText = { [weak self, weak client] text in
                guard let self, let client else { return }
                // Handle audio session lifecycle synchronously in frame-arrival order so
                // `audio_start` -> binary `0x10`/`0x12` -> `audio_end` never reorder on TCP coalescing.
                if self.handleSyncAudioControl(client, text: text) {
                    return
                }
                Task { await self.handleClientText(client, text: text) }
            }
            client.onBinary = { [weak self, weak client] data in
                guard let self, let client else { return }
                self.handleClientBinary(client, data: data)
            }
            client.onClose = { [weak self, id = client.id] in
                self?.removeClient(id: id)
            }

            conn.send(content: upgrade, completion: .contentProcessed { [weak self] err in
                guard let self, err == nil else {
                    connGuard.release()
                    conn.cancel()
                    return
                }
                connGuard.release()
                self.attachClient(client)
            })
            return
        }

        sendJSONHTTP(conn, status: 404, obj: ["error": "Not found"])
    }

    private func attachClient(_ client: RemoteWSClient) {
        let count: Int? = lock.withLock {
            guard clients.count < Self.maxWSClients else { return nil }
            clients[client.id] = client
            return clients.count
        }
        guard let count else {
            client.sendJSON(["type": "error", "message": "Too many connected WebSocket clients."])
            client.close()
            return
        }
        VirtualDisplayManager.shared.cancelDisconnectTeardown()
        powerMonitor.setActiveClientCount(count)
        client.startReading(on: queue)
        if count == 1 {
            MacDockMonitor.shared.startObserving { [weak self] in
                self?.broadcastDockState()
            }
        }

        Task {
            let cfg = await dispatcher.engine.store.loadConfig()
            let snap = powerMonitor.snapshot()
            let ts = TailscaleHelper.statusCached()
            let bounds = lock.withLock { activeDisplayBounds }
            let helloFields = RemoteFocusInspector.makeDictateHelloFields()
            let helloObj: [String: Any] = [
                "type": "hello",
                "version": "0.1.0",
                "hostId": hostId,
                "login": client.identity.tailscaleLogin.map { $0 as Any } ?? NSNull(),
                "name": client.identity.tailscaleName.map { $0 as Any } ?? NSNull(),
                "mode": cfg.delegationMode.rawValue,
                "tier": client.tier.rawValue,
                "power": encodableToJSONObject(snap),
                "vncURL": ts.vncURL.map { $0 as Any } ?? NSNull(),
                "bounds": ["x": bounds.x, "y": bounds.y, "width": bounds.width, "height": bounds.height],
                "sttModel": helloFields["sttModel"] ?? "parakeet-unified",
                "voiceMode": helloFields["voiceMode"] ?? RemoteVoiceMode.dictate.rawValue,
                "unlimitedDictation": helloFields["unlimitedDictation"] ?? true,
            ]
            client.sendJSON(helloObj)
            scheduleFocusProbe()
            reconcileCapture()
        }
    }

    private func removeClient(id: UUID) {
        let (removed, count) = lock.withLock { () -> (RemoteWSClient?, Int) in
            let r = clients.removeValue(forKey: id)
            pendingApprovals = pendingApprovals.filter { $0.value.clientId != id }
            if clients.isEmpty { lastFocusFingerprint = "" }
            return (r, clients.count)
        }
        if let removed {
            cancelDictationOnClose(for: removed)
        }
        let de = self.deckEngine
        Task {
            await de.cancel(clientId: id)
            await de.releaseHeldModifiers(clientId: id)
        }
        if count == 0 {
            VirtualDisplayManager.shared.scheduleDisconnectTeardown(graceSeconds: 10.0)
            MacDockMonitor.shared.stopObserving()
        }
        powerMonitor.setActiveClientCount(count)
        reconcileCapture()
        reconcileSysStats()
        reconcileCC()
        if !lock.withLock({ clients.values.contains { $0.audioOutEnabled } }) {
            MacAudioStreamer.shared.stop()
        }
    }

    // MARK: - Client message handling

    private func handleSyncAudioControl(_ client: RemoteWSClient, text: String) -> Bool {
        guard text.contains("\"audio_") else { return false }
        guard let data = text.data(using: .utf8),
              let msg = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = msg["type"] as? String else { return false }
        switch type {
        case "audio_start":
            enqueueDictationStart(for: client, sessionId: msg["sessionId"] as? String)
            return true
        case "audio_resume":
            enqueueDictationResume(for: client, sessionId: msg["sessionId"] as? String)
            return true
        case "audio_end":
            enqueueDictationEnd(for: client)
            return true
        case "audio_cancel":
            enqueueDictationCancel(for: client)
            return true
        default:
            return false
        }
    }

    private func handleClientBinary(_ client: RemoteWSClient, data: Data) {
        guard let frame = RemoteAudioFrame.parse(data) else { return }
        enqueueDictationAudio(for: client, frame: frame)
    }

    private func enqueueDictationStart(for client: RemoteWSClient, sessionId rawID: String?) {
        let newNumID = allocateDictationNumericID()
        let (prevNumID, prevExtID, extID, gen) = client.beginDictationSession(
            sessionId: rawID,
            numericSessionID: newNumID
        )
        if !prevExtID.isEmpty {
            clearRecentDictationMeta(matching: prevExtID)
        }
        client.sendJSON(["type": "status", "message": "Listening…", "active": true])
        client.dictationQueue.enqueue { [weak self, weak client] in
            guard let self, let client else { return }
            if let prevNumID {
                await ParakeetUnifiedSTT.shared.cancelSession(sessionID: prevNumID)
            }
            guard client.isDictationGenerationCurrent(gen) else { return }
            await client.resetDictationHistory()
            await ParakeetUnifiedSTT.shared.beginSession(id: newNumID)
            _ = self
            _ = extID
        }
    }

    private func enqueueDictationResume(for client: RemoteWSClient, sessionId rawID: String?) {
        let trimmed = rawID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else {
            enqueueDictationStart(for: client, sessionId: nil)
            return
        }
        // Case 1: matching active session on the same client — preserve everything.
        if let activeAck = client.matchingActiveDictationAck(sessionId: trimmed) {
            client.sendJSON([
                "type": "audio_ack",
                "sessionId": trimmed,
                "lastAckedSeq": activeAck,
            ])
            return
        }
        // Case 2: matching recent disconnected session — restore segId, dedupe seq, and undo history.
        if let meta = takeRecentDictationMeta(matching: trimmed) {
            let newNumID = allocateDictationNumericID()
            let (gen, ackVal) = client.resumeDictationSession(
                sessionId: meta.sessionId,
                numericSessionID: newNumID,
                segId: meta.segId,
                hasAckedSeq: meta.hasAckedSeq,
                lastAckedSeq: meta.lastAckedSeq
            )
            let restoredHistory = meta.dictationSession
            client.dictationQueue.enqueue { [weak client] in
                guard let client, client.isDictationGenerationCurrent(gen) else { return }
                await client.replaceDictationHistory(with: restoredHistory)
                await ParakeetUnifiedSTT.shared.beginSession(id: newNumID)
            }
            client.sendJSON(["type": "status", "message": "Listening…", "active": true])
            client.sendJSON([
                "type": "audio_ack",
                "sessionId": meta.sessionId,
                "lastAckedSeq": ackVal,
            ])
            return
        }
        // Case 3: unknown/expired session — start a fresh session using the supplied sessionId.
        let newNumID = allocateDictationNumericID()
        let (prevNumID, _, extID, gen) = client.beginDictationSession(
            sessionId: trimmed,
            numericSessionID: newNumID
        )
        client.dictationQueue.enqueue { [weak client] in
            guard let client else { return }
            if let prevNumID {
                await ParakeetUnifiedSTT.shared.cancelSession(sessionID: prevNumID)
            }
            guard client.isDictationGenerationCurrent(gen) else { return }
            await client.resetDictationHistory()
            await ParakeetUnifiedSTT.shared.beginSession(id: newNumID)
        }
        client.sendJSON(["type": "status", "message": "Listening…", "active": true])
        client.sendJSON([
            "type": "audio_ack",
            "sessionId": extID,
            "lastAckedSeq": Int64(-1),
        ])
    }

    private func enqueueDictationAudio(for client: RemoteWSClient, frame: RemoteAudioFrame) {
        let pcm: Data
        switch frame {
        case .legacy(let d), .sequenced(_, let d):
            pcm = d
        }
        guard !pcm.isEmpty else { return }
        guard let ticket = client.acceptDictationFrame(frame) else { return }
        client.dictationQueue.enqueue { [weak self, weak client] in
            guard let self, let client else { return }
            guard client.isDictationGenerationCurrent(ticket.generation) else { return }
            do {
                let upd = try await ParakeetUnifiedSTT.shared.appendPCM16(pcm, sessionID: ticket.numericSessionID)
                guard !upd.isStaleSession, client.isDictationGenerationCurrent(ticket.generation) else { return }
                let now = CFAbsoluteTimeGetCurrent()
                if !upd.partialText.isEmpty,
                   let segId = client.checkAndRecordPartialEmission(
                       generation: ticket.generation,
                       text: upd.partialText,
                       now: now
                   )
                {
                    // Safety invariant: NEVER type/execute partial text.
                    client.sendJSON([
                        "type": "transcript_partial",
                        "text": upd.partialText,
                        "segId": segId,
                        "sttMs": 0,
                    ])
                }
                if ticket.shouldEmitPeriodicAck {
                    client.sendJSON([
                        "type": "audio_ack",
                        "sessionId": ticket.sessionId,
                        "lastAckedSeq": ticket.ackSeqValue,
                    ])
                }
                if upd.shouldCommitSegment {
                    let reason = upd.pauseElapsedSec >= ParakeetUnifiedSTT.defaultPauseCommitSeconds
                        ? "pause"
                        : "soft_cut"
                    await self.commitDictationSegment(
                        for: client,
                        sessionId: ticket.sessionId,
                        numericSessionID: ticket.numericSessionID,
                        generation: ticket.generation,
                        reason: reason,
                        isFinal: false,
                        upToSeq: ticket.receivedSeq
                    )
                }
            } catch {
                client.sendJSON(["type": "error", "message": "STT failed: \(error.localizedDescription)"])
            }
        }
    }

    private func enqueueDictationEnd(for client: RemoteWSClient) {
        guard let snap = client.beginFinishDictationSession() else {
            client.sendJSON(["type": "status", "message": "", "active": false])
            return
        }
        clearRecentDictationMeta(matching: snap.sessionId)
        client.dictationQueue.enqueue { [weak self, weak client] in
            guard let self, let client else { return }
            guard client.isDictationGenerationCurrent(snap.generation) else { return }
            await self.commitDictationSegment(
                for: client,
                sessionId: snap.sessionId,
                numericSessionID: snap.numericSessionID,
                generation: snap.generation,
                reason: "end",
                isFinal: true
            )
            client.sendJSON(["type": "status", "message": "", "active": false])
        }
    }

    private func enqueueDictationCancel(for client: RemoteWSClient) {
        guard let snap = client.cancelDictationSession() else {
            client.sendJSON(["type": "status", "message": "", "active": false])
            return
        }
        clearRecentDictationMeta(matching: snap.sessionId)
        client.dictationQueue.enqueue { [weak client] in
            await ParakeetUnifiedSTT.shared.cancelSession(sessionID: snap.numericSessionID)
            client?.sendJSON(["type": "status", "message": "", "active": false])
        }
    }

    private func cancelDictationOnClose(for client: RemoteWSClient) {
        guard let snap = client.cancelDictationSession() else { return }
        let extID = snap.sessionId
        let segId = snap.segId
        let hasAcked = snap.hasAckedSeq
        let lastAcked = snap.lastAckedSeq
        let numID = snap.numericSessionID
        Task { @MainActor [weak self, weak client] in
            let savedSession = client?.currentDictationHistory()
            await ParakeetUnifiedSTT.shared.cancelSession(sessionID: numID)
            self?.saveRecentDictationMeta(
                sessionId: extID,
                segId: segId,
                hasAckedSeq: hasAcked,
                lastAckedSeq: lastAcked,
                dictationSession: savedSession
            )
        }
    }

    private func commitDictationSegment(
        for client: RemoteWSClient,
        sessionId: String,
        numericSessionID: UInt64,
        generation: UInt64,
        reason: String,
        isFinal: Bool,
        upToSeq: UInt32? = nil
    ) async {
        let t0 = CFAbsoluteTimeGetCurrent()
        let rawText: String
        do {
            rawText = isFinal
                ? try await ParakeetUnifiedSTT.shared.finishSession(sessionID: numericSessionID)
                : try await ParakeetUnifiedSTT.shared.commitSegment(sessionID: numericSessionID)
        } catch {
            client.sendJSON(["type": "error", "message": "STT failed: \(error.localizedDescription)"])
            return
        }
        let sttMs = Int(((CFAbsoluteTimeGetCurrent() - t0) * 1000.0).rounded())
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            client.resetDictationPartialThrottle(generation: generation)
            return
        }
        let (segId, ackSeqValue) = client.advanceDictationSegment(generation: generation, upToSeq: upToSeq)

        var typedOk = false
        var summary = ""
        var dispatchMs: Double = 0

        if rejectIfLocked(client) {
            summary = "Mac is locked. Unlock via Apple Screen Sharing (vnc://) first."
        } else {
            let cfg = await dispatcher.engine.store.loadConfig()
            let obs = await dispatcher.engine.perception.observe(config: cfg, includeOCR: false, includeImage: false)
            let focus = RemoteFocusInspector.buildFocusPayload(from: obs.snapshot)
            client.sendJSON(focus)
            let isSecure = (focus["isSecure"] as? Bool) ?? false

            if !RemoteFocusInspector.shouldAllowDictationTyping(isSecure: isSecure) {
                summary = RemoteFocusInspector.dictationBlockedSecureMessage
                client.sendJSON(["type": "error", "message": summary])
            } else {
                let polishProvider: (any ModelProvider)? = cfg.dictationStyle == .polish
                    ? (try? ProviderFactory.make(spec: cfg.provider, allowCloud: cfg.allowCloud))
                    : nil
                let action = await client.dictationAction(for: text, style: cfg.dictationStyle, provider: polishProvider)
                switch action {
                case .type(let chunk):
                    let step = await InputExecutor.execute(.type(chunk), mode: .drive, snapshot: obs.snapshot)
                    if !step.ok && !AXIsProcessTrusted() {
                        client.sendJSON(["type": "power", "power": encodableToJSONObject(powerMonitor.snapshot())])
                    }
                    typedOk = step.ok
                    dispatchMs = step.dispatchMs
                    summary = step.ok ? "Typed: \(chunk)" : step.message
                case .erase(let count):
                    let step = InputExecutor.eraseBackward(count: count, snapshot: obs.snapshot)
                    if !step.ok && !AXIsProcessTrusted() {
                        client.sendJSON(["type": "power", "power": encodableToJSONObject(powerMonitor.snapshot())])
                    }
                    typedOk = step.ok
                    dispatchMs = step.dispatchMs
                    summary = step.message
                case .undo:
                    let step = await InputExecutor.execute(.press("cmd+z"), mode: .drive, snapshot: nil)
                    if !step.ok && !AXIsProcessTrusted() {
                        client.sendJSON(["type": "power", "power": encodableToJSONObject(powerMonitor.snapshot())])
                    }
                    typedOk = step.ok
                    dispatchMs = step.dispatchMs
                    summary = step.ok ? "Undid last edit." : step.message
                case .insertLastAnswer:
                    summary = "No cached answer to insert."
                    client.sendJSON(["type": "status", "message": summary, "active": false])
                case .none:
                    break
                }
                scheduleFocusProbe()
            }
        }

        client.sendJSON([
            "type": "transcript_commit",
            "segId": segId,
            "text": text,
            "typedOk": typedOk,
            "sttMs": sttMs,
            "reason": reason,
            "lastAckedSeq": ackSeqValue,
        ])
        // Backward-compat events for legacy clients/tests.
        client.sendJSON(["type": "transcript", "text": text, "sttMs": sttMs])
        client.sendJSON([
            "type": "result",
            "request": text,
            "tier": "Dictate",
            "summary": summary,
            "ok": typedOk,
            "totalMs": Double(sttMs) + dispatchMs,
            "tokens": 0,
        ])
        if ackSeqValue >= 0 {
            client.sendJSON([
                "type": "audio_ack",
                "sessionId": sessionId,
                "lastAckedSeq": ackSeqValue,
            ])
        }
    }

    private func handleClientText(_ client: RemoteWSClient, text: String) async {
        guard let data = text.data(using: .utf8),
              let msg = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let type = msg["type"] as? String else { return }

        switch type {
        case "ping":
            var pong: [String: Any] = ["type": "pong"]
            if let ts = msg["ts"] {
                pong["ts"] = ts
            }
            client.sendJSON(pong)

        case "video_stats":
            if let rttMs = msg["rttMs"] as? Double,
               let newBR = videoABR.onRTTSample(rttMs: rttMs) {
                let videoClients = lock.withLock { clients.values.filter { $0.tier == .video } }
                applyABRBitrate(newBR, targets: videoClients)
            }

        case "get_stats":
            emitVideoStats(videoABR.snapshot(), to: [client])

        case "sys_stats":
            let enabled = (msg["enabled"] as? Bool) ?? false
            let sortStr = (msg["sort"] as? String) ?? client.sysStatsSort.rawValue
            let sort = ProcessSortKey(rawValue: sortStr) ?? .cpu
            let intervalMs = (msg["intervalMs"] as? Int) ?? client.sysStatsIntervalMs
            client.setSysStats(enabled: enabled, sort: sort, intervalMs: intervalMs)
            reconcileSysStats()
            if enabled {
                await sendSysStats(to: [client])
            }

        case "cc_subscribe":
            let enabled = (msg["enabled"] as? Bool) ?? false
            client.setCCSubscribed(enabled)
            reconcileCC()
            if enabled {
                await sendCCState(to: [client], force: true)
            }

        case "cc_action":
            let reqId = (msg["reqId"] as? String) ?? ""
            let module = ((msg["module"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let action = ((msg["action"] as? String) ?? "toggle").trimmingCharacters(in: .whitespacesAndNewlines)
            let value = msg["value"]
            let confirmed = (msg["confirmed"] as? Bool) ?? false
            let approvalId = ((msg["approvalId"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !module.isEmpty else {
                client.sendJSON(["type": "cc_action_result", "reqId": reqId, "ok": false, "reason": "Missing module."])
                return
            }
            var cfg = await dispatcher.engine.store.loadConfig()
            let powerSnap = powerMonitor.snapshot()
            let macState: MacAvailabilityState = (powerSnap.screenLocked || !powerSnap.onConsole) ? .locked : powerSnap.state
            let lockoutRisk = isSelfLockoutRisk(for: client)

            // Special case: changing Glide's active DelegationMode directly from Control Center.
            // Refuse remote escalation to a less restrictive mode without host-only confirmation.
            if module.lowercased() == "delegationmode",
               let modeStr = (value as? String) ?? (action != "toggle" ? action : nil),
               let newMode = DelegationMode(rawValue: modeStr) {
                if Self.restrictivenessRank(newMode) < Self.restrictivenessRank(cfg.delegationMode) {
                    client.sendJSON([
                        "type": "cc_action_result",
                        "reqId": reqId,
                        "ok": false,
                        "module": module,
                        "reason": "Refused to escalate delegation mode from \(cfg.delegationMode.displayName) to \(newMode.displayName) remotely; change it on the host Mac.",
                    ])
                    return
                }
                cfg.delegationMode = newMode
                try? await dispatcher.engine.store.saveConfig(cfg)
                client.sendJSON(["type": "cc_action_result", "reqId": reqId, "ok": true, "module": module, "message": "Delegation mode set to \(newMode.displayName).", "source": "Glide"])
                await broadcastCCState(force: true)
                return
            }

            let ccFP = Self.ccActionFingerprint(module: module, action: action, value: value)
            let effectiveConfirmed = confirmed && consumePendingApproval(
                id: approvalId,
                clientId: client.id,
                kind: "cc_action",
                fingerprint: ccFP
            )
            let decision = SafetyGate.evaluateControlCenterAction(
                module: module,
                action: action,
                value: value as? Bool,
                macState: macState,
                delegationMode: cfg.delegationMode,
                selfLockoutRisk: lockoutRisk,
                confirmed: effectiveConfirmed
            )
            switch decision {
            case .confirm(let reason, let risk):
                let newApprovalId = issuePendingApproval(clientId: client.id, kind: "cc_action", fingerprint: ccFP)
                client.sendJSON([
                    "type": "cc_action_result",
                    "reqId": reqId,
                    "ok": false,
                    "module": module,
                    "action": action,
                    "requiresConfirmation": true,
                    "approvalId": newApprovalId,
                    "riskLevel": risk.rawValue,
                    "reason": reason,
                ])
                return
            case .deny(let reason):
                client.sendJSON([
                    "type": "cc_action_result",
                    "reqId": reqId,
                    "ok": false,
                    "module": module,
                    "action": action,
                    "reason": reason,
                ])
                return
            case .allow:
                break
            }

            let outcome = await Task.detached(priority: .userInitiated) {
                MacControlCenterBridge.shared.perform(module: module, action: action, value: value, macState: macState)
            }.value
            client.sendJSON([
                "type": "cc_action_result",
                "reqId": reqId,
                "ok": outcome.ok,
                "module": module,
                "action": action,
                "message": outcome.message,
                "source": outcome.source,
            ])
            await broadcastCCState(force: true)

        case "dock_subscribe", "dock_get":
            let payload = MacDockMonitor.shared.dockStatePayload()
            client.sendJSON(payload)

        case "dock_windows":
            let reqId = (msg["reqId"] as? String) ?? ""
            let bundleId = msg["bundleId"] as? String
            let rawPID = (msg["pid"] as? Int).map(Int32.init)
                ?? bundleId.flatMap { bid in
                    NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bid })?.processIdentifier
                } ?? 0
            let wins = await Task.detached(priority: .userInitiated) {
                MacDockMonitor.shared.windows(forPID: rawPID)
            }.value
            let winObjs: [[String: Any]] = wins.map { w in
                var obj: [String: Any] = ["index": w.index, "title": w.title, "minimized": w.minimized]
                if let f = w.frame {
                    obj["frame"] = ["x": f.x, "y": f.y, "width": f.width, "height": f.height]
                }
                return obj
            }
            client.sendJSON([
                "type": "dock_windows",
                "reqId": reqId,
                "pid": rawPID,
                "bundleId": bundleId ?? "",
                "windows": winObjs,
            ])

        case "dock_action":
            let reqId = (msg["reqId"] as? String) ?? ""
            let action = ((msg["action"] as? String) ?? "focus_or_open").trimmingCharacters(in: .whitespacesAndNewlines)
            let bundleId = msg["bundleId"] as? String
            let name = msg["name"] as? String
            let pid = (msg["pid"] as? Int).map(Int32.init)
            let windowIndex = msg["windowIndex"] as? Int
            let layoutStr = msg["layout"] as? String
            let confirmed = (msg["confirmed"] as? Bool) ?? false
            let approvalId = ((msg["approvalId"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let force = (msg["force"] as? Bool) ?? false
            let cfg = await dispatcher.engine.store.loadConfig()
            let powerSnap = powerMonitor.snapshot()
            let macState: MacAvailabilityState = (powerSnap.screenLocked || !powerSnap.onConsole) ? .locked : powerSnap.state

            let dockFP = Self.dockActionFingerprint(
                action: action,
                bundleId: bundleId,
                name: name,
                pid: pid,
                windowIndex: windowIndex,
                layout: layoutStr,
                force: force
            )
            let effectiveConfirmed = confirmed && consumePendingApproval(
                id: approvalId,
                clientId: client.id,
                kind: "dock_action",
                fingerprint: dockFP
            )
            let decision = SafetyGate.evaluateDockAction(
                action: action,
                bundleId: bundleId,
                appName: name,
                macState: macState,
                delegationMode: cfg.delegationMode,
                confirmed: effectiveConfirmed
            )
            switch decision {
            case .confirm(let reason, let risk):
                let newApprovalId = issuePendingApproval(clientId: client.id, kind: "dock_action", fingerprint: dockFP)
                client.sendJSON([
                    "type": "dock_action_result",
                    "reqId": reqId,
                    "ok": false,
                    "action": action,
                    "requiresConfirmation": true,
                    "approvalId": newApprovalId,
                    "riskLevel": risk.rawValue,
                    "reason": reason,
                ])
                return
            case .deny(let reason):
                client.sendJSON([
                    "type": "dock_action_result",
                    "reqId": reqId,
                    "ok": false,
                    "action": action,
                    "reason": reason,
                ])
                return
            case .allow:
                break
            }

            let res: (ok: Bool, message: String)
            if action.lowercased() == "tile", let layoutStr, let tileLayout = WindowTile(rawValue: layoutStr) {
                res = WindowManager.tile(appName: name, layout: tileLayout)
            } else {
                res = await Task.detached(priority: .userInitiated) {
                    MacDockMonitor.shared.performAction(
                        action: action,
                        bundleId: bundleId,
                        name: name,
                        pid: pid,
                        windowIndex: windowIndex,
                        force: force
                    )
                }.value
            }
            let targetDisplay = (msg["targetDisplay"] as? String)?.lowercased()
            if res.ok, (action.lowercased() == "open" || action.lowercased() == "focus" || action.lowercased() == "focus_or_open") {
                if targetDisplay == "virtual",
                   let vDisplayID = VirtualDisplayManager.shared.status().displayID {
                    // Wait up to 400 ms for newly launched apps to expose their main AXWindow.
                    for _ in 0..<8 {
                        let moved = WindowManager.moveToDisplay(bundleId: bundleId, appName: name, displayID: vDisplayID)
                        if moved.ok { break }
                        try? await Task.sleep(for: .milliseconds(50))
                    }
                } else if let layoutStr, let tileLayout = WindowTile(rawValue: layoutStr) {
                    try? await Task.sleep(for: .milliseconds(120))
                    _ = WindowManager.tile(appName: name, layout: tileLayout)
                }
            }
            client.sendJSON([
                "type": "dock_action_result",
                "reqId": reqId,
                "ok": res.ok,
                "action": action,
                "message": res.message,
            ])
            broadcastDockState()
            if res.ok && (action.lowercased() == "open" || action.lowercased() == "focus" || action.lowercased() == "focus_or_open"),
               let appLabel = name ?? bundleId {
                recordStepIfActive("open \(appLabel)")
            }
            if action.lowercased() == "open" || action.lowercased() == "focus" || action.lowercased() == "focus_or_open" || action.lowercased() == "raise_window" {
                scheduleFocusProbe()
            }

        case "shortcuts_list":
            let names = await Task.detached(priority: .utility) { MacOSBridge.listShortcuts() }.value
            client.sendJSON(["type": "shortcuts_list", "shortcuts": names])

        case "run_shortcut":
            guard await allowDirectInput(client, action: "run_shortcut") else { return }
            guard let scName = (msg["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !scName.isEmpty else { return }
            let scInput = msg["input"] as? String
            let res = await Task.detached(priority: .userInitiated) {
                MacOSBridge.runShortcut(name: scName, input: scInput)
            }.value
            client.sendJSON([
                "type": "result",
                "request": "shortcut: \(scName)",
                "tier": "Shortcut",
                "summary": res.message,
                "ok": res.ok,
                "totalMs": 0,
                "tokens": 0,
            ])

        case "audio_out":
            let enabled = (msg["enabled"] as? Bool) ?? false
            client.setAudioOutEnabled(enabled)
            let outcome = await reconcileAudioOut()
            client.sendJSON([
                "type": "audio_out_ack",
                "enabled": enabled && outcome.ok,
                "ok": outcome.ok,
                "error": outcome.error.map { $0 as Any } ?? NSNull(),
            ])

        case "workflow_record":
            let wfAct = ((msg["action"] as? String) ?? "status").lowercased()
            switch wfAct {
            case "start":
                lock.withLock {
                    workflowRecording = true
                    recordedWorkflowSteps.removeAll()
                }
                client.sendJSON(["type": "workflow_state", "recording": true, "steps": [] as [String]])
            case "stop":
                let steps = lock.withLock { () -> [String] in
                    workflowRecording = false
                    let copy = recordedWorkflowSteps
                    recordedWorkflowSteps.removeAll()
                    return copy
                }
                var savedName: String? = nil
                if let rawName = (msg["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !rawName.isEmpty, !steps.isEmpty {
                    let trigger = ((msg["trigger"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines))
                        .flatMap { $0.isEmpty ? nil : $0 } ?? rawName.lowercased()
                    let wf = SavedWorkflow(name: rawName, trigger: trigger, description: "Recorded from Glide Remote", steps: steps)
                    try? await dispatcher.engine.store.saveWorkflow(wf)
                    savedName = rawName
                }
                client.sendJSON([
                    "type": "workflow_state",
                    "recording": false,
                    "steps": steps,
                    "savedName": savedName.map { $0 as Any } ?? NSNull(),
                ])
            case "list":
                let wfs = await dispatcher.engine.store.loadWorkflows()
                let items: [[String: Any]] = wfs.map {
                    ["id": $0.id, "name": $0.name, "trigger": $0.trigger, "description": $0.description, "steps": $0.steps]
                }
                client.sendJSON(["type": "workflow_list", "workflows": items])
            case "run":
                guard await allowDirectInput(client, action: "workflow_run") else { return }
                let cfg = await dispatcher.engine.store.loadConfig()
                let effectiveMode = Self.stricterMode(.background, cfg.delegationMode)
                guard effectiveMode.allowsInputInjection else {
                    client.sendJSON(["type": "task_status", "ok": false, "state": "failed", "message": "\(cfg.delegationMode.displayName) mode blocks running workflows."])
                    return
                }
                let wfs = await dispatcher.engine.store.loadWorkflows()
                let targetID = msg["id"] as? String
                let targetTrigger = (msg["trigger"] as? String)?.lowercased()
                guard let wf = wfs.first(where: {
                    (targetID != nil && $0.id == targetID) || (targetTrigger != nil && $0.trigger.lowercased() == targetTrigger)
                }) else {
                    client.sendJSON(["type": "task_status", "ok": false, "state": "failed", "message": "Workflow not found."])
                    return
                }
                let arg = msg["arg"] as? String
                client.sendJSON(["type": "task_status", "state": "running", "name": wf.name, "stepCount": wf.steps.count, "message": "Running \(wf.name)…"])
                let requestText = (arg?.isEmpty == false) ? "\(wf.trigger) \(arg!)" : wf.trigger
                let res = await dispatcher.engine.run(request: requestText, modeOverride: effectiveMode, autoApprove: false)
                let wfOK = res.steps.allSatisfy(\.ok) || res.pendingCommand != nil
                await recordRemoteAudit(request: "workflow:\(wf.name)", tier: res.tier, mode: effectiveMode, outcome: wfOK ? "ok" : "failed", client: client, surface: "workflow")
                client.sendJSON(["type": "task_status", "state": wfOK ? "done" : "failed", "ok": wfOK, "name": wf.name, "message": res.summary])
                sendRunResult(res, to: client)
            default:
                let (rec, steps) = lock.withLock { (workflowRecording, recordedWorkflowSteps) }
                client.sendJSON(["type": "workflow_state", "recording": rec, "steps": steps])
            }

        case "menu_tree":
            guard !rejectIfLocked(client) else { return }
            let targetPID = (msg["pid"] as? Int).map(Int32.init)
                ?? NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
            let appName = NSRunningApplication(processIdentifier: targetPID)?.localizedName ?? "App"
            let titles = await Task.detached(priority: .userInitiated) {
                targetPID > 0 && AXIsProcessTrusted() ? AccessibilityReader.collectMenuTitles(pid: targetPID) : []
            }.value
            client.sendJSON(["type": "menu_tree", "pid": targetPID, "appName": appName, "items": Array(titles.prefix(80))])

        case "menu_invoke":
            guard await allowDirectInput(client, action: "menu_invoke") else { return }
            let targetPID = (msg["pid"] as? Int).map(Int32.init)
                ?? NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
            let path: [String]
            if let arr = msg["path"] as? [String] {
                path = arr
            } else if let str = msg["path"] as? String {
                path = str.components(separatedBy: " > ").map { $0.trimmingCharacters(in: .whitespaces) }
            } else {
                path = []
            }
            guard targetPID > 0, !path.isEmpty else { return }
            let ok = await Task.detached(priority: .userInitiated) { () -> Bool in
                guard AXIsProcessTrusted(),
                      let item = AccessibilityReader.findMenuItem(pid: targetPID, path: path) else { return false }
                return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
            }.value
            await recordRemoteAudit(request: "menu:\(path.joined(separator: ">"))", tier: .accessibility, mode: .drive, outcome: ok ? "ok" : "failed", client: client, surface: "control_center")
            client.sendJSON(["type": "status", "message": ok ? "Invoked \(path.last ?? "menu")." : "Menu item unavailable.", "active": false])

        case "deck_get":
            let snap = await deckStore.load()
            let ifRev = msg["ifRevision"] as? Int
            let ifEtag = msg["ifEtag"] as? String
            if (ifRev != nil && ifRev == snap.config.revision)
                || (ifEtag != nil && RemoteHTTPCodec.matchesETag(header: ifEtag, etag: snap.etag)) {
                client.sendJSON(["type": "deck_not_modified", "revision": snap.config.revision, "etag": snap.etag])
            } else {
                client.sendJSON(deckStatePayload(from: snap))
            }

        case "deck_save":
            let reqId = (msg["reqId"] as? String) ?? ""
            let baseRev = msg["baseRevision"] as? Int
            guard let configObj = msg["config"] ?? msg["deck"],
                  let configData = try? JSONSerialization.data(withJSONObject: configObj) else {
                client.sendJSON(["type": "deck_save_result", "reqId": reqId, "ok": false, "status": 400, "error": "Missing or invalid deck config object."])
                return
            }
            if configData.count > 131_072 {
                client.sendJSON(["type": "deck_save_result", "reqId": reqId, "ok": false, "status": 413, "error": "Deck payload too large (max 131072 bytes)."])
                return
            }
            let decoded: DeckStoreConfig
            do {
                decoded = try DeckStoreConfig.makeDecoder().decode(DeckStoreConfig.self, from: configData)
            } catch {
                client.sendJSON(["type": "deck_save_result", "reqId": reqId, "ok": false, "status": 400, "error": "Invalid deck config: \(error.localizedDescription)"])
                return
            }
            do {
                let saveRes = try await deckStore.save(config: decoded, baseRevision: baseRev)
                switch saveRes {
                case .saved(let snap):
                    client.sendJSON([
                        "type": "deck_save_result",
                        "reqId": reqId,
                        "ok": true,
                        "status": 200,
                        "revision": snap.config.revision,
                        "etag": snap.etag,
                    ])
                    broadcastDeckState(snap)
                case .conflict(let serverRev, let serverEtag, let serverCfg):
                    let serverSnap = DeckSnapshot(config: serverCfg, etag: serverEtag, fileURL: deckStore.deckURL)
                    client.sendJSON([
                        "type": "deck_save_result",
                        "reqId": reqId,
                        "ok": false,
                        "status": 409,
                        "conflict": true,
                        "serverRevision": serverRev,
                        "serverEtag": serverEtag,
                        "serverState": deckStatePayload(from: serverSnap),
                    ])
                case .tooLarge(let bytes, let maxBytes):
                    client.sendJSON(["type": "deck_save_result", "reqId": reqId, "ok": false, "status": 413, "error": "Deck config is \(bytes) bytes (max \(maxBytes))."])
                case .invalid(let err):
                    client.sendJSON(["type": "deck_save_result", "reqId": reqId, "ok": false, "status": 400, "error": err.localizedDescription])
                }
            } catch {
                client.sendJSON(["type": "deck_save_result", "reqId": reqId, "ok": false, "status": 400, "error": error.localizedDescription])
            }

        case "deck_reset_presets":
            let reqId = (msg["reqId"] as? String) ?? ""
            guard (msg["confirm"] as? Bool) == true else {
                client.sendJSON([
                    "type": "deck_save_result",
                    "reqId": reqId,
                    "ok": false,
                    "requiresConfirmation": true,
                    "error": "Resetting presets requires confirm: true.",
                ])
                return
            }
            let presetId = (msg["presetId"] as? String) ?? "all"
            do {
                let snap = try await deckStore.resetPresets(presetId: presetId)
                client.sendJSON([
                    "type": "deck_save_result",
                    "reqId": reqId,
                    "ok": true,
                    "status": 200,
                    "presetId": presetId,
                    "revision": snap.config.revision,
                    "etag": snap.etag,
                ])
                broadcastDeckState(snap)
            } catch {
                client.sendJSON(["type": "deck_save_result", "reqId": reqId, "ok": false, "status": 400, "error": error.localizedDescription])
            }

        case "deck_action":
            let reqId = (msg["reqId"] as? String) ?? ""
            let widgetId = msg["widgetId"] as? String
            let phase = (msg["phase"] as? String) ?? "tap"
            let slot = (msg["slot"] as? String) ?? "tap"
            let confirmed = (msg["confirmed"] as? Bool) ?? false
            let approvalId = ((msg["approvalId"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            // Always allow key release ("up") even if mode changed while held.
            if phase.lowercased() != "up" {
                guard await allowDirectInput(client, action: "deck_action") else {
                    client.sendJSON([
                        "type": "deck_action_result",
                        "reqId": reqId,
                        "widgetId": widgetId.map { $0 as Any } ?? NSNull(),
                        "ok": false,
                        "ms": 0,
                        "message": "Action blocked by current mode or lock state.",
                        "error": "blocked",
                    ])
                    return
                }
            }
            var inlineAction: DeckAction?
            if let inlineObj = msg["inlineAction"] {
                guard let inlineData = try? JSONSerialization.data(withJSONObject: inlineObj),
                      let decodedInline = try? DeckStoreConfig.makeDecoder().decode(DeckAction.self, from: inlineData) else {
                    client.sendJSON([
                        "type": "deck_action_result",
                        "reqId": reqId,
                        "widgetId": widgetId.map { $0 as Any } ?? NSNull(),
                        "ok": false,
                        "ms": 0,
                        "message": "Invalid inlineAction payload.",
                        "error": "invalid_inline_action",
                    ])
                    return
                }
                do {
                    try DeckStoreConfig.validateAction(decodedInline, limits: .default)
                } catch {
                    client.sendJSON([
                        "type": "deck_action_result",
                        "reqId": reqId,
                        "widgetId": widgetId.map { $0 as Any } ?? NSNull(),
                        "ok": false,
                        "ms": 0,
                        "message": "Inline action rejected: \(error.localizedDescription)",
                        "error": "invalid_inline_action",
                    ])
                    return
                }
                inlineAction = decodedInline
            }
            let snap = await deckStore.load()
            let resolved = DeckEngine.resolveAction(
                widgetId: widgetId,
                inlineAction: inlineAction,
                slot: slot,
                in: snap.config
            )
            guard let action = resolved.action else {
                client.sendJSON([
                    "type": "deck_action_result",
                    "reqId": reqId,
                    "widgetId": widgetId.map { $0 as Any } ?? NSNull(),
                    "ok": false,
                    "ms": 0,
                    "message": "Widget or inlineAction not found.",
                    "error": "not_found",
                ])
                return
            }
            let cfg = await dispatcher.engine.store.loadConfig()
            let powerSnap = powerMonitor.snapshot()
            let macState: MacAvailabilityState = (powerSnap.screenLocked || !powerSnap.onConsole) ? .locked : powerSnap.state
            let deckFP = Self.deckActionFingerprint(widgetId: widgetId, slot: slot, phase: phase, action: action)
            let effectiveConfirmed = confirmed && consumePendingApproval(
                id: approvalId,
                clientId: client.id,
                kind: "deck_action",
                fingerprint: deckFP
            )
            let result = await deckEngine.execute(
                action: action,
                clientId: client.id,
                phase: phase,
                confirmed: effectiveConfirmed,
                macState: macState,
                delegationMode: cfg.delegationMode,
                selfLockoutRisk: isSelfLockoutRisk(for: client)
            )
            let auditReq = SecretScrubber.scrub(DeckEngine.auditLabel(for: action, widgetTitle: resolved.title))
            let outcomeLabel = result.ok ? "ok" : (result.requiresConfirmation == true ? "confirm" : "failed")
            await recordRemoteAudit(
                request: auditReq,
                tier: .localGrammar,
                mode: cfg.delegationMode,
                outcome: outcomeLabel,
                client: client,
                surface: "deck"
            )
            var payload = result.toJSONObject()
            payload["type"] = "deck_action_result"
            payload["reqId"] = reqId
            payload["widgetId"] = widgetId.map { $0 as Any } ?? NSNull()
            if result.requiresConfirmation == true {
                payload["approvalId"] = issuePendingApproval(clientId: client.id, kind: "deck_action", fingerprint: deckFP)
            }
            client.sendJSON(payload)

        case "deck_slider":
            let reqId = (msg["reqId"] as? String) ?? ""
            let widgetId = msg["widgetId"] as? String
            let target = (msg["target"] as? String) ?? ""
            let value = (msg["value"] as? NSNumber)?.doubleValue
            let delta = (msg["delta"] as? NSNumber)?.doubleValue
            let isFinal = (msg["final"] as? Bool) ?? false
            guard await allowDirectInput(client, action: "deck_slider") else {
                client.sendJSON([
                    "type": "deck_action_result",
                    "reqId": reqId,
                    "widgetId": widgetId.map { $0 as Any } ?? NSNull(),
                    "ok": false,
                    "ms": 0,
                    "message": "Slider blocked by current mode or lock state.",
                    "error": "blocked",
                ])
                return
            }
            var scrubBack: String?
            var scrubFwd: String?
            if target.lowercased() == "scrub", let widgetId {
                let snap = await deckStore.load()
                if let w = DeckEngine.resolveWidget(id: widgetId, in: snap.config),
                   case .scrub(_, let back, let fwd, _) = w.action {
                    scrubBack = back
                    scrubFwd = fwd
                }
            }
            let cfg = await dispatcher.engine.store.loadConfig()
            let powerSnap = powerMonitor.snapshot()
            let macState: MacAvailabilityState = (powerSnap.screenLocked || !powerSnap.onConsole) ? .locked : powerSnap.state
            let result = await deckEngine.applySlider(
                target: target,
                value: value,
                delta: delta,
                final: isFinal,
                macState: macState,
                delegationMode: cfg.delegationMode,
                scrubBackChord: scrubBack,
                scrubFwdChord: scrubFwd
            )
            if isFinal || !result.ok {
                var payload = result.toJSONObject()
                payload["type"] = "deck_action_result"
                payload["reqId"] = reqId
                payload["widgetId"] = widgetId.map { $0 as Any } ?? NSNull()
                client.sendJSON(payload)
            }

        case "modifiers_reset":
            let reqId = (msg["reqId"] as? String) ?? ""
            await deckEngine.releaseAllHeldModifiers()
            client.sendJSON([
                "type": "deck_action_result",
                "reqId": reqId,
                "ok": true,
                "ms": 0,
                "message": "Released all held modifiers.",
            ])

        case "blackout":
            // Emergency privacy kill switch: always works immediately (even mid-task or locked).
            let clearClip = (msg["clearClipboard"] as? Bool) ?? true
            await deckEngine.cancelAll()
            await deckEngine.releaseAllHeldModifiers()
            _ = await dispatcher.handle(DaemonRequest(method: "stop"))
            MacAudioStreamer.shared.stop()
            client.cancelUtterance(clearPCM: true, clearReuse: true)
            enqueueDictationCancel(for: client)
            if clearClip {
                NSPasteboard.general.clearContents()
            }
            let lockOut = MacControlCenterBridge.shared.perform(module: "lock", action: "toggle", value: true, macState: powerMonitor.snapshot().state)
            await recordRemoteAudit(request: "privacy_blackout", tier: .localGrammar, mode: .drive, outcome: lockOut.ok ? "ok" : "lock_failed", client: client, surface: "control_center")
            client.sendJSON(["type": "blackout_ack", "ok": lockOut.ok, "clearedClipboard": clearClip, "message": lockOut.ok ? "Blackout complete — Mac locked." : lockOut.message])
            client.sendJSON(["type": "power", "power": encodableToJSONObject(powerMonitor.snapshot())])
            reconcileCapture()

        case "stop":
            // Instant remote kill switch (always works even when locked or mid-task).
            await deckEngine.cancelAll()
            await deckEngine.releaseAllHeldModifiers()
            _ = await dispatcher.handle(DaemonRequest(method: "stop"))
            client.cancelUtterance(clearPCM: true, clearReuse: true)
            enqueueDictationCancel(for: client)
            client.sendJSON(["type": "status", "message": "Stopped.", "active": false])

        case "wake":
            let ok = powerMonitor.wakeDisplay()
            let snap = powerMonitor.snapshot()
            client.sendJSON(["type": "power", "power": encodableToJSONObject(snap)])
            if ok {
                client.setAwaitingVideoKeyframe(true)
                videoEncoder.requestKeyframe(force: true)
                reconcileCapture()
            }

        case "keep_awake":
            guard await allowDirectInput(client, action: "keep_awake") else { return }
            let enabled = (msg["enabled"] as? Bool) ?? false
            powerMonitor.setManualKeepAwake(enabled)
            var cfg = await dispatcher.engine.store.loadConfig()
            cfg.remoteKeepAwake = enabled
            try? await dispatcher.engine.store.saveConfig(cfg)
            client.sendJSON(["type": "power", "power": encodableToJSONObject(powerMonitor.snapshot())])

        case "virtual_display":
            guard await allowDirectInput(client, action: "virtual_display") else { return }
            let enabled = (msg["enabled"] as? Bool) ?? false
            let vStatus: VirtualDisplayStatus
            if enabled {
                let presetStr = (msg["preset"] as? String) ?? VirtualDisplayPreset.compactLandscape.rawValue
                let preset = VirtualDisplayPreset(rawValue: presetStr) ?? .compactLandscape
                vStatus = VirtualDisplayManager.shared.enable(preset: preset)
            } else {
                vStatus = VirtualDisplayManager.shared.disable()
            }
            client.sendJSON(["type": "virtual_display", "status": encodableToJSONObject(vStatus)])
            client.sendJSON(["type": "power", "power": encodableToJSONObject(powerMonitor.snapshot())])
            reconcileCapture()

        case "mode":
            if let tier = RemoteMirrorTier.parse(msg["tier"] as? String) {
                client.updateTier(
                    tier,
                    maxWidth: (msg["maxWidth"] as? Int).map { max(480, min(1920, $0)) } ?? client.maxWidth
                )
                if tier == .video {
                    let targetCodec: RemoteVideoCodec = lock.withLock {
                        if let codecStr = msg["codec"] as? String {
                            activeVideoCodec = (codecStr == "hevc") ? .hevc : .h264
                        }
                        return activeVideoCodec
                    }
                    if let br = msg["bitrate"] as? Int {
                        let clamped = max(videoABR.config.minBitrate, min(videoABR.config.maxBitrate, br))
                        lock.withLock {
                            activeVideoBitrate = clamped
                            lastABRTickTime = CFAbsoluteTimeGetCurrent()
                        }
                        videoABR.reset(initialBitrate: clamped)
                        videoControlQueue.async { [weak self] in _ = self?.videoEncoder.updateBitrate(clamped) }
                    }
                    if let mw = msg["maxWidth"] as? Int {
                        lock.withLock { activeVideoMaxWidth = Int32(max(480, min(1920, mw))) }
                    }
                    // Only replay cached 0x03 config when its codec byte matches the requested codec
                    // (otherwise a prior HEVC session sends stale hvc1 config before H.264 reconfigures).
                    if let cfgPkt = videoEncoder.cachedConfigPacket(),
                       cfgPkt.count > 1,
                       cfgPkt[cfgPkt.startIndex + 1] == targetCodec.rawValue {
                        client.sendBinary(cfgPkt, droppable: false)
                    }
                    client.setAwaitingVideoKeyframe(true)
                    videoEncoder.requestKeyframe(force: true)
                }
                client.sendJSON(["type": "mode_ack", "tier": tier.rawValue])
                reconcileCapture()
            }

        case "keyframe":
            client.setAwaitingVideoKeyframe(true)
            videoEncoder.requestKeyframe(force: true)

        case "voice_mode":
            // Dictate-first spine: always coerce legacy `auto`/`agent` modes to `.dictate`.
            let coerced = RemoteVoiceMode.coerceDictateFirst(msg["mode"] as? String)
            client.setVoiceMode(coerced)
            client.sendJSON(["type": "voice_mode_ack", "mode": coerced.rawValue])

        case "type_text":
            guard await allowDirectInput(client, action: "type_text") else { return }
            guard let rawText = msg["text"] as? String, !rawText.isEmpty else { return }
            let clipped = String(rawText.prefix(8_000))
            let cfg = await dispatcher.engine.store.loadConfig()
            let obs = await dispatcher.engine.perception.observe(config: cfg, includeOCR: false, includeImage: false)
            let focus = RemoteFocusInspector.buildFocusPayload(from: obs.snapshot)
            if (focus["isSecure"] as? Bool) == true {
                client.sendJSON(focus)
                client.sendJSON(["type": "error", "message": "Refused to type into a secure password field."])
                return
            }
            let step = await InputExecutor.execute(.type(clipped), mode: .drive, snapshot: obs.snapshot)
            if !step.ok && !AXIsProcessTrusted() {
                client.sendJSON(["type": "power", "power": encodableToJSONObject(powerMonitor.snapshot())])
            }
            if step.ok {
                let escapedClipped = clipped
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\r", with: "\\r")
                    .replacingOccurrences(of: "\n", with: "\\n")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                recordStepIfActive("type \"\(escapedClipped)\"")
            }
            client.sendJSON([
                "type": "result",
                "request": "type_text",
                "tier": "Direct",
                "summary": step.message,
                "ok": step.ok,
                "totalMs": step.dispatchMs,
                "tokens": 0,
            ])
            scheduleFocusProbe()

        case "key":
            guard await allowDirectInput(client, action: "key") else { return }
            guard let chord = (msg["chord"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !chord.isEmpty, chord.count <= 48 else { return }
            let step = await InputExecutor.execute(.press(chord), mode: .drive, snapshot: nil)
            if !step.ok && !AXIsProcessTrusted() {
                client.sendJSON(["type": "power", "power": encodableToJSONObject(powerMonitor.snapshot())])
            }
            if step.ok { recordStepIfActive("press \(chord)") }
            client.sendJSON([
                "type": "result",
                "request": "key \(chord)",
                "tier": "Direct",
                "summary": step.message,
                "ok": step.ok,
                "totalMs": step.dispatchMs,
                "tokens": 0,
            ])

        case "drag":
            guard await allowDirectInput(client, action: "drag") else { return }
            guard let nx1 = msg["nx1"] as? Double, let ny1 = msg["ny1"] as? Double,
                  let nx2 = msg["nx2"] as? Double, let ny2 = msg["ny2"] as? Double else { return }
            let bounds = lock.withLock { activeDisplayBounds }
            let x1 = bounds.x + max(0, min(1, nx1)) * bounds.width
            let y1 = bounds.y + max(0, min(1, ny1)) * bounds.height
            let x2 = bounds.x + max(0, min(1, nx2)) * bounds.width
            let y2 = bounds.y + max(0, min(1, ny2)) * bounds.height
            let res = await dispatcher.engine.executeDirect(.drag(x1: x1, y1: y1, x2: x2, y2: y2), modeOverride: .drive)
            sendRunResult(res, to: client)
            scheduleFocusProbe()

        case "move_delta":
            guard await allowDirectInput(client, action: "move_delta") else { return }
            let dx = (msg["dx"] as? Double) ?? 0
            let dy = (msg["dy"] as? Double) ?? 0
            guard dx.isFinite, dy.isFinite else { return }
            let bounds = lock.withLock { activeDisplayBounds }
            let cur = CGEvent(source: nil)?.location ?? CGPoint(x: bounds.midX, y: bounds.midY)
            let nx = max(bounds.x, min(bounds.maxX, Double(cur.x) + dx))
            let ny = max(bounds.y, min(bounds.maxY, Double(cur.y) + dy))
            _ = await InputExecutor.execute(.move(x: nx, y: ny), mode: .drive, snapshot: nil)

        case "clipboard_get":
            let pb = NSPasteboard.general
            let concealedTypes: Set<NSPasteboard.PasteboardType> = [
                NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
                NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType"),
                NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
            ]
            let pbTypes = Set(pb.types ?? [])
            let itemTypes = Set((pb.pasteboardItems ?? []).flatMap(\.types))
            if !pbTypes.isDisjoint(with: concealedTypes) || !itemTypes.isDisjoint(with: concealedTypes) {
                client.sendJSON([
                    "type": "clipboard",
                    "text": "",
                    "redacted": true,
                    "blocked": true,
                ])
                return
            }
            let raw = pb.string(forType: .string) ?? ""
            let clipped = String(raw.prefix(65_536))
            let scrubbed = SecretScrubber.scrub(clipped)
            client.sendJSON([
                "type": "clipboard",
                "text": scrubbed,
                "redacted": scrubbed != clipped,
            ])

        case "clipboard_set":
            guard await allowDirectInput(client, action: "clipboard_set") else { return }
            guard let text = msg["text"] as? String else { return }
            let clipped = String(text.prefix(65_536))
            let pb = NSPasteboard.general
            pb.clearContents()
            let ok = pb.setString(clipped, forType: .string)
            client.sendJSON([
                "type": ok ? "status" : "error",
                "message": ok ? "Copied to Mac clipboard." : "Failed to write Mac clipboard.",
                "active": false,
            ])

        case "analyze":
            guard !rejectIfLocked(client) else { return }
            let rawQ = (msg["question"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let question = rawQ.isEmpty
                ? "Summarize the current screen state, focused element, and key interactive controls."
                : String(rawQ.prefix(500))
            let forceVision = (msg["vision"] as? Bool) ?? false
            client.sendJSON(["type": "status", "message": "Analyzing screen…", "active": true])
            let res = await dispatcher.engine.ask(question: question, forceVision: forceVision)
            sendRunResult(res, to: client)
            client.sendJSON(["type": "status", "message": "", "active": false])
            scheduleFocusProbe()

        case "tap":
            guard await allowDirectInput(client, action: "tap") else { return }
            guard let nx = msg["nx"] as? Double, let ny = msg["ny"] as? Double else { return }
            let clicks = max(1, min(3, (msg["clicks"] as? Int) ?? 1))
            let button = (msg["button"] as? String) == "right" ? "right" : "left"
            let bounds = lock.withLock { activeDisplayBounds }
            let x = bounds.x + max(0, min(1, nx)) * bounds.width
            let y = bounds.y + max(0, min(1, ny)) * bounds.height
            let cfg = await dispatcher.engine.store.loadConfig()
            let requestedMode = (msg["mode"] as? String).flatMap(DelegationMode.init(rawValue:))
            let effectiveMode = requestedMode.map { Self.stricterMode($0, cfg.delegationMode) } ?? cfg.delegationMode
            guard effectiveMode.allowsInputInjection else {
                client.sendJSON(["type": "error", "message": "\(cfg.delegationMode.displayName) mode blocks direct 'tap' input injection."])
                return
            }
            let res = await dispatcher.engine.executeDirect(.clickPoint(x: x, y: y, clicks: clicks, button: button), modeOverride: effectiveMode)
            sendRunResult(res, to: client)
            scheduleFocusProbe()

        case "scroll":
            guard await allowDirectInput(client, action: "scroll") else { return }
            let dx = (msg["dx"] as? Double) ?? 0
            let dy = (msg["dy"] as? Double) ?? 0
            if let nx = msg["nx"] as? Double, let ny = msg["ny"] as? Double {
                let bounds = lock.withLock { activeDisplayBounds }
                let x = bounds.x + max(0, min(1, nx)) * bounds.width
                let y = bounds.y + max(0, min(1, ny)) * bounds.height
                _ = await dispatcher.engine.executeDirect(.move(x: x, y: y), modeOverride: .drive)
            }
            let dir: ScrollDirection
            let mag: Int
            if abs(dy) >= abs(dx) {
                dir = dy >= 0 ? .down : .up
                mag = max(1, min(12, Int(abs(dy).rounded())))
            } else {
                dir = dx >= 0 ? .right : .left
                mag = max(1, min(12, Int(abs(dx).rounded())))
            }
            _ = await dispatcher.engine.executeDirect(.scroll(direction: dir, amount: mag), modeOverride: .drive)

        case "do":
            guard await allowDirectInput(client, action: "do") else { return }
            guard let cmdText = msg["text"] as? String, !cmdText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            let cfg = await dispatcher.engine.store.loadConfig()
            let requestedMode = (msg["mode"] as? String).flatMap(DelegationMode.init(rawValue:))
            let effectiveMode = requestedMode.map { Self.stricterMode($0, cfg.delegationMode) } ?? cfg.delegationMode
            guard effectiveMode.allowsInputInjection else {
                client.sendJSON(["type": "error", "message": "\(cfg.delegationMode.displayName) mode blocks remote 'do' execution."])
                return
            }
            client.sendJSON(["type": "status", "message": "Running…", "active": true])
            let res = await dispatcher.engine.run(request: cmdText, modeOverride: effectiveMode, autoApprove: false)
            sendRunResult(res, to: client)
            client.sendJSON(["type": "status", "message": "", "active": false])
            scheduleFocusProbe()

        case "approve":
            guard !rejectIfLocked(client) else { return }
            guard let cmd = msg["command"] as? String, !cmd.isEmpty else { return }
            let approvalId = ((msg["approvalId"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let approved: Bool
            if !approvalId.isEmpty {
                approved = consumePendingApproval(id: approvalId, clientId: client.id, kind: "dsl", fingerprint: cmd)
            } else {
                approved = consumePendingDSLByCommand(cmd, clientId: client.id)
            }
            guard approved else {
                client.sendJSON([
                    "type": "result",
                    "request": cmd,
                    "tier": "Safety",
                    "summary": "Approval denied: no matching unexpired server-issued pending command.",
                    "ok": false,
                    "totalMs": 0,
                    "tokens": 0,
                ])
                return
            }
            let step = await dispatcher.engine.approveAndExecute(dslLine: cmd)
            client.sendJSON([
                "type": "result",
                "request": cmd,
                "tier": step.tier.label,
                "summary": step.message,
                "ok": step.ok,
                "totalMs": step.latencyMs,
                "tokens": 0,
            ])
            scheduleFocusProbe()

        case "deny":
            let halted = await dispatcher.engine.safety.recordDenial()
            client.sendJSON([
                "type": "status",
                "message": halted ? "Denied (halted after 3 denials)." : "Action denied.",
                "active": false,
            ])

        case "audio_start":
            enqueueDictationStart(for: client, sessionId: msg["sessionId"] as? String)

        case "audio_resume":
            enqueueDictationResume(for: client, sessionId: msg["sessionId"] as? String)

        case "audio_end":
            enqueueDictationEnd(for: client)

        case "audio_cancel":
            enqueueDictationCancel(for: client)

        default:
            break
        }
    }

    private func rejectIfLocked(_ client: RemoteWSClient) -> Bool {
        let snap = powerMonitor.snapshot()
        if snap.screenLocked || !snap.onConsole {
            client.sendJSON(["type": "power", "power": encodableToJSONObject(snap)])
            client.sendJSON(["type": "error", "message": "Mac is locked. Unlock via Apple Screen Sharing (vnc://) first."])
            return true
        }
        return false
    }

    private func sendRunResult(_ res: AgentRunResponse, to client: RemoteWSClient) {
        var obj: [String: Any] = [
            "type": "result",
            "request": res.request,
            "tier": res.tier.label,
            "summary": res.summary,
            "ok": res.steps.allSatisfy(\.ok) || res.pendingCommand != nil,
            "totalMs": res.totalMs,
            "tokens": res.totalInputTokens + res.totalOutputTokens,
        ]
        if let pending = res.pendingCommand {
            let approvalId = issuePendingApproval(clientId: client.id, kind: "dsl", fingerprint: pending)
            obj["pendingCommand"] = pending
            obj["pendingReason"] = res.pendingReason ?? "Requires confirmation."
            obj["approvalId"] = approvalId
        }
        client.sendJSON(obj)
    }

    // MARK: - Mirror stream & power coordination

    private func handlePowerChange(_ snap: MacPowerSnapshot) {
        let all = lock.withLock { Array(clients.values) }
        let payload: [String: Any] = ["type": "power", "power": encodableToJSONObject(snap)]
        for c in all { c.sendJSON(payload) }

        if snap.state == .locked || snap.state == .displayAsleep || snap.state == .noDisplay {
            Task { await ScreenStreamCache.shared.stop() }
            videoControlQueue.async { [weak self] in self?.videoEncoder.invalidate() }
            reconcileCapture()
        } else if snap.state == .awake {
            for c in all {
                if c.tier == .video { c.setAwaitingVideoKeyframe(true) }
            }
            videoEncoder.requestKeyframe(force: true)
            reconcileCapture()
        }
    }

    private func handleAXChange(_ kind: AXChangeKind) {
        let hasClients = lock.withLock { !clients.isEmpty }
        guard hasClients else { return }
        guard !powerMonitor.snapshot().screenLocked else { return }
        scheduleFocusProbe()
    }

    private func scheduleFocusProbe() {
        let shouldStart: Bool = lock.withLock {
            focusProbeDirty = true
            if focusProbeScheduled { return false }
            focusProbeScheduled = true
            return true
        }
        guard shouldStart else { return }
        axQueue.async { [weak self] in
            self?.runCoalescedFocusProbe()
        }
    }

    private func runCoalescedFocusProbe() {
        while true {
            let shouldContinue: Bool = lock.withLock {
                if !focusProbeDirty {
                    focusProbeScheduled = false
                    return false
                }
                focusProbeDirty = false
                return true
            }
            guard shouldContinue else { return }
            guard !powerMonitor.snapshot().screenLocked else { continue }
            let hasClients = lock.withLock { !clients.isEmpty }
            guard hasClients else { continue }
            guard let probe = RemoteFocusInspector.probeFrontmostFocus(screenLocked: false) else { continue }
            let targets: [RemoteWSClient]? = lock.withLock {
                guard RemoteFocusInspector.focusChanged(from: lastFocusFingerprint, to: probe) else {
                    return nil
                }
                lastFocusFingerprint = probe.fingerprint
                return Array(clients.values)
            }
            guard let targets, !targets.isEmpty else { continue }
            let payload = probe.toPayload()
            for c in targets {
                c.sendJSON(payload)
            }
        }
    }

    private func broadcastFocusIfChanged() async {
        scheduleFocusProbe()
    }

    private func reconcileCapture() {
        let (all, hasSub, hasTimer, videoMaxW) = lock.withLock {
            (Array(clients.values), screenSubID != nil, focusTimerTask != nil, Int(activeVideoMaxWidth))
        }
        let needsVideo = all.contains { $0.tier == .video }
        let snap = powerMonitor.snapshot()

        if needsVideo && snap.state == .awake {
            if !hasSub {
                let id = ScreenStreamCache.shared.addSubscriber { [weak self] pxBox in
                    self?.handleCapturedFrame(pxBox)
                }
                lock.withLock { screenSubID = id }
            }
            let targetFPS: Int32 = 30
            let targetPixelFormat: OSType = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            let targetMaxWidth: Int? = videoMaxW > 0 ? videoMaxW : nil
            Task {
                let cfg = await dispatcher.engine.store.loadConfig()
                if let bounds = try? await ScreenCapturer.startActiveDisplayStream(
                    excludedBundleIDs: cfg.excludedBundleIDs,
                    fps: targetFPS,
                    showsCursor: true,
                    maxWidth: targetMaxWidth,
                    pixelFormat: targetPixelFormat
                ) {
                    lock.withLock { activeDisplayBounds = bounds }
                }
            }
        } else {
            if hasSub, let id = lock.withLock({ () -> UUID? in let s = screenSubID; screenSubID = nil; return s }) {
                ScreenStreamCache.shared.removeSubscriber(id)
            }
            if !needsVideo {
                videoControlQueue.async { [weak self] in self?.videoEncoder.invalidate() }
            }
        }

        // Slow 4 s safety-net fallback for apps that omit AXObserver events (Electron/Java/Chromium).
        let needsFallback = !all.isEmpty && !snap.screenLocked
        if needsFallback && !hasTimer {
            let task = Task.detached(priority: .utility) { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(4_000))
                    guard !Task.isCancelled, let self else { break }
                    guard !self.powerMonitor.snapshot().screenLocked else { continue }
                    await self.broadcastFocusIfChanged()
                }
            }
            lock.withLock { focusTimerTask = task }
        } else if !needsFallback && hasTimer {
            let old = lock.withLock { () -> Task<Void, Never>? in let t = focusTimerTask; focusTimerTask = nil; return t }
            old?.cancel()
        }
    }

    private func handleCapturedFrame(_ pixelBuffer: PixelBufferBox) {
        let (hasClients, anyVideo, codec, bitrate, vidMaxW) = lock.withLock {
            activeDisplayBounds = pixelBuffer.displayBounds
            let video = clients.values.contains { $0.tier == .video }
            return (!clients.isEmpty, video, activeVideoCodec, activeVideoBitrate, activeVideoMaxWidth)
        }
        guard hasClients, anyVideo else { return }

        videoEncoder.encode(
            pixelBuffer: pixelBuffer.buffer,
            pts: pixelBuffer.pts,
            maxWidth: vidMaxW,
            fps: 30,
            bitrate: bitrate,
            codec: codec
        )
    }

    private func broadcastVideoPacket(_ packet: Data) {
        let base = packet.startIndex
        guard let first = packet.first else { return }
        let isConfig = first == RemoteBinaryType.videoConfig.rawValue
        let isKey = first == RemoteBinaryType.videoChunk.rawValue && packet.count > 1 && (packet[base + 1] & 0x01) != 0
        let all = lock.withLock { Array(clients.values) }
        let videoClients = all.filter { $0.tier == .video }
        let now = CFAbsoluteTimeGetCurrent()
        var sentAny = false
        var newBRFromDrop: Int?

        for c in videoClients {
            if isConfig {
                c.sendBinary(packet, droppable: false)
                continue
            }
            if isKey {
                if c.canAcceptMediaFrame {
                    c.setAwaitingVideoKeyframe(false)
                    c.sendBinary(packet, droppable: false)
                    sentAny = true
                } else {
                    c.setAwaitingVideoKeyframe(true)
                    videoEncoder.requestKeyframe(force: false)
                    if let br = videoABR.onFrameDropped(now: now) {
                        newBRFromDrop = br
                    }
                }
                continue
            }
            if c.awaitingVideoKeyframe {
                continue
            }
            if !c.canAcceptMediaFrame {
                c.setAwaitingVideoKeyframe(true)
                videoEncoder.requestKeyframe(force: false)
                if let br = videoABR.onFrameDropped(now: now) {
                    newBRFromDrop = br
                }
                continue
            }
            c.sendBinary(packet, droppable: true)
            sentAny = true
        }

        if sentAny {
            videoABR.onFrameSent(now: now)
        }
        if let newBR = newBRFromDrop {
            applyABRBitrate(newBR, targets: videoClients)
        } else if !videoClients.isEmpty && !isConfig {
            let shouldTick: Bool = lock.withLock {
                if (now - lastABRTickTime) >= 2.0 {
                    lastABRTickTime = now
                    return true
                }
                return false
            }
            if shouldTick, let newBR = videoABR.tick(now: now) {
                applyABRBitrate(newBR, targets: videoClients)
            }
        }
    }

    private func applyABRBitrate(_ newBR: Int, targets: [RemoteWSClient]) {
        lock.withLock { activeVideoBitrate = newBR }
        // Never invoke VTSessionSetProperty synchronously from vtencoder-callback-queue;
        // doing so AB-BA deadlocks against VTCompressionSessionInvalidate on disconnect.
        videoControlQueue.async { [weak self] in
            guard let self else { return }
            _ = self.videoEncoder.updateBitrate(newBR)
        }
        if !targets.isEmpty {
            emitVideoStats(videoABR.snapshot(), to: targets)
        }
    }

    private func emitVideoStats(_ snap: VideoABRSnapshot, to targets: [RemoteWSClient]) {
        let payload: [String: Any] = [
            "type": "stats",
            "bitrateKbps": snap.bitrate / 1000,
            "rttMs": snap.rttMs.map { $0 as Any } ?? NSNull(),
            "droppedFrames": snap.droppedFrames,
            "sentFrames": snap.sentFrames,
        ]
        for c in targets {
            c.sendJSON(payload)
        }
    }

    // MARK: - On-demand sys_stats streaming (F2)

    private func reconcileSysStats() {
        let (anySysStats, existingTask) = lock.withLock {
            (clients.values.contains { $0.sysStatsEnabled }, sysStatsTimerTask)
        }
        if !anySysStats {
            let old = lock.withLock { () -> Task<Void, Never>? in
                let t = sysStatsTimerTask
                sysStatsTimerTask = nil
                return t
            }
            old?.cancel()
            return
        }
        guard existingTask == nil else { return }
        MacSystemMonitor.shared.resetDeltas()
        let newTask = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                let minIntervalMs = self.lock.withLock { () -> Int in
                    let active = self.clients.values.filter { $0.sysStatsEnabled }
                    return active.map(\.sysStatsIntervalMs).min() ?? 1000
                }
                let clampedMs = max(500, min(5000, minIntervalMs))
                try? await Task.sleep(for: .milliseconds(clampedMs))
                guard !Task.isCancelled else { break }
                await self.broadcastSysStats()
            }
        }
        let duplicate = lock.withLock { () -> Bool in
            if sysStatsTimerTask != nil { return true }
            sysStatsTimerTask = newTask
            return false
        }
        if duplicate {
            newTask.cancel()
        }
    }

    private func broadcastSysStats() async {
        let targets = lock.withLock { clients.values.filter { $0.sysStatsEnabled } }
        guard !targets.isEmpty else {
            reconcileSysStats()
            return
        }
        await sendSysStats(to: targets)
    }

    private func sendSysStats(to requestedTargets: [RemoteWSClient]) async {
        guard !requestedTargets.isEmpty else { return }
        let cfg = await dispatcher.engine.store.loadConfig()
        let powerSnap = powerMonitor.snapshot()
        let abrKbps = videoABR.snapshot().bitrate / 1000
        let (liveTargets, clientCount) = lock.withLock { () -> ([RemoteWSClient], Int) in
            let live = requestedTargets.filter { clients[$0.id] != nil && $0.sysStatsEnabled }
            return (live, clients.count)
        }
        guard !liveTargets.isEmpty else { return }

        let grouped = Dictionary(grouping: liveTargets) { $0.sysStatsSort }
        for (sortKey, group) in grouped {
            let snapshot = MacSystemMonitor.shared.sample(sort: sortKey)
            var base = (encodableToJSONObject(snapshot) as? [String: Any]) ?? [:]
            base["type"] = "sys_stats"
            for client in group {
                var payload = base
                payload["glide"] = [
                    "clients": clientCount,
                    "feedPaused": client.tier == .paused || client.tier == .stats || client.tier == .control || client.tier == .deck,
                    "tier": client.tier.rawValue,
                    "abrKbps": abrKbps,
                    "sttModel": cfg.sttModel,
                    "keepAwake": powerSnap.keepAwakeActive,
                    "virtualDisplayActive": powerSnap.virtualDisplayActive,
                    "axGranted": powerSnap.accessibilityGranted,
                    "scrGranted": powerSnap.screenRecordingGranted,
                ] as [String: Any]
                client.sendJSON(payload)
            }
        }
    }

    private func recordStepIfActive(_ dslLine: String) {
        guard !SecretScrubber.containsSecret(dslLine) else { return }
        lock.withLock {
            guard workflowRecording, recordedWorkflowSteps.count < 40 else { return }
            recordedWorkflowSteps.append(dslLine)
        }
    }

    private func recordRemoteAudit(
        request: String,
        tier: EscalationTier,
        mode: DelegationMode,
        outcome: String,
        client: RemoteWSClient,
        surface: String,
        biometricVerified: Bool? = nil
    ) async {
        let rec = SixClockRecord(
            request: SecretScrubber.scrub(request),
            tier: tier,
            mode: mode,
            command: nil,
            outcome: outcome,
            remoteLogin: client.identity.tailscaleLogin,
            sourceSurface: surface,
            biometricVerified: biometricVerified
        )
        await dispatcher.engine.store.appendTelemetry(rec)
    }

    private func isSelfLockoutRisk(for client: RemoteWSClient) -> Bool {
        if client.identity.tailscaleLogin != nil { return true }
        let peer = client.identity.peerDescription.lowercased()
        let isLoopbackPeer = peer.contains("127.0.0.1") || peer.contains("::1") || peer.contains("localhost")
        return !isLoopbackPeer
    }

    private func allowDirectInput(_ client: RemoteWSClient, action: String) async -> Bool {
        let snap = powerMonitor.snapshot()
        let cfg = await dispatcher.engine.store.loadConfig()
        let macState: MacAvailabilityState = (snap.screenLocked || !snap.onConsole) ? .locked : snap.state
        let decision = SafetyGate.evaluateDirectInput(
            delegationMode: cfg.delegationMode,
            action: action,
            macState: macState
        )
        switch decision {
        case .allow:
            return true
        case .deny(let reason), .confirm(let reason, _):
            if macState == .locked {
                client.sendJSON(["type": "power", "power": encodableToJSONObject(snap)])
            }
            client.sendJSON(["type": "error", "message": reason])
            return false
        }
    }

    // MARK: - On-demand Control Center & Dock streaming (Next-Phase A)

    private func reconcileCC() {
        let (anyCC, existingTask) = lock.withLock {
            (clients.values.contains { $0.ccSubscribed }, ccTimerTask)
        }
        if !anyCC {
            let old = lock.withLock { () -> Task<Void, Never>? in
                let t = ccTimerTask
                ccTimerTask = nil
                lastCCStateFingerprint = ""
                return t
            }
            old?.cancel()
            MacControlCenterBridge.shared.stopObserving()
            return
        }
        MacControlCenterBridge.shared.startObserving { [weak self] in
            guard let self else { return }
            Task { await self.broadcastCCState(force: false) }
        }
        guard existingTask == nil else { return }
        let newTask = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(2000))
                guard !Task.isCancelled, let self else { break }
                await self.broadcastCCState(force: false)
            }
        }
        let duplicate = lock.withLock { () -> Bool in
            if ccTimerTask != nil { return true }
            ccTimerTask = newTask
            return false
        }
        if duplicate { newTask.cancel() }
    }

    private func broadcastCCState(force: Bool) async {
        let targets = lock.withLock { clients.values.filter { $0.ccSubscribed } }
        guard !targets.isEmpty else {
            reconcileCC()
            return
        }
        await sendCCState(to: targets, force: force)
    }

    private func sendCCState(to targets: [RemoteWSClient], force: Bool) async {
        guard !targets.isEmpty else { return }
        let cfg = await dispatcher.engine.store.loadConfig()
        let macState = powerMonitor.snapshot().state
        for client in targets {
            let payload = MacControlCenterBridge.shared.snapshotPayload(
                macState: macState,
                delegationMode: cfg.delegationMode,
                selfLockoutRisk: isSelfLockoutRisk(for: client)
            )
            if !force, targets.count == 1 {
                var stable = payload
                stable.removeValue(forKey: "ts")
                let data = jsonBytes(stable)
                let fp = String(data: data, encoding: .utf8) ?? ""
                let unchanged = lock.withLock { () -> Bool in
                    if fp == lastCCStateFingerprint { return true }
                    lastCCStateFingerprint = fp
                    return false
                }
                if unchanged { continue }
            }
            client.sendJSON(payload)
        }
    }

    private func deckStatePayload(from snap: DeckSnapshot) -> [String: Any] {
        let micMuted = MacControlCenterBridge.shared.readInputMute()
        var payload: [String: Any] = [
            "type": "deck_state",
            "revision": snap.config.revision,
            "etag": snap.etag,
            "config": encodableToJSONObject(snap.config),
        ]
        payload["micMuted"] = micMuted.map { $0 as Any } ?? NSNull()
        return payload
    }

    private func broadcastDeckState(_ snap: DeckSnapshot) {
        let targets = lock.withLock { Array(clients.values) }
        guard !targets.isEmpty else { return }
        let payload = deckStatePayload(from: snap)
        for c in targets {
            c.sendJSON(payload)
        }
    }

    private func broadcastDockState() {
        let targets = lock.withLock { Array(clients.values) }
        guard !targets.isEmpty else { return }
        let payload = MacDockMonitor.shared.dockStatePayload()
        for c in targets {
            c.sendJSON(payload)
        }
    }

    @discardableResult
    private func reconcileAudioOut() async -> (ok: Bool, error: String?) {
        let anyAudio = lock.withLock { clients.values.contains { $0.audioOutEnabled } }
        if !anyAudio {
            MacAudioStreamer.shared.stop()
            return (true, nil)
        }
        return await MacAudioStreamer.shared.start { [weak self] pkt in
            guard let self else { return }
            let targets = self.lock.withLock { self.clients.values.filter { $0.audioOutEnabled } }
            for c in targets {
                c.sendBinary(pkt, droppable: true)
            }
        }
    }

    // MARK: - HTTP helpers

    private func jsonBytes(_ obj: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
    }

    private func encodableToJSONObject<T: Encodable>(_ value: T) -> Any {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let d = try? enc.encode(value),
              let obj = try? JSONSerialization.jsonObject(with: d) else { return [:] }
        return obj
    }

    private func sendJSONHTTP(_ conn: NWConnection, status: Int, obj: Any) {
        let resp = RemoteHTTPCodec.response(status: status, body: jsonBytes(obj))
        sendAndClose(conn, resp)
    }

    private func sendAndClose(_ conn: NWConnection, _ data: Data) {
        conn.send(content: data, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }
}

/// Thread-safe PCM capture buffer and speculative partial-STT gating state for one WS utterance.
public final class RemoteUtteranceState: @unchecked Sendable {
    public static let maxPCMBytes = 16_000 * 2 * 30 // 30 seconds @ 16 kHz Int16 mono
    public static let minInitialPartialSamples = 19_200 // 1.2 s @ 16 kHz
    public static let minPartialStrideSamples = 14_400 // 0.9 s @ 16 kHz

    private let lock = NSLock()
    private var pcmBuffer = Data()
    private var _utteranceActive = false
    private var _utteranceID: UInt64 = 0
    private var _reuseContext: BatchWindowReuseContext?
    private var _partialTask: Task<Void, Never>?
    private var _lastPartialSampleCount = 0
    private var _partialInFlight = false

    public init() {}

    public var currentUtteranceID: UInt64 { lock.withLock { _utteranceID } }
    public var sampleCount: Int { lock.withLock { pcmBuffer.count / 2 } }
    public var lastPartialSampleCount: Int { lock.withLock { _lastPartialSampleCount } }
    public var partialInFlight: Bool { lock.withLock { _partialInFlight } }
    public var isUtteranceActive: Bool { lock.withLock { _utteranceActive } }
    public var hasReuseContext: Bool { lock.withLock { _reuseContext != nil } }

    public static func shouldTriggerPartial(totalSamples: Int, lastPartialSampleCount: Int, partialInFlight: Bool) -> Bool {
        totalSamples >= minInitialPartialSamples
            && (totalSamples - lastPartialSampleCount) >= minPartialStrideSamples
            && !partialInFlight
    }

    @discardableResult
    public func beginUtterance() -> UInt64 {
        let (id, oldTask) = lock.withLock { () -> (UInt64, Task<Void, Never>?) in
            _utteranceID &+= 1
            _utteranceActive = true
            let old = _partialTask
            _partialTask = nil
            _partialInFlight = false
            _lastPartialSampleCount = 0
            _reuseContext = BatchWindowReuseContext()
            pcmBuffer.removeAll(keepingCapacity: true)
            return (_utteranceID, old)
        }
        oldTask?.cancel()
        return id
    }

    @discardableResult
    public func cancelUtterance(clearPCM: Bool = true, clearReuse: Bool = true) -> UInt64 {
        let (id, oldTask) = lock.withLock { () -> (UInt64, Task<Void, Never>?) in
            _utteranceID &+= 1
            _utteranceActive = false
            let old = _partialTask
            _partialTask = nil
            _partialInFlight = false
            _lastPartialSampleCount = 0
            if clearReuse { _reuseContext = nil }
            if clearPCM { pcmBuffer.removeAll(keepingCapacity: true) }
            return (_utteranceID, old)
        }
        oldTask?.cancel()
        return id
    }

    public func finishUtteranceForFinalSTT() -> (utteranceID: UInt64, samples: [Float], reuse: BatchWindowReuseContext?) {
        let (id, oldTask, raw, reuse) = lock.withLock { () -> (UInt64, Task<Void, Never>?, Data, BatchWindowReuseContext?) in
            _utteranceID &+= 1
            _utteranceActive = false
            let old = _partialTask
            _partialTask = nil
            _partialInFlight = false
            _lastPartialSampleCount = 0
            let copy = pcmBuffer
            pcmBuffer.removeAll(keepingCapacity: true)
            let ctx = _reuseContext
            _reuseContext = nil
            return (_utteranceID, old, copy, ctx)
        }
        oldTask?.cancel()
        return (id, Self.int16DataToFloat(raw), reuse)
    }

    public func appendPCM16(_ slice: Data.SubSequence) {
        lock.withLock {
            let room = Self.maxPCMBytes - pcmBuffer.count
            if room > 0 {
                pcmBuffer.append(contentsOf: slice.prefix(room))
            }
        }
    }

    public func clearPCM() {
        lock.withLock { pcmBuffer.removeAll(keepingCapacity: true) }
    }

    public func snapshotPCMAsFloat() -> [Float] {
        let raw = lock.withLock { pcmBuffer }
        return Self.int16DataToFloat(raw)
    }

    public func drainPCMAsFloat() -> [Float] {
        let raw = lock.withLock { () -> Data in
            let copy = pcmBuffer
            pcmBuffer.removeAll(keepingCapacity: true)
            return copy
        }
        return Self.int16DataToFloat(raw)
    }

    public func tryBeginPartial() -> (utteranceID: UInt64, samples: [Float], reuse: BatchWindowReuseContext?)? {
        let reserved = lock.withLock { () -> (UInt64, Data, BatchWindowReuseContext?)? in
            guard _utteranceActive else { return nil }
            let total = pcmBuffer.count / 2
            guard Self.shouldTriggerPartial(
                totalSamples: total,
                lastPartialSampleCount: _lastPartialSampleCount,
                partialInFlight: _partialInFlight
            ) else {
                return nil
            }
            _partialInFlight = true
            _lastPartialSampleCount = total
            return (_utteranceID, pcmBuffer, _reuseContext)
        }
        guard let reserved else { return nil }
        return (reserved.0, Self.int16DataToFloat(reserved.1), reserved.2)
    }

    public func setPartialTask(_ task: Task<Void, Never>?, for utteranceID: UInt64) {
        let stale: Bool = lock.withLock {
            guard _utteranceID == utteranceID else { return true }
            _partialTask = task
            return false
        }
        if stale { task?.cancel() }
    }

    @discardableResult
    public func completePartial(for utteranceID: UInt64) -> Bool {
        lock.withLock {
            guard _utteranceID == utteranceID else { return false }
            _partialInFlight = false
            _partialTask = nil
            return true
        }
    }

    public func canEmitPartial(for utteranceID: UInt64) -> Bool {
        lock.withLock { _utteranceID == utteranceID && _utteranceActive }
    }

    private static func int16DataToFloat(_ raw: Data) -> [Float] {
        let count = raw.count / 2
        guard count > 0 else { return [] }
        var out = [Float](repeating: 0, count: count)
        raw.withUnsafeBytes { ptr in
            let i16 = ptr.bindMemory(to: Int16.self)
            for i in 0..<count {
                out[i] = Float(Int16(littleEndian: i16[i])) / 32768.0
            }
        }
        return out
    }
}

private final class RemoteWSClient: @unchecked Sendable {
    let id = UUID()
    let conn: NWConnection
    let identity: RemoteIdentity
    @MainActor private var dictationSession: DictationSession?

    private let lock = NSLock()
    private var _tier: RemoteMirrorTier
    private var _voiceMode: RemoteVoiceMode = .dictate
    private var _maxWidth: Int = 1280
    private var _sysStatsEnabled = false
    private var _sysStatsSort: ProcessSortKey = .cpu
    private var _sysStatsIntervalMs = 1000
    private var _ccSubscribed = false
    private var _audioOutEnabled = false
    private var _awaitingVideoKeyframe: Bool
    private var _inFlightMedia = 0
    private var _closed = false
    private var rxBuffer = Data()
    private var rxOffset = 0
    private let utterance = RemoteUtteranceState()
    private var dictationTracker = RemoteAudioSessionTracker()
    let dictationQueue = RemoteFIFOSerialQueue()

    struct DictationAudioTicket: Sendable {
        let sessionId: String
        let numericSessionID: UInt64
        let generation: UInt64
        let shouldEmitPeriodicAck: Bool
        let ackSeqValue: Int64
        let receivedSeq: UInt32?
    }

    struct DictationSessionSnapshot: Sendable {
        let sessionId: String
        let numericSessionID: UInt64
        let generation: UInt64
        let segId: Int
        let hasAckedSeq: Bool
        let lastAckedSeq: UInt32
    }

    var onText: (@Sendable (String) -> Void)?
    var onBinary: (@Sendable (Data) -> Void)?
    var onClose: (@Sendable () -> Void)?

    init(conn: NWConnection, identity: RemoteIdentity, tier: RemoteMirrorTier) {
        self.conn = conn
        self.identity = identity
        self._tier = tier
        self._awaitingVideoKeyframe = (tier == .video)
    }

    var tier: RemoteMirrorTier { lock.withLock { _tier } }
    var voiceMode: RemoteVoiceMode { lock.withLock { _voiceMode } }
    var maxWidth: Int { lock.withLock { _maxWidth } }
    var sysStatsEnabled: Bool { lock.withLock { _sysStatsEnabled } }
    var sysStatsSort: ProcessSortKey { lock.withLock { _sysStatsSort } }
    var sysStatsIntervalMs: Int { lock.withLock { _sysStatsIntervalMs } }
    var ccSubscribed: Bool { lock.withLock { _ccSubscribed } }
    var audioOutEnabled: Bool { lock.withLock { _audioOutEnabled } }
    var awaitingVideoKeyframe: Bool { lock.withLock { _awaitingVideoKeyframe } }
    var canAcceptMediaFrame: Bool { lock.withLock { !_closed && _inFlightMedia < 3 } }

    func setAwaitingVideoKeyframe(_ awaiting: Bool) {
        lock.withLock { _awaitingVideoKeyframe = awaiting }
    }

    func setVoiceMode(_ mode: RemoteVoiceMode) {
        lock.withLock { _voiceMode = RemoteVoiceMode.coerceDictateFirst(mode.rawValue) }
    }

    func beginDictationSession(
        sessionId rawID: String?,
        numericSessionID: UInt64
    ) -> (prevNumericID: UInt64?, prevSessionId: String, sessionId: String, generation: UInt64) {
        lock.withLock {
            let prevNum = dictationTracker.active ? dictationTracker.numericSessionID : nil
            let prevExt = dictationTracker.sessionId
            let extID = dictationTracker.start(sessionId: rawID, numericSessionID: numericSessionID)
            return (prevNum, prevExt, extID, dictationTracker.generation)
        }
    }

    func matchingActiveDictationAck(sessionId: String) -> Int64? {
        lock.withLock {
            guard dictationTracker.active, dictationTracker.sessionId == sessionId else { return nil }
            return dictationTracker.ackSeqValue
        }
    }

    func resumeDictationSession(
        sessionId: String,
        numericSessionID: UInt64,
        segId: Int,
        hasAckedSeq: Bool,
        lastAckedSeq: UInt32
    ) -> (generation: UInt64, ackSeqValue: Int64) {
        lock.withLock {
            dictationTracker.resumeFrom(
                sessionId: sessionId,
                numericSessionID: numericSessionID,
                segId: segId,
                hasAckedSeq: hasAckedSeq,
                lastAckedSeq: lastAckedSeq
            )
            return (dictationTracker.generation, dictationTracker.ackSeqValue)
        }
    }

    func acceptDictationFrame(_ frame: RemoteAudioFrame) -> DictationAudioTicket? {
        lock.withLock {
            let dec = dictationTracker.acceptFrame(frame)
            guard dec.accepted else { return nil }
            return DictationAudioTicket(
                sessionId: dictationTracker.sessionId,
                numericSessionID: dictationTracker.numericSessionID,
                generation: dictationTracker.generation,
                shouldEmitPeriodicAck: dec.shouldEmitPeriodicAck,
                ackSeqValue: dec.ackSeqValue,
                receivedSeq: dec.receivedSeq
            )
        }
    }

    func isDictationGenerationCurrent(_ gen: UInt64) -> Bool {
        lock.withLock { dictationTracker.generation == gen }
    }

    func checkAndRecordPartialEmission(generation: UInt64, text: String, now: Double) -> Int? {
        lock.withLock {
            guard dictationTracker.generation == generation else { return nil }
            guard dictationTracker.shouldEmitPartial(text: text, now: now) else { return nil }
            return dictationTracker.segId
        }
    }

    func resetDictationPartialThrottle(generation: UInt64) {
        lock.withLock {
            guard dictationTracker.generation == generation else { return }
            dictationTracker.resetPartialThrottle()
        }
    }

    func advanceDictationSegment(generation: UInt64, upToSeq: UInt32? = nil) -> (segId: Int, ackSeqValue: Int64) {
        lock.withLock {
            guard dictationTracker.generation == generation else {
                return (dictationTracker.segId, dictationTracker.ackSeqValue)
            }
            let seg = dictationTracker.advanceSegmentAfterCommit(upToSeq: upToSeq)
            return (seg, dictationTracker.ackSeqValue)
        }
    }

    /// Marks the session inactive for new audio while keeping `generation` unchanged so
    /// already-enqueued chunks and the final `finishSession` barrier execute cleanly in order.
    func beginFinishDictationSession() -> DictationSessionSnapshot? {
        lock.withLock {
            guard dictationTracker.active else { return nil }
            let snap = DictationSessionSnapshot(
                sessionId: dictationTracker.sessionId,
                numericSessionID: dictationTracker.numericSessionID,
                generation: dictationTracker.generation,
                segId: dictationTracker.segId,
                hasAckedSeq: dictationTracker.hasAckedSeq,
                lastAckedSeq: dictationTracker.lastAckedSeq
            )
            // Keep generation identical so enqueued chunks before audio_end finish,
            // while rejecting subsequent chunks until a new audio_start/resume.
            dictationTracker.markFinishing()
            return snap
        }
    }

    func cancelDictationSession() -> DictationSessionSnapshot? {
        lock.withLock {
            guard dictationTracker.active else { return nil }
            let snap = DictationSessionSnapshot(
                sessionId: dictationTracker.sessionId,
                numericSessionID: dictationTracker.numericSessionID,
                generation: dictationTracker.generation,
                segId: dictationTracker.segId,
                hasAckedSeq: dictationTracker.hasCommittedSeq,
                lastAckedSeq: dictationTracker.lastCommittedSeq
            )
            dictationTracker.stop()
            return snap
        }
    }

    @MainActor
    func resetDictationHistory() {
        dictationSession?.reset()
    }

    @MainActor
    func currentDictationHistory() -> DictationSession? {
        dictationSession
    }

    @MainActor
    func replaceDictationHistory(with restored: DictationSession?) {
        dictationSession = restored
    }

    @MainActor
    func dictationAction(for text: String, style: DictationStyle, provider: (any ModelProvider)?) async -> DictationAction {
        let dictation = dictationSession ?? {
            let s = DictationSession()
            dictationSession = s
            return s
        }()
        return await dictation.handle(text, style: style, provider: provider)
    }

    func updateTier(_ tier: RemoteMirrorTier, maxWidth: Int) {
        lock.withLock {
            _tier = tier
            _maxWidth = maxWidth
            if tier == .video {
                _awaitingVideoKeyframe = true
            }
        }
    }

    func setSysStats(enabled: Bool, sort: ProcessSortKey, intervalMs: Int) {
        let clamped = max(500, min(5000, intervalMs))
        lock.withLock {
            _sysStatsEnabled = enabled
            _sysStatsSort = sort
            _sysStatsIntervalMs = clamped
        }
    }

    func setCCSubscribed(_ enabled: Bool) {
        lock.withLock { _ccSubscribed = enabled }
    }

    func setAudioOutEnabled(_ enabled: Bool) {
        lock.withLock { _audioOutEnabled = enabled }
    }

    var sampleCount: Int { utterance.sampleCount }
    var currentUtteranceID: UInt64 { utterance.currentUtteranceID }

    @discardableResult
    func beginUtterance() -> UInt64 {
        utterance.beginUtterance()
    }

    @discardableResult
    func cancelUtterance(clearPCM: Bool = true, clearReuse: Bool = true) -> UInt64 {
        utterance.cancelUtterance(clearPCM: clearPCM, clearReuse: clearReuse)
    }

    func finishUtteranceForFinalSTT() -> (utteranceID: UInt64, samples: [Float], reuse: BatchWindowReuseContext?) {
        utterance.finishUtteranceForFinalSTT()
    }

    func appendPCM16(_ slice: Data.SubSequence) {
        utterance.appendPCM16(slice)
    }

    func clearPCM() {
        utterance.clearPCM()
    }

    func snapshotPCMAsFloat() -> [Float] {
        utterance.snapshotPCMAsFloat()
    }

    func drainPCMAsFloat() -> [Float] {
        utterance.drainPCMAsFloat()
    }

    func tryBeginPartial() -> (utteranceID: UInt64, samples: [Float], reuse: BatchWindowReuseContext?)? {
        utterance.tryBeginPartial()
    }

    func setPartialTask(_ task: Task<Void, Never>?, for utteranceID: UInt64) {
        utterance.setPartialTask(task, for: utteranceID)
    }

    @discardableResult
    func completePartial(for utteranceID: UInt64) -> Bool {
        utterance.completePartial(for: utteranceID)
    }

    func canEmitPartial(for utteranceID: UInt64) -> Bool {
        utterance.canEmitPartial(for: utteranceID)
    }

    func startReading(on queue: DispatchQueue) {
        conn.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.close() }
            if case .cancelled = state { self?.close() }
        }
        readLoop(on: queue)
    }

    private func readLoop(on queue: DispatchQueue) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                var frames: [RemoteWSFrame] = []
                var invalid = false
                self.lock.withLock {
                    self.rxBuffer.append(data)
                    var decoding = true
                    while decoding {
                        switch RemoteWSCodec.decode(&self.rxBuffer, offset: &self.rxOffset, requireMask: true) {
                        case .frame(let f):
                            frames.append(f)
                        case .incomplete:
                            decoding = false
                        case .invalid:
                            invalid = true
                            decoding = false
                        }
                    }
                    if self.rxOffset == self.rxBuffer.count {
                        self.rxBuffer.removeAll(keepingCapacity: true)
                        self.rxOffset = 0
                    } else if self.rxOffset >= 16_384 {
                        self.rxBuffer.removeSubrange(self.rxBuffer.startIndex..<(self.rxBuffer.startIndex + self.rxOffset))
                        self.rxOffset = 0
                    }
                }
                if invalid {
                    self.close()
                    return
                }
                for f in frames {
                    switch f.opcode {
                    case .text:
                        if let s = String(data: f.payload, encoding: .utf8) { self.onText?(s) }
                    case .binary:
                        self.onBinary?(f.payload)
                    case .ping:
                        self.sendRaw(RemoteWSCodec.encode(opcode: .pong, payload: f.payload), isMedia: false)
                    case .close:
                        self.sendRaw(RemoteWSCodec.encode(opcode: .close), isMedia: false)
                        self.close()
                        return
                    case .pong, .continuation:
                        break
                    }
                }
            }
            if isComplete || error != nil {
                self.close()
                return
            }
            self.readLoop(on: queue)
        }
    }

    func sendJSON(_ obj: Any) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        sendRaw(RemoteWSCodec.encode(opcode: .text, payload: data), isMedia: false)
    }

    func sendBinary(_ payload: Data, droppable: Bool) {
        sendRaw(RemoteWSCodec.encode(opcode: .binary, payload: payload), isMedia: droppable)
    }

    private func sendRaw(_ frame: Data, isMedia: Bool) {
        let shouldSend: Bool = lock.withLock {
            guard !_closed else { return false }
            if isMedia { _inFlightMedia += 1 }
            return true
        }
        guard shouldSend else { return }
        conn.send(content: frame, completion: .contentProcessed { [weak self] err in
            guard let self else { return }
            if isMedia {
                self.lock.withLock { self._inFlightMedia = max(0, self._inFlightMedia - 1) }
            }
            if err != nil { self.close() }
        })
    }

    func close() {
        utterance.cancelUtterance(clearPCM: true, clearReuse: true)
        let cb: (@Sendable () -> Void)? = lock.withLock {
            guard !_closed else { return nil }
            _closed = true
            _sysStatsEnabled = false
            let c = onClose
            onClose = nil
            return c
        }
        conn.cancel()
        cb?()
    }
}
