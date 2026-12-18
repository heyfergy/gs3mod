import Testing
@testable import GS3Core

@Suite struct BrewByWeightTests {
    /// Samples with constant flow `rate` g/s starting at `start` seconds, every 0.1 s.
    private func linearSamples(rate: Double, start: Double = 5, until end: Double) -> [ShotSample] {
        stride(from: 0.1, through: end, by: 0.1).map { t in
            ShotSample(time: t, weight: max(0, (t - start) * rate), flow: t > start ? rate : 0, pressure: 9)
        }
    }

    @Test func noPredictionBeforeTenGrams() {
        let bbw = BrewByWeight(targetWeight: 36, dripOffset: 1.5)
        #expect(bbw.predictedStopTime(linearSamples(rate: 2, until: 9)) == nil)   // 8 g so far
    }

    @Test func predictsWhenCutWeightIsReached() throws {
        let bbw = BrewByWeight(targetWeight: 36, dripOffset: 1.5)
        let predicted = try #require(bbw.predictedStopTime(linearSamples(rate: 2, until: 15)))
        // cut = 34.5 g, weight = 2(t − 5) → t = 22.25 s
        #expect(abs(predicted - 22.25) < 0.01)
    }

    @Test func stalledFlowGivesNoPrediction() {
        let bbw = BrewByWeight()
        let samples = (0..<20).map { i in ShotSample(time: 10 + Double(i) * 0.1, weight: 15, flow: 0, pressure: 9) }
        #expect(bbw.predictedStopTime(samples) == nil)
    }

    @Test func decideStopsAtPrediction() {
        let bbw = BrewByWeight(targetWeight: 36, dripOffset: 1.5)
        #expect(bbw.decide(elapsed: 20, samples: linearSamples(rate: 2, until: 20)) == .keepBrewing)
        #expect(bbw.decide(elapsed: 22.3, samples: linearSamples(rate: 2, until: 22.3)) == .stop(.targetWeight))
    }

    @Test func decideHonorsMinAndMaxDuration() {
        let bbw = BrewByWeight(targetWeight: 36, dripOffset: 1.5)
        let heavy = [ShotSample(time: 2, weight: 40, flow: 2, pressure: 9)]
        #expect(bbw.decide(elapsed: 2, samples: heavy) == .keepBrewing)
        #expect(bbw.decide(elapsed: 50, samples: []) == .stop(.timeLimit))
    }

    @Test func learnMovesOffsetByTheMiss() {
        var bbw = BrewByWeight(targetWeight: 36, dripOffset: 1.5)
        let first = bbw.learn(finalWeight: 36.8)
        guard case .adjusted(let from, let to) = first else {
            Issue.record("expected adjusted, got \(first)"); return
        }
        #expect(from == 1.5)
        #expect(abs(to - 2.3) < 1e-9)
        bbw.learn(finalWeight: 35.5)
        #expect(abs(bbw.dripOffset - 1.8) < 1e-9)
    }

    @Test func learnIgnoresBadShots() {
        var bbw = BrewByWeight(targetWeight: 36, dripOffset: 1.5)
        // Cut at 34.5 g, cup ended at 42 g: 7.5 g of "drip" is not believable.
        #expect(bbw.learn(finalWeight: 42) == .ignored(miss: 6))
        #expect(bbw.dripOffset == 1.5)
    }

    @Test func offsetNeverGoesNegative() {
        var bbw = BrewByWeight(targetWeight: 36, dripOffset: 1.5)
        bbw.learn(finalWeight: 33.5)   // stopped at 34.5 g but the cup read 1 g less
        #expect(bbw.dripOffset == 0)
    }
}
