import XCTest
@testable import GS3Core

final class BrewByWeightTests: XCTestCase {
    /// Samples with constant flow `rate` g/s starting at `start` seconds, every 0.1 s.
    private func linearSamples(rate: Double, start: Double = 5, until end: Double) -> [ShotSample] {
        stride(from: 0.1, through: end, by: 0.1).map { t in
            ShotSample(time: t, weight: max(0, (t - start) * rate), flow: t > start ? rate : 0, pressure: 9)
        }
    }

    func testNoPredictionBeforeTenGrams() {
        let bbw = BrewByWeight(targetWeight: 36, dripOffset: 1.5)
        let samples = linearSamples(rate: 2, until: 9)   // 8 g so far
        XCTAssertNil(bbw.predictedStopTime(samples))
    }

    func testPredictsWhenCutWeightIsReached() throws {
        let bbw = BrewByWeight(targetWeight: 36, dripOffset: 1.5)
        let samples = linearSamples(rate: 2, until: 15)  // 20 g
        let predicted = try XCTUnwrap(bbw.predictedStopTime(samples))
        // cut = 34.5 g, weight = 2(t − 5) → t = 22.25 s
        XCTAssertEqual(predicted, 22.25, accuracy: 0.01)
    }

    func testStalledFlowGivesNoPrediction() {
        let bbw = BrewByWeight()
        let samples = (0..<20).map { i in
            ShotSample(time: 10 + Double(i) * 0.1, weight: 15, flow: 0, pressure: 9)
        }
        XCTAssertNil(bbw.predictedStopTime(samples))
    }

    func testDecideStopsAtPrediction() {
        let bbw = BrewByWeight(targetWeight: 36, dripOffset: 1.5)
        let early = linearSamples(rate: 2, until: 20)
        XCTAssertEqual(bbw.decide(elapsed: 20, samples: early), .keepBrewing)
        let late = linearSamples(rate: 2, until: 22.3)
        XCTAssertEqual(bbw.decide(elapsed: 22.3, samples: late), .stop(.targetWeight))
    }

    func testDecideHonorsMinAndMaxDuration() {
        let bbw = BrewByWeight(targetWeight: 36, dripOffset: 1.5)
        let heavy = [ShotSample(time: 2, weight: 40, flow: 2, pressure: 9)]
        XCTAssertEqual(bbw.decide(elapsed: 2, samples: heavy), .keepBrewing)
        XCTAssertEqual(bbw.decide(elapsed: 50, samples: []), .stop(.timeLimit))
    }

    func testLearnMovesOffsetByTheMiss() {
        var bbw = BrewByWeight(targetWeight: 36, dripOffset: 1.5)
        XCTAssertEqual(bbw.learn(finalWeight: 36.8), .adjusted(from: 1.5, to: 2.3))
        XCTAssertEqual(bbw.dripOffset, 2.3, accuracy: 1e-9)
        bbw.learn(finalWeight: 35.5)
        XCTAssertEqual(bbw.dripOffset, 1.8, accuracy: 1e-9)
    }

    func testLearnIgnoresBadShots() {
        var bbw = BrewByWeight(targetWeight: 36, dripOffset: 1.5)
        // Cut at 34.5 g, cup ended at 42 g: 7.5 g of "drip" is not believable.
        XCTAssertEqual(bbw.learn(finalWeight: 42), .ignored(miss: 6))
        XCTAssertEqual(bbw.dripOffset, 1.5)
    }

    func testOffsetNeverGoesNegative() {
        var bbw = BrewByWeight(targetWeight: 36, dripOffset: 1.5)
        bbw.learn(finalWeight: 33.5)   // stopped at 34.5 g but the cup read 1 g less
        XCTAssertEqual(bbw.dripOffset, 0)
    }
}
