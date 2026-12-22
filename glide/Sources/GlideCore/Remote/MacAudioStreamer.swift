import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit

/// Decoupled Mac-to-Android system audio streamer (binary frame type `0x11`).
/// Runs its own lightweight audio-only `SCStream` output handler completely independent of
/// `ScreenStreamCache` so audio continues seamlessly while video is paused (`Control`, `Stats`,
/// `Paused` tabs) or when the display sleeps.
public final class MacAudioStreamer: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    public static let shared = MacAudioStreamer()
    public static let defaultSampleRate: Int = 24_000
    public static let headerBytes: Int = 5 // [0x11, codec, sr_hi, sr_lo, channels]

    private let lock = NSLock()
    private let audioQueue = DispatchQueue(label: "dev.glide.remote.audioout", qos: .userInteractive)
    private var stream: SCStream?
    private var active = false
    private var onPacket: (@Sendable (Data) -> Void)?

    private override init() {
        super.init()
    }

    public var isRunning: Bool {
        lock.withLock { active }
    }

    // MARK: - Pure Framing & Conversion Helpers (unit-testable without audio hardware)

    /// Packs mono Int16 LE PCM into a `0x11` binary frame:
    /// `[0]=0x11, [1]=0x01 (PCM16 LE), [2..3]=sampleRate BE, [4]=channels, [5..]=PCM16 bytes`.
    public static func packPCM16Packet(
        samples: [Int16],
        sampleRate: Int = defaultSampleRate,
        channels: UInt8 = 1
    ) -> Data {
        var out = Data(capacity: headerBytes + samples.count * 2)
        out.append(RemoteBinaryType.macAudioOut.rawValue)
        out.append(0x01) // codec: Int16 LE PCM
        let sr = UInt16(max(8_000, min(48_000, sampleRate)))
        out.append(UInt8((sr >> 8) & 0xFF))
        out.append(UInt8(sr & 0xFF))
        out.append(channels)
        for s in samples {
            var le = s.littleEndian
            Swift.withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
        }
        return out
    }

    /// Converts interleaved or planar Float32 samples into clamped mono Int16 PCM.
    public static func floatToMonoPCM16(
        channels: [[Float]]
    ) -> [Int16] {
        guard let first = channels.first, !first.isEmpty else { return [] }
        let frameCount = first.count
        let chCount = max(1, channels.count)
        let inv = 1.0 / Float(chCount)
        var out = [Int16](repeating: 0, count: frameCount)
        for i in 0..<frameCount {
            var sum: Float = 0
            for c in channels {
                if i < c.count { sum += c[i] }
            }
            let clamped = max(-1.0, min(1.0, sum * inv))
            out[i] = Int16((clamped * Float(Int16.max)).rounded())
        }
        return out
    }

    // MARK: - Stream Lifecycle

    public func start(onPacket: @escaping @Sendable (Data) -> Void) async -> (ok: Bool, error: String?) {
        let alreadyActive = lock.withLock { () -> Bool in
            self.onPacket = onPacket
            return active
        }
        if alreadyActive { return (true, nil) }

        guard CGPreflightScreenCaptureAccess() else {
            return (false, "Screen Recording permission required for system audio capture.")
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard let display = content.displays.first else {
                return (false, "No display available for ScreenCaptureKit audio stream.")
            }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let cfg = SCStreamConfiguration()
            cfg.width = 2
            cfg.height = 2
            cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1) // minimal 1 fps dummy video
            cfg.capturesAudio = true
            cfg.excludesCurrentProcessAudio = true
            cfg.sampleRate = Self.defaultSampleRate
            cfg.channelCount = 1

            let sc = SCStream(filter: filter, configuration: cfg, delegate: self)
            try sc.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
            try await sc.startCapture()
            lock.withLock {
                self.stream = sc
                self.active = true
            }
            return (true, nil)
        } catch {
            return (false, "MacAudioStreamer failed: \(error.localizedDescription)")
        }
    }

    public func stop() {
        let oldStream = lock.withLock { () -> SCStream? in
            let s = stream
            stream = nil
            active = false
            onPacket = nil
            return s
        }
        if let oldStream {
            Task.detached(priority: .utility) {
                try? await oldStream.stopCapture()
            }
        }
    }

    // MARK: - SCStreamOutput

    public func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, CMSampleBufferDataIsReady(sampleBuffer) else { return }
        let cb = lock.withLock { onPacket }
        guard let cb else { return }

        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else { return }
        let asbd = asbdPtr.pointee
        let sampleRate = Int(asbd.mSampleRate.rounded())
        let numFrames = CMSampleBufferGetNumSamples(sampleBuffer)
        guard numFrames > 0 else { return }

        var neededSize = 0
        CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: &neededSize,
            bufferListOut: nil,
            bufferListSize: 0,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: nil
        )
        guard neededSize > 0 else { return }

        let rawABL = UnsafeMutableRawPointer.allocate(byteCount: neededSize, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { rawABL.deallocate() }
        let ablPtr = rawABL.bindMemory(to: AudioBufferList.self, capacity: 1)
        var blockBuffer: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: ablPtr,
            bufferListSize: neededSize,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return }

        let buffers = UnsafeMutableAudioBufferListPointer(ablPtr)
        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0

        let pcm16: [Int16]
        if isFloat {
            var chArrays: [[Float]] = []
            if isNonInterleaved {
                for buf in buffers {
                    guard let dataPtr = buf.mData else { continue }
                    let count = Int(buf.mDataByteSize) / MemoryLayout<Float>.size
                    let fp = dataPtr.assumingMemoryBound(to: Float.self)
                    chArrays.append(Array(UnsafeBufferPointer(start: fp, count: min(count, numFrames))))
                }
            } else if let buf = buffers.first, let dataPtr = buf.mData {
                let chCount = max(1, Int(buf.mNumberChannels))
                let totalFloats = Int(buf.mDataByteSize) / MemoryLayout<Float>.size
                let fp = dataPtr.assumingMemoryBound(to: Float.self)
                var mono = [Float](repeating: 0, count: min(numFrames, totalFloats / chCount))
                for i in 0..<mono.count {
                    var sum: Float = 0
                    for c in 0..<chCount { sum += fp[i * chCount + c] }
                    mono[i] = sum / Float(chCount)
                }
                chArrays.append(mono)
            }
            pcm16 = Self.floatToMonoPCM16(channels: chArrays)
        } else if let buf = buffers.first, let dataPtr = buf.mData {
            let count = Int(buf.mDataByteSize) / MemoryLayout<Int16>.size
            let ip = dataPtr.assumingMemoryBound(to: Int16.self)
            pcm16 = Array(UnsafeBufferPointer(start: ip, count: count))
        } else {
            return
        }

        guard !pcm16.isEmpty else { return }
        let pkt = Self.packPCM16Packet(samples: pcm16, sampleRate: sampleRate, channels: 1)
        cb(pkt)
    }

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        lock.withLock {
            self.stream = nil
            self.active = false
        }
    }
}
