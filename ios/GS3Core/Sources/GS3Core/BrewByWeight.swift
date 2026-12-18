import Foundation

/// Brew-by-weight with learned drip compensation.
///
/// Ported from the shotStopper firmware by Tate Mazer (MIT),
/// examples/shotStopper/shotStopper.ino in tatemazer/AcaiaArduinoBLE:
///
/// 1. Fit a line to the last `window` (time, weight) samples and predict when the cup
///    reaches `target − dripOffset`. Stop the shot at that time.
/// 2. `dripDelay` seconds after the stop, read the settled weight and move the offset by
///    the miss. A miss larger than `maxOffset` is treated as a bad shot and ignored.
public struct BrewByWeight: Codable, Equatable, Sendable {
    public var targetWeight: Double
    public var dripOffset: Double

    public var window = 10
    public var minPredictWeight = 10.0
    public var minShotDuration = 3.0
    public var maxShotDuration = 50.0
    public var dripDelay = 3.0
    public var maxOffset = 5.0
    public static let defaultOffset = 1.5

    public init(targetWeight: Double = 36, dripOffset: Double = BrewByWeight.defaultOffset) {
        self.targetWeight = targetWeight
        self.dripOffset = dripOffset
    }

    /// The weight at which the pump should stop.
    public var cutWeight: Double { targetWeight - dripOffset }

    /// Predicted shot time at which the cup reaches `cutWeight`, or nil when there isn't
    /// enough data yet or flow has stalled (slope ≤ 0).
    public func predictedStopTime(_ samples: [ShotSample]) -> Double? {
        guard samples.count >= window, let last = samples.last, last.weight >= minPredictWeight else {
            return nil
        }
        let recent = samples.suffix(window)
        let n = Double(recent.count)
        var sumX = 0.0, sumY = 0.0, sumXY = 0.0, sumXX = 0.0
        for s in recent {
            sumX += s.time
            sumY += s.weight
            sumXY += s.time * s.weight
            sumXX += s.time * s.time
        }
        let denominator = n * sumXX - sumX * sumX
        guard denominator != 0 else { return nil }
        let slope = (n * sumXY - sumX * sumY) / denominator
        guard slope > 0 else { return nil }
        let intercept = sumY / n - slope * sumX / n
        return (cutWeight - intercept) / slope
    }

    public enum Decision: Equatable, Sendable {
        case keepBrewing
        case stop(StopReason)
    }

    /// Whether to stop the pump now.
    public func decide(elapsed: Double, samples: [ShotSample]) -> Decision {
        if elapsed >= maxShotDuration { return .stop(.timeLimit) }
        guard elapsed > minShotDuration else { return .keepBrewing }
        if let weight = samples.last?.weight, weight >= cutWeight { return .stop(.targetWeight) }
        if let predicted = predictedStopTime(samples), elapsed >= predicted { return .stop(.targetWeight) }
        return .keepBrewing
    }

    public enum LearnOutcome: Equatable, Sendable {
        case adjusted(from: Double, to: Double)
        case ignored(miss: Double)
    }

    /// Update the drip offset from the settled final weight of a shot that brew-by-weight stopped.
    @discardableResult
    public mutating func learn(finalWeight: Double) -> LearnOutcome {
        let miss = finalWeight - cutWeight - dripOffset   // = finalWeight − target
        let dripSeen = finalWeight - cutWeight
        if abs(dripSeen) > maxOffset {
            return .ignored(miss: miss)
        }
        let old = dripOffset
        dripOffset = min(max(dripOffset + miss, 0), maxOffset)
        return .adjusted(from: old, to: dripOffset)
    }
}
