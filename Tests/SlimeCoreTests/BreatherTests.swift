import XCTest
@testable import SlimeCore

final class BreatherTests: XCTestCase {
    private let dt = 1.0 / 120.0

    func testBreathsAreIrregular() {
        var rng = SeededRandom(seed: 42)
        var b = Breather()
        while b.durations.count < 60 {
            _ = b.advance(dt: dt, sleepy: false, using: &rng)
        }
        let ds = b.durations
        XCTAssertGreaterThan(stddev(ds), 0.3)
        for i in 1 ..< ds.count {
            XCTAssertGreaterThan(abs(ds[i] - ds[i - 1]), 0.05, "indices \(i - 1) and \(i)")
        }
    }

    func testBreathIsSmooth() {
        var rng = SeededRandom(seed: 7)
        var b = Breather()
        var prev = b.advance(dt: dt, sleepy: false, using: &rng)
        var t = dt
        while t < 120 {
            let sleepy = t >= 37.3
            let v = b.advance(dt: dt, sleepy: sleepy, using: &rng)
            XCTAssertLessThanOrEqual(abs(v - prev), 0.002, "t=\(t)")
            prev = v
            t += dt
        }
    }

    func testSleepyBreathsAreSlowerAndDeeper() {
        var rngAwake = SeededRandom(seed: 100)
        var rngSleepy = SeededRandom(seed: 100)
        var awake = Breather()
        var sleepyBreather = Breather()
        var awakeMax = 0.0
        var sleepyMax = 0.0
        let steps = Int((60 / dt).rounded())
        for _ in 0 ..< steps {
            let v = awake.advance(dt: dt, sleepy: false, using: &rngAwake)
            awakeMax = max(awakeMax, v)
        }
        for _ in 0 ..< steps {
            let v = sleepyBreather.advance(dt: dt, sleepy: true, using: &rngSleepy)
            sleepyMax = max(sleepyMax, v)
        }
        let awakeMean = awake.durations.reduce(0, +) / Double(awake.durations.count)
        let sleepyMean = sleepyBreather.durations.reduce(0, +) / Double(sleepyBreather.durations.count)
        XCTAssertGreaterThan(sleepyMean, awakeMean + 0.8)
        XCTAssertGreaterThan(sleepyMax, awakeMax + 0.02)
    }
}
