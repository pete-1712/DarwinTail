import CoreGraphics
import Foundation
import ObjectiveC

/// Preset display geometries for opt-in headless / "fit to phone" virtual displays.
public enum VirtualDisplayPreset: String, Codable, Sendable, CaseIterable {
    case portraitPhone
    case compactLandscape
    case tabletLandscape

    public var width: Int {
        switch self {
        case .portraitPhone: return 720
        case .compactLandscape: return 1280
        case .tabletLandscape: return 1440
        }
    }

    public var height: Int {
        switch self {
        case .portraitPhone: return 1280
        case .compactLandscape: return 720
        case .tabletLandscape: return 960
        }
    }

    public var ppi: Int {
        144
    }

    public var hiDPI: Bool {
        true
    }

    public var displayName: String {
        switch self {
        case .portraitPhone: return "Glide Phone Portrait"
        case .compactLandscape: return "Glide Compact Landscape"
        case .tabletLandscape: return "Glide Tablet Landscape"
        }
    }

    public var sizeInMillimeters: CGSize {
        let mmPerInch = 25.4
        let scale = Double(max(1, ppi))
        return CGSize(
            width: Double(width) / scale * mmPerInch,
            height: Double(height) / scale * mmPerInch
        )
    }

    public var backingPixelsWide: UInt32 {
        UInt32(max(1, width * (hiDPI ? 2 : 1)))
    }

    public var backingPixelsHigh: UInt32 {
        UInt32(max(1, height * (hiDPI ? 2 : 1)))
    }
}

public struct VirtualDisplayStatus: Codable, Sendable, Equatable {
    public var active: Bool
    public var available: Bool
    public var preset: String?
    public var width: Int
    public var height: Int
    public var displayID: UInt32?
    public var error: String?

    public init(
        active: Bool,
        available: Bool,
        preset: String?,
        width: Int,
        height: Int,
        displayID: UInt32?,
        error: String? = nil
    ) {
        self.active = active
        self.available = available
        self.preset = preset
        self.width = width
        self.height = height
        self.displayID = displayID
        self.error = error
    }
}

/// Strictly opt-in dynamic `CGVirtualDisplay` manager.
/// - Zero private headers or compile-time linkage: uses `NSClassFromString` and selector checks (`responds(to:)` + `IMP`).
/// - Never creates a display automatically on launch or during tests.
/// - Always tears down on `RemoteServer.stop()` and after a disconnect grace period when no clients remain.
public final class VirtualDisplayManager: @unchecked Sendable {
    public static let shared = VirtualDisplayManager()

    private static let descriptorClassName = "CGVirtualDisplayDescriptor"
    private static let displayClassName = "CGVirtualDisplay"
    private static let settingsClassName = "CGVirtualDisplaySettings"
    private static let modeClassName = "CGVirtualDisplayMode"

    private let lock = NSLock()
    private let displayQueue = DispatchQueue(label: "dev.glide.remote.virtual-display", qos: .userInitiated)
    private let timerQueue = DispatchQueue(label: "dev.glide.remote.virtual-display-timer", qos: .utility)

    private var display: AnyObject?
    private var activePreset: VirtualDisplayPreset?
    private var activeDisplayID: CGDirectDisplayID?
    private var graceTimer: DispatchWorkItem?
    private var lastError: String?

    public init() {}

    /// Read-only runtime probe verifying that required `CGVirtualDisplay` classes exist.
    /// Creates ZERO displays.
    public static func runtimeAvailable() -> Bool {
        NSClassFromString(descriptorClassName) != nil
            && NSClassFromString(displayClassName) != nil
            && NSClassFromString(settingsClassName) != nil
            && NSClassFromString(modeClassName) != nil
    }

    public func status() -> VirtualDisplayStatus {
        let available = Self.runtimeAvailable()
        return lock.withLock {
            let preset = activePreset
            return VirtualDisplayStatus(
                active: display != nil,
                available: available,
                preset: preset?.rawValue,
                width: preset?.width ?? 0,
                height: preset?.height ?? 0,
                displayID: activeDisplayID,
                error: lastError
            )
        }
    }

