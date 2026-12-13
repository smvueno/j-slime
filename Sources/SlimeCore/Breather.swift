import Foundation

public struct Breather: Sendable {
    public private(set) var durations: [Double] = []

    private var breathLength: Double = 0
    private var breathDepth: Double = 0
    private var breathElapsed: Double = 0
    private var sleepyForBreath: Bool = false
    private var pauseRemaining: Double = 0
    private var needsStart = true

    public init() {}

    public mutating func advance(dt: Double, sleepy: Bool, using rng: inout some RandomNumberGenerator) -> Double {
        var remaining = dt
        var value = 0.0
        while remaining > 0 {
            if needsStart {
                beginBreath(sleepy: sleepy, using: &rng)
                needsStart = false
            }

            if pauseRemaining > 0 {
                let step = min(remaining, pauseRemaining)
                pauseRemaining -= step
                remaining -= step
                value = 0
                if pauseRemaining <= 0 {
                    beginBreath(sleepy: sleepy, using: &rng)
                }
                continue
            }

            let left = breathLength - breathElapsed
            let step = min(remaining, left)
            breathElapsed += step
            remaining -= step
            value = sampleSquash()

            if breathElapsed >= breathLength - 1e-12 {
                appendDuration(breathLength)
                if !sleepyForBreath, Double.random(in: 0 ..< 1, using: &rng) < 0.15 {
                    pauseRemaining = Double.random(in: 0.4 ... 1.2, using: &rng)
                    breathElapsed = 0
                } else {
                    beginBreath(sleepy: sleepy, using: &rng)
                }
            }
        }
        return max(0, value)
    }

    private mutating func beginBreath(sleepy: Bool, using rng: inout some RandomNumberGenerator) {
        sleepyForBreath = sleepy
        if sleepy {
            breathLength = pickLength(in: 3.6 ... 5.6, using: &rng)
            breathDepth = Double.random(in: 0.04 ... 0.07, using: &rng)
        } else {
            breathLength = pickLength(in: 2.6 ... 4.4, using: &rng)
            breathDepth = Double.random(in: 0.015 ... 0.035, using: &rng)
        }
        breathElapsed = 0
    }

    private func pickLength(in range: ClosedRange<Double>, using rng: inout some RandomNumberGenerator) -> Double {
        let previous = durations.last
        while true {
            let length = Double.random(in: range, using: &rng)
            guard let previous else { return length }
            if abs(length - previous) > 0.05 {
                return length
            }
        }
    }

    private func sampleSquash() -> Double {
        guard breathLength > 0 else { return 0 }
        let phi = min(1, breathElapsed / breathLength)
        return breathDepth * (1 - Darwin.cos(2 * Double.pi * phi)) / 2
    }

    private mutating func appendDuration(_ length: Double) {
        durations.append(length)
        if durations.count > 64 {
            durations.removeFirst(durations.count - 64)
        }
    }
}
