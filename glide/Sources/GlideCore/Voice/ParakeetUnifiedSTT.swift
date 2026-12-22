import AVFoundation
@preconcurrency import CoreML
import FluidAudio
import Foundation

/// Active model backend selected by `ParakeetUnifiedSTT`.
///
/// - `.streaming`: uses `StreamingUnifiedAsrManager` with the chunked-attention
///   streaming encoder (`parakeet_unified_encoder_streaming_70_13_13_int8.mlmodelc`).
/// - `.offlineWindowed`: uses `UnifiedAsrManager` with the cached 15 s full-attention
///   encoder (`parakeet_unified_encoder_int8.mlmodelc`), bounded strictly per segment
///   (`O(1)` memory across arbitrarily long recordings).
public enum ParakeetUnifiedBackend: String, Sendable, Equatable {
    case streaming
    case offlineWindowed = "offline-windowed"
}

/// Result of resolving cached Parakeet Unified model files on disk.
public struct UnifiedModelResolution: Sendable, Equatable {
    public let directory: URL?
    public let backend: ParakeetUnifiedBackend
    public let missingFiles: [String]

    public var isCached: Bool { directory != nil }

    public init(directory: URL?, backend: ParakeetUnifiedBackend, missingFiles: [String]) {
        self.directory = directory
        self.backend = backend
        self.missingFiles = missingFiles
    }
}

/// Per-chunk result emitted by `ParakeetUnifiedSTT.appendPCM16(_:sessionID:)`.
public struct UnifiedStreamUpdate: Sendable, Equatable {
    public let partialText: String
    public let speechActive: Bool
    public let pauseElapsedSec: Double
    public let shouldCommitSegment: Bool
    public let segmentDurationSec: Double
    public let isStaleSession: Bool

    public init(
        partialText: String,
        speechActive: Bool,
        pauseElapsedSec: Double,
        shouldCommitSegment: Bool,
        segmentDurationSec: Double = 0,
        isStaleSession: Bool = false
    ) {
        self.partialText = partialText
        self.speechActive = speechActive
        self.pauseElapsedSec = pauseElapsedSec
        self.shouldCommitSegment = shouldCommitSegment
        self.segmentDurationSec = segmentDurationSec
        self.isStaleSession = isStaleSession
    }
}

/// Pure, bounded state machine deciding when to commit a dictated segment.
///
/// Rules:
/// - Pure silence (never crossed speech threshold): never commits.
/// - Natural pause after speech (`>= pauseThresholdSec`, default 1.0 s): commits.
/// - Continuous nonstop speech (`>= maxSegmentDurationSec`, default 25.0 s): safety soft-cut
///   so audio buffers remain strictly `O(1)` even over multi-hour recordings.
public struct UnifiedSegmentGateState: Sendable, Equatable {
    public let sampleRate: Int
    public let pauseThresholdSec: Double
    public let maxSegmentDurationSec: Double
    public let minSpeechDurationSec: Double

    public private(set) var hasSpeechInSegment: Bool = false
    public private(set) var speechActive: Bool = false
    public private(set) var segmentSamples: Int = 0
    public private(set) var activeSpeechSamples: Int = 0
    public private(set) var trailingSilenceSamples: Int = 0

    public init(
        sampleRate: Int = ParakeetUnifiedSTT.sampleRate,
        pauseThresholdSec: Double = ParakeetUnifiedSTT.defaultPauseCommitSeconds,
        maxSegmentDurationSec: Double = ParakeetUnifiedSTT.defaultMaxSegmentSeconds,
        minSpeechDurationSec: Double = ParakeetUnifiedSTT.defaultMinSpeechSeconds
    ) {
        self.sampleRate = max(1, sampleRate)
        self.pauseThresholdSec = max(0.1, pauseThresholdSec)
        self.maxSegmentDurationSec = max(1.0, maxSegmentDurationSec)
        self.minSpeechDurationSec = max(0.0, minSpeechDurationSec)
    }

    public var pauseElapsedSec: Double {
        guard hasSpeechInSegment else { return 0 }
        return Double(trailingSilenceSamples) / Double(sampleRate)
    }

    public var segmentDurationSec: Double {
        Double(segmentSamples) / Double(sampleRate)
    }