    /// Creates and activates a virtual display for the requested preset.
    /// Returns `active: false` with a descriptive `error` if macOS removes/changes the dynamic classes or selectors.
    @discardableResult
    public func enable(preset: VirtualDisplayPreset) -> VirtualDisplayStatus {
        cancelDisconnectTeardown()

        let available = Self.runtimeAvailable()
        guard available else {
            let err = "CGVirtualDisplay runtime classes are unavailable on this macOS version."
            lock.withLock { lastError = err }
            return status()
        }

        // Fast-path: already active with the same preset.
        if let existing = lock.withLock({ (display != nil && activePreset == preset) ? statusLocked(available: available) : nil }) {
            return existing
        }

        // Cleanly tear down any prior virtual display before creating a new one.
        _ = disable()

        let result = Self.createDynamicDisplay(preset: preset, queue: displayQueue)
        switch result {
        case .success(let created):
            lock.withLock {
                display = created.object
                activePreset = preset
                activeDisplayID = created.displayID
                lastError = nil
            }
        case .failure(let err):
            lock.withLock {
                display = nil
                activePreset = nil
                activeDisplayID = nil
                lastError = err.message
            }
        }
        return status()
    }

    /// Immediately releases any active virtual display and cancels any pending grace timer.
    /// Idempotent and non-blocking when no display is active.
    @discardableResult
    public func disable() -> VirtualDisplayStatus {
        let (oldDisplay, oldTimer): (AnyObject?, DispatchWorkItem?) = lock.withLock {
            let d = display
            let t = graceTimer
            display = nil
            activePreset = nil
            activeDisplayID = nil
            graceTimer = nil
            lastError = nil
            return (d, t)
        }
        oldTimer?.cancel()
        if let oldDisplay {
            // Release outside lock so WindowServer teardown callbacks cannot deadlock.
            withExtendedLifetime(oldDisplay) {}
        }
        return status()
    }

