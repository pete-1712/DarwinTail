import Foundation

/// Configuration parameters for the AIMD (Additive Increase / Multiplicative Decrease)
/// video adaptive bitrate controller.
public struct VideoABRConfig: Sendable, Equatable {
    public var minBitrate: Int
    public var maxBitrate: Int
    public var initialBitrate: Int
    public var decreaseFactor: Double
    public var increaseStep: Int
    public var decreaseCooldownSec: TimeInterval
    public var increaseIntervalSec: TimeInterval
    public var highRTTMs: Double
    public var minChangeDeltaRatio: Double

    public init(
        minBitrate: Int = 400_000,
        maxBitrate: Int = 4_000_000,
        initialBitrate: Int = 1_500_000,
        decreaseFactor: Double = 0.70,
        increaseStep: Int = 150_000,
        decreaseCooldownSec: TimeInterval = 0.75,
        increaseIntervalSec: TimeInterval = 2.0,
        highRTTMs: Double = 120.0,
        minChangeDeltaRatio: Double = 0.05
    ) {
        self.minBitrate = minBitrate
        self.maxBitrate = maxBitrate
        self.initialBitrate = initialBitrate
        self.decreaseFactor = decreaseFactor
        self.increaseStep = increaseStep
        self.decreaseCooldownSec = decreaseCooldownSec
        self.increaseIntervalSec = increaseIntervalSec
        self.highRTTMs = highRTTMs
        self.minChangeDeltaRatio = minChangeDeltaRatio
    }
}

/// Thread-safe snapshot of current ABR state for telemetry reporting.
public struct VideoABRSnapshot: Codable, Sendable, Equatable {
    public var bitrate: Int
    public var rttMs: Double?
    public var droppedFrames: Int
    public var sentFrames: Int

    public init(bitrate: Int, rttMs: Double?, droppedFrames: Int, sentFrames: Int) {
        self.bitrate = bitrate
        self.rttMs = rttMs
        self.droppedFrames = droppedFrames
        self.sentFrames = sentFrames
    }
}

/// Pure, deterministic, thread-safe AIMD adaptive bitrate controller for live VideoToolbox streaming.
/// Performs zero I/O and has no timer side effects; callers inject timestamps (`now`).
public final class VideoABRController: @unchecked Sendable {
    public let config: VideoABRConfig

    private let lock = NSLock()
    private var currentBitrate: Int
    private var lastRTTMs: Double?
    private var droppedFrames = 0
    private var sentFrames = 0
    private var sentFramesSinceLastIncrease = 0
    private var lastDecreaseTime: TimeInterval?
    private var lastIncreaseTime: TimeInterval?
    private var lastCongestionTime: TimeInterval?

    public init(config: VideoABRConfig = VideoABRConfig()) {
        self.config = config
        self.currentBitrate = Self.clamp(config.initialBitrate, config: config)
    }

    public func onFrameSent(now: TimeInterval = CFAbsoluteTimeGetCurrent()) {
        lock.withLock {
            sentFrames += 1
            sentFramesSinceLastIncrease += 1
            if lastIncreaseTime == nil {
                lastIncreaseTime = now
            }
        }
    }

    /// Records a frame drop due to backpressure.
    /// - Returns: New target bitrate if decreased past `minChangeDeltaRatio` outside `decreaseCooldownSec`, else `nil`.
    public func onFrameDropped(now: TimeInterval = CFAbsoluteTimeGetCurrent()) -> Int? {
        lock.withLock {
            droppedFrames += 1
            lastCongestionTime = now
            sentFramesSinceLastIncrease = 0
            return applyDecreaseLocked(now: now)
        }
    }

    /// Incorporates a client-reported RTT measurement in milliseconds.
    /// Negative or non-finite values are ignored.
    /// - Returns: New target bitrate if `rttMs > highRTTMs` triggered a step-down outside cooldown, else `nil`.
    public func onRTTSample(rttMs: Double, now: TimeInterval = CFAbsoluteTimeGetCurrent()) -> Int? {
        guard rttMs.isFinite, rttMs >= 0 else { return nil }
        return lock.withLock {
            lastRTTMs = rttMs
            if rttMs > config.highRTTMs {
                lastCongestionTime = now
                sentFramesSinceLastIncrease = 0
                return applyDecreaseLocked(now: now)
            }
            return nil
        }
    }

    /// Periodic additive-increase check. Ramps up by `increaseStep` (clamped to `maxBitrate`)
    /// only when clean delivery occurred and no drop/high-RTT occurred within `increaseIntervalSec`.
    public func tick(now: TimeInterval = CFAbsoluteTimeGetCurrent()) -> Int? {
        lock.withLock {
            guard sentFramesSinceLastIncrease > 0 else { return nil }
            if let lastCong = lastCongestionTime, (now - lastCong) < config.increaseIntervalSec {
                return nil
            }
            guard let lastInc = lastIncreaseTime else {
                lastIncreaseTime = now
                return nil
            }
            guard (now - lastInc) >= config.increaseIntervalSec else { return nil }

            let candidate = Self.clamp(currentBitrate + config.increaseStep, config: config)
            lastIncreaseTime = now
            sentFramesSinceLastIncrease = 0
            guard candidate != currentBitrate else { return nil }
            currentBitrate = candidate
            return candidate
        }
    }

    public func reset(initialBitrate: Int? = nil) {
        lock.withLock {
            currentBitrate = Self.clamp(initialBitrate ?? config.initialBitrate, config: config)
            lastRTTMs = nil
            droppedFrames = 0
            sentFrames = 0
            sentFramesSinceLastIncrease = 0
            lastDecreaseTime = nil
            lastIncreaseTime = nil
            lastCongestionTime = nil
        }
    }

    public func snapshot() -> VideoABRSnapshot {
        lock.withLock {
            VideoABRSnapshot(
                bitrate: currentBitrate,
                rttMs: lastRTTMs,
                droppedFrames: droppedFrames,
                sentFrames: sentFrames
            )
        }
    }

    private func applyDecreaseLocked(now: TimeInterval) -> Int? {
        if let lastDec = lastDecreaseTime, (now - lastDec) < config.decreaseCooldownSec {
            return nil
        }
        let candidate = Self.clamp(Int((Double(currentBitrate) * config.decreaseFactor).rounded()), config: config)
        guard candidate != currentBitrate else {
            return nil
        }
        let deltaRatio = Double(abs(candidate - currentBitrate)) / Double(max(1, currentBitrate))
        if deltaRatio < config.minChangeDeltaRatio && candidate != config.minBitrate {
            return nil
        }
        currentBitrate = candidate
        lastDecreaseTime = now
        lastIncreaseTime = now
        return candidate
    }

    private static func clamp(_ value: Int, config: VideoABRConfig) -> Int {
        let lo = max(1, min(config.minBitrate, config.maxBitrate))
        let hi = max(lo, max(config.minBitrate, config.maxBitrate))
        return max(lo, min(hi, value))
    }
}
