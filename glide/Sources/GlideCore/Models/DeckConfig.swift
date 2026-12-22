import Foundation

// MARK: - Limits & Validation

public struct DeckLimits: Sendable, Equatable {
    public var maxBytes: Int
    public var maxPages: Int
    public var maxWidgetsPerPage: Int
    public var maxSlotsPerPage: Int
    public var maxMacroSteps: Int
    public var maxDelayMs: Int
    public var maxRepeatCount: Int
    public var allowedURLSchemes: Set<String>

    public static let `default` = DeckLimits(
        maxBytes: 131_072,
        maxPages: 12,
        maxWidgetsPerPage: 24,
        maxSlotsPerPage: 24,
        maxMacroSteps: 16,
        maxDelayMs: 5_000,
        maxRepeatCount: 32,
        allowedURLSchemes: [
            "http",
            "https",
            "raycast",
            "x-apple.systempreferences",
            "mailto",
        ]
    )

    public init(
        maxBytes: Int = 131_072,
        maxPages: Int = 12,
        maxWidgetsPerPage: Int = 24,
        maxSlotsPerPage: Int = 24,
        maxMacroSteps: Int = 16,
        maxDelayMs: Int = 5_000,
        maxRepeatCount: Int = 32,
        allowedURLSchemes: Set<String> = DeckLimits.default.allowedURLSchemes
    ) {
        self.maxBytes = maxBytes
        self.maxPages = maxPages
        self.maxWidgetsPerPage = maxWidgetsPerPage
        self.maxSlotsPerPage = maxSlotsPerPage
        self.maxMacroSteps = maxMacroSteps
        self.maxDelayMs = maxDelayMs
        self.maxRepeatCount = maxRepeatCount
        self.allowedURLSchemes = allowedURLSchemes
    }
}

public enum DeckValidationError: Error, LocalizedError, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
    case emptyProfiles
    case invalidActiveProfile(String)
    case tooLarge(bytes: Int, maxBytes: Int)
    case tooManyPages(count: Int, maxPages: Int)
    case tooManyWidgets(pageId: String, count: Int, maxWidgets: Int)
    case tooManySlots(pageId: String, slots: Int, maxSlots: Int)
    case duplicatePageId(String)
    case duplicateWidgetId(String)
    case tooManyMacroSteps(widgetId: String, count: Int, maxSteps: Int)
    case nestedMacro(widgetId: String)
    case invalidMacroDelay(widgetId: String, delayMs: Int, maxDelayMs: Int)
    case invalidURL(widgetId: String, url: String)
    case invalidActionParameter(widgetId: String, detail: String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedSchemaVersion(let v):
            return "Unsupported deck schemaVersion \(v) (expected 1)."
        case .emptyProfiles:
            return "Deck config must contain at least one profile."
        case .invalidActiveProfile(let id):
            return "activeProfileId '\(id)' does not match any profile."
        case .tooLarge(let bytes, let maxBytes):
            return "Deck config is \(bytes) bytes, exceeding limit of \(maxBytes) bytes."
        case .tooManyPages(let count, let maxPages):
            return "Deck has \(count) pages, exceeding limit of \(maxPages)."
        case .tooManyWidgets(let pageId, let count, let maxWidgets):
            return "Page '\(pageId)' has \(count) widgets, exceeding limit of \(maxWidgets)."
        case .tooManySlots(let pageId, let slots, let maxSlots):
            return "Page '\(pageId)' uses \(slots) grid slots, exceeding limit of \(maxSlots)."
        case .duplicatePageId(let id):
            return "Duplicate page id '\(id)'."
        case .duplicateWidgetId(let id):
            return "Duplicate widget id '\(id)'."
        case .tooManyMacroSteps(let widgetId, let count, let maxSteps):
            return "Widget '\(widgetId)' macro has \(count) steps, exceeding limit of \(maxSteps)."
        case .nestedMacro(let widgetId):
            return "Widget '\(widgetId)' contains a nested macro, which is disallowed."
        case .invalidMacroDelay(let widgetId, let delayMs, let maxDelayMs):
            return "Widget '\(widgetId)' macro delayMs \(delayMs) is outside [0, \(maxDelayMs)]."
        case .invalidURL(let widgetId, let url):
            return "Widget '\(widgetId)' has disallowed or invalid URL '\(url)'."
        case .invalidActionParameter(let widgetId, let detail):
            return "Widget '\(widgetId)' has invalid action parameter: \(detail)."
        }
    }
}

// MARK: - Supporting Types

public enum DeckReflowMode: String, Codable, Sendable, Equatable {
    case dense
    case fixedRow = "fixed_row"
}

public enum DeckWidgetKind: String, Codable, Sendable, Equatable {
    case button
    case toggle
    case slider
    case dial
}

public enum DeckGuardMode: String, Codable, Sendable, Equatable {
    case none
    case doubleTap
    case hold
}

public struct DeckSpan: Codable, Sendable, Equatable {
    public var w: Int
    public var h: Int

    public var slots: Int { w * h }

    public init(w: Int = 1, h: Int = 1) {
        self.w = min(max(w, 1), 4)
        self.h = min(max(h, 1), 2)
    }

    private enum CodingKeys: String, CodingKey {
        case w, h
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawW = (try? c.decode(Int.self, forKey: .w)) ?? 1
        let rawH = (try? c.decode(Int.self, forKey: .h)) ?? 1
        self.init(w: rawW, h: rawH)
    }
}

public struct DeckOrientationPos: Codable, Sendable, Equatable {
    public var portrait: [Int]?
    public var landscape: [Int]?

    public init(portrait: [Int]? = nil, landscape: [Int]? = nil) {
        self.portrait = portrait
        self.landscape = landscape
    }

    private enum CodingKeys: String, CodingKey {
        case portrait, landscape
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.portrait = try c.decodeIfPresent([Int].self, forKey: .portrait)
        self.landscape = try c.decodeIfPresent([Int].self, forKey: .landscape)
    }
}