    public struct Decision: Sendable, Equatable {
        public let speechActive: Bool
        public let pauseElapsedSec: Double
        public let segmentDurationSec: Double
        public let shouldCommitSegment: Bool
    }

    @discardableResult
    public mutating func observe(sampleCount: Int, isSpeech: Bool) -> Decision {
        guard sampleCount > 0 else {
            return Decision(
                speechActive: speechActive,
                pauseElapsedSec: pauseElapsedSec,
                segmentDurationSec: segmentDurationSec,
                shouldCommitSegment: false
            )
        }

        speechActive = isSpeech
        if isSpeech {
            hasSpeechInSegment = true
            activeSpeechSamples += sampleCount
            trailingSilenceSamples = 0
            segmentSamples += sampleCount
        } else if hasSpeechInSegment {
            trailingSilenceSamples += sampleCount
            segmentSamples += sampleCount
        } else {
            // Pure silence before speech starts: never advance segment duration toward a soft-cut.
            trailingSilenceSamples = 0
        }

        let hasEnoughSpeech = Double(activeSpeechSamples) / Double(sampleRate) >= minSpeechDurationSec
        let naturalPauseCommit = hasEnoughSpeech && pauseElapsedSec >= pauseThresholdSec
        let safetySoftCut = hasSpeechInSegment && segmentDurationSec >= maxSegmentDurationSec

        return Decision(
            speechActive: speechActive,
            pauseElapsedSec: pauseElapsedSec,
            segmentDurationSec: segmentDurationSec,
            shouldCommitSegment: naturalPauseCommit || safetySoftCut
        )
    }

    public mutating func reset() {
        hasSpeechInSegment = false
        speechActive = false
        segmentSamples = 0
        activeSpeechSamples = 0
        trailingSilenceSamples = 0
    }
}

