import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

public enum RemoteVideoCodec: UInt8, Sendable {
    case h264 = 1
    case hevc = 2

    public var cmCodecType: CMVideoCodecType {
        switch self {
        case .h264: return kCMVideoCodecType_H264
        case .hevc: return kCMVideoCodecType_HEVC
        }
    }
}

/// Tier-2 mirror encoder: hardware-accelerated H.264/HEVC via Apple Silicon's VideoToolbox media engine.
/// Emits AVCC/HVCC decoder config (`0x03`) and raw length-prefixed access units (`0x04`) for sub-100 ms
/// WebCodecs `VideoDecoder` playback straight onto the Safari PWA `<canvas>`.
/// Only encodes when `encode()` is called on a damaged `SCStream` frame (0 fps / 0 bytes/sec when idle).
public final class VideoToolboxEncoder: @unchecked Sendable {
    public typealias PacketHandler = @Sendable (Data) -> Void

    public static let minKeyframeInterval: CFAbsoluteTime = 0.75
    public static let forceCooldownInterval: CFAbsoluteTime = 0.15

    private let lock = NSLock()
    private var session: VTCompressionSession?
    private var sessionInvalid = false
    private var width: Int32 = 0
    private var height: Int32 = 0
    private var codec: RemoteVideoCodec = .h264
    private var pixelFormat: OSType = kCVPixelFormatType_32BGRA
    private var currentBitrate: Int = 0
    private var lastConfigAtom: Data?
    private var lastConfigPacket: Data?
    private var forceNextKeyFrame = true
    private var deferredKeyframePending = false
    private var lastKeyframeRequestTime: CFAbsoluteTime = 0
    private var lastKeyframeEmitTime: CFAbsoluteTime = 0
    private var startPTS: Double?
    private var onPacket: PacketHandler?

    public init() {}

    deinit {
        invalidate()
    }

    public func setPacketHandler(_ handler: PacketHandler?) {
        lock.withLock { onPacket = handler }
    }

    /// Requests an IDR keyframe with cooldown coalescing to prevent keyframe storms.
    /// - Parameter force: When `true` (client switch, wake, explicit request), allows a keyframe
    ///   as soon as `forceCooldownInterval` (0.15 s) has elapsed since the last emit.
    ///   When `false` (backpressure/congestion drop), strictly enforces `minKeyframeInterval` (0.75 s)
    ///   and defers excess requests into a single pending IDR.
    /// - Returns: `true` if a keyframe flag was newly armed, `false` if coalesced or deferred.
    @discardableResult
    public func requestKeyframe(force: Bool = false) -> Bool {
        let now = CFAbsoluteTimeGetCurrent()
        return lock.withLock {
            let sinceEmit = lastKeyframeEmitTime > 0 ? now - lastKeyframeEmitTime : .infinity
            if force {
                if sinceEmit >= Self.forceCooldownInterval {
                    forceNextKeyFrame = true
                    deferredKeyframePending = false
                    lastKeyframeRequestTime = now
                    return true
                }
                deferredKeyframePending = true
                return false
            }

            if forceNextKeyFrame {
                return false
            }
            let sinceReq = lastKeyframeRequestTime > 0 ? now - lastKeyframeRequestTime : .infinity
            if sinceEmit >= Self.minKeyframeInterval && sinceReq >= Self.minKeyframeInterval {
                forceNextKeyFrame = true
                deferredKeyframePending = false
                lastKeyframeRequestTime = now
                return true
            }
            deferredKeyframePending = true
            return false
        }
    }

    public func cachedConfigPacket() -> Data? {
        lock.withLock { lastConfigPacket }
    }

    public func targetBitrate() -> Int {
        lock.withLock { currentBitrate }
    }

    /// Updates target bitrate live on the active `VTCompressionSession` without recreating it or forcing an IDR.
    /// - Returns: `true` if `VTSessionSetProperty` updated both `AverageBitRate` and `DataRateLimits` cleanly.
    @discardableResult
    public func updateBitrate(_ bitrate: Int) -> Bool {
        let clamped = max(300_000, min(8_000_000, bitrate))
        let targetSession: VTCompressionSession? = lock.withLock {
            guard let s = session, !sessionInvalid else {
                currentBitrate = clamped
                return nil
            }
            if currentBitrate == clamped {
                return nil
            }
            currentBitrate = clamped
            return s
        }
        guard let s = targetSession else { return false }

        let avgStatus = VTSessionSetProperty(
            s,
            key: kVTCompressionPropertyKey_AverageBitRate,
            value: NSNumber(value: clamped)
        )
        let bytesPerSec = Self.dataRateLimitBytesPerSec(for: clamped)
        let limits: [NSNumber] = [NSNumber(value: bytesPerSec), NSNumber(value: 1)]
        let limStatus = VTSessionSetProperty(
            s,
            key: kVTCompressionPropertyKey_DataRateLimits,
            value: limits as CFArray
        )
        return avgStatus == noErr && limStatus == noErr
    }

