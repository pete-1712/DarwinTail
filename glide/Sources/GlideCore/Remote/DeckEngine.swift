import AppKit
import CoreGraphics
import Foundation

public struct DeckExecutionResult: Sendable, Equatable {
    public var ok: Bool
    public var ms: Double
    public var message: String
    public var error: String?
    public var state: [String: AnyCodableValue]?
    public var requiresConfirmation: Bool?
    public var riskLevel: String?
    public var reason: String?
    public var failedStepIndex: Int?
    public var totalSteps: Int?

    public init(
        ok: Bool,
        ms: Double,
        message: String,
        error: String? = nil,
        state: [String: AnyCodableValue]? = nil,
        requiresConfirmation: Bool? = nil,
        riskLevel: String? = nil,
        reason: String? = nil,
        failedStepIndex: Int? = nil,
        totalSteps: Int? = nil
    ) {
        self.ok = ok
        self.ms = ms
        self.message = SecretScrubber.scrub(message)
        self.error = error.map { SecretScrubber.scrub($0) }
        self.state = state
        self.requiresConfirmation = requiresConfirmation
        self.riskLevel = riskLevel
        self.reason = reason.map { SecretScrubber.scrub($0) }
        self.failedStepIndex = failedStepIndex
        self.totalSteps = totalSteps
    }

    public func toJSONObject() -> [String: Any] {
        var obj: [String: Any] = [
            "ok": ok,
            "ms": ms,
            "message": message,
        ]
        if let error { obj["error"] = error }
        if let state { obj["state"] = state.mapValues(\.anyValue) }
        if let requiresConfirmation { obj["requiresConfirmation"] = requiresConfirmation }
        if let riskLevel { obj["riskLevel"] = riskLevel }
        if let reason { obj["reason"] = reason }
        if let failedStepIndex { obj["failedStepIndex"] = failedStepIndex }
        if let totalSteps { obj["totalSteps"] = totalSteps }
        return obj
    }
}