/// Reserved hook for v2 live telemetry badges (CPU/RAM/Battery/Now Playing).
public struct DeckBadgeConfig: Codable, Sendable, Equatable {
    public var source: String
    public var format: String?

    public init(source: String, format: String? = nil) {
        self.source = source
        self.format = format
    }

    private enum CodingKeys: String, CodingKey {
        case source, format
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.source = try c.decode(String.self, forKey: .source)
        self.format = try c.decodeIfPresent(String.self, forKey: .format)
    }
}

/// Convenience conversion from existing `DaemonProtocol.AnyCodableValue` to `Any` for bridges like `MacControlCenterBridge`.
extension AnyCodableValue {
    public var anyValue: Any {
        switch self {
        case .bool(let v): return v
        case .int(let v): return v
        case .double(let v): return v
        case .string(let v): return v
        case .array(let arr): return arr.map(\.anyValue)
        case .object(let dict): return dict.mapValues(\.anyValue)
        case .null: return NSNull()
        }
    }
}

// MARK: - Actions

public struct DeckMacroStep: Codable, Sendable, Equatable {
    public var action: DeckAction
    public var delayMs: Int?

    public init(action: DeckAction, delayMs: Int? = nil) {
        self.action = action
        self.delayMs = delayMs
    }

    private enum CodingKeys: String, CodingKey {
        case action, delayMs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.action = try c.decode(DeckAction.self, forKey: .action)
        self.delayMs = try c.decodeIfPresent(Int.self, forKey: .delayMs)
    }
}

/// Discriminated union via `"type"`. Explicitly excludes any shell/bash/osascript variant in v1.
public enum DeckAction: Codable, Sendable, Equatable {
    case hotkey(chord: String, repeatCount: Int? = nil)
    case textPaste(text: String, mode: String = "paste")
    case macro(steps: [DeckMacroStep], continueOnError: Bool? = nil)
    case shortcut(name: String, input: String? = nil)
    case workflow(workflowId: String, arg: String? = nil)
    case appLaunch(name: String, bundleId: String? = nil, focusOnly: Bool? = nil)
    case url(url: String)
    case windowTile(layout: String, appName: String? = nil)
    case ccAction(module: String, action: String, value: AnyCodableValue? = nil, confirmRequired: Bool? = nil)
    case ccSlider(module: String, min: Double? = nil, max: Double? = nil, step: Double? = nil, throttleMs: Int? = nil)
    case scroll(axis: String, delta: Int, units: String? = nil)
    case scrub(target: String, stepChordBack: String, stepChordFwd: String, sensitivity: Double? = nil)
    case mediaKey(action: String)

    public static let allowedTextPasteModes: Set<String> = ["type", "paste"]
    public static let allowedSliderModules: Set<String> = ["volume", "brightness", "kbdbrightness"]
    public static let allowedScrollAxes: Set<String> = ["vertical", "horizontal"]
    public static let allowedScrollUnits: Set<String> = ["line", "pixel"]
    public static let allowedMediaActions: Set<String> = [
        "playpause", "next", "previous", "rewind", "fastforward", "vol_up", "vol_down", "mic_mute",
    ]