    private static func dataRateLimitBytesPerSec(for bitrate: Int) -> Int {
        max(56_250, Int(Double(bitrate) * 1.5 / 8.0))
    }

    public func configure(
        width: Int32,
        height: Int32,
        fps: Int32 = 30,
        bitrate: Int = 1_500_000,
        codec: RemoteVideoCodec = .h264,
        pixelFormat: OSType = kCVPixelFormatType_32BGRA
    ) -> Bool {
        let evenW = max(64, width - (width % 2))
        let evenH = max(64, height - (height % 2))

        let alreadySame: Bool = lock.withLock {
            session != nil
                && !sessionInvalid
                && self.width == evenW
                && self.height == evenH
                && self.codec == codec
                && self.pixelFormat == pixelFormat
        }
        if alreadySame { return true }

        invalidate()

        let encoderSpec: [CFString: Any] = [
            kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: true,
        ]
        let srcAttrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: pixelFormat,
        ]

        var newSession: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: evenW,
            height: evenH,
            codecType: codec.cmCodecType,
            encoderSpecification: encoderSpec as CFDictionary,
            imageBufferAttributes: srcAttrs as CFDictionary,
            compressedDataAllocator: nil,
            outputCallback: nil,
            refcon: nil,
            compressionSessionOut: &newSession
        )
        guard status == noErr, let s = newSession else { return false }

        let clampedBitrate = max(300_000, min(8_000_000, bitrate))

        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: NSNumber(value: fps))
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_AverageBitRate, value: NSNumber(value: clampedBitrate))
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: NSNumber(value: max(15, fps * 2)))
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, value: NSNumber(value: 3.0))
        if codec == .h264 {
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_Main_AutoLevel)
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_H264EntropyMode, value: kVTH264EntropyMode_CABAC)
        } else {
            VTSessionSetProperty(s, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_HEVC_Main_AutoLevel)
        }

        // Data rate limit (1.5x average over 1s window) prevents cellular spikes during full-screen scrolling.
        let bytesPerSec = Self.dataRateLimitBytesPerSec(for: clampedBitrate)
        let limits: [NSNumber] = [NSNumber(value: bytesPerSec), NSNumber(value: 1)]
        VTSessionSetProperty(s, key: kVTCompressionPropertyKey_DataRateLimits, value: limits as CFArray)

        VTCompressionSessionPrepareToEncodeFrames(s)

        lock.withLock {
            session = s
            sessionInvalid = false
            self.width = evenW
            self.height = evenH
            self.codec = codec
            self.pixelFormat = pixelFormat
            self.currentBitrate = clampedBitrate
            lastConfigAtom = nil
            lastConfigPacket = nil
            forceNextKeyFrame = true
            deferredKeyframePending = false
            lastKeyframeRequestTime = 0
            lastKeyframeEmitTime = 0
            startPTS = nil
        }
        return true
    }

    public func encode(pixelBuffer: CVPixelBuffer, pts: CMTime, maxWidth: Int32 = 1280, fps: Int32 = 30, bitrate: Int = 1_500_000, codec: RemoteVideoCodec = .h264) {
        let srcW = Int32(CVPixelBufferGetWidth(pixelBuffer))
        let srcH = Int32(CVPixelBufferGetHeight(pixelBuffer))
        guard srcW > 0, srcH > 0 else { return }

        var targetW = min(srcW, max(64, maxWidth))
        var targetH = Int32((Double(srcH) * Double(targetW) / Double(srcW)).rounded())
        targetW -= targetW % 2
        targetH -= targetH % 2

        let rawFormat = CVPixelBufferGetPixelFormatType(pixelBuffer)
        let inputFormat: OSType = rawFormat != 0 ? rawFormat : kCVPixelFormatType_32BGRA

        let effectiveBitrate = lock.withLock { currentBitrate > 0 ? currentBitrate : bitrate }
        for attempt in 0..<2 {
            guard configure(width: targetW, height: targetH, fps: fps, bitrate: effectiveBitrate, codec: codec, pixelFormat: inputFormat) else {
                return
            }

            let now = CFAbsoluteTimeGetCurrent()
            let (activeSession, forceKey): (VTCompressionSession?, Bool) = lock.withLock {
                if !forceNextKeyFrame && deferredKeyframePending {
                    let sinceEmit = lastKeyframeEmitTime > 0 ? now - lastKeyframeEmitTime : .infinity
                    if sinceEmit >= Self.minKeyframeInterval {
                        forceNextKeyFrame = true
                        deferredKeyframePending = false
                    }
                }
                let fk = forceNextKeyFrame
                if fk {
                    forceNextKeyFrame = false
                    deferredKeyframePending = false
                    lastKeyframeRequestTime = now
                }
                return (session, fk)
            }
            guard let activeSession else { return }

            var props: [CFString: Any]? = nil
            if forceKey {
                props = [kVTEncodeFrameOptionKey_ForceKeyFrame: true]
            }

            var flagsOut = VTEncodeInfoFlags()
            let status = VTCompressionSessionEncodeFrame(
                activeSession,
                imageBuffer: pixelBuffer,
                presentationTimeStamp: pts,
                duration: CMTime(value: 1, timescale: fps),
                frameProperties: props as CFDictionary?,
                infoFlagsOut: &flagsOut
            ) { [weak self] cbStatus, _, sampleBuffer in
                guard let self else { return }
                if cbStatus == kVTInvalidSessionErr {
                    self.markSessionInvalid()
                    return
                }
                guard cbStatus == noErr, let sampleBuffer else { return }
                self.handleEncodedSample(sampleBuffer)
            }

            if status == kVTInvalidSessionErr && attempt == 0 {
                invalidate()
                continue
            }
            break
        }
    }

    public func flush() {
        let s = lock.withLock { session }
        if let s {
            VTCompressionSessionCompleteFrames(s, untilPresentationTimeStamp: .invalid)
        }
    }

    public func invalidate() {
        let old = lock.withLock { () -> VTCompressionSession? in
            let s = session
            session = nil
            sessionInvalid = false
            lastConfigAtom = nil
            lastConfigPacket = nil
            forceNextKeyFrame = true
            deferredKeyframePending = false
            lastKeyframeRequestTime = 0
            lastKeyframeEmitTime = 0
            return s
        }
        if let old {
            VTCompressionSessionInvalidate(old)
        }
    }

    private func markSessionInvalid() {
        lock.withLock {
            sessionInvalid = true
        }
    }

    private func handleEncodedSample(_ sampleBuffer: CMSampleBuffer) {
        guard let handler = lock.withLock({ onPacket }) else { return }
        guard let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }

        let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[CFString: Any]]
        let notSync = (attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool) ?? false
        let isKey = !notSync

        if isKey {
            let now = CFAbsoluteTimeGetCurrent()
            lock.withLock {
                lastKeyframeEmitTime = now
            }
        }

        let (curCodec, curW, curH, prevAtom) = lock.withLock { (codec, width, height, lastConfigAtom) }

        if isKey, let desc = CMSampleBufferGetFormatDescription(sampleBuffer),
           let atom = Self.extractConfigAtom(from: desc, codec: curCodec),
           atom != prevAtom || prevAtom == nil,
           let codecStr = Self.buildWebCodecsString(from: atom, codec: curCodec) {
            let codecUTF8 = Data(codecStr.utf8)
            var cfg = Data(capacity: 7 + codecUTF8.count + atom.count)
            cfg.append(RemoteBinaryType.videoConfig.rawValue)
            cfg.append(curCodec.rawValue)
            cfg.appendBE(UInt16(clamping: Int(curW)))
            cfg.appendBE(UInt16(clamping: Int(curH)))
            cfg.append(UInt8(clamping: codecUTF8.count))
            cfg.append(codecUTF8)
            cfg.append(atom)
            lock.withLock {
                lastConfigAtom = atom
                lastConfigPacket = cfg
            }
            handler(cfg)
        }

        var length = 0
        var totalLength = 0
        var dataPtr: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(dataBuffer, atOffset: 0, lengthAtOffsetOut: &length, totalLengthOut: &totalLength, dataPointerOut: &dataPtr) == kCMBlockBufferNoErr,
              totalLength > 0 else { return }

        var payload = Data(count: totalLength)
        let copyStatus = payload.withUnsafeMutableBytes { dst in
            CMBlockBufferCopyDataBytes(dataBuffer, atOffset: 0, dataLength: totalLength, destination: dst.baseAddress!)
        }
        guard copyStatus == kCMBlockBufferNoErr else { return }

        let ptsSec = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        let relMs: UInt32 = lock.withLock {
            if startPTS == nil || !ptsSec.isFinite {
                startPTS = ptsSec.isFinite ? ptsSec : 0
            }
            let diff = max(0, (ptsSec.isFinite ? ptsSec : 0) - (startPTS ?? 0))
            return UInt32(clamping: Int64((diff * 1000.0).rounded()))
        }

        var pkt = Data(capacity: 6 + payload.count)
        pkt.append(RemoteBinaryType.videoChunk.rawValue)
        pkt.append(isKey ? 0x01 : 0x00)
        pkt.appendBE(relMs)
        pkt.append(payload)
        handler(pkt)
    }

    private static func extractConfigAtom(from desc: CMFormatDescription, codec: RemoteVideoCodec) -> Data? {
        guard let exts = CMFormatDescriptionGetExtensions(desc) as? [String: Any],
              let atoms = exts["SampleDescriptionExtensionAtoms"] as? [String: Any] else { return nil }
        let key = codec == .h264 ? "avcC" : "hvcC"
        return atoms[key] as? Data
    }

    /// Parses ISO/IEC 14496-15 `avcC` configuration atom into a W3C WebCodecs H.264 codec string
    /// (e.g. `avc1.4D001F`). Safe for non-zero-based `Data` slices. Returns `nil` when truncated.
    public static func parseAVCCCodecString(from atom: Data) -> String? {
        let base = atom.startIndex
        guard atom.count >= 4 else { return nil }
        return String(format: "avc1.%02X%02X%02X", atom[base + 1], atom[base + 2], atom[base + 3])
    }

    private static func buildWebCodecsString(from atom: Data, codec: RemoteVideoCodec) -> String? {
        if codec == .h264 {
            return parseAVCCCodecString(from: atom)
        }
        if codec == .hevc {
            return parseHVCCCodecString(from: atom)
        }
        return nil
    }

    /// Parses ISO/IEC 14496-15 `hvcC` configuration atom into a W3C WebCodecs HEVC codec string
    /// (e.g. `hvc1.1.6.L93.B0`, `hvc1.2.4.L120.90`). Returns `nil` when truncated or malformed.
    public static func parseHVCCCodecString(from atom: Data) -> String? {
        let base = atom.startIndex
        guard atom.count >= 13 else { return nil }
        let profileByte = atom[base + 1]
        let profileSpace = (profileByte >> 6) & 0x03
        let tierFlag = (profileByte >> 5) & 0x01
        let profileIDC = profileByte & 0x1F

        let spacePrefix: String
        switch profileSpace {
        case 1: spacePrefix = "A"
        case 2: spacePrefix = "B"
        case 3: spacePrefix = "C"
        default: spacePrefix = ""
        }

        // Reverse bits in the 32-bit general_profile_compatibility_flags field per RFC 6381 / ISO BMFF.
        let compatBE = (UInt32(atom[base + 2]) << 24)
            | (UInt32(atom[base + 3]) << 16)
            | (UInt32(atom[base + 4]) << 8)
            | UInt32(atom[base + 5])
        var reversedCompat: UInt32 = 0
        for i in 0..<32 {
            if (compatBE & (1 << i)) != 0 {
                reversedCompat |= (1 << (31 - i))
            }
        }
        let compatHex = String(reversedCompat, radix: 16, uppercase: true)

        let tierChar = tierFlag == 0 ? "L" : "H"
        let levelIDC = atom[base + 12]

        var constraints = [UInt8](atom[(base + 6)..<(base + 12)])
        while let last = constraints.last, last == 0 {
            constraints.removeLast()
        }

        var parts = ["hvc1", "\(spacePrefix)\(profileIDC)", compatHex, "\(tierChar)\(levelIDC)"]
        for b in constraints {
            parts.append(String(format: "%02X", b))
        }
        return parts.joined(separator: ".")
    }
}