    /// Schedules automatic teardown after `graceSeconds` when the last client disconnects.
    public func scheduleDisconnectTeardown(graceSeconds: TimeInterval = 10.0) {
        let delay = max(0.0, graceSeconds)
        let work = DispatchWorkItem { [weak self] in
            self?.disable()
        }
        let previous: DispatchWorkItem? = lock.withLock {
            let old = graceTimer
            graceTimer = work
            return old
        }
        previous?.cancel()
        timerQueue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Cancels any pending disconnect teardown timer (e.g., when a client reconnects within the grace window).
    public func cancelDisconnectTeardown() {
        let previous: DispatchWorkItem? = lock.withLock {
            let old = graceTimer
            graceTimer = nil
            return old
        }
        previous?.cancel()
    }

    private func statusLocked(available: Bool) -> VirtualDisplayStatus {
        let preset = activePreset
        return VirtualDisplayStatus(
            active: display != nil,
            available: available,
            preset: preset?.rawValue,
            width: preset?.width ?? 0,
            height: preset?.height ?? 0,
            displayID: activeDisplayID,
            error: lastError
        )
    }

    // MARK: - Dynamic Objective-C Invocation

    private struct DynamicError: Error {
        let message: String
    }

    private struct CreatedDisplay {
        let object: AnyObject
        let displayID: CGDirectDisplayID
    }

    private typealias AllocIMP = @convention(c) (AnyClass, Selector) -> UnsafeMutableRawPointer?
    private typealias InitIMP = @convention(c) (UnsafeMutableRawPointer, Selector) -> UnsafeMutableRawPointer?
    private typealias InitModeIMP = @convention(c) (UnsafeMutableRawPointer, Selector, UInt32, UInt32, Double) -> UnsafeMutableRawPointer?
    private typealias InitWithObjectIMP = @convention(c) (UnsafeMutableRawPointer, Selector, AnyObject) -> UnsafeMutableRawPointer?
    private typealias SetObjectIMP = @convention(c) (AnyObject, Selector, AnyObject) -> Void
    private typealias SetUInt32IMP = @convention(c) (AnyObject, Selector, UInt32) -> Void
    private typealias SetCGSizeIMP = @convention(c) (AnyObject, Selector, CGSize) -> Void
    private typealias ApplySettingsIMP = @convention(c) (AnyObject, Selector, AnyObject) -> ObjCBool
    private typealias GetUInt32IMP = @convention(c) (AnyObject, Selector) -> UInt32

    private static func allocRaw(_ cls: AnyClass) -> UnsafeMutableRawPointer? {
        let sel = NSSelectorFromString("alloc")
        guard let method = class_getClassMethod(cls, sel) else { return nil }
        let imp = method_getImplementation(method)
        let fn = unsafeBitCast(imp, to: AllocIMP.self)
        return fn(cls, sel)
    }

    private static func allocAndInit(_ cls: AnyClass) -> AnyObject? {
        let initSel = NSSelectorFromString("init")
        guard let initMethod = class_getInstanceMethod(cls, initSel),
              let raw = allocRaw(cls) else { return nil }
        let fn = unsafeBitCast(method_getImplementation(initMethod), to: InitIMP.self)
        guard let inited = fn(raw, initSel) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(inited).takeRetainedValue()
    }

    private static func callSetObject(_ obj: AnyObject, selectorName: String, value: AnyObject) -> Bool {
        let sel = NSSelectorFromString(selectorName)
        guard obj.responds(to: sel), let cls = object_getClass(obj), let method = class_getInstanceMethod(cls, sel) else {
            return false
        }
        let fn = unsafeBitCast(method_getImplementation(method), to: SetObjectIMP.self)
        fn(obj, sel, value)
        return true
    }

    private static func callSetUInt32(_ obj: AnyObject, selectorName: String, value: UInt32) -> Bool {
        let sel = NSSelectorFromString(selectorName)
        guard obj.responds(to: sel), let cls = object_getClass(obj), let method = class_getInstanceMethod(cls, sel) else {
            return false
        }
        let fn = unsafeBitCast(method_getImplementation(method), to: SetUInt32IMP.self)
        fn(obj, sel, value)
        return true
    }

    private static func callSetCGSize(_ obj: AnyObject, selectorName: String, value: CGSize) -> Bool {
        let sel = NSSelectorFromString(selectorName)
        guard obj.responds(to: sel), let cls = object_getClass(obj), let method = class_getInstanceMethod(cls, sel) else {
            return false
        }
        let fn = unsafeBitCast(method_getImplementation(method), to: SetCGSizeIMP.self)
        fn(obj, sel, value)
        return true
    }

    private static func callGetUInt32(_ obj: AnyObject, selectorName: String) -> UInt32? {
        let sel = NSSelectorFromString(selectorName)
        guard obj.responds(to: sel), let cls = object_getClass(obj), let method = class_getInstanceMethod(cls, sel) else {
            return nil
        }
        let fn = unsafeBitCast(method_getImplementation(method), to: GetUInt32IMP.self)
        return fn(obj, sel)
    }

    private static func createDynamicDisplay(preset: VirtualDisplayPreset, queue: DispatchQueue) -> Result<CreatedDisplay, DynamicError> {
        guard let descCls = NSClassFromString(descriptorClassName),
              let dispCls = NSClassFromString(displayClassName),
              let settingsCls = NSClassFromString(settingsClassName),
              let modeCls = NSClassFromString(modeClassName) else {
            return .failure(DynamicError(message: "CGVirtualDisplay classes unavailable."))
        }

        // 1. Descriptor
        guard let descriptor = allocAndInit(descCls) else {
            return .failure(DynamicError(message: "Failed to initialize CGVirtualDisplayDescriptor."))
        }
        let nameOK = callSetObject(descriptor, selectorName: "setName:", value: preset.displayName as NSString)
        let maxWOK = callSetUInt32(descriptor, selectorName: "setMaxPixelsWide:", value: preset.backingPixelsWide)
        let maxHOK = callSetUInt32(descriptor, selectorName: "setMaxPixelsHigh:", value: preset.backingPixelsHigh)
        let sizeOK = callSetCGSize(descriptor, selectorName: "setSizeInMillimeters:", value: preset.sizeInMillimeters)
        let queueOK = callSetObject(descriptor, selectorName: "setQueue:", value: queue)
            || callSetObject(descriptor, selectorName: "setDispatchQueue:", value: queue)
        let vendorOK = callSetUInt32(descriptor, selectorName: "setVendorID:", value: 0x474C)
        let productOK = callSetUInt32(descriptor, selectorName: "setProductID:", value: UInt32(0x1000 + (VirtualDisplayPreset.allCases.firstIndex(of: preset) ?? 0)))
        let serialOK = callSetUInt32(descriptor, selectorName: "setSerialNum:", value: 0x0001)
            || callSetUInt32(descriptor, selectorName: "setSerialNumber:", value: 0x0001)
        guard nameOK && maxWOK && maxHOK && sizeOK && queueOK && vendorOK && productOK && serialOK else {
            return .failure(DynamicError(message: "CGVirtualDisplayDescriptor is missing expected selectors."))
        }

        // 2. Display mode
        let modeSel = NSSelectorFromString("initWithWidth:height:refreshRate:")
        guard let modeMethod = class_getInstanceMethod(modeCls, modeSel),
              let modeRaw = allocRaw(modeCls) else {
            return .failure(DynamicError(message: "CGVirtualDisplayMode initWithWidth:height:refreshRate: unavailable."))
        }
        let modeInit = unsafeBitCast(method_getImplementation(modeMethod), to: InitModeIMP.self)
        guard let modePtr = modeInit(modeRaw, modeSel, UInt32(preset.width), UInt32(preset.height), 60.0) else {
            return .failure(DynamicError(message: "Failed to initialize CGVirtualDisplayMode."))
        }
        let mode = Unmanaged<AnyObject>.fromOpaque(modePtr).takeRetainedValue()

        // 3. Display settings
        guard let settings = allocAndInit(settingsCls) else {
            return .failure(DynamicError(message: "Failed to initialize CGVirtualDisplaySettings."))
        }
        let hiDPIOK = callSetUInt32(settings, selectorName: "setHiDPI:", value: preset.hiDPI ? 1 : 0)
        let modesOK = callSetObject(settings, selectorName: "setModes:", value: [mode] as NSArray)
        guard hiDPIOK && modesOK else {
            return .failure(DynamicError(message: "CGVirtualDisplaySettings is missing expected selectors."))
        }

        // 4. Virtual display
        let dispInitSel = NSSelectorFromString("initWithDescriptor:")
        guard let dispInitMethod = class_getInstanceMethod(dispCls, dispInitSel),
              let dispRaw = allocRaw(dispCls) else {
            return .failure(DynamicError(message: "CGVirtualDisplay initWithDescriptor: unavailable."))
        }
        let dispInit = unsafeBitCast(method_getImplementation(dispInitMethod), to: InitWithObjectIMP.self)
        guard let dispPtr = dispInit(dispRaw, dispInitSel, descriptor) else {
            return .failure(DynamicError(message: "CGVirtualDisplay initWithDescriptor: returned nil."))
        }
        let displayObj = Unmanaged<AnyObject>.fromOpaque(dispPtr).takeRetainedValue()

        // 5. Apply settings
        let applySel = NSSelectorFromString("applySettings:")
        guard displayObj.responds(to: applySel),
              let dispObjCls = object_getClass(displayObj),
              let applyMethod = class_getInstanceMethod(dispObjCls, applySel) else {
            return .failure(DynamicError(message: "CGVirtualDisplay applySettings: selector unavailable."))
        }
        let applyFn = unsafeBitCast(method_getImplementation(applyMethod), to: ApplySettingsIMP.self)
        let applied = applyFn(displayObj, applySel, settings).boolValue
        guard applied else {
            return .failure(DynamicError(message: "CGVirtualDisplay applySettings: returned false."))
        }

        guard let displayID = callGetUInt32(displayObj, selectorName: "displayID"), displayID != 0 else {
            return .failure(DynamicError(message: "CGVirtualDisplay returned invalid displayID."))
        }
        return .success(CreatedDisplay(object: displayObj, displayID: displayID))
    }
}