    private enum CodingKeys: String, CodingKey {
        case type
        case chord, repeatCount
        case text, mode
        case steps, continueOnError
        case name, input
        case workflowId, arg
        case bundleId, focusOnly
        case url
        case layout, appName
        case module, action, value, confirmRequired
        case min, max, step, throttleMs
        case axis, delta, units
        case target, stepChordBack, stepChordFwd, sensitivity
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "hotkey":
            self = .hotkey(
                chord: try c.decode(String.self, forKey: .chord),
                repeatCount: try c.decodeIfPresent(Int.self, forKey: .repeatCount)
            )
        case "textPaste":
            self = .textPaste(
                text: try c.decode(String.self, forKey: .text),
                mode: (try c.decodeIfPresent(String.self, forKey: .mode)) ?? "paste"
            )
        case "macro":
            self = .macro(
                steps: try c.decode([DeckMacroStep].self, forKey: .steps),
                continueOnError: try c.decodeIfPresent(Bool.self, forKey: .continueOnError)
            )
        case "shortcut":
            self = .shortcut(
                name: try c.decode(String.self, forKey: .name),
                input: try c.decodeIfPresent(String.self, forKey: .input)
            )
        case "workflow":
            self = .workflow(
                workflowId: try c.decode(String.self, forKey: .workflowId),
                arg: try c.decodeIfPresent(String.self, forKey: .arg)
            )
        case "appLaunch":
            self = .appLaunch(
                name: try c.decode(String.self, forKey: .name),
                bundleId: try c.decodeIfPresent(String.self, forKey: .bundleId),
                focusOnly: try c.decodeIfPresent(Bool.self, forKey: .focusOnly)
            )
        case "url":
            self = .url(url: try c.decode(String.self, forKey: .url))
        case "windowTile":
            self = .windowTile(
                layout: try c.decode(String.self, forKey: .layout),
                appName: try c.decodeIfPresent(String.self, forKey: .appName)
            )
        case "ccAction":
            self = .ccAction(
                module: try c.decode(String.self, forKey: .module),
                action: try c.decode(String.self, forKey: .action),
                value: try c.decodeIfPresent(AnyCodableValue.self, forKey: .value),
                confirmRequired: try c.decodeIfPresent(Bool.self, forKey: .confirmRequired)
            )
        case "ccSlider":
            self = .ccSlider(
                module: try c.decode(String.self, forKey: .module),
                min: try c.decodeIfPresent(Double.self, forKey: .min),
                max: try c.decodeIfPresent(Double.self, forKey: .max),
                step: try c.decodeIfPresent(Double.self, forKey: .step),
                throttleMs: try c.decodeIfPresent(Int.self, forKey: .throttleMs)
            )
        case "scroll":
            self = .scroll(
                axis: try c.decode(String.self, forKey: .axis),
                delta: try c.decode(Int.self, forKey: .delta),
                units: try c.decodeIfPresent(String.self, forKey: .units)
            )
        case "scrub":
            self = .scrub(
                target: try c.decode(String.self, forKey: .target),
                stepChordBack: try c.decode(String.self, forKey: .stepChordBack),
                stepChordFwd: try c.decode(String.self, forKey: .stepChordFwd),
                sensitivity: try c.decodeIfPresent(Double.self, forKey: .sensitivity)
            )
        case "mediaKey":
            self = .mediaKey(action: try c.decode(String.self, forKey: .action))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: c,
                debugDescription: "Unsupported DeckAction type '\(type)'."
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .hotkey(let chord, let repeatCount):
            try c.encode("hotkey", forKey: .type)
            try c.encode(chord, forKey: .chord)
            try c.encodeIfPresent(repeatCount, forKey: .repeatCount)
        case .textPaste(let text, let mode):
            try c.encode("textPaste", forKey: .type)
            try c.encode(text, forKey: .text)
            try c.encode(mode, forKey: .mode)
        case .macro(let steps, let continueOnError):
            try c.encode("macro", forKey: .type)
            try c.encode(steps, forKey: .steps)
            try c.encodeIfPresent(continueOnError, forKey: .continueOnError)
        case .shortcut(let name, let input):
            try c.encode("shortcut", forKey: .type)
            try c.encode(name, forKey: .name)
            try c.encodeIfPresent(input, forKey: .input)
        case .workflow(let workflowId, let arg):
            try c.encode("workflow", forKey: .type)
            try c.encode(workflowId, forKey: .workflowId)
            try c.encodeIfPresent(arg, forKey: .arg)
        case .appLaunch(let name, let bundleId, let focusOnly):
            try c.encode("appLaunch", forKey: .type)
            try c.encode(name, forKey: .name)
            try c.encodeIfPresent(bundleId, forKey: .bundleId)
            try c.encodeIfPresent(focusOnly, forKey: .focusOnly)
        case .url(let url):
            try c.encode("url", forKey: .type)
            try c.encode(url, forKey: .url)
        case .windowTile(let layout, let appName):
            try c.encode("windowTile", forKey: .type)
            try c.encode(layout, forKey: .layout)
            try c.encodeIfPresent(appName, forKey: .appName)
        case .ccAction(let module, let action, let value, let confirmRequired):
            try c.encode("ccAction", forKey: .type)
            try c.encode(module, forKey: .module)
            try c.encode(action, forKey: .action)
            try c.encodeIfPresent(value, forKey: .value)
            try c.encodeIfPresent(confirmRequired, forKey: .confirmRequired)
        case .ccSlider(let module, let min, let max, let step, let throttleMs):
            try c.encode("ccSlider", forKey: .type)
            try c.encode(module, forKey: .module)
            try c.encodeIfPresent(min, forKey: .min)
            try c.encodeIfPresent(max, forKey: .max)
            try c.encodeIfPresent(step, forKey: .step)
            try c.encodeIfPresent(throttleMs, forKey: .throttleMs)
        case .scroll(let axis, let delta, let units):
            try c.encode("scroll", forKey: .type)
            try c.encode(axis, forKey: .axis)
            try c.encode(delta, forKey: .delta)
            try c.encodeIfPresent(units, forKey: .units)
        case .scrub(let target, let stepChordBack, let stepChordFwd, let sensitivity):
            try c.encode("scrub", forKey: .type)
            try c.encode(target, forKey: .target)
            try c.encode(stepChordBack, forKey: .stepChordBack)
            try c.encode(stepChordFwd, forKey: .stepChordFwd)
            try c.encodeIfPresent(sensitivity, forKey: .sensitivity)
        case .mediaKey(let action):
            try c.encode("mediaKey", forKey: .type)
            try c.encode(action, forKey: .action)
        }
    }
}

// MARK: - Entities

public struct DeckWidget: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var pageId: String
    public var title: String
    public var subtitle: String?
    public var icon: String
    public var accent: String
    public var kind: DeckWidgetKind
    public var span: DeckSpan
    public var order: Int
    public var pos: DeckOrientationPos?
    public var guardMode: DeckGuardMode?
    public var action: DeckAction
    public var longPressAction: DeckAction?
    public var centerAction: DeckAction?
    public var updatedAt: Date
    public var badge: DeckBadgeConfig?

    public init(
        id: String,
        pageId: String,
        title: String,
        subtitle: String? = nil,
        icon: String = "command",
        accent: String = "slate",
        kind: DeckWidgetKind = .button,
        span: DeckSpan = DeckSpan(w: 1, h: 1),
        order: Int,
        pos: DeckOrientationPos? = nil,
        guardMode: DeckGuardMode? = nil,
        action: DeckAction,
        longPressAction: DeckAction? = nil,
        centerAction: DeckAction? = nil,
        updatedAt: Date = Date(timeIntervalSince1970: 1_766_304_000),
        badge: DeckBadgeConfig? = nil
    ) {
        self.id = id
        self.pageId = pageId
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.accent = accent
        self.kind = kind
        self.span = span
        self.order = order
        self.pos = pos
        self.guardMode = guardMode
        self.action = action
        self.longPressAction = longPressAction
        self.centerAction = centerAction
        self.updatedAt = updatedAt
        self.badge = badge
    }

    private enum CodingKeys: String, CodingKey {
        case id, pageId, title, subtitle, icon, accent, kind, span, order, pos
        case guardMode, action, longPressAction, centerAction, updatedAt, badge
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.pageId = try c.decode(String.self, forKey: .pageId)
        self.title = try c.decode(String.self, forKey: .title)
        self.subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle)
        self.icon = (try c.decodeIfPresent(String.self, forKey: .icon)) ?? "command"
        self.accent = (try c.decodeIfPresent(String.self, forKey: .accent)) ?? "slate"
        self.kind = (try c.decodeIfPresent(DeckWidgetKind.self, forKey: .kind)) ?? .button
        self.span = (try c.decodeIfPresent(DeckSpan.self, forKey: .span)) ?? DeckSpan(w: 1, h: 1)
        self.order = (try c.decodeIfPresent(Int.self, forKey: .order)) ?? 0
        self.pos = try c.decodeIfPresent(DeckOrientationPos.self, forKey: .pos)
        self.guardMode = try c.decodeIfPresent(DeckGuardMode.self, forKey: .guardMode)
        self.action = try c.decode(DeckAction.self, forKey: .action)
        self.longPressAction = try c.decodeIfPresent(DeckAction.self, forKey: .longPressAction)
        self.centerAction = try c.decodeIfPresent(DeckAction.self, forKey: .centerAction)
        self.updatedAt = (try c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? Date(timeIntervalSince1970: 1_766_304_000)
        self.badge = try c.decodeIfPresent(DeckBadgeConfig.self, forKey: .badge)
    }
}