/// Execution actor for Glide's Deck tab.
/// Supports all 13 `DeckAction` variants, momentary `tap`/`down`/`up` phases with held-modifier cleanup,
/// cancellable sequential macros (`maxMacroSteps = 16`, `delayMs ∈ [0, 5000]`, `30 s` timeout, no nesting),
/// lock-free sliders/dials, `SafetyGate` + live `isSecure` field protection, and `SecretScrubber` audit safety.
public actor DeckEngine {
    public struct Hooks: Sendable {
        public var probeFocus: @Sendable (Bool) -> RemoteFocusInspector.FocusProbe?
        public var pressChord: @Sendable (String, Int, Int32?) async -> Bool
        public var postKeyEdge: @Sendable (String, Bool) async -> Bool
        public var releaseModifiers: @Sendable ([String]) async -> Void
        public var postType: @Sendable (String) async -> (ok: Bool, message: String)
        public var postPaste: @Sendable (String, Int) async -> Bool
        public var postScroll: @Sendable (Int32, Int32, InputExecutor.ScrollUnit) -> Bool
        public var openApp: @Sendable (String, String?, Bool) -> (ok: Bool, message: String)
        public var openURL: @Sendable (String) -> (ok: Bool, message: String)
        public var runShortcut: @Sendable (String, String?) -> (ok: Bool, message: String)
        public var tileWindow: @Sendable (String?, WindowTile) -> (ok: Bool, message: String)
        public var performCC: @Sendable (String, String, Any?, MacAvailabilityState) -> (ok: Bool, message: String)
        public var postAuxKey: @Sendable (Int32) -> (ok: Bool, message: String)
        public var readMicMute: @Sendable () -> Bool?
        public var toggleMicMute: @Sendable () -> (ok: Bool, message: String)
        public var loadWorkflows: @Sendable () async -> [SavedWorkflow]
        public var executeWorkflowCommand: @Sendable (ActionCommand, DelegationMode) async -> (ok: Bool, message: String)

        public init(
            probeFocus: @escaping @Sendable (Bool) -> RemoteFocusInspector.FocusProbe? = { locked in
                RemoteFocusInspector.probeFrontmostFocus(screenLocked: locked)
            },
            pressChord: @escaping @Sendable (String, Int, Int32?) async -> Bool = { chord, count, pid in
                await InputExecutor.pressChord(chord, repeatCount: count, pid: pid)
            },
            postKeyEdge: @escaping @Sendable (String, Bool) async -> Bool = { chord, isDown in
                await DeckEngine.livePostKeyEdge(chord: chord, isDown: isDown)
            },
            releaseModifiers: @escaping @Sendable ([String]) async -> Void = { chords in
                await DeckEngine.liveReleaseHeld(chords: chords)
            },
            postType: @escaping @Sendable (String) async -> (ok: Bool, message: String) = { text in
                let r = await InputExecutor.execute(.type(text), mode: .drive, snapshot: nil)
                return (r.ok, r.message)
            },
            postPaste: @escaping @Sendable (String, Int) async -> Bool = { text, restoreMs in
                await InputExecutor.postPaste(text, restoreAfterMs: restoreMs)
            },
            postScroll: @escaping @Sendable (Int32, Int32, InputExecutor.ScrollUnit) -> Bool = { dx, dy, units in
                InputExecutor.postScroll(dx: dx, dy: dy, units: units)
            },
            openApp: @escaping @Sendable (String, String?, Bool) -> (ok: Bool, message: String) = { name, bundleId, focusOnly in
                MacOSBridge.openApp(name, bundleId: bundleId, focusOnly: focusOnly)
            },
            openURL: @escaping @Sendable (String) -> (ok: Bool, message: String) = { url in
                MacOSBridge.openURL(url)
            },
            runShortcut: @escaping @Sendable (String, String?) -> (ok: Bool, message: String) = { name, input in
                MacOSBridge.runShortcut(name: name, input: input)
            },
            tileWindow: @escaping @Sendable (String?, WindowTile) -> (ok: Bool, message: String) = { app, layout in
                WindowManager.tile(appName: app, layout: layout)
            },
            performCC: @escaping @Sendable (String, String, Any?, MacAvailabilityState) -> (ok: Bool, message: String) = { module, action, value, macState in
                let out = MacControlCenterBridge.shared.perform(module: module, action: action, value: value, macState: macState)
                return (out.ok, out.message)
            },
            postAuxKey: @escaping @Sendable (Int32) -> (ok: Bool, message: String) = { keyCode in
                let out = MacControlCenterBridge.shared.postHIDAuxKey(keyCode: keyCode)
                return (out.ok, out.message)
            },
            readMicMute: @escaping @Sendable () -> Bool? = {
                MacControlCenterBridge.shared.readInputMute()
            },
            toggleMicMute: @escaping @Sendable () -> (ok: Bool, message: String) = {
                let out = MacControlCenterBridge.shared.toggleInputMicMute()
                return (out.ok, out.message)
            },
            loadWorkflows: @escaping @Sendable () async -> [SavedWorkflow] = {
                []
            },
            executeWorkflowCommand: @escaping @Sendable (ActionCommand, DelegationMode) async -> (ok: Bool, message: String) = { cmd, mode in
                let r = await InputExecutor.execute(cmd, mode: mode, snapshot: nil)
                return (r.ok, r.message)
            }
        ) {
            self.probeFocus = probeFocus
            self.pressChord = pressChord
            self.postKeyEdge = postKeyEdge
            self.releaseModifiers = releaseModifiers
            self.postType = postType
            self.postPaste = postPaste
            self.postScroll = postScroll
            self.openApp = openApp
            self.openURL = openURL
            self.runShortcut = runShortcut
            self.tileWindow = tileWindow
            self.performCC = performCC
            self.postAuxKey = postAuxKey
            self.readMicMute = readMicMute
            self.toggleMicMute = toggleMicMute
            self.loadWorkflows = loadWorkflows
            self.executeWorkflowCommand = executeWorkflowCommand
        }

        public static func live(store: StateStore?) -> Hooks {
            Hooks(
                loadWorkflows: {
                    if let store {
                        return await store.loadWorkflows()
                    }
                    return StateStore.defaultWorkflows
                }
            )
        }
    }

    public static let maxMacroRuntimeSeconds: Double = 30.0
    private static let globalClientID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    private let engine: EscalationEngine?
    private let store: StateStore?
    private let limits: DeckLimits
    private let hooks: Hooks
    private let macroTimeoutSeconds: Double

    private struct ActiveMacro {
        let token: UUID
        let task: Task<DeckExecutionResult, Never>
    }

    private var activeMacros: [UUID: ActiveMacro] = [:]
    private var heldChords: [UUID: [String]] = [:]

    public init(
        engine: EscalationEngine? = nil,
        store: StateStore? = nil,
        limits: DeckLimits = .default,
        macroTimeoutSeconds: Double = DeckEngine.maxMacroRuntimeSeconds,
        hooks: Hooks? = nil
    ) {
        self.engine = engine
        let resolvedStore = store ?? engine?.store
        self.store = resolvedStore
        self.limits = limits
        self.macroTimeoutSeconds = max(0.05, min(macroTimeoutSeconds, Self.maxMacroRuntimeSeconds))
        self.hooks = hooks ?? Hooks.live(store: resolvedStore)
    }

    // MARK: - Resolution & Audit Helpers

    public static func scrubbedAuditString(_ raw: String) -> String {
        SecretScrubber.scrub(raw)
    }

    public static func resolveWidget(id: String, in config: DeckStoreConfig) -> DeckWidget? {
        for profile in config.profiles {
            for page in profile.pages {
                if let w = page.widgets.first(where: { $0.id == id }) {
                    return w
                }
            }
        }
        return nil
    }

    public static func resolveAction(
        widgetId: String?,
        inlineAction: DeckAction?,
        slot: String = "tap",
        in config: DeckStoreConfig
    ) -> (action: DeckAction?, title: String?) {
        if let inlineAction {
            return (inlineAction, nil)
        }
        guard let widgetId, let widget = resolveWidget(id: widgetId, in: config) else {
            return (nil, nil)
        }
        switch slot.lowercased() {
        case "longpress", "long_press":
            return (widget.longPressAction ?? widget.action, widget.title)
        case "center":
            return (widget.centerAction ?? widget.action, widget.title)
        default:
            return (widget.action, widget.title)
        }
    }

    public static func auditLabel(for action: DeckAction, widgetTitle: String? = nil) -> String {
        if let widgetTitle, !widgetTitle.isEmpty {
            return scrubbedAuditString("deck:\(widgetTitle)")
        }
        switch action {
        case .hotkey(let chord, _): return scrubbedAuditString("deck:hotkey:\(chord)")
        case .textPaste(let text, let mode):
            let scrubbed = scrubbedAuditString(text)
            let preview: String
            if scrubbed.count <= 40 {
                preview = scrubbed
            } else {
                var end = scrubbed.index(scrubbed.startIndex, offsetBy: 40)
                let marker = SecretScrubber.marker
                var searchFrom = scrubbed.startIndex
                while let mRange = scrubbed.range(of: marker, range: searchFrom..<scrubbed.endIndex) {
                    if mRange.lowerBound < end && end < mRange.upperBound {
                        end = mRange.upperBound
                        break
                    }
                    if mRange.lowerBound >= end { break }
                    searchFrom = mRange.upperBound
                }
                preview = String(scrubbed[..<end]) + "…"
            }
            return "deck:\(mode):\(preview)"
        case .macro(let steps, _): return "deck:macro:\(steps.count)"
        case .shortcut(let name, _): return scrubbedAuditString("deck:shortcut:\(name)")
        case .workflow(let id, _): return scrubbedAuditString("deck:workflow:\(id)")
        case .appLaunch(let name, let bundleId, _): return scrubbedAuditString("deck:app:\(bundleId ?? name)")
        case .url(let raw): return scrubbedAuditString("deck:url:\(raw)")
        case .windowTile(let layout, let appName): return scrubbedAuditString("deck:tile:\(appName ?? "front"):\(layout)")
        case .ccAction(let mod, let act, _, _): return scrubbedAuditString("deck:cc:\(mod).\(act)")
        case .ccSlider(let mod, _, _, _, _): return scrubbedAuditString("deck:slider:\(mod)")
        case .scroll(let axis, let delta, _): return "deck:scroll:\(axis):\(delta)"
        case .scrub(let target, _, _, _): return scrubbedAuditString("deck:scrub:\(target)")
        case .mediaKey(let act): return scrubbedAuditString("deck:media:\(act)")
        }
    }

    // MARK: - Cancellation & Held Modifier Cleanup

    public func cancel(clientId: UUID) {
        if let active = activeMacros.removeValue(forKey: clientId) {
            active.task.cancel()
        }
    }

    public func cancelAll() {
        let all = activeMacros.values
        activeMacros.removeAll()
        for active in all {
            active.task.cancel()
        }
    }

    public func releaseHeldModifiers(clientId: UUID) async {
        guard let chords = heldChords.removeValue(forKey: clientId), !chords.isEmpty else { return }
        await hooks.releaseModifiers(chords)
    }

    public func releaseAllHeldModifiers() async {
        let all = heldChords.values.flatMap { $0 }
        heldChords.removeAll()
        await hooks.releaseModifiers(all)
    }

    public func activeMacroCount() -> Int {
        activeMacros.count
    }

    public func heldChordCount(clientId: UUID? = nil) -> Int {
        if let clientId {
            return heldChords[clientId]?.count ?? 0
        }
        return heldChords.values.reduce(0) { $0 + $1.count }
    }

    // MARK: - Main Execution Entrypoint

    public func execute(
        action: DeckAction,
        clientId: UUID? = nil,
        phase: String = "tap",
        confirmed: Bool = false,
        macState: MacAvailabilityState = .awake,
        delegationMode: DelegationMode = .drive,
        selfLockoutRisk: Bool = false
    ) async -> DeckExecutionResult {
        let start = CFAbsoluteTimeGetCurrent()
        let owner = clientId ?? Self.globalClientID
        let normPhase = phase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Release keys cleanly even when locked/restricted if client sends phase == "up".
        if normPhase == "up", case .hotkey(let chord, _) = action {
            var list = heldChords[owner] ?? []
            list.removeAll { $0.lowercased() == chord.lowercased() }
            if list.isEmpty { heldChords.removeValue(forKey: owner) } else { heldChords[owner] = list }
            let ok = await hooks.postKeyEdge(chord, false)
            return DeckExecutionResult(
                ok: ok,
                ms: elapsedMs(since: start),
                message: ok ? "Released \(chord)." : "Failed to release \(chord).",
                error: ok ? nil : "release_failed"
            )
        }

        // Enforce direct-input policy (Mac locked / guide / dryRun).
        let policy = SafetyGate.evaluateDirectInput(
            delegationMode: delegationMode,
            action: "deck_action",
            macState: macState
        )
        if case .deny(let reason) = policy {
            return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: reason, error: reason)
        }

        if case .macro(let steps, let continueOnError) = action {
            return await runTrackedMacro(
                steps: steps,
                continueOnError: continueOnError ?? false,
                owner: owner,
                confirmed: confirmed,
                macState: macState,
                delegationMode: delegationMode,
                selfLockoutRisk: selfLockoutRisk,
                start: start
            )
        }

        return await executeLeaf(
            action: action,
            owner: owner,
            phase: normPhase.isEmpty ? "tap" : normPhase,
            confirmed: confirmed,
            macState: macState,
            delegationMode: delegationMode,
            selfLockoutRisk: selfLockoutRisk,
            start: start
        )
    }

    // MARK: - Slider & Dial Handler (Zero Disk Writes)

    public func applySlider(
        target rawTarget: String,
        value: Double?,
        delta: Double?,
        final: Bool,
        macState: MacAvailabilityState = .awake,
        delegationMode: DelegationMode = .drive,
        scrubBackChord: String? = nil,
        scrubFwdChord: String? = nil
    ) async -> DeckExecutionResult {
        let start = CFAbsoluteTimeGetCurrent()
        let policy = SafetyGate.evaluateDirectInput(
            delegationMode: delegationMode,
            action: "deck_slider",
            macState: macState
        )
        if case .deny(let reason) = policy {
            return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: reason, error: reason)
        }

        let target = rawTarget.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch target {
        case "volume":
            if let value, value.isFinite {
                let clamped = max(0.0, min(1.0, value))
                let out = hooks.performCC("volume", "set", clamped, macState)
                return DeckExecutionResult(
                    ok: out.ok,
                    ms: elapsedMs(since: start),
                    message: out.message,
                    error: out.ok ? nil : out.message,
                    state: ["value": .double(clamped)]
                )
            }
            if let delta, delta.isFinite, delta != 0 {
                let out = hooks.performCC("volume", delta > 0 ? "up" : "down", nil, macState)
                return DeckExecutionResult(
                    ok: out.ok,
                    ms: elapsedMs(since: start),
                    message: out.message,
                    error: out.ok ? nil : out.message
                )
            }
            return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: "Missing volume value or delta.", error: "invalid_slider_value")

        case "brightness":
            if let value, value.isFinite {
                let clamped = max(0.0, min(1.0, value))
                let out = hooks.performCC("brightness", "set", clamped, macState)
                return DeckExecutionResult(
                    ok: out.ok,
                    ms: elapsedMs(since: start),
                    message: out.message,
                    error: out.ok ? nil : out.message,
                    state: ["value": .double(clamped)]
                )
            }
            if let delta, delta.isFinite, delta != 0 {
                let out = hooks.performCC("brightness", delta > 0 ? "up" : "down", nil, macState)
                return DeckExecutionResult(
                    ok: out.ok,
                    ms: elapsedMs(since: start),
                    message: out.message,
                    error: out.ok ? nil : out.message
                )
            }
            return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: "Missing brightness value or delta.", error: "invalid_slider_value")

        case "kbdbrightness", "kbd_brightness":
            if let value, value.isFinite {
                let clamped = max(0.0, min(1.0, value))
                let out = hooks.performCC("kbdbrightness", "set", clamped, macState)
                return DeckExecutionResult(
                    ok: out.ok,
                    ms: elapsedMs(since: start),
                    message: out.message,
                    error: out.ok ? nil : out.message,
                    state: ["value": .double(clamped)]
                )
            }
            if let delta, delta.isFinite, delta != 0 {
                let out = hooks.performCC("kbdbrightness", delta > 0 ? "up" : "down", nil, macState)
                return DeckExecutionResult(
                    ok: out.ok,
                    ms: elapsedMs(since: start),
                    message: out.message,
                    error: out.ok ? nil : out.message
                )
            }
            return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: "Missing keyboard brightness value or delta.", error: "invalid_slider_value")

        case "scrolly", "scroll_y":
            let rawDelta = delta ?? value ?? 0
            guard rawDelta.isFinite else {
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: "Invalid scrollY delta.", error: "invalid_slider_value")
            }
            let dy = Int32(max(-500, min(500, rawDelta.rounded())))
            if dy == 0 {
                return DeckExecutionResult(ok: true, ms: elapsedMs(since: start), message: "Scroll no-op.")
            }
            let ok = hooks.postScroll(0, dy, .line)
            return DeckExecutionResult(
                ok: ok,
                ms: elapsedMs(since: start),
                message: ok ? "Scrolled vertically (\(dy))." : "Scroll failed.",
                error: ok ? nil : "scroll_failed"
            )

        case "scrollx", "scroll_x":
            let rawDelta = delta ?? value ?? 0
            guard rawDelta.isFinite else {
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: "Invalid scrollX delta.", error: "invalid_slider_value")
            }
            let dx = Int32(max(-500, min(500, rawDelta.rounded())))
            if dx == 0 {
                return DeckExecutionResult(ok: true, ms: elapsedMs(since: start), message: "Scroll no-op.")
            }
            let ok = hooks.postScroll(dx, 0, .line)
            return DeckExecutionResult(
                ok: ok,
                ms: elapsedMs(since: start),
                message: ok ? "Scrolled horizontally (\(dx))." : "Scroll failed.",
                error: ok ? nil : "scroll_failed"
            )

        case "scrub":
            let rawDelta = delta ?? value ?? 0
            guard rawDelta.isFinite else {
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: "Invalid scrub delta.", error: "invalid_slider_value")
            }
            let steps = Int(rawDelta.rounded())
            if steps == 0 {
                return DeckExecutionResult(ok: true, ms: elapsedMs(since: start), message: "Scrub no-op.")
            }
            let chord = steps > 0 ? (scrubFwdChord ?? "right") : (scrubBackChord ?? "left")
            let count = max(1, min(abs(steps), limits.maxRepeatCount))
            let ok = await hooks.pressChord(chord, count, nil)
            return DeckExecutionResult(
                ok: ok,
                ms: elapsedMs(since: start),
                message: ok ? "Scrubbed \(steps > 0 ? "forward" : "back") (\(count))." : "Scrub chord failed.",
                error: ok ? nil : "scrub_failed"
            )

        default:
            return DeckExecutionResult(
                ok: false,
                ms: elapsedMs(since: start),
                message: "Unsupported slider target '\(rawTarget)'.",
                error: "unsupported_slider_target"
            )
        }
    }

    // MARK: - Macro Runner

    private func runTrackedMacro(
        steps: [DeckMacroStep],
        continueOnError: Bool,
        owner: UUID,
        confirmed: Bool,
        macState: MacAvailabilityState,
        delegationMode: DelegationMode,
        selfLockoutRisk: Bool,
        start: CFAbsoluteTime
    ) async -> DeckExecutionResult {
        if steps.count > limits.maxMacroSteps {
            return DeckExecutionResult(
                ok: false,
                ms: elapsedMs(since: start),
                message: "Macro has \(steps.count) steps (max \(limits.maxMacroSteps)).",
                error: "too_many_macro_steps",
                failedStepIndex: 0,
                totalSteps: steps.count
            )
        }
        for (idx, step) in steps.enumerated() {
            if case .macro = step.action {
                return DeckExecutionResult(
                    ok: false,
                    ms: elapsedMs(since: start),
                    message: "Nested macros are disallowed (step \(idx)).",
                    error: "nested_macro",
                    failedStepIndex: idx,
                    totalSteps: steps.count
                )
            }
            if let d = step.delayMs, (d < 0 || d > limits.maxDelayMs) {
                return DeckExecutionResult(
                    ok: false,
                    ms: elapsedMs(since: start),
                    message: "Macro step \(idx) delayMs \(d) outside [0, \(limits.maxDelayMs)].",
                    error: "invalid_macro_delay",
                    failedStepIndex: idx,
                    totalSteps: steps.count
                )
            }
        }
        if steps.isEmpty {
            return DeckExecutionResult(ok: true, ms: elapsedMs(since: start), message: "Macro completed (0 steps).", totalSteps: 0)
        }

        // Cancel any previous running macro for the same client.
        if let prev = activeMacros.removeValue(forKey: owner) {
            prev.task.cancel()
        }

        let token = UUID()
        let deadline = CFAbsoluteTimeGetCurrent() + macroTimeoutSeconds
        let task = Task<DeckExecutionResult, Never> {
            await self.runMacroLoop(
                steps: steps,
                continueOnError: continueOnError,
                owner: owner,
                confirmed: confirmed,
                macState: macState,
                delegationMode: delegationMode,
                selfLockoutRisk: selfLockoutRisk,
                start: start,
                deadline: deadline
            )
        }
        activeMacros[owner] = ActiveMacro(token: token, task: task)

        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }

        if activeMacros[owner]?.token == token {
            activeMacros.removeValue(forKey: owner)
        }
        return result
    }

    private func runMacroLoop(
        steps: [DeckMacroStep],
        continueOnError: Bool,
        owner: UUID,
        confirmed: Bool,
        macState: MacAvailabilityState,
        delegationMode: DelegationMode,
        selfLockoutRisk: Bool,
        start: CFAbsoluteTime,
        deadline: CFAbsoluteTime
    ) async -> DeckExecutionResult {
        var firstFailureIndex: Int?
        var firstFailureMessage: String?
        var firstFailureError: String?

        for (idx, step) in steps.enumerated() {
            if Task.isCancelled {
                return DeckExecutionResult(
                    ok: false,
                    ms: elapsedMs(since: start),
                    message: "Macro cancelled.",
                    error: "cancelled",
                    failedStepIndex: idx,
                    totalSteps: steps.count
                )
            }
            if CFAbsoluteTimeGetCurrent() >= deadline {
                return DeckExecutionResult(
                    ok: false,
                    ms: elapsedMs(since: start),
                    message: "Macro timed out after \(Int(macroTimeoutSeconds))s.",
                    error: "timeout",
                    failedStepIndex: idx,
                    totalSteps: steps.count
                )
            }

            let stepRes = await executeLeaf(
                action: step.action,
                owner: owner,
                phase: "tap",
                confirmed: confirmed,
                macState: macState,
                delegationMode: delegationMode,
                selfLockoutRisk: selfLockoutRisk,
                start: CFAbsoluteTimeGetCurrent()
            )

            if Task.isCancelled {
                return DeckExecutionResult(
                    ok: false,
                    ms: elapsedMs(since: start),
                    message: "Macro cancelled.",
                    error: "cancelled",
                    failedStepIndex: idx,
                    totalSteps: steps.count
                )
            }

            if stepRes.requiresConfirmation == true {
                return DeckExecutionResult(
                    ok: false,
                    ms: elapsedMs(since: start),
                    message: stepRes.message,
                    error: stepRes.error ?? "confirmation_required",
                    requiresConfirmation: true,
                    riskLevel: stepRes.riskLevel,
                    reason: stepRes.reason,
                    failedStepIndex: idx,
                    totalSteps: steps.count
                )
            }

            if !stepRes.ok {
                if firstFailureIndex == nil {
                    firstFailureIndex = idx
                    firstFailureMessage = stepRes.message
                    firstFailureError = stepRes.error ?? "step_failed"
                }
                if !continueOnError {
                    return DeckExecutionResult(
                        ok: false,
                        ms: elapsedMs(since: start),
                        message: "Macro step \(idx + 1)/\(steps.count) failed: \(stepRes.message)",
                        error: stepRes.error ?? "step_failed",
                        failedStepIndex: idx,
                        totalSteps: steps.count
                    )
                }
            }

            if let delayMs = step.delayMs, delayMs > 0 {
                let remainingMs = (deadline - CFAbsoluteTimeGetCurrent()) * 1000.0
                if remainingMs <= 0 {
                    return DeckExecutionResult(
                        ok: false,
                        ms: elapsedMs(since: start),
                        message: "Macro timed out after \(Int(macroTimeoutSeconds))s.",
                        error: "timeout",
                        failedStepIndex: idx,
                        totalSteps: steps.count
                    )
                }
                let sleepMs = min(Double(delayMs), remainingMs)
                do {
                    try await Task.sleep(for: .milliseconds(Int(sleepMs.rounded())))
                } catch {
                    return DeckExecutionResult(
                        ok: false,
                        ms: elapsedMs(since: start),
                        message: "Macro cancelled.",
                        error: "cancelled",
                        failedStepIndex: idx,
                        totalSteps: steps.count
                    )
                }
            }
        }

        if let firstFailureIndex {
            return DeckExecutionResult(
                ok: false,
                ms: elapsedMs(since: start),
                message: firstFailureMessage ?? "Macro completed with errors.",
                error: firstFailureError ?? "step_failed",
                failedStepIndex: firstFailureIndex,
                totalSteps: steps.count
            )
        }
        return DeckExecutionResult(
            ok: true,
            ms: elapsedMs(since: start),
            message: "Macro completed (\(steps.count) step\(steps.count == 1 ? "" : "s")).",
            totalSteps: steps.count
        )
    }

    // MARK: - Leaf Action Execution

    private func executeLeaf(
        action: DeckAction,
        owner: UUID,
        phase: String,
        confirmed: Bool,
        macState: MacAvailabilityState,
        delegationMode: DelegationMode,
        selfLockoutRisk: Bool,
        start: CFAbsoluteTime
    ) async -> DeckExecutionResult {
        switch action {
        case .hotkey(let chord, let repeatCount):
            let trimmed = chord.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: "Empty hotkey chord.", error: "invalid_chord")
            }
            if !confirmed, let safety = await evaluateHotkeySafety(chord: trimmed, macState: macState, delegationMode: delegationMode) {
                return DeckExecutionResult(
                    ok: false,
                    ms: elapsedMs(since: start),
                    message: safety.reason,
                    error: "confirmation_required",
                    requiresConfirmation: true,
                    riskLevel: safety.riskLevel.rawValue,
                    reason: safety.reason
                )
            }
            if phase == "down" {
                var list = heldChords[owner] ?? []
                if !list.contains(where: { $0.lowercased() == trimmed.lowercased() }) {
                    list.append(trimmed)
                }
                heldChords[owner] = list
                let ok = await hooks.postKeyEdge(trimmed, true)
                return DeckExecutionResult(
                    ok: ok,
                    ms: elapsedMs(since: start),
                    message: ok ? "Holding \(trimmed)." : "Failed to hold \(trimmed).",
                    error: ok ? nil : "hotkey_down_failed"
                )
            }
            let count = max(1, min(repeatCount ?? 1, limits.maxRepeatCount))
            let ok = await hooks.pressChord(trimmed, count, nil)
            return DeckExecutionResult(
                ok: ok,
                ms: elapsedMs(since: start),
                message: ok ? (count > 1 ? "Pressed \(trimmed) ×\(count)." : "Pressed \(trimmed).") : "Unknown key chord '\(trimmed)'.",
                error: ok ? nil : "hotkey_failed"
            )

        case .textPaste(let text, let mode):
            guard let probe = hooks.probeFocus(macState == .locked) else {
                let msg = "Blocked typing/pasting because the focused field could not be verified as non-secure."
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: msg, error: "secure_field")
            }
            if probe.isSecure {
                let msg = "Blocked typing/pasting into a password/secure field."
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: msg, error: "secure_field")
            }
            if !confirmed {
                let gate = engine?.safety ?? SafetyGate()
                let snap = ScreenSnapshot(
                    appName: probe.appName,
                    bundleIdentifier: probe.bundleId,
                    windowTitle: probe.windowTitle,
                    displayBounds: ScreenRect(x: 0, y: 0, width: 1, height: 1),
                    elements: [],
                    focusedIsSecure: probe.isSecure
                )
                let decision = await gate.evaluate(command: .type(text), mode: delegationMode, snapshot: snap)
                switch decision {
                case .deny(let reason):
                    return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: reason, error: "denied")
                case .confirm(let reason, let risk):
                    return DeckExecutionResult(
                        ok: false,
                        ms: elapsedMs(since: start),
                        message: reason,
                        error: "confirmation_required",
                        requiresConfirmation: true,
                        riskLevel: risk.rawValue,
                        reason: reason
                    )
                case .allow:
                    break
                }
            }
            if mode.lowercased() == "type" {
                let r = await hooks.postType(text)
                return DeckExecutionResult(
                    ok: r.ok,
                    ms: elapsedMs(since: start),
                    message: r.ok ? "Typed \(text.count) characters." : r.message,
                    error: r.ok ? nil : r.message
                )
            } else {
                let ok = await hooks.postPaste(text, 250)
                return DeckExecutionResult(
                    ok: ok,
                    ms: elapsedMs(since: start),
                    message: ok ? "Pasted \(text.count) characters." : "Paste failed.",
                    error: ok ? nil : "paste_failed"
                )
            }

        case .macro:
            return DeckExecutionResult(
                ok: false,
                ms: elapsedMs(since: start),
                message: "Nested macros are disallowed.",
                error: "nested_macro"
            )

        case .shortcut(let name, let input):
            let gate = engine?.safety ?? SafetyGate()
            let decision = await gate.evaluateShortcut(
                name: name,
                input: input,
                mode: delegationMode,
                macState: macState,
                fromMCP: false,
                confirmed: confirmed
            )
            switch decision {
            case .deny(let reason):
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: reason, error: "denied")
            case .confirm(let reason, let risk):
                return DeckExecutionResult(
                    ok: false,
                    ms: elapsedMs(since: start),
                    message: reason,
                    error: "confirmation_required",
                    requiresConfirmation: true,
                    riskLevel: risk.rawValue,
                    reason: reason
                )
            case .allow:
                break
            }
            let res = await runCancellable {
                self.hooks.runShortcut(name, input)
            }
            return DeckExecutionResult(
                ok: res.ok,
                ms: elapsedMs(since: start),
                message: res.message,
                error: res.ok ? nil : res.message
            )

        case .workflow(let workflowId, let arg):
            let workflows = await hooks.loadWorkflows()
            let key = workflowId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard let wf = workflows.first(where: {
                $0.id.lowercased() == key || $0.trigger.lowercased() == key || $0.name.lowercased() == key
            }) else {
                let msg = "Workflow '\(workflowId)' not found."
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: msg, error: "workflow_not_found")
            }
            let commands = wf.render(argument: arg)
            guard !commands.isEmpty else {
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: "Workflow '\(wf.name)' has no executable steps.", error: "empty_workflow")
            }
            let gate = engine?.safety ?? SafetyGate()
            for (idx, cmd) in commands.enumerated() {
                if Task.isCancelled {
                    return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: "Workflow cancelled.", error: "cancelled", failedStepIndex: idx, totalSteps: commands.count)
                }
                if !confirmed {
                    let decision = await gate.evaluate(command: cmd, mode: delegationMode, snapshot: nil)
                    if case .confirm(let reason, let risk) = decision {
                        return DeckExecutionResult(
                            ok: false,
                            ms: elapsedMs(since: start),
                            message: reason,
                            error: "confirmation_required",
                            requiresConfirmation: true,
                            riskLevel: risk.rawValue,
                            reason: reason,
                            failedStepIndex: idx,
                            totalSteps: commands.count
                        )
                    } else if case .deny(let reason) = decision {
                        return DeckExecutionResult(
                            ok: false,
                            ms: elapsedMs(since: start),
                            message: reason,
                            error: "denied",
                            failedStepIndex: idx,
                            totalSteps: commands.count
                        )
                    }
                }
                let step = await hooks.executeWorkflowCommand(cmd, delegationMode)
                if !step.ok {
                    return DeckExecutionResult(
                        ok: false,
                        ms: elapsedMs(since: start),
                        message: "Workflow '\(wf.name)' failed at step \(idx + 1)/\(commands.count): \(step.message)",
                        error: step.message,
                        failedStepIndex: idx,
                        totalSteps: commands.count
                    )
                }
            }
            return DeckExecutionResult(
                ok: true,
                ms: elapsedMs(since: start),
                message: "Ran workflow '\(wf.name)' (\(commands.count) step\(commands.count == 1 ? "" : "s")).",
                totalSteps: commands.count
            )

        case .appLaunch(let name, let bundleId, let focusOnly):
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedBundle = bundleId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmedName.hasPrefix("-") || trimmedName.contains("\0") || trimmedBundle.hasPrefix("-") || trimmedBundle.contains("\0") || (trimmedName.isEmpty && trimmedBundle.isEmpty) {
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: "Refused invalid app name or bundleId.", error: "denied")
            }
            let gate = engine?.safety ?? SafetyGate()
            let target = trimmedBundle.isEmpty ? trimmedName : trimmedBundle
            let decision = await gate.evaluate(command: .openApp(target), mode: delegationMode, snapshot: nil)
            switch decision {
            case .deny(let reason):
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: reason, error: "denied")
            case .confirm(let reason, let risk):
                if !confirmed {
                    return DeckExecutionResult(
                        ok: false,
                        ms: elapsedMs(since: start),
                        message: reason,
                        error: "confirmation_required",
                        requiresConfirmation: true,
                        riskLevel: risk.rawValue,
                        reason: reason
                    )
                }
            case .allow:
                break
            }
            let res = hooks.openApp(name, bundleId, focusOnly ?? false)
            return DeckExecutionResult(
                ok: res.ok,
                ms: elapsedMs(since: start),
                message: res.message,
                error: res.ok ? nil : res.message
            )

        case .url(let raw):
            let gate = engine?.safety ?? SafetyGate()
            let decision = await gate.evaluate(command: .openURL(raw), mode: delegationMode, snapshot: nil)
            switch decision {
            case .deny(let reason):
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: reason, error: "denied")
            case .confirm(let reason, let risk):
                if !confirmed {
                    return DeckExecutionResult(
                        ok: false,
                        ms: elapsedMs(since: start),
                        message: reason,
                        error: "confirmation_required",
                        requiresConfirmation: true,
                        riskLevel: risk.rawValue,
                        reason: reason
                    )
                }
            case .allow:
                break
            }
            let res = hooks.openURL(raw)
            return DeckExecutionResult(
                ok: res.ok,
                ms: elapsedMs(since: start),
                message: res.message,
                error: res.ok ? nil : res.message
            )

        case .windowTile(let layoutRaw, let appName):
            guard let tile = WindowTile(rawValue: layoutRaw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) else {
                let msg = "Unknown window tile layout '\(layoutRaw)'."
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: msg, error: "invalid_layout")
            }
            let res = hooks.tileWindow(appName, tile)
            return DeckExecutionResult(
                ok: res.ok,
                ms: elapsedMs(since: start),
                message: res.message,
                error: res.ok ? nil : res.message
            )

        case .ccAction(let module, let act, let value, let confirmRequired):
            if confirmRequired == true && !confirmed {
                let reason = "Control Center action '\(module).\(act)' requires confirmation."
                return DeckExecutionResult(
                    ok: false,
                    ms: elapsedMs(since: start),
                    message: reason,
                    error: "confirmation_required",
                    requiresConfirmation: true,
                    riskLevel: RiskLevel.high.rawValue,
                    reason: reason
                )
            }
            let boolVal: Bool? = {
                if case .bool(let b)? = value { return b }
                return nil
            }()
            let decision = SafetyGate.evaluateControlCenterAction(
                module: module,
                action: act,
                value: boolVal,
                macState: macState,
                delegationMode: delegationMode,
                selfLockoutRisk: selfLockoutRisk,
                confirmed: confirmed
            )
            switch decision {
            case .confirm(let reason, let risk):
                return DeckExecutionResult(
                    ok: false,
                    ms: elapsedMs(since: start),
                    message: reason,
                    error: "confirmation_required",
                    requiresConfirmation: true,
                    riskLevel: risk.rawValue,
                    reason: reason
                )
            case .deny(let reason):
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: reason, error: "denied")
            case .allow:
                break
            }
            let out = hooks.performCC(module, act, value?.anyValue, macState)
            var state: [String: AnyCodableValue]?
            if out.ok {
                let mLower = module.lowercased()
                if mLower == "micmute" || mLower == "mic_mute", let muted = hooks.readMicMute() {
                    state = ["micMuted": .bool(muted)]
                }
            }
            return DeckExecutionResult(
                ok: out.ok,
                ms: elapsedMs(since: start),
                message: out.message,
                error: out.ok ? nil : out.message,
                state: state
            )

        case .ccSlider(let module, let minVal, let maxVal, _, _):
            let clamped = max(minVal ?? 0.0, min(maxVal ?? 1.0, 0.5))
            return DeckExecutionResult(
                ok: true,
                ms: elapsedMs(since: start),
                message: "Slider '\(module)' ready (use deck_slider for continuous updates).",
                state: ["module": .string(module), "defaultValue": .double(clamped)]
            )

        case .scroll(let axis, let delta, let units):
            let isHoriz = axis.lowercased() == "horizontal"
            let dx: Int32 = isHoriz ? Int32(clamping: delta) : 0
            let dy: Int32 = isHoriz ? 0 : Int32(clamping: delta)
            let unit: InputExecutor.ScrollUnit = (units?.lowercased() == "pixel") ? .pixel : .line
            let ok = hooks.postScroll(dx, dy, unit)
            return DeckExecutionResult(
                ok: ok,
                ms: elapsedMs(since: start),
                message: ok ? "Scrolled \(axis) (\(delta))." : "Scroll failed.",
                error: ok ? nil : "scroll_failed"
            )

        case .scrub(_, let stepChordBack, let stepChordFwd, _):
            let chord = stepChordFwd.isEmpty ? stepChordBack : stepChordFwd
            let ok = await hooks.pressChord(chord, 1, nil)
            return DeckExecutionResult(
                ok: ok,
                ms: elapsedMs(since: start),
                message: ok ? "Scrubbed step (\(chord))." : "Scrub chord failed.",
                error: ok ? nil : "scrub_failed"
            )

        case .mediaKey(let act):
            switch act.lowercased() {
            case "playpause", "play", "pause", "toggle":
                let out = hooks.postAuxKey(16)
                return DeckExecutionResult(ok: out.ok, ms: elapsedMs(since: start), message: out.message, error: out.ok ? nil : out.message)
            case "next":
                let out = hooks.postAuxKey(17)
                return DeckExecutionResult(ok: out.ok, ms: elapsedMs(since: start), message: out.message, error: out.ok ? nil : out.message)
            case "previous", "prev":
                let out = hooks.postAuxKey(18)
                return DeckExecutionResult(ok: out.ok, ms: elapsedMs(since: start), message: out.message, error: out.ok ? nil : out.message)
            case "fastforward", "fast_forward", "ff":
                let out = hooks.postAuxKey(19)
                return DeckExecutionResult(ok: out.ok, ms: elapsedMs(since: start), message: out.message, error: out.ok ? nil : out.message)
            case "rewind", "rw":
                let out = hooks.postAuxKey(20)
                return DeckExecutionResult(ok: out.ok, ms: elapsedMs(since: start), message: out.message, error: out.ok ? nil : out.message)
            case "vol_up", "volume_up":
                let out = hooks.postAuxKey(0)
                return DeckExecutionResult(ok: out.ok, ms: elapsedMs(since: start), message: out.message, error: out.ok ? nil : out.message)
            case "vol_down", "volume_down":
                let out = hooks.postAuxKey(1)
                return DeckExecutionResult(ok: out.ok, ms: elapsedMs(since: start), message: out.message, error: out.ok ? nil : out.message)
            case "mic_mute", "micmute":
                let out = hooks.toggleMicMute()
                var state: [String: AnyCodableValue]?
                if let muted = hooks.readMicMute() {
                    state = ["micMuted": .bool(muted)]
                }
                return DeckExecutionResult(ok: out.ok, ms: elapsedMs(since: start), message: out.message, error: out.ok ? nil : out.message, state: state)
            default:
                return DeckExecutionResult(ok: false, ms: elapsedMs(since: start), message: "Unsupported mediaKey '\(act)'.", error: "unsupported_media_key")
            }
        }
    }

    private func evaluateHotkeySafety(
        chord: String,
        macState: MacAvailabilityState,
        delegationMode: DelegationMode
    ) async -> (reason: String, riskLevel: RiskLevel)? {
        let gate = engine?.safety ?? SafetyGate()
        let probe = hooks.probeFocus(macState == .locked)
        let snap: ScreenSnapshot? = probe.map {
            ScreenSnapshot(
                appName: $0.appName,
                bundleIdentifier: $0.bundleId,
                windowTitle: $0.windowTitle,
                displayBounds: ScreenRect(x: 0, y: 0, width: 1, height: 1),
                elements: [],
                focusedIsSecure: $0.isSecure
            )
        }
        let decision = await gate.evaluate(command: .press(chord), mode: delegationMode, snapshot: snap)
        if case .confirm(let reason, let risk) = decision, risk != .low {
            return (reason, risk)
        }
        return nil
    }

    private func runCancellable<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        let task = Task(priority: .userInitiated) {
            work()
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func elapsedMs(since start: CFAbsoluteTime) -> Double {
        ((CFAbsoluteTimeGetCurrent() - start) * 1000.0 * 100.0).rounded() / 100.0
    }

    // MARK: - Live CGEvent Key-Edge / Modifier Release

    private static func parseChord(_ chord: String) async -> (flags: CGEventFlags, keyCode: CGKeyCode?) {
        let parts = chord.lowercased().split(separator: "+").map { String($0).trimmingCharacters(in: .whitespaces) }
        var flags: CGEventFlags = []
        var keyName: String?
        for p in parts {
            switch p {
            case "cmd", "command", "meta", "super": flags.insert(.maskCommand)
            case "ctrl", "control": flags.insert(.maskControl)
            case "opt", "option", "alt": flags.insert(.maskAlternate)
            case "shift": flags.insert(.maskShift)
            case "fn": flags.insert(.maskSecondaryFn)
            default: keyName = p
            }
        }
        let code = await keyName.asyncFlatMap { await InputExecutor.resolveKeyCode(for: $0) }
        return (flags, code)
    }

    public static func livePostKeyEdge(chord: String, isDown: Bool) async -> Bool {
        let (flags, keyCode) = await parseChord(chord)
        let src = CGEventSource(stateID: .hidSystemState)
        guard let code = keyCode,
              let ev = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: isDown) else {
            return false
        }
        ev.flags = isDown ? flags : []
        ev.post(tap: .cghidEventTap)
        if !isDown {
            let clear = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: false)
            clear?.flags = []
            clear?.post(tap: .cghidEventTap)
        }
        return true
    }

    public static func liveReleaseHeld(chords: [String]) async {
        let src = CGEventSource(stateID: .hidSystemState)
        for chord in chords {
            let (_, keyCode) = await parseChord(chord)
            if let code = keyCode,
               let up = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false) {
                up.flags = []
                up.post(tap: .cghidEventTap)
            }
        }
        let clear = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: false)
        clear?.flags = []
        clear?.post(tap: .cghidEventTap)
    }
}

private extension Optional {
    func asyncFlatMap<T>(_ transform: (Wrapped) async -> T?) async -> T? {
        guard let value = self else { return nil }
        return await transform(value)
    }
}