/// Bounded-memory streaming dictation STT engine backed by FluidAudio Parakeet Unified 0.6B
/// and Silero VAD (with automatic RMS fallback if VAD is unavailable).
///
/// Key properties:
/// - **Zero hard 30 s cap:** `O(1)` memory for arbitrarily long continuous dictation.
/// - **Cache-first loading:** uses already-cached `parakeet-unified-en-0.6b-coreml`
///   (prefers `StreamingUnifiedAsrManager` if the streaming encoder bundle is present;
///   automatically uses `UnifiedAsrManager` with the already-cached 15 s offline encoder
///   without triggering a 565 MB download; falls back to download only if neither is cached).
/// - **Silero VAD pause gating:** loads `silero-vad-unified-256ms-v6.2.1.mlmodelc` directly
///   into `VadManager(config:vadModel:)` and feeds exact 4096-sample (256 ms) windows.
/// - **Idle auto-unload:** releases CoreML models after 3 minutes of inactivity.
public actor ParakeetUnifiedSTT {
    public static let shared = ParakeetUnifiedSTT()

    public static let sampleRate: Int = 16_000
    public static let defaultPauseCommitSeconds: Double = 1.0
    public static let defaultMaxSegmentSeconds: Double = 25.0
    public static let defaultMinSpeechSeconds: Double = 0.08
    public static let defaultPartialIntervalSeconds: Double = 1.0
    public static let defaultPreRollSeconds: Double = 0.5
    public static let defaultMinDecodeSeconds: Double = 0.1
    public static let defaultSilenceRMSThreshold: Float = FluidAudioSTT.silenceRMSThreshold

    public static let defaultUnifiedFolderName = "parakeet-unified-en-0.6b-coreml"
    public static let defaultSileroFolderNames = ["silero-vad", "silero-vad-coreml"]

    private let config: UnifiedConfig
    private let encoderPrecision: UnifiedEncoderPrecision
    private let idleUnloadSeconds: TimeInterval
    private let pauseCommitSeconds: Double
    private let maxSegmentSeconds: Double
    private let partialIntervalSeconds: Double
    private let allowDownloadIfMissing: Bool

    private var streamingManager: StreamingUnifiedAsrManager?
    private var offlineManager: UnifiedAsrManager?
    private var activeBackend: ParakeetUnifiedBackend?
    private var vadManager: VadManager?
    private var vadBackendName: String = "uninitialized"
    private var isLoading = false

    private var lastUsed: Date = .distantPast
    private var unloadTask: Task<Void, Never>?

    // Active session state (strictly one session at a time, O(1) memory).
    private var activeSessionID: UInt64?
    private var gateState: UnifiedSegmentGateState
    private var vadStreamState: VadStreamState = .initial()
    private var vadPendingSamples: [Float] = []
    private var vadWindowsProcessed: Int = 0
    private var lastVadSpeechActive: Bool = false

    // Segment stats tracked in O(1) for silence/hallucination guards across both backends.
    private var segmentTotalSamples: Int = 0
    private var segmentMaxChunkRMS: Float = 0
    private var segmentEnergySumSq: Double = 0

    // Bounded audio buffer used ONLY when running `.offlineWindowed` backend:
    // - While silent before speech: retains at most `preRollSeconds` (0.5 s = 32 KB).
    // - While speaking: bounded strictly by `maxSegmentSeconds` (25 s = 1.6 MB max).
    private var offlineSegmentSamples: [Float] = []
    private var offlinePreRollSamples: [Float] = []
    private var lastPartialDecodeSample: Int = 0
    private var lastPartialText: String = ""

    public init(
        config: UnifiedConfig = UnifiedConfig(),
        encoderPrecision: UnifiedEncoderPrecision = .int8,
        idleUnloadSeconds: TimeInterval = 180,
        pauseCommitSeconds: Double = ParakeetUnifiedSTT.defaultPauseCommitSeconds,
        maxSegmentSeconds: Double = ParakeetUnifiedSTT.defaultMaxSegmentSeconds,
        partialIntervalSeconds: Double = ParakeetUnifiedSTT.defaultPartialIntervalSeconds,
        allowDownloadIfMissing: Bool = true
    ) {
        self.config = config
        self.encoderPrecision = encoderPrecision
        self.idleUnloadSeconds = idleUnloadSeconds
        self.pauseCommitSeconds = pauseCommitSeconds
        self.maxSegmentSeconds = maxSegmentSeconds
        self.partialIntervalSeconds = partialIntervalSeconds
        self.allowDownloadIfMissing = allowDownloadIfMissing
        self.gateState = UnifiedSegmentGateState(
            sampleRate: Self.sampleRate,
            pauseThresholdSec: pauseCommitSeconds,
            maxSegmentDurationSec: maxSegmentSeconds
        )
    }

    // MARK: - Diagnostics

    public var isReady: Bool {
        streamingManager != nil || offlineManager != nil
    }

    public var currentBackend: ParakeetUnifiedBackend? {
        activeBackend
    }

    public var currentVADBackend: String {
        vadBackendName
    }

    // MARK: - Pure Static Helpers (Unit-Testable)

    public static func defaultModelsBaseDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("FluidAudio", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
    }

    public static func defaultUnifiedSearchDirectories() -> [URL] {
        [defaultModelsBaseDirectory().appendingPathComponent(defaultUnifiedFolderName, isDirectory: true)]
    }

    public static func defaultSileroSearchDirectories() -> [URL] {
        let base = defaultModelsBaseDirectory()
        return defaultSileroFolderNames.map { base.appendingPathComponent($0, isDirectory: true) }
    }

    /// Resolves a cached Parakeet Unified directory, preferring the streaming encoder
    /// bundle when present and falling back to the cached 15 s offline encoder bundle.
    public static func resolveModelDirectory(
        searchDirectories: [URL] = defaultUnifiedSearchDirectories(),
        config: UnifiedConfig = UnifiedConfig(),
        encoderPrecision: UnifiedEncoderPrecision = .int8,
        fileManager: FileManager = .default
    ) -> UnifiedModelResolution {
        let family = config.family
        let streamingEncoder = family.streamingEncoderFile(
            precision: encoderPrecision,
            contextSuffix: config.contextSuffix
        )
        let offlineEncoder = family.offlineEncoderFile(precision: encoderPrecision)
        let sharedFiles = [family.decoderFile, family.jointDecisionFile, family.vocab]
        let requiredStreaming = [streamingEncoder] + sharedFiles
        let requiredOffline = [offlineEncoder] + sharedFiles

        // Pass 1: prefer streaming encoder if completely cached.
        for dir in searchDirectories {
            let missing = requiredStreaming.filter { !fileManager.fileExists(atPath: dir.appendingPathComponent($0).path) }
            if missing.isEmpty {
                return UnifiedModelResolution(directory: dir, backend: .streaming, missingFiles: [])
            }
        }

        // Pass 2: accept already-cached offline 15 s encoder (zero download).
        for dir in searchDirectories {
            let missing = requiredOffline.filter { !fileManager.fileExists(atPath: dir.appendingPathComponent($0).path) }
            if missing.isEmpty {
                return UnifiedModelResolution(directory: dir, backend: .offlineWindowed, missingFiles: [])
            }
        }

        // Report missing files from the first existing dir (or expected streaming list if none exist).
        let reportDir = searchDirectories.first { fileManager.fileExists(atPath: $0.path) }
        let missing = reportDir.map { dir in
            requiredStreaming.filter { !fileManager.fileExists(atPath: dir.appendingPathComponent($0).path) }
        } ?? requiredStreaming
        return UnifiedModelResolution(directory: nil, backend: .streaming, missingFiles: missing)
    }

    /// Resolves a cached Silero VAD `.mlmodelc` URL across candidate directories.
    public static func resolveSileroVADModelURL(
        searchDirectories: [URL] = defaultSileroSearchDirectories(),
        fileManager: FileManager = .default
    ) -> URL? {
        for dir in searchDirectories {
            let candidate = dir.appendingPathComponent(ModelNames.VAD.sileroVadFile)
            if fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    /// Converts little-endian mono Int16 PCM bytes to normalized Float32 samples in `[-1.0, 1.0]`.
    /// Truncates a dangling odd byte safely.
    public static func pcm16LEToFloat32(_ data: Data) -> [Float] {
        let sampleCount = data.count / 2
        guard sampleCount > 0 else { return [] }
        var out = [Float](repeating: 0, count: sampleCount)
        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            let scale: Float = 1.0 / 32768.0
            for i in 0..<sampleCount {
                let lo = UInt16(base[i &* 2])
                let hi = UInt16(base[i &* 2 &+ 1])
                let signed = Int16(bitPattern: lo | (hi << 8))
                out[i] = Float(signed) * scale
            }
        }
        return out
    }

    /// Wraps 16 kHz mono Float32 samples into an `AVAudioPCMBuffer`.
    public static func makePCMBuffer(from samples: [Float], sampleRate: Double = Double(ParakeetUnifiedSTT.sampleRate)) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty,
              let format = AVAudioFormat(
                  commonFormat: .pcmFormatFloat32,
                  sampleRate: sampleRate,
                  channels: 1,
                  interleaved: false
              ),
              let buffer = AVAudioPCMBuffer(
                  pcmFormat: format,
                  frameCapacity: AVAudioFrameCount(samples.count)
              ),
              let channel = buffer.floatChannelData?[0]
        else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { src in
            guard let srcBase = src.baseAddress else { return }
            channel.update(from: srcBase, count: samples.count)
        }
        return buffer
    }

    /// True when samples are empty or below the RMS silence threshold.
    public static func isSilent(_ samples: [Float], threshold: Float = defaultSilenceRMSThreshold) -> Bool {
        samples.isEmpty || FluidAudioSTT.rms(of: samples) < threshold
    }

    // MARK: - Model Loading & Idle Lifecycle

    /// Loads cached Parakeet Unified + Silero VAD models (downloading streaming Unified only if nothing is cached).
    public func ensureLoaded(
        unifiedSearchDirectories: [URL] = ParakeetUnifiedSTT.defaultUnifiedSearchDirectories(),
        sileroSearchDirectories: [URL] = ParakeetUnifiedSTT.defaultSileroSearchDirectories()
    ) async throws {
        if isReady {
            touch()
            return
        }
        guard !isLoading else {
            for _ in 0..<160 {
                try? await Task.sleep(for: .milliseconds(250))
                if isReady { return }
                if !isLoading { break }
            }
            if isReady { return }
            throw ASRError.notInitialized
        }

        isLoading = true
        defer { isLoading = false }

        let resolution = Self.resolveModelDirectory(
            searchDirectories: unifiedSearchDirectories,
            config: config,
            encoderPrecision: encoderPrecision
        )

        if let dir = resolution.directory {
            switch resolution.backend {
            case .streaming:
                let mgr = StreamingUnifiedAsrManager(
                    config: config,
                    encoderPrecision: encoderPrecision
                )
                try await mgr.loadModels(from: dir)
                streamingManager = mgr
                offlineManager = nil
                activeBackend = .streaming
            case .offlineWindowed:
                let mgr = UnifiedAsrManager(
                    config: config,
                    encoderPrecision: encoderPrecision
                )
                try await mgr.loadModels(from: dir)
                offlineManager = mgr
                streamingManager = nil
                activeBackend = .offlineWindowed
            }
        } else if allowDownloadIfMissing {
            let mgr = StreamingUnifiedAsrManager(
                config: config,
                encoderPrecision: encoderPrecision
            )
            try await mgr.loadModels()
            streamingManager = mgr
            offlineManager = nil
            activeBackend = .streaming
        } else {
            throw NSError(
                domain: "GlideUnifiedSTT",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Parakeet Unified model missing files: \(resolution.missingFiles.joined(separator: ", "))"]
            )
        }

        await loadVADIfAvailable(searchDirectories: sileroSearchDirectories)
        touch()
    }

    private func loadVADIfAvailable(searchDirectories: [URL]) async {
        guard vadManager == nil else { return }
        if let modelURL = Self.resolveSileroVADModelURL(searchDirectories: searchDirectories) {
            do {
                let mlConfig = MLModelConfiguration()
                mlConfig.computeUnits = .cpuAndNeuralEngine
                let model = try await MLModel.load(contentsOf: modelURL, configuration: mlConfig)
                let vadConfig = VadConfig(defaultThreshold: 0.5, computeUnits: .cpuAndNeuralEngine)
                vadManager = VadManager(config: vadConfig, vadModel: model)
                vadBackendName = "silero-vad"
                return
            } catch {
                vadManager = nil
                vadBackendName = "rms-fallback"
                return
            }
        }
        vadBackendName = "rms-fallback"
    }

    public func unload() async {
        unloadTask?.cancel()
        unloadTask = nil
        if let mgr = streamingManager {
            await mgr.cleanup()
        }
        if let mgr = offlineManager {
            await mgr.cleanup()
        }
        streamingManager = nil
        offlineManager = nil
        activeBackend = nil
        vadManager = nil
        vadBackendName = "uninitialized"
        clearSessionState()
    }

    private func touch() {
        lastUsed = Date()
        unloadTask?.cancel()
        let delay = idleUnloadSeconds
        unloadTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            await self?.unloadIfIdle()
        }
    }

    private func unloadIfIdle() async {
        if Date().timeIntervalSince(lastUsed) >= idleUnloadSeconds - 1 {
            await unload()
        }
    }

    // MARK: - Streaming Session API

    /// Begins (or resets to) a single active streaming dictation session.
    public func beginSession(id: UInt64) async {
        activeSessionID = id
        await resetSegmentBuffers(resetModels: true)
        touch()
    }

    /// Appends a chunk of mono 16 kHz Int16 LE PCM audio to the active session.
    /// Returns a stale update (without mutating state) if `sessionID` does not match.
    public func appendPCM16(_ data: Data, sessionID: UInt64) async throws -> UnifiedStreamUpdate {
        guard activeSessionID == sessionID else {
            return UnifiedStreamUpdate(
                partialText: "",
                speechActive: false,
                pauseElapsedSec: 0,
                shouldCommitSegment: false,
                segmentDurationSec: 0,
                isStaleSession: true
            )
        }

        let samples = Self.pcm16LEToFloat32(data)
        guard !samples.isEmpty else {
            return UnifiedStreamUpdate(
                partialText: lastPartialText,
                speechActive: gateState.speechActive,
                pauseElapsedSec: gateState.pauseElapsedSec,
                shouldCommitSegment: false,
                segmentDurationSec: gateState.segmentDurationSec
            )
        }

        try await ensureLoaded()
        touch()

        let chunkRMS = FluidAudioSTT.rms(of: samples)
        let isSpeech = await detectSpeech(samples: samples, chunkRMS: chunkRMS)
        let decision = gateState.observe(sampleCount: samples.count, isSpeech: isSpeech)

        // Update O(1) segment energy statistics.
        if gateState.hasSpeechInSegment {
            segmentTotalSamples += samples.count
            if chunkRMS > segmentMaxChunkRMS { segmentMaxChunkRMS = chunkRMS }
            var sumSq: Double = 0
            for s in samples where s.isFinite {
                let d = Double(s)
                sumSq += d * d
            }
            segmentEnergySumSq += sumSq
        }

        switch activeBackend {
        case .streaming:
            if let mgr = streamingManager, let buffer = Self.makePCMBuffer(from: samples) {
                try await mgr.appendAudio(buffer)
                try await mgr.processBufferedAudio()
                lastPartialText = await mgr.getPartialTranscript()
            }
        case .offlineWindowed:
            appendOfflineBounded(samples: samples, isSpeech: isSpeech)
            if gateState.hasSpeechInSegment,
               let mgr = offlineManager,
               offlineSegmentSamples.count >= Int(0.4 * Double(Self.sampleRate)),
               (segmentTotalSamples - lastPartialDecodeSample) >= Int(partialIntervalSeconds * Double(Self.sampleRate))
            {
                lastPartialDecodeSample = segmentTotalSamples
                let candidate = try await mgr.transcribe(offlineSegmentSamples)
                lastPartialText = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        case nil:
            break
        }

        return UnifiedStreamUpdate(
            partialText: lastPartialText,
            speechActive: decision.speechActive,
            pauseElapsedSec: decision.pauseElapsedSec,
            shouldCommitSegment: decision.shouldCommitSegment,
            segmentDurationSec: decision.segmentDurationSec
        )
    }

    /// Flushes trailing audio for the current segment, returns trimmed text (empty on silence),
    /// and resets streaming state cleanly for the next segment while preserving `sessionID`.
    public func commitSegment(sessionID: UInt64) async throws -> String {
        guard activeSessionID == sessionID else { return "" }
        let text = try await finalizeCurrentSegment(resetForNextSegment: true)
        touch()
        return text
    }

    /// Flushes remaining audio, resets model state, and clears the active session.
    public func finishSession(sessionID: UInt64) async throws -> String {
        guard activeSessionID == sessionID else { return "" }
        let text = try await finalizeCurrentSegment(resetForNextSegment: false)
        activeSessionID = nil
        touch()
        return text
    }

    /// Cancels the active session immediately without emitting text.
    public func cancelSession(sessionID: UInt64) async {
        guard activeSessionID == sessionID else { return }
        activeSessionID = nil
        await resetSegmentBuffers(resetModels: true)
    }

    // MARK: - Internal Helpers

    private func finalizeCurrentSegment(resetForNextSegment: Bool) async throws -> String {
        let minSamples = Int(Self.defaultMinDecodeSeconds * Double(Self.sampleRate))
        let overallRMS: Float = segmentTotalSamples > 0
            ? Float(sqrt(segmentEnergySumSq / Double(segmentTotalSamples)))
            : 0
        let hasUsableSpeech = gateState.hasSpeechInSegment
            && segmentTotalSamples >= minSamples
            && (overallRMS >= Self.defaultSilenceRMSThreshold || segmentMaxChunkRMS >= Self.defaultSilenceRMSThreshold * 2.0)

        var text = ""
        if hasUsableSpeech {
            switch activeBackend {
            case .streaming:
                if let mgr = streamingManager {
                    text = try await mgr.finish().trimmingCharacters(in: .whitespacesAndNewlines)
                }
            case .offlineWindowed:
                if let mgr = offlineManager, !offlineSegmentSamples.isEmpty {
                    text = try await mgr.transcribe(offlineSegmentSamples)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                }
            case nil:
                break
            }
        }

        await resetSegmentBuffers(resetModels: true)
        if !resetForNextSegment {
            // Ensure VAD stream state is fresh for the next session.
            vadStreamState = .initial()
        }
        return text
    }

    private func resetSegmentBuffers(resetModels: Bool) async {
        gateState.reset()
        vadStreamState = .initial()
        vadPendingSamples.removeAll(keepingCapacity: true)
        vadWindowsProcessed = 0
        lastVadSpeechActive = false

        segmentTotalSamples = 0
        segmentMaxChunkRMS = 0
        segmentEnergySumSq = 0

        offlineSegmentSamples.removeAll(keepingCapacity: false)
        offlinePreRollSamples.removeAll(keepingCapacity: false)
        lastPartialDecodeSample = 0
        lastPartialText = ""

        if resetModels {
            try? await streamingManager?.reset()
            try? await offlineManager?.reset()
        }
    }

    private func clearSessionState() {
        activeSessionID = nil
        gateState.reset()
        vadStreamState = .initial()
        vadPendingSamples.removeAll(keepingCapacity: false)
        vadWindowsProcessed = 0
        lastVadSpeechActive = false
        segmentTotalSamples = 0
        segmentMaxChunkRMS = 0
        segmentEnergySumSq = 0
        offlineSegmentSamples.removeAll(keepingCapacity: false)
        offlinePreRollSamples.removeAll(keepingCapacity: false)
        lastPartialDecodeSample = 0
        lastPartialText = ""
    }

    private func appendOfflineBounded(samples: [Float], isSpeech: Bool) {
        let preRollCap = Int(Self.defaultPreRollSeconds * Double(Self.sampleRate))
        let maxSegCap = Int((maxSegmentSeconds + 2.0) * Double(Self.sampleRate))

        if !gateState.hasSpeechInSegment {
            offlinePreRollSamples.append(contentsOf: samples)
            if offlinePreRollSamples.count > preRollCap {
                offlinePreRollSamples.removeFirst(offlinePreRollSamples.count - preRollCap)
            }
            return
        }

        if offlineSegmentSamples.isEmpty && !offlinePreRollSamples.isEmpty {
            offlineSegmentSamples.append(contentsOf: offlinePreRollSamples)
            offlinePreRollSamples.removeAll(keepingCapacity: true)
        }
        offlineSegmentSamples.append(contentsOf: samples)
        if offlineSegmentSamples.count > maxSegCap {
            // Hard defensive cap so memory stays strictly O(1) even if caller forgets to commit.
            offlineSegmentSamples.removeFirst(offlineSegmentSamples.count - maxSegCap)
        }
    }

    private func detectSpeech(samples: [Float], chunkRMS: Float) async -> Bool {
        let rmsSpeech = chunkRMS >= Self.defaultSilenceRMSThreshold
        guard let vad = vadManager else {
            return rmsSpeech
        }

        vadPendingSamples.append(contentsOf: samples)
        let windowSize = VadManager.chunkSize
        let segConfig = VadSegmentationConfig(
            minSpeechDuration: 0.12,
            minSilenceDuration: 0.25,
            maxSpeechDuration: maxSegmentSeconds,
            speechPadding: 0.08,
            silenceThresholdForSplit: 0.5,
            negativeThreshold: 0.35
        )

        var sawWindow = false
        var anySpeechInBatch = false
        while vadPendingSamples.count >= windowSize {
            let chunk = Array(vadPendingSamples.prefix(windowSize))
            vadPendingSamples.removeFirst(windowSize)
            do {
                let result = try await vad.processStreamingChunk(
                    chunk,
                    state: vadStreamState,
                    config: segConfig
                )
                vadStreamState = result.state
                vadWindowsProcessed += 1
                // Schmitt-trigger hysteresis so Silero's internal minSilenceDuration
                // does not double-count against UnifiedSegmentGateState's 1.0 s pause threshold.
                if result.probability >= 0.5 {
                    lastVadSpeechActive = true
                } else if result.probability < 0.35 {
                    lastVadSpeechActive = false
                }
                sawWindow = true
                if lastVadSpeechActive { anySpeechInBatch = true }
            } catch {
                // Degrade cleanly to RMS if Silero throws on a frame.
                return rmsSpeech
            }
        }

        if sawWindow {
            return anySpeechInBatch || lastVadSpeechActive
        }
        if vadWindowsProcessed == 0 {
            return rmsSpeech
        }
        return lastVadSpeechActive
    }
}