public struct DeckPage: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var icon: String
    public var columns: Int
    public var reflow: DeckReflowMode
    public var widgets: [DeckWidget]

    public var totalSlots: Int {
        widgets.reduce(0) { $0 + $1.span.slots }
    }

    public init(
        id: String,
        title: String,
        icon: String = "grid",
        columns: Int = 4,
        reflow: DeckReflowMode = .dense,
        widgets: [DeckWidget]
    ) {
        self.id = id
        self.title = title
        self.icon = icon
        self.columns = max(1, min(columns, 8))
        self.reflow = reflow
        self.widgets = widgets
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, icon, columns, reflow, widgets
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.title = try c.decode(String.self, forKey: .title)
        self.icon = (try c.decodeIfPresent(String.self, forKey: .icon)) ?? "grid"
        let rawCols = (try c.decodeIfPresent(Int.self, forKey: .columns)) ?? 4
        self.columns = max(1, min(rawCols, 8))
        self.reflow = (try c.decodeIfPresent(DeckReflowMode.self, forKey: .reflow)) ?? .dense
        self.widgets = (try c.decodeIfPresent([DeckWidget].self, forKey: .widgets)) ?? []
    }
}

public struct DeckProfile: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var icon: String
    public var accent: String
    public var pages: [DeckPage]
    /// Reserved for v2 automatic per-app profile switching.
    public var matchBundleIds: [String]?

    public init(
        id: String,
        title: String,
        icon: String = "layers",
        accent: String = "cyan",
        pages: [DeckPage],
        matchBundleIds: [String]? = nil
    ) {
        self.id = id
        self.title = title
        self.icon = icon
        self.accent = accent
        self.pages = pages
        self.matchBundleIds = matchBundleIds
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, icon, accent, pages, matchBundleIds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.title = try c.decode(String.self, forKey: .title)
        self.icon = (try c.decodeIfPresent(String.self, forKey: .icon)) ?? "layers"
        self.accent = (try c.decodeIfPresent(String.self, forKey: .accent)) ?? "cyan"
        self.pages = (try c.decodeIfPresent([DeckPage].self, forKey: .pages)) ?? []
        self.matchBundleIds = try c.decodeIfPresent([String].self, forKey: .matchBundleIds)
    }
}

