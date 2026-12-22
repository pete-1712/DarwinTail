import AppKit
import ApplicationServices
import CoreAudio
import CoreGraphics
import CoreWLAN
import Darwin
import Foundation
import IOBluetooth

/// Objective-C selector shim for dynamic `KeyboardBrightnessClient` probing (zero hard private-API linkage).
@objc private protocol GlideKeyboardBrightnessClientProtocol {
    @objc(brightnessForKeyboard:)
    optional func brightnessForKeyboard(_ keyboardID: UInt64) -> Float
    @objc(setBrightness:forKeyboard:)
    optional func setBrightness(_ brightness: Float, forKeyboard keyboardID: UInt64) -> Bool
}

public struct CCAudioDevice: Codable, Sendable, Equatable {
    public var id: UInt32
    public var name: String
    public var isDefault: Bool
}

public struct CCMenuExtra: Codable, Sendable, Equatable {
    public var id: String
    public var title: String
    public var owner: String
}

public struct CCActionOutcome: Sendable, Equatable {
    public var ok: Bool
    public var message: String
    public var source: String
}

/// Mac-side Control Center bridge implementing the strict fallback ladder:
///   1. Public Apple frameworks (`CoreAudio`, `CoreWLAN`, `IOBluetooth` device list)
///   2. Safe dynamic runtime probes (`DisplayServices`, `KeyboardBrightnessClient`, `SACLockScreenImmediate`)
///   3. `Shortcuts` / AppleScript / `AXUIElement` fallbacks
/// Every module exposes `supported`, `source`, and respects `MacAvailabilityState`.
public final class MacControlCenterBridge: @unchecked Sendable {
    public static let shared = MacControlCenterBridge()

    private let lock = NSLock()
    private var observing = false
    private var changeHandler: (@Sendable () -> Void)?
    private var distTokens: [NSObjectProtocol] = []
    private var defaultAudioListenerInstalled = false
    private var observedOutputDevices: Set<AudioObjectID> = []
    private var shortcutCache: (names: [String], ts: CFAbsoluteTime) = ([], 0)
    private var lastDynamicBrightness: Double?

    private typealias DisplayGetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias DisplaySetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias LockScreenFn = @convention(c) () -> Int32

    private lazy var displayServicesHandle: UnsafeMutableRawPointer? = {
        dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    }()
    private lazy var loginFrameworkHandle: UnsafeMutableRawPointer? = {
        dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY)
    }()
    private lazy var coreBrightnessLoaded: Bool = {
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY) != nil
    }()

    private lazy var displayGetBrightness: DisplayGetFn? = {
        guard let h = displayServicesHandle, let sym = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(sym, to: DisplayGetFn.self)
    }()
    private lazy var displaySetBrightness: DisplaySetFn? = {
        guard let h = displayServicesHandle, let sym = dlsym(h, "DisplayServicesSetBrightness") else { return nil }
        return unsafeBitCast(sym, to: DisplaySetFn.self)
    }()
    private lazy var lockScreenImmediate: LockScreenFn? = {
        guard let h = loginFrameworkHandle, let sym = dlsym(h, "SACLockScreenImmediate") else { return nil }
        return unsafeBitCast(sym, to: LockScreenFn.self)
    }()

    private init() {}

    // MARK: - Observation lifecycle

    public func startObserving(onChange: @escaping @Sendable () -> Void) {
        let shouldInstallAudio = lock.withLock { () -> Bool in
            changeHandler = onChange
            guard !observing else { return false }
            observing = true

            let dnc = DistributedNotificationCenter.default()
            let names: [Notification.Name] = [
                Notification.Name("AppleInterfaceThemeChangedNotification"),
                Notification.Name("com.apple.screenIsLocked"),
                Notification.Name("com.apple.screenIsUnlocked"),
            ]
            for name in names {
                let tok = dnc.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                    self?.notifyChanged()
                }
                distTokens.append(tok)
            }
            if !defaultAudioListenerInstalled {
                defaultAudioListenerInstalled = true
                return true
            }
            return false
        }
        // Always register CoreAudio listeners OUTSIDE `lock` (no NSLock re-entrancy or CoreAudio lock inversion).
        if shouldInstallAudio {
            installAudioListeners()
        } else {
            reattachDeviceVolumeListener()
        }
    }

    public func stopObserving() {
        lock.withLock {
            guard observing else { return }
            observing = false
            changeHandler = nil
            let dnc = DistributedNotificationCenter.default()
            for tok in distTokens { dnc.removeObserver(tok) }
            distTokens.removeAll()
        }
    }

    private func notifyChanged() {
        let cb = lock.withLock { changeHandler }
        cb?()
    }

    private func installAudioListeners() {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            DispatchQueue.global(qos: .utility)
        ) { [weak self] _, _ in
            guard let self else { return }
            self.reattachDeviceVolumeListener()
            self.notifyChanged()
        }
        reattachDeviceVolumeListener()
    }

    private func reattachDeviceVolumeListener() {
        guard let dev = defaultOutputDeviceID() else { return }
        let shouldAttach = lock.withLock { () -> Bool in
            guard observing, !observedOutputDevices.contains(dev) else { return false }
            observedOutputDevices.insert(dev)
            return true
        }
        guard shouldAttach else { return }
        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(dev, &volAddr, DispatchQueue.global(qos: .utility)) { [weak self] _, _ in
            self?.notifyChanged()
        }
        AudioObjectAddPropertyListenerBlock(dev, &muteAddr, DispatchQueue.global(qos: .utility)) { [weak self] _, _ in
            self?.notifyChanged()
        }
    }

    // MARK: - Snapshot

    public func snapshotPayload(
        macState: MacAvailabilityState,
        delegationMode: DelegationMode,
        selfLockoutRisk: Bool
    ) -> [String: Any] {
        let sound = readSoundState()
        let wifi = readWiFiState(selfLockoutRisk: selfLockoutRisk)
        let bt = readBluetoothState()
        let brightness = readBrightnessState(macState: macState)
        let kbd = readKeyboardBrightnessState(macState: macState)
        let appearance = readAppearanceState()
        let media = readMediaState(macState: macState)
        let focus = readFocusState()
        let airdrop = readAirDropState()
        let extras = (macState == .awake || macState == .noScreenRecording) ? readMenuBarExtras() : []

        let modules: [String: Any] = [
            "wifi": wifi,
            "bluetooth": bt,
            "airdrop": airdrop,
            "focus": focus,
            "brightness": brightness,
            "kbdBrightness": kbd,
            "sound": sound,
            "media": media,
            "appearance": appearance,
            "delegationMode": delegationMode.rawValue,
            "menuExtras": extras.map { ["id": $0.id, "title": $0.title, "owner": $0.owner] },
        ]
        return [
            "type": "cc_state",
            "ts": Int64(Date().timeIntervalSince1970 * 1000),
            "macState": macState.rawValue,
            "modules": modules,
        ]
    }

    // MARK: - Action Dispatch

    public func perform(
        module rawModule: String,
        action rawAction: String,
        value: Any?,
        macState: MacAvailabilityState
    ) -> CCActionOutcome {
        let mod = rawModule.lowercased()
        let act = rawAction.lowercased()

        switch mod {
        case "volume":
            if act == "up" {
                return postHIDAuxKey(keyCode: 0) // NX_KEYTYPE_SOUND_UP
            }
            if act == "down" {
                return postHIDAuxKey(keyCode: 1) // NX_KEYTYPE_SOUND_DOWN
            }
            if let v = asDouble(value) {
                let ok = setOutputVolume(max(0, min(1, v)))
                return CCActionOutcome(ok: ok, message: ok ? "Volume set to \(Int((max(0, min(1, v)) * 100).rounded()))%." : "Failed to set volume.", source: "CoreAudio")
            }
            return CCActionOutcome(ok: false, message: "Missing numeric volume value.", source: "CoreAudio")

        case "micmute", "mic_mute":
            if act == "toggle" {
                return toggleInputMicMute()
            }
            let target: Bool
            if let b = value as? Bool {
                target = b
            } else {
                target = (act == "on" || act == "mute")
            }
            return setInputMute(target)

        case "mute":
            let target: Bool
            if act == "toggle" {
                target = !(readOutputMute() ?? false)
            } else if let b = value as? Bool {
                target = b
            } else {
                target = (act == "on" || act == "mute")
            }
            let ok = setOutputMute(target)
            return CCActionOutcome(ok: ok, message: ok ? (target ? "Audio muted." : "Audio unmuted.") : "Failed to update mute.", source: "CoreAudio")

        case "audiodevice":
            if let devID = asUInt32(value) {
                let ok = setDefaultOutputDevice(devID)
                return CCActionOutcome(ok: ok, message: ok ? "Switched audio output device." : "Failed to switch audio output.", source: "CoreAudio")
            }
            return CCActionOutcome(ok: false, message: "Missing audio device ID.", source: "CoreAudio")

        case "wifi":
            return performWiFi(action: act, value: value)

        case "bluetooth":
            return performBluetooth(action: act, value: value)

        case "brightness":
            guard macState != .noDisplay else {
                return CCActionOutcome(ok: false, message: "No physical display attached.", source: "DisplayServices")
            }
            if let v = asDouble(value) {
                return setDisplayBrightness(max(0, min(1, v)))
            }
            if act == "up" {
                return postHIDAuxKey(keyCode: 2) // NX_KEYTYPE_BRIGHTNESS_UP
            }
            if act == "down" {
                return postHIDAuxKey(keyCode: 3) // NX_KEYTYPE_BRIGHTNESS_DOWN
            }
            return CCActionOutcome(ok: false, message: "Invalid brightness action.", source: "DisplayServices")

        case "kbdbrightness":
            guard macState != .noDisplay else {
                return CCActionOutcome(ok: false, message: "No internal keyboard backlight available.", source: "CoreBrightness")
            }
            if let v = asDouble(value) {
                return setKeyboardBrightness(max(0, min(1, v)))
            }
            if act == "up" {
                return postHIDAuxKey(keyCode: 21) // NX_KEYTYPE_ILLUMINATION_UP
            }
            if act == "down" {
                return postHIDAuxKey(keyCode: 22) // NX_KEYTYPE_ILLUMINATION_DOWN
            }
            return CCActionOutcome(ok: false, message: "Invalid keyboard brightness action.", source: "CoreBrightness")

        case "appearance":
            return performDarkMode(action: act, value: value)

        case "stagemanager":
            return performStageManager(action: act, value: value)

        case "focus":
            let name = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if let sc = findShortcut(matching: ["glide focus", "set focus", "toggle focus"]) {
                let res = MacOSBridge.runShortcut(name: sc, input: name.isEmpty ? act : name)
                return CCActionOutcome(ok: res.ok, message: res.message, source: "Shortcuts")
            }
            return CCActionOutcome(ok: false, message: "Install a 'Glide Focus' Shortcut to toggle Focus headlessly.", source: "Shortcuts")

        case "airdrop":
            let mode = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? act
            if let sc = findShortcut(matching: ["glide airdrop", "set airdrop"]) {
                let res = MacOSBridge.runShortcut(name: sc, input: mode)
                return CCActionOutcome(ok: res.ok, message: res.message, source: "Shortcuts")
            }
            return CCActionOutcome(ok: false, message: "Install a 'Glide AirDrop' Shortcut to change AirDrop receiving.", source: "Shortcuts")

        case "media":
            return performMedia(action: act)

        case "lock":
            return performLockScreen()

        case "sleep":
            let res = MacOSBridge.runProcess("/usr/bin/pmset", args: ["sleepnow"], timeout: 5)
            return CCActionOutcome(ok: res.exitCode == 0, message: res.exitCode == 0 ? "Sleeping Mac." : "Sleep failed: \(res.stderr)", source: "pmset")

        case "menuextra":
            guard let id = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty else {
                return CCActionOutcome(ok: false, message: "Missing menu bar extra identifier.", source: "AXMenuBarExtras")
            }
            return pressMenuBarExtra(identifier: id)

        default:
            return CCActionOutcome(ok: false, message: "Unsupported Control Center module '\(rawModule)'.", source: "Glide")
        }
    }

    // MARK: - CoreAudio (100% public)

    public func readSoundState() -> [String: Any] {
        let devID = defaultOutputDeviceID()
        let vol = devID.flatMap { readVolume(deviceID: $0) }
        let muted = devID.flatMap { readMute(deviceID: $0) } ?? false
        let devices = listOutputDevices()
        let activeName = devices.first(where: { $0.isDefault })?.name ?? "Speakers"
        return [
            "supported": devID != nil,
            "volume": vol ?? 0.0,
            "muted": muted,
            "device": activeName,
            "deviceId": devID ?? 0,
            "devices": devices.map { ["id": $0.id, "name": $0.name, "isDefault": $0.isDefault] },
            "source": "CoreAudio",
        ]
    }

    private func defaultOutputDeviceID() -> AudioObjectID? {
        var dev = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev)
        return (status == noErr && dev != kAudioObjectUnknown) ? dev : nil
    }

    private func readVolume(deviceID: AudioObjectID) -> Double? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var vol: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        if AudioObjectHasProperty(deviceID, &addr),
           AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &vol) == noErr {
            return Double(vol)
        }
        // Fallback to stereo channels 1 / 2 when main element is absent (common on built-in speakers).
        var samples: [Float32] = []
        for ch: UInt32 in [1, 2] {
            addr.mElement = ch
            if AudioObjectHasProperty(deviceID, &addr),
               AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &vol) == noErr {
                samples.append(vol)
            }
        }
        if !samples.isEmpty {
            return Double(samples.reduce(0, +) / Float32(samples.count))
        }
        return nil
    }

    private func setOutputVolume(_ level: Double) -> Bool {
        guard let devID = defaultOutputDeviceID() else { return false }
        var val = Float32(max(0, min(1, level)))
        let size = UInt32(MemoryLayout<Float32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var settable: DarwinBoolean = false
        if AudioObjectHasProperty(devID, &addr),
           AudioObjectIsPropertySettable(devID, &addr, &settable) == noErr,
           settable.boolValue {
            return AudioObjectSetPropertyData(devID, &addr, 0, nil, size, &val) == noErr
        }
        var anyOK = false
        for ch: UInt32 in [1, 2] {
            addr.mElement = ch
            settable = false
            if AudioObjectHasProperty(devID, &addr),
               AudioObjectIsPropertySettable(devID, &addr, &settable) == noErr,
               settable.boolValue {
                if AudioObjectSetPropertyData(devID, &addr, 0, nil, size, &val) == noErr {
                    anyOK = true
                }
            }
        }
        return anyOK
    }

    private func readOutputMute() -> Bool? {
        guard let devID = defaultOutputDeviceID() else { return nil }
        return readMute(deviceID: devID)
    }

    private func readMute(deviceID: AudioObjectID) -> Bool? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectHasProperty(deviceID, &addr),
              AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &muted) == noErr else { return nil }
        return muted != 0
    }

    private func setOutputMute(_ muted: Bool) -> Bool {
        guard let devID = defaultOutputDeviceID() else { return false }
        var val: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(devID, &addr),
              AudioObjectIsPropertySettable(devID, &addr, &settable) == noErr,
              settable.boolValue else { return false }
        return AudioObjectSetPropertyData(devID, &addr, 0, nil, size, &val) == noErr
    }

    // MARK: - CoreAudio Input Mic Mute

    private func defaultInputDeviceID() -> AudioObjectID? {
        var dev = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev)
        return (status == noErr && dev != kAudioObjectUnknown) ? dev : nil
    }

    public func readInputMute() -> Bool? {
        guard let devID = defaultInputDeviceID() else { return nil }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var muted: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectHasProperty(devID, &addr),
           AudioObjectGetPropertyData(devID, &addr, 0, nil, &size, &muted) == noErr {
            return muted != 0
        }
        for ch: UInt32 in [1, 2] {
            addr.mElement = ch
            if AudioObjectHasProperty(devID, &addr),
               AudioObjectGetPropertyData(devID, &addr, 0, nil, &size, &muted) == noErr {
                return muted != 0
            }
        }
        return nil
    }

    public func setInputMute(_ muted: Bool) -> CCActionOutcome {
        guard let devID = defaultInputDeviceID() else {
            return CCActionOutcome(ok: false, message: "No default input device found.", source: "CoreAudio")
        }
        var val: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var settable: DarwinBoolean = false
        if AudioObjectHasProperty(devID, &addr),
           AudioObjectIsPropertySettable(devID, &addr, &settable) == noErr,
           settable.boolValue {
            let ok = AudioObjectSetPropertyData(devID, &addr, 0, nil, size, &val) == noErr
            return CCActionOutcome(
                ok: ok,
                message: ok ? (muted ? "Microphone muted." : "Microphone unmuted.") : "Failed to update mic mute.",
                source: "CoreAudio"
            )
        }
        var anyOK = false
        for ch: UInt32 in [1, 2] {
            addr.mElement = ch
            settable = false
            if AudioObjectHasProperty(devID, &addr),
               AudioObjectIsPropertySettable(devID, &addr, &settable) == noErr,
               settable.boolValue {
                if AudioObjectSetPropertyData(devID, &addr, 0, nil, size, &val) == noErr {
                    anyOK = true
                }
            }
        }
        return CCActionOutcome(
            ok: anyOK,
            message: anyOK ? (muted ? "Microphone muted." : "Microphone unmuted.") : "Microphone mute not supported on this input device.",
            source: "CoreAudio"
        )
    }

    public func toggleInputMicMute() -> CCActionOutcome {
        let next = !(readInputMute() ?? false)
        return setInputMute(next)
    }

    private func setDefaultOutputDevice(_ target: AudioObjectID) -> Bool {
        var dev = target
        let size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, size, &dev) == noErr
    }

    private func listOutputDevices() -> [CCAudioDevice] {
        let defaultID = defaultOutputDeviceID()
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else {
            return []
        }

        var result: [CCAudioDevice] = []
        for id in ids {
            // Check output stream count > 0 so microphones are excluded.
            var streamAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streamAddr, 0, nil, &streamSize) == noErr,
                  streamSize > 0 else { continue }
            var nameRef: Unmanaged<CFString>?
            var nameSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            var nameAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceNameCFString,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let status = withUnsafeMutablePointer(to: &nameRef) { ptr in
                AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &nameSize, ptr)
            }
            let name: String
            if status == noErr, let cfName = nameRef?.takeRetainedValue() {
                name = cfName as String
            } else {
                name = "Output \(id)"
            }
            result.append(CCAudioDevice(id: id, name: name, isDefault: id == defaultID))
        }
        return result
    }

    // MARK: - CoreWLAN (100% public; SSID requires Location auth on macOS 14+)

    private func readWiFiState(selfLockoutRisk: Bool) -> [String: Any] {
        guard let iface = CWWiFiClient.shared().interface() else {
            return ["supported": false, "power": false, "source": "CoreWLAN", "selfLockoutRisk": selfLockoutRisk]
        }
        let powered = iface.powerOn()
        let ssid = iface.ssid()
        let rssi = iface.rssiValue()
        return [
            "supported": true,
            "power": powered,
            "ssid": ssid ?? (powered ? "Connected (SSID hidden)" : "Off"),
            "ssidRedacted": powered && ssid == nil,
            "rssi": rssi,
            "source": "CoreWLAN",
            "selfLockoutRisk": selfLockoutRisk,
        ]
    }

    private func performWiFi(action: String, value: Any?) -> CCActionOutcome {
        guard let iface = CWWiFiClient.shared().interface() else {
            return CCActionOutcome(ok: false, message: "No Wi-Fi interface found.", source: "CoreWLAN")
        }
        if action == "scan" {
            do {
                let nets = try iface.scanForNetworks(withName: nil)
                let names = Array(Set(nets.compactMap(\.ssid))).sorted().prefix(20)
                return CCActionOutcome(ok: true, message: names.joined(separator: ", "), source: "CoreWLAN")
            } catch {
                return CCActionOutcome(ok: false, message: "Wi-Fi scan failed: \(error.localizedDescription)", source: "CoreWLAN")
            }
        }
        let target: Bool
        if action == "toggle" {
            target = !iface.powerOn()
        } else if let b = value as? Bool {
            target = b
        } else {
            target = (action == "on" || action == "enable")
        }
        do {
            try iface.setPower(target)
            return CCActionOutcome(ok: true, message: target ? "Wi-Fi turned on." : "Wi-Fi turned off.", source: "CoreWLAN")
        } catch {
            return CCActionOutcome(ok: false, message: "Wi-Fi change failed: \(error.localizedDescription)", source: "CoreWLAN")
        }
    }

    // MARK: - Bluetooth (public IOBluetooth read/device connect + Shortcuts power fallback)

    private func readBluetoothState() -> [String: Any] {
        let controller = IOBluetoothHostController.default()
        let powered = controller?.powerState == kBluetoothHCIPowerStateON
        let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let devices: [[String: Any]] = paired.prefix(12).map { dev in
            [
                "address": dev.addressString ?? "",
                "name": dev.name ?? "Bluetooth Device",
                "connected": dev.isConnected(),
            ]
        }
        let connectedCount = paired.filter { $0.isConnected() }.count
        let canTogglePower = findShortcut(matching: ["glide bluetooth", "set bluetooth", "toggle bluetooth"]) != nil
        return [
            "supported": controller != nil,
            "power": powered,
            "connectedCount": connectedCount,
            "devices": devices,
            "canTogglePower": canTogglePower,
            "source": canTogglePower ? "IOBluetooth+Shortcuts" : "IOBluetooth",
        ]
    }

    private func performBluetooth(action: String, value: Any?) -> CCActionOutcome {
        if (action == "connect" || action == "disconnect"), let addr = value as? String, !addr.isEmpty {
            let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
            guard let dev = paired.first(where: { ($0.addressString ?? "").lowercased() == addr.lowercased() }) else {
                return CCActionOutcome(ok: false, message: "Paired Bluetooth device not found.", source: "IOBluetooth")
            }
            let status = (action == "connect") ? dev.openConnection() : dev.closeConnection()
            return CCActionOutcome(
                ok: status == kIOReturnSuccess,
                message: status == kIOReturnSuccess ? "\(action.capitalized)ed \(dev.name ?? addr)." : "Bluetooth \(action) failed (code \(status)).",
                source: "IOBluetooth"
            )
        }
        if let sc = findShortcut(matching: ["glide bluetooth", "set bluetooth", "toggle bluetooth"]) {
            let input: String
            if let b = value as? Bool { input = b ? "on" : "off" } else { input = action }
            let res = MacOSBridge.runShortcut(name: sc, input: input)
            return CCActionOutcome(ok: res.ok, message: res.message, source: "Shortcuts")
        }
        return CCActionOutcome(ok: false, message: "Install a 'Glide Bluetooth' Shortcut for Bluetooth power toggling.", source: "Shortcuts")
    }

    // MARK: - Display & Keyboard Brightness (safe dynamic probes)

    private func readBrightnessState(macState: MacAvailabilityState) -> [String: Any] {
        guard macState != .noDisplay else {
            return ["supported": false, "value": 0.0, "source": "noDisplay"]
        }
        if let fn = displayGetBrightness {
            var val: Float = 0
            if fn(CGMainDisplayID(), &val) == 0 {
                let d = Double(max(0, min(1, val)))
                lock.withLock { lastDynamicBrightness = d }
                return ["supported": true, "value": d, "source": "DisplayServices"]
            }
        }
        return ["supported": false, "value": lock.withLock { lastDynamicBrightness } ?? 0.5, "source": "HIDKeys"]
    }

    private func setDisplayBrightness(_ value: Double) -> CCActionOutcome {
        if let fn = displaySetBrightness {
            let status = fn(CGMainDisplayID(), Float(value))
            if status == 0 {
                lock.withLock { lastDynamicBrightness = value }
                return CCActionOutcome(ok: true, message: "Brightness set to \(Int((value * 100).rounded()))%.", source: "DisplayServices")
            }
        }
        return CCActionOutcome(ok: false, message: "Direct brightness slider unavailable on this display.", source: "DisplayServices")
    }

    private func readKeyboardBrightnessState(macState: MacAvailabilityState) -> [String: Any] {
        guard macState != .noDisplay else {
            return ["supported": false, "value": 0.0, "source": "noDisplay"]
        }
        guard coreBrightnessLoaded,
              let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else {
            return ["supported": false, "value": 0.0, "source": "unavailable"]
        }
        let client = cls.init()
        if let typed = client as? GlideKeyboardBrightnessClientProtocol,
           let val = typed.brightnessForKeyboard?(1) {
            return ["supported": true, "value": Double(max(0, min(1, val))), "source": "CoreBrightness"]
        }
        return ["supported": false, "value": 0.0, "source": "unavailable"]
    }

    private func setKeyboardBrightness(_ value: Double) -> CCActionOutcome {
        guard coreBrightnessLoaded,
              let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else {
            return CCActionOutcome(ok: false, message: "Keyboard backlight API unavailable.", source: "CoreBrightness")
        }
        let client = cls.init()
        if let typed = client as? GlideKeyboardBrightnessClientProtocol,
           let ok = typed.setBrightness?(Float(value), forKeyboard: 1) {
            return CCActionOutcome(ok: ok, message: ok ? "Keyboard backlight updated." : "Keyboard backlight update failed.", source: "CoreBrightness")
        }
        return CCActionOutcome(ok: false, message: "Keyboard backlight setter unavailable.", source: "CoreBrightness")
    }

    // MARK: - Appearance, Stage Manager, Focus, AirDrop

    private func readAppearanceState() -> [String: Any] {
        let dark = (UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark")
        let stageMgr = (CFPreferencesCopyAppValue("GloballyEnabled" as CFString, "com.apple.WindowManager" as CFString) as? Bool) ?? false
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        return [
            "supported": true,
            "dark": dark,
            "stageManager": stageMgr,
            "lowPower": lowPower,
            "source": "AppleScript+Preferences",
        ]
    }

    private func performDarkMode(action: String, value: Any?) -> CCActionOutcome {
        let script: String
        if let b = value as? Bool {
            script = "tell application \"System Events\" to tell appearance preferences to set dark mode to \(b ? "true" : "false")"
        } else if action == "on" || action == "dark" {
            script = "tell application \"System Events\" to tell appearance preferences to set dark mode to true"
        } else if action == "off" || action == "light" {
            script = "tell application \"System Events\" to tell appearance preferences to set dark mode to false"
        } else {
            script = "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"
        }
        let res = MacOSBridge.runProcess("/usr/bin/osascript", args: ["-e", script], timeout: 5)
        return CCActionOutcome(ok: res.exitCode == 0, message: res.exitCode == 0 ? "Updated appearance." : "Appearance toggle failed: \(res.stderr)", source: "AppleScript")
    }

    private func performStageManager(action: String, value: Any?) -> CCActionOutcome {
        let current = (CFPreferencesCopyAppValue("GloballyEnabled" as CFString, "com.apple.WindowManager" as CFString) as? Bool) ?? false
        let target: Bool
        if let b = value as? Bool { target = b } else if action == "on" { target = true } else if action == "off" { target = false } else { target = !current }
        let res = MacOSBridge.runProcess("/usr/bin/defaults", args: ["write", "com.apple.WindowManager", "GloballyEnabled", "-bool", target ? "true" : "false"], timeout: 5)
        return CCActionOutcome(ok: res.exitCode == 0, message: res.exitCode == 0 ? "Stage Manager \(target ? "enabled" : "disabled")." : "Stage Manager update failed.", source: "defaults")
    }

    private func readFocusState() -> [String: Any] {
        let available = findShortcut(matching: ["glide focus", "set focus", "toggle focus"]) != nil
        return ["supported": available, "active": NSNull(), "source": "Shortcuts"]
    }

    private func readAirDropState() -> [String: Any] {
        let available = findShortcut(matching: ["glide airdrop", "set airdrop"]) != nil
        return ["supported": available, "mode": "unknown", "source": "Shortcuts"]
    }

    // MARK: - Media (AppleScript for running players + HID media keys; avoids restricted MRMediaRemote)

    private func readMediaState(macState: MacAvailabilityState) -> [String: Any] {
        guard macState != .locked else {
            return ["supported": false, "playing": false, "source": "locked"]
        }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
        if running.contains("com.spotify.client") {
            let res = MacOSBridge.runProcess("/usr/bin/osascript", args: ["-e", "tell application \"Spotify\" to if player state is playing then return \"1|\" & name of current track & \"|\" & artist of current track else return \"0|\""], timeout: 2)
            if res.exitCode == 0 {
                let parts = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "|")
                return [
                    "supported": true,
                    "playing": parts.first == "1",
                    "title": parts.count > 1 ? parts[1] : "",
                    "artist": parts.count > 2 ? parts[2] : "",
                    "app": "Spotify",
                    "source": "AppleScript",
                ]
            }
        }
        if running.contains("com.apple.Music") {
            let res = MacOSBridge.runProcess("/usr/bin/osascript", args: ["-e", "tell application \"Music\" to if player state is playing then return \"1|\" & name of current track & \"|\" & artist of current track else return \"0|\""], timeout: 2)
            if res.exitCode == 0 {
                let parts = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "|")
                return [
                    "supported": true,
                    "playing": parts.first == "1",
                    "title": parts.count > 1 ? parts[1] : "",
                    "artist": parts.count > 2 ? parts[2] : "",
                    "app": "Music",
                    "source": "AppleScript",
                ]
            }
        }
        return ["supported": true, "playing": false, "title": "", "artist": "", "app": "", "source": "HIDMediaKeys"]
    }

    private func performMedia(action: String) -> CCActionOutcome {
        switch action {
        case "play", "pause", "toggle", "playpause":
            return postHIDAuxKey(keyCode: 16) // NX_KEYTYPE_PLAY
        case "next":
            return postHIDAuxKey(keyCode: 17) // NX_KEYTYPE_NEXT
        case "prev", "previous":
            return postHIDAuxKey(keyCode: 18) // NX_KEYTYPE_PREVIOUS
        case "fastforward", "fast_forward", "ff":
            return postHIDAuxKey(keyCode: 19) // NX_KEYTYPE_FAST (ev_keymap.h)
        case "rewind", "rw":
            return postHIDAuxKey(keyCode: 20) // NX_KEYTYPE_REWIND (ev_keymap.h)
        case "vol_up", "volume_up":
            return postHIDAuxKey(keyCode: 0) // NX_KEYTYPE_SOUND_UP
        case "vol_down", "volume_down":
            return postHIDAuxKey(keyCode: 1) // NX_KEYTYPE_SOUND_DOWN
        case "mic_mute", "micmute":
            return toggleInputMicMute()
        default:
            return CCActionOutcome(ok: false, message: "Unsupported media action '\(action)'.", source: "HIDMediaKeys")
        }
    }

    private func performLockScreen() -> CCActionOutcome {
        if let fn = lockScreenImmediate {
            let code = fn()
            if code == 0 {
                return CCActionOutcome(ok: true, message: "Mac locked.", source: "SACLockScreenImmediate")
            }
        }
        let res = MacOSBridge.runProcess("/usr/bin/osascript", args: ["-e", "tell application \"System Events\" to keystroke \"q\" using {control down, command down}"], timeout: 4)
        return CCActionOutcome(ok: res.exitCode == 0, message: res.exitCode == 0 ? "Mac locked." : "Lock failed: \(res.stderr)", source: "SystemEvents")
    }

    public func postHIDAuxKey(keyCode: Int32) -> CCActionOutcome {
        func send(down: Bool) -> Bool {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data1 = Int((keyCode << 16) | (down ? 0xA00 : 0xB00))
            guard let ev = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: flags,
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: data1,
                data2: -1
            )?.cgEvent else { return false }
            ev.post(tap: .cghidEventTap)
            return true
        }
        let ok = send(down: true) && send(down: false)
        return CCActionOutcome(ok: ok, message: ok ? "Dispatched media/hardware key." : "Failed to post hardware key event.", source: "HIDMediaKeys")
    }

    // MARK: - Menu Bar Extras (AX)

    private func readMenuBarExtras() -> [CCMenuExtra] {
        guard AXIsProcessTrusted() else { return [] }
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier == "com.apple.controlcenter" || $0.bundleIdentifier == "com.apple.systemuiserver"
        }
        var items: [CCMenuExtra] = []
        for app in apps {
            let owner = app.localizedName ?? app.bundleIdentifier ?? "System"
            let appEl = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(appEl, 0.15)
            guard let extrasBar = AccessibilityReader.copyElement(appEl, attr: "AXExtrasMenuBar" as CFString) else { continue }
            for child in AccessibilityReader.copyChildren(extrasBar).prefix(16) {
                let title = (AccessibilityReader.copyString(child, attr: kAXDescriptionAttribute as CFString)
                    ?? AccessibilityReader.copyString(child, attr: kAXTitleAttribute as CFString) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { continue }
                let id = "\(app.bundleIdentifier ?? "sys"):\(title)"
                items.append(CCMenuExtra(id: id, title: title, owner: owner))
            }
        }
        return items
    }

    private func pressMenuBarExtra(identifier: String) -> CCActionOutcome {
        guard AXIsProcessTrusted() else {
            return CCActionOutcome(ok: false, message: "Accessibility permission required for menu bar extras.", source: "AXMenuBarExtras")
        }
        let parts = identifier.split(separator: ":", maxSplits: 1)
        guard parts.count == 2 else {
            return CCActionOutcome(ok: false, message: "Malformed menu bar extra id.", source: "AXMenuBarExtras")
        }
        let bundleID = String(parts[0])
        let targetTitle = String(parts[1])
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) else {
            return CCActionOutcome(ok: false, message: "Menu bar host app not running.", source: "AXMenuBarExtras")
        }
        let appEl = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appEl, 0.15)
        guard let extrasBar = AccessibilityReader.copyElement(appEl, attr: "AXExtrasMenuBar" as CFString) else {
            return CCActionOutcome(ok: false, message: "No extras menu bar found.", source: "AXMenuBarExtras")
        }
        for child in AccessibilityReader.copyChildren(extrasBar) {
            let title = (AccessibilityReader.copyString(child, attr: kAXDescriptionAttribute as CFString)
                ?? AccessibilityReader.copyString(child, attr: kAXTitleAttribute as CFString) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if title == targetTitle {
                let err = AXUIElementPerformAction(child, kAXPressAction as CFString)
                return CCActionOutcome(ok: err == .success, message: err == .success ? "Pressed '\(title)'." : "AXPress failed (\(err.rawValue)).", source: "AXMenuBarExtras")
            }
        }
        return CCActionOutcome(ok: false, message: "Menu bar item '\(targetTitle)' not found.", source: "AXMenuBarExtras")
    }

    // MARK: - Helpers

    private func findShortcut(matching candidates: [String]) -> String? {
        let now = CFAbsoluteTimeGetCurrent()
        let names = lock.withLock { () -> [String] in
            if now - shortcutCache.ts < 60 && !shortcutCache.names.isEmpty {
                return shortcutCache.names
            }
            return []
        }
        let list: [String]
        if names.isEmpty && lock.withLock({ now - shortcutCache.ts >= 60 }) {
            let fetched = MacOSBridge.listShortcuts()
            lock.withLock { shortcutCache = (fetched, now) }
            list = fetched
        } else {
            list = names
        }
        let lowerMap = Dictionary(uniqueKeysWithValues: list.map { ($0.lowercased(), $0) })
        for c in candidates {
            if let hit = lowerMap[c.lowercased()] { return hit }
        }
        return nil
    }

    private func asDouble(_ value: Any?) -> Double? {
        if let d = value as? Double { return d.isFinite ? d : nil }
        if let i = value as? Int { return Double(i) }
        if let n = value as? NSNumber { return n.doubleValue.isFinite ? n.doubleValue : nil }
        return nil
    }

    private func asUInt32(_ value: Any?) -> UInt32? {
        if let u = value as? UInt32 { return u }
        if let i = value as? Int, i >= 0 { return UInt32(i) }
        if let n = value as? NSNumber, n.intValue >= 0 { return UInt32(n.intValue) }
        return nil
    }
}