public struct DeckStoreConfig: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var revision: Int
    public var updatedAt: Date
    public var activeProfileId: String
    public var profiles: [DeckProfile]

    public init(
        schemaVersion: Int = DeckStoreConfig.currentSchemaVersion,
        revision: Int = 1,
        updatedAt: Date = Date(timeIntervalSince1970: 1_766_304_000),
        activeProfileId: String,
        profiles: [DeckProfile]
    ) {
        self.schemaVersion = schemaVersion
        self.revision = revision
        self.updatedAt = updatedAt
        self.activeProfileId = activeProfileId
        self.profiles = profiles
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, revision, updatedAt, activeProfileId, profiles
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = (try c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 1
        self.revision = (try c.decodeIfPresent(Int.self, forKey: .revision)) ?? 1
        self.updatedAt = (try c.decodeIfPresent(Date.self, forKey: .updatedAt)) ?? Date(timeIntervalSince1970: 1_766_304_000)
        self.activeProfileId = try c.decode(String.self, forKey: .activeProfileId)
        self.profiles = try c.decode([DeckProfile].self, forKey: .profiles)
    }

    // MARK: - Canonical JSON Encoder / Decoder

    public static func makeEncoder() -> JSONEncoder {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }

    public static func makeDecoder() -> JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }

    public func canonicalJSONData() throws -> Data {
        try Self.makeEncoder().encode(self)
    }

    // MARK: - Validation

    public func validate(limits: DeckLimits = .default) throws {
        guard schemaVersion == Self.currentSchemaVersion else {
            throw DeckValidationError.unsupportedSchemaVersion(schemaVersion)
        }
        guard !profiles.isEmpty else {
            throw DeckValidationError.emptyProfiles
        }
        guard profiles.contains(where: { $0.id == activeProfileId }) else {
            throw DeckValidationError.invalidActiveProfile(activeProfileId)
        }

        let allPages = profiles.flatMap(\.pages)
        if allPages.count > limits.maxPages {
            throw DeckValidationError.tooManyPages(count: allPages.count, maxPages: limits.maxPages)
        }

        var seenPageIds = Set<String>()
        var seenWidgetIds = Set<String>()

        for page in allPages {
            if !seenPageIds.insert(page.id).inserted {
                throw DeckValidationError.duplicatePageId(page.id)
            }
            if page.widgets.count > limits.maxWidgetsPerPage {
                throw DeckValidationError.tooManyWidgets(
                    pageId: page.id,
                    count: page.widgets.count,
                    maxWidgets: limits.maxWidgetsPerPage
                )
            }
            let slots = page.totalSlots
            if slots > limits.maxSlotsPerPage {
                throw DeckValidationError.tooManySlots(
                    pageId: page.id,
                    slots: slots,
                    maxSlots: limits.maxSlotsPerPage
                )
            }

            for widget in page.widgets {
                if !seenWidgetIds.insert(widget.id).inserted {
                    throw DeckValidationError.duplicateWidgetId(widget.id)
                }
                try Self.validateActionWithContext(widget.action, widgetId: widget.id, depth: 0, limits: limits)
                if let lp = widget.longPressAction {
                    try Self.validateActionWithContext(lp, widgetId: widget.id, depth: 0, limits: limits)
                }
                if let center = widget.centerAction {
                    try Self.validateActionWithContext(center, widgetId: widget.id, depth: 0, limits: limits)
                }
            }
        }

        let encoded = try canonicalJSONData()
        if encoded.count > limits.maxBytes {
            throw DeckValidationError.tooLarge(bytes: encoded.count, maxBytes: limits.maxBytes)
        }
    }

    public static func validateAction(
        _ action: DeckAction,
        limits: DeckLimits = .default,
        depth: Int = 0
    ) throws {
        try validateActionWithContext(action, widgetId: "inline", depth: depth, limits: limits)
    }

    private static func validateActionWithContext(
        _ action: DeckAction,
        widgetId: String,
        depth: Int,
        limits: DeckLimits
    ) throws {
        switch action {
        case .hotkey(let chord, let repeatCount):
            if chord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "empty hotkey chord")
            }
            if let rc = repeatCount, (rc < 1 || rc > limits.maxRepeatCount) {
                throw DeckValidationError.invalidActionParameter(
                    widgetId: widgetId,
                    detail: "repeatCount \(rc) outside [1, \(limits.maxRepeatCount)]"
                )
            }

        case .textPaste(_, let mode):
            if !DeckAction.allowedTextPasteModes.contains(mode.lowercased()) {
                throw DeckValidationError.invalidActionParameter(
                    widgetId: widgetId,
                    detail: "invalid textPaste mode '\(mode)'"
                )
            }

        case .macro(let steps, _):
            if depth >= 1 {
                throw DeckValidationError.nestedMacro(widgetId: widgetId)
            }
            if steps.count > limits.maxMacroSteps {
                throw DeckValidationError.tooManyMacroSteps(
                    widgetId: widgetId,
                    count: steps.count,
                    maxSteps: limits.maxMacroSteps
                )
            }
            for step in steps {
                if let d = step.delayMs, (d < 0 || d > limits.maxDelayMs) {
                    throw DeckValidationError.invalidMacroDelay(
                        widgetId: widgetId,
                        delayMs: d,
                        maxDelayMs: limits.maxDelayMs
                    )
                }
                try validateActionWithContext(step.action, widgetId: widgetId, depth: depth + 1, limits: limits)
            }

        case .shortcut(let name, _):
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("-") || trimmed.contains("\0") {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "invalid shortcut name")
            }

        case .workflow(let workflowId, _):
            if workflowId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "empty workflowId")
            }

        case .appLaunch(let name, let bundleId, _):
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedBundle = bundleId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let hasName = !trimmedName.isEmpty
            let hasBundle = !trimmedBundle.isEmpty
            if !hasName && !hasBundle {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "appLaunch requires name or bundleId")
            }
            if trimmedName.hasPrefix("-") || trimmedName.contains("\0") || trimmedBundle.hasPrefix("-") || trimmedBundle.contains("\0") {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "invalid appLaunch name or bundleId")
            }

        case .url(let raw):
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let parsed = URL(string: trimmed),
                  let scheme = parsed.scheme?.lowercased(),
                  limits.allowedURLSchemes.contains(scheme) else {
                throw DeckValidationError.invalidURL(widgetId: widgetId, url: raw)
            }

        case .windowTile(let layout, _):
            if layout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "empty windowTile layout")
            }

        case .ccAction(let module, let act, _, _):
            if module.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                act.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "ccAction requires module and action")
            }

        case .ccSlider(let module, let minVal, let maxVal, let step, let throttleMs):
            if !DeckAction.allowedSliderModules.contains(module.lowercased()) {
                throw DeckValidationError.invalidActionParameter(
                    widgetId: widgetId,
                    detail: "invalid ccSlider module '\(module)'"
                )
            }
            if let lo = minVal, let hi = maxVal, (!lo.isFinite || !hi.isFinite || lo >= hi) {
                throw DeckValidationError.invalidActionParameter(
                    widgetId: widgetId,
                    detail: "ccSlider min must be finite and less than max"
                )
            }
            if let s = step, (!s.isFinite || s <= 0) {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "ccSlider step must be > 0")
            }
            if let t = throttleMs, t < 0 {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "ccSlider throttleMs must be >= 0")
            }

        case .scroll(let axis, let delta, let units):
            if !DeckAction.allowedScrollAxes.contains(axis.lowercased()) {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "invalid scroll axis '\(axis)'")
            }
            if delta == 0 {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "scroll delta must be non-zero")
            }
            if let u = units, !DeckAction.allowedScrollUnits.contains(u.lowercased()) {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "invalid scroll units '\(u)'")
            }

        case .scrub(_, let back, let fwd, let sens):
            if back.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                fwd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "scrub chords must be non-empty")
            }
            if let s = sens, (!s.isFinite || s <= 0) {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "scrub sensitivity must be > 0")
            }

        case .mediaKey(let act):
            if !DeckAction.allowedMediaActions.contains(act.lowercased()) {
                throw DeckValidationError.invalidActionParameter(widgetId: widgetId, detail: "invalid mediaKey action '\(act)'")
            }
        }
    }

    // MARK: - Day-1 Starter Presets

    public static let presetPageIds: [String] = ["coding", "windows", "media"]

    public static func presetPage(id: String, now: Date = Date(timeIntervalSince1970: 1_766_304_000)) -> DeckPage? {
        switch id.lowercased() {
        case "coding": return makeCodingPresetPage(now: now)
        case "windows": return makeWindowsPresetPage(now: now)
        case "media": return makeMediaPresetPage(now: now)
        default: return nil
        }
    }

    public static func defaultConfig(now: Date = Date(timeIntervalSince1970: 1_766_304_000)) -> DeckStoreConfig {
        let profile = DeckProfile(
            id: "default",
            title: "Main Deck",
            icon: "layers",
            accent: "cyan",
            pages: [
                makeCodingPresetPage(now: now),
                makeWindowsPresetPage(now: now),
                makeMediaPresetPage(now: now),
            ],
            matchBundleIds: nil
        )
        return DeckStoreConfig(
            schemaVersion: currentSchemaVersion,
            revision: 1,
            updatedAt: now,
            activeProfileId: profile.id,
            profiles: [profile]
        )
    }

    /// Coding / IDE & terminal — 18 widgets, 20/24 slots (4×5 portrait / clean 8×3 landscape).
    private static func makeCodingPresetPage(now: Date) -> DeckPage {
        let p = "coding"
        let widgets: [DeckWidget] = [
            // Row 1 (4 slots)
            DeckWidget(id: "coding-cmd-palette", pageId: p, title: "Cmd Palette", subtitle: "⇧⌘P", icon: "command", accent: "indigo", kind: .button, span: DeckSpan(w: 2, h: 1), order: 0, action: .hotkey(chord: "cmd+shift+p"), updatedAt: now),
            DeckWidget(id: "coding-quick-open", pageId: p, title: "Quick Open", subtitle: "⌘P", icon: "search", accent: "cyan", kind: .button, span: DeckSpan(w: 1, h: 1), order: 1, action: .hotkey(chord: "cmd+p"), updatedAt: now),
            DeckWidget(id: "coding-find", pageId: p, title: "Find All", subtitle: "⇧⌘F", icon: "search", accent: "cyan", kind: .button, span: DeckSpan(w: 1, h: 1), order: 2, action: .hotkey(chord: "cmd+shift+f"), updatedAt: now),
            // Row 2 (4 slots)
            DeckWidget(id: "coding-run", pageId: p, title: "Run", subtitle: "⌘R", icon: "play", accent: "emerald", kind: .button, span: DeckSpan(w: 1, h: 1), order: 3, action: .hotkey(chord: "cmd+r"), updatedAt: now),
            DeckWidget(id: "coding-stop", pageId: p, title: "Stop", subtitle: "⌘.", icon: "stop", accent: "rose", kind: .button, span: DeckSpan(w: 1, h: 1), order: 4, action: .hotkey(chord: "cmd+."), updatedAt: now),
            DeckWidget(id: "coding-term-toggle", pageId: p, title: "Terminal", subtitle: "⌃`", icon: "terminal", accent: "amber", kind: .button, span: DeckSpan(w: 1, h: 1), order: 5, action: .hotkey(chord: "ctrl+`"), updatedAt: now),
            DeckWidget(id: "coding-sidebar", pageId: p, title: "Sidebar", subtitle: "⌘B", icon: "sidebar", accent: "slate", kind: .button, span: DeckSpan(w: 1, h: 1), order: 6, action: .hotkey(chord: "cmd+b"), updatedAt: now),
            // Row 3 (4 slots)
            DeckWidget(id: "coding-git-panel", pageId: p, title: "Git", subtitle: "⌃⇧G", icon: "git", accent: "orange", kind: .button, span: DeckSpan(w: 1, h: 1), order: 7, action: .hotkey(chord: "ctrl+shift+g"), updatedAt: now),
            DeckWidget(id: "coding-format", pageId: p, title: "Format", subtitle: "⌥⇧F", icon: "code", accent: "violet", kind: .button, span: DeckSpan(w: 1, h: 1), order: 8, action: .hotkey(chord: "opt+shift+f"), updatedAt: now),
            DeckWidget(id: "coding-comment", pageId: p, title: "Comment", subtitle: "⌘/", icon: "comment", accent: "slate", kind: .button, span: DeckSpan(w: 1, h: 1), order: 9, action: .hotkey(chord: "cmd+/"), updatedAt: now),
            DeckWidget(id: "coding-save", pageId: p, title: "Save", subtitle: "⌘S", icon: "save", accent: "emerald", kind: .button, span: DeckSpan(w: 1, h: 1), order: 10, action: .hotkey(chord: "cmd+s"), updatedAt: now),
            // Row 4 (4 slots)
            DeckWidget(id: "coding-open-terminal", pageId: p, title: "Open Term", subtitle: "App", icon: "terminal", accent: "amber", kind: .button, span: DeckSpan(w: 1, h: 1), order: 11, action: .appLaunch(name: "Terminal", bundleId: "com.apple.Terminal", focusOnly: false), updatedAt: now),
            DeckWidget(id: "coding-open-vscode", pageId: p, title: "VS Code", subtitle: "App", icon: "code", accent: "blue", kind: .button, span: DeckSpan(w: 1, h: 1), order: 12, action: .appLaunch(name: "Visual Studio Code", bundleId: "com.microsoft.VSCode", focusOnly: false), updatedAt: now),
            DeckWidget(id: "coding-undo", pageId: p, title: "Undo", subtitle: "⌘Z", icon: "undo", accent: "slate", kind: .button, span: DeckSpan(w: 1, h: 1), order: 13, action: .hotkey(chord: "cmd+z"), updatedAt: now),
            DeckWidget(id: "coding-close-tab", pageId: p, title: "Close Tab", subtitle: "⌘W", icon: "close", accent: "rose", kind: .button, span: DeckSpan(w: 1, h: 1), order: 14, guardMode: .doubleTap, action: .hotkey(chord: "cmd+w"), updatedAt: now),
            // Row 5 (4 slots)
            DeckWidget(
                id: "coding-git-status",
                pageId: p,
                title: "Git Status",
                subtitle: "Macro",
                icon: "git",
                accent: "orange",
                kind: .button,
                span: DeckSpan(w: 2, h: 1),
                order: 15,
                action: .macro(
                    steps: [
                        DeckMacroStep(action: .appLaunch(name: "Terminal", bundleId: "com.apple.Terminal", focusOnly: false), delayMs: 250),
                        DeckMacroStep(action: .textPaste(text: "git status", mode: "paste"), delayMs: 80),
                        DeckMacroStep(action: .hotkey(chord: "return"), delayMs: 0),
                    ],
                    continueOnError: false
                ),
                updatedAt: now
            ),
            DeckWidget(
                id: "coding-scroll-dial",
                pageId: p,
                title: "Scroll Code",
                subtitle: "Dial",
                icon: "dial",
                accent: "cyan",
                kind: .dial,
                span: DeckSpan(w: 2, h: 1),
                order: 16,
                action: .scroll(axis: "vertical", delta: 3, units: "line"),
                centerAction: .hotkey(chord: "cmd+up"),
                updatedAt: now
            ),
        ]
        return DeckPage(id: p, title: "Coding", icon: "code", columns: 4, reflow: .dense, widgets: widgets)
    }

    /// Window management & navigation — 19 widgets, 20/24 slots.
    private static func makeWindowsPresetPage(now: Date) -> DeckPage {
        let p = "windows"
        let widgets: [DeckWidget] = [
            // Row 1 (4 slots)
            DeckWidget(id: "win-left", pageId: p, title: "Left Half", subtitle: "Tile", icon: "win-left", accent: "cyan", kind: .button, span: DeckSpan(w: 1, h: 1), order: 0, action: .windowTile(layout: "left"), updatedAt: now),
            DeckWidget(id: "win-right", pageId: p, title: "Right Half", subtitle: "Tile", icon: "win-right", accent: "cyan", kind: .button, span: DeckSpan(w: 1, h: 1), order: 1, action: .windowTile(layout: "right"), updatedAt: now),
            DeckWidget(id: "win-max", pageId: p, title: "Maximize", subtitle: "Tile", icon: "maximize", accent: "indigo", kind: .button, span: DeckSpan(w: 1, h: 1), order: 2, action: .windowTile(layout: "maximize"), updatedAt: now),
            DeckWidget(id: "win-center", pageId: p, title: "Center", subtitle: "Tile", icon: "center", accent: "indigo", kind: .button, span: DeckSpan(w: 1, h: 1), order: 3, action: .windowTile(layout: "center"), updatedAt: now),
            // Row 2 (4 slots)
            DeckWidget(id: "win-left-23", pageId: p, title: "Left 2/3", subtitle: "Tile", icon: "win-left", accent: "blue", kind: .button, span: DeckSpan(w: 1, h: 1), order: 4, action: .windowTile(layout: "left-two-thirds"), updatedAt: now),
            DeckWidget(id: "win-right-13", pageId: p, title: "Right 1/3", subtitle: "Tile", icon: "win-right", accent: "blue", kind: .button, span: DeckSpan(w: 1, h: 1), order: 5, action: .windowTile(layout: "right-third"), updatedAt: now),
            DeckWidget(id: "win-top-left", pageId: p, title: "Top Left", subtitle: "Tile", icon: "corner-tl", accent: "slate", kind: .button, span: DeckSpan(w: 1, h: 1), order: 6, action: .windowTile(layout: "top-left"), updatedAt: now),
            DeckWidget(id: "win-top-right", pageId: p, title: "Top Right", subtitle: "Tile", icon: "corner-tr", accent: "slate", kind: .button, span: DeckSpan(w: 1, h: 1), order: 7, action: .windowTile(layout: "top-right"), updatedAt: now),
            // Row 3 (4 slots)
            DeckWidget(id: "win-next-display", pageId: p, title: "Next Disp", subtitle: "Move", icon: "display", accent: "violet", kind: .button, span: DeckSpan(w: 1, h: 1), order: 8, action: .windowTile(layout: "next-display"), updatedAt: now),
            DeckWidget(id: "win-stage-mgr", pageId: p, title: "Stage Mgr", subtitle: "Toggle", icon: "layers", accent: "violet", kind: .toggle, span: DeckSpan(w: 1, h: 1), order: 9, action: .ccAction(module: "stagemanager", action: "toggle"), updatedAt: now),
            DeckWidget(id: "win-space-left", pageId: p, title: "Space ←", subtitle: "⌃←", icon: "arrow-left", accent: "amber", kind: .button, span: DeckSpan(w: 1, h: 1), order: 10, action: .hotkey(chord: "ctrl+left"), updatedAt: now),
            DeckWidget(id: "win-space-right", pageId: p, title: "Space →", subtitle: "⌃→", icon: "arrow-right", accent: "amber", kind: .button, span: DeckSpan(w: 1, h: 1), order: 11, action: .hotkey(chord: "ctrl+right"), updatedAt: now),
            // Row 4 (4 slots)
            DeckWidget(id: "win-mission", pageId: p, title: "Mission", subtitle: "⌃↑", icon: "grid", accent: "emerald", kind: .button, span: DeckSpan(w: 1, h: 1), order: 12, action: .hotkey(chord: "ctrl+up"), updatedAt: now),
            DeckWidget(id: "win-app-switch", pageId: p, title: "App Switch", subtitle: "⌘⇥", icon: "layers", accent: "emerald", kind: .button, span: DeckSpan(w: 1, h: 1), order: 13, action: .hotkey(chord: "cmd+tab"), updatedAt: now),
            DeckWidget(id: "win-spotlight", pageId: p, title: "Spotlight", subtitle: "⌘Space", icon: "search", accent: "cyan", kind: .button, span: DeckSpan(w: 1, h: 1), order: 14, action: .hotkey(chord: "cmd+space"), updatedAt: now),
            DeckWidget(id: "win-hide", pageId: p, title: "Hide App", subtitle: "⌘H", icon: "eye-off", accent: "slate", kind: .button, span: DeckSpan(w: 1, h: 1), order: 15, action: .hotkey(chord: "cmd+h"), updatedAt: now),
            // Row 5 (4 slots)
            DeckWidget(id: "win-split-focus", pageId: p, title: "Split Focus", subtitle: "Workflow", icon: "workflow", accent: "indigo", kind: .button, span: DeckSpan(w: 2, h: 1), order: 16, action: .workflow(workflowId: "split focus"), updatedAt: now),
            DeckWidget(id: "win-close", pageId: p, title: "Close Win", subtitle: "⌘W", icon: "close", accent: "rose", kind: .button, span: DeckSpan(w: 1, h: 1), order: 17, guardMode: .doubleTap, action: .hotkey(chord: "cmd+w"), updatedAt: now),
            DeckWidget(id: "win-quit", pageId: p, title: "Quit App", subtitle: "⌘Q", icon: "power", accent: "rose", kind: .button, span: DeckSpan(w: 1, h: 1), order: 18, guardMode: .doubleTap, action: .hotkey(chord: "cmd+q"), updatedAt: now),
        ]
        return DeckPage(id: p, title: "Windows", icon: "grid", columns: 4, reflow: .dense, widgets: widgets)
    }

    /// Audio, media & calls — 12 widgets, 20/24 slots.
    private static func makeMediaPresetPage(now: Date) -> DeckPage {
        let p = "media"
        let widgets: [DeckWidget] = [
            // Row 1 (4 slots)
            DeckWidget(id: "media-volume", pageId: p, title: "Volume", subtitle: "Output", icon: "volume", accent: "cyan", kind: .slider, span: DeckSpan(w: 3, h: 1), order: 0, action: .ccSlider(module: "volume", min: 0, max: 1, step: 0.02, throttleMs: 55), updatedAt: now),
            DeckWidget(id: "media-mute", pageId: p, title: "Mute", subtitle: "Output", icon: "mute", accent: "rose", kind: .toggle, span: DeckSpan(w: 1, h: 1), order: 1, action: .ccAction(module: "mute", action: "toggle"), updatedAt: now),
            // Row 2 (4 slots)
            DeckWidget(id: "media-brightness", pageId: p, title: "Brightness", subtitle: "Display", icon: "sun", accent: "amber", kind: .slider, span: DeckSpan(w: 3, h: 1), order: 2, action: .ccSlider(module: "brightness", min: 0, max: 1, step: 0.02, throttleMs: 55), updatedAt: now),
            DeckWidget(id: "media-dark-mode", pageId: p, title: "Dark Mode", subtitle: "Toggle", icon: "moon", accent: "indigo", kind: .toggle, span: DeckSpan(w: 1, h: 1), order: 3, action: .ccAction(module: "appearance", action: "toggle"), updatedAt: now),
            // Row 3 (4 slots)
            DeckWidget(id: "media-kbd-light", pageId: p, title: "Kbd Light", subtitle: "Backlight", icon: "sun", accent: "amber", kind: .slider, span: DeckSpan(w: 2, h: 1), order: 4, action: .ccSlider(module: "kbdbrightness", min: 0, max: 1, step: 0.05, throttleMs: 55), updatedAt: now),
            DeckWidget(id: "media-mic-mute", pageId: p, title: "Mic Mute", subtitle: "Input", icon: "mic-off", accent: "rose", kind: .toggle, span: DeckSpan(w: 2, h: 1), order: 5, action: .mediaKey(action: "mic_mute"), updatedAt: now),
            // Row 4 (4 slots)
            DeckWidget(id: "media-prev", pageId: p, title: "Prev", subtitle: "Track", icon: "prev", accent: "slate", kind: .button, span: DeckSpan(w: 1, h: 1), order: 6, action: .mediaKey(action: "previous"), updatedAt: now),
            DeckWidget(id: "media-playpause", pageId: p, title: "Play / Pause", subtitle: "Media", icon: "play", accent: "emerald", kind: .button, span: DeckSpan(w: 2, h: 1), order: 7, action: .mediaKey(action: "playpause"), updatedAt: now),
            DeckWidget(id: "media-next", pageId: p, title: "Next", subtitle: "Track", icon: "next", accent: "slate", kind: .button, span: DeckSpan(w: 1, h: 1), order: 8, action: .mediaKey(action: "next"), updatedAt: now),
            // Row 5 (4 slots)
            DeckWidget(
                id: "media-scrub",
                pageId: p,
                title: "Timeline",
                subtitle: "Scrub",
                icon: "dial",
                accent: "violet",
                kind: .dial,
                span: DeckSpan(w: 2, h: 1),
                order: 9,
                action: .scrub(target: "timeline", stepChordBack: "left", stepChordFwd: "right", sensitivity: 1.0),
                centerAction: .mediaKey(action: "playpause"),
                updatedAt: now
            ),
            DeckWidget(id: "media-focus", pageId: p, title: "Focus", subtitle: "Shortcut", icon: "moon", accent: "indigo", kind: .button, span: DeckSpan(w: 1, h: 1), order: 10, action: .shortcut(name: "Glide Focus"), updatedAt: now),
            DeckWidget(id: "media-lock", pageId: p, title: "Lock Mac", subtitle: "Guard", icon: "lock", accent: "rose", kind: .button, span: DeckSpan(w: 1, h: 1), order: 11, guardMode: .doubleTap, action: .ccAction(module: "lock", action: "lock", confirmRequired: true), updatedAt: now),
        ]
        return DeckPage(id: p, title: "Media", icon: "volume", columns: 4, reflow: .dense, widgets: widgets)
    }
}
