import XCTest
@testable import SlimeCore

final class BeatMeterTests: XCTestCase {
    func testShortBlipDoesNotCountAsMusic() {
        var meter = BeatMeter()
        var t = 0.0
        while t < 0.2 {
            meter.push(time: t, level: 0.4)
            t += 0.02
        }
        while t < 2.0 {
            meter.push(time: t, level: 0)
            t += 0.02
        }
        XCTAssertFalse(meter.hearing)
        XCTAssertEqual(meter.beat, 0.50, accuracy: 0.001)
    }

    func testQuietDoesNotCountAsMusic() {
        var meter = BeatMeter()
        var t = 0.0
        while t < 2.0 {
            meter.push(time: t, level: 0.001)
            t += 0.02
        }
        XCTAssertFalse(meter.hearing)
    }

    func testRegularHalfSecondPeaksBecomeHearing() {
        var meter = BeatMeter()
        _ = feedPeaks(&meter, every: 0.50, until: 1.4)
        XCTAssertTrue(meter.hearing)
        XCTAssertEqual(meter.beat, 0.50, accuracy: 0.05)
    }

    func testFasterPeaksReportAShorterBeat() {
        var meter = BeatMeter()
        _ = feedPeaks(&meter, every: 0.40, until: 1.5)
        XCTAssertTrue(meter.hearing)
        XCTAssertEqual(meter.beat, 0.40, accuracy: 0.05)
        XCTAssertLessThan(meter.beat, 0.47)
    }

    func testSilenceClearsHearing() {
        var meter = BeatMeter()
        let lastLoud = feedPeaks(&meter, every: 0.50, until: 1.4)
        XCTAssertTrue(meter.hearing)
        meter.push(time: lastLoud + 1.4, level: 0)
        XCTAssertTrue(meter.hearing)
        meter.push(time: lastLoud + 1.5, level: 0)
        XCTAssertFalse(meter.hearing)
        XCTAssertEqual(meter.beat, 0.50, accuracy: 0.05)
    }

    /// Kicks with hats between. While the song plays the last kick is never
    /// more than a beat old. When it stops, the missing kick shows within a
    /// beat and a bit, long before `hearing` lets go.
    func testAMissedKickShowsAtOnceWhenTheMusicStops() {
        var meter = BeatMeter()
        var t = 0.0
        var lastKick = 0.0
        var longest = 0.0
        var step = 0
        while t < 6 {
            // 5 ms steps: a kick every 112, a hat halfway between.
            let kick = step % 112 == 0
            let hat = step % 112 == 56
            meter.addFlux(time: t, value: kick ? 0.4 : (hat ? 0.15 : 0))
            meter.push(time: t, level: kick ? 0.4 : (hat ? 0.1 : 0.02))
            if kick { lastKick = t }
            if t > 3 { longest = max(longest, meter.sinceKick) }
            step += 1
            t = Double(step) * 0.005
        }
        XCTAssertTrue(meter.hearing)
        XCTAssertLessThan(longest, 0.6, "a playing song looked kickless for \(longest) s")
        // Silence: hats stop too.
        while t < lastKick + 0.56 * 1.4 {
            meter.addFlux(time: t, value: 0)
            meter.push(time: t, level: 0)
            t += 0.005
        }
        XCTAssertTrue(meter.hearing, "hearing should still hold on")
        XCTAssertGreaterThan(meter.sinceKick, 0.56 * 1.3, "the missed kick did not show")
    }

    func testLoudPeaksCountAsAHardKick() {
        var meter = BeatMeter()
        _ = feedPeaks(&meter, every: 0.47, until: 2.0, level: 0.40)
        XCTAssertTrue(meter.hearing)
        XCTAssertGreaterThanOrEqual(meter.drive, 0.40)
    }

    func testAShortFastFlurryDoesNotSprint() {
        var meter = BeatMeter()
        _ = feedPeaks(&meter, every: 0.34, until: 0.7)
        XCTAssertGreaterThan(meter.beat, 0.45)
    }

    func testStrumDoesNotReplaceTheSlowBeat() {
        var meter = BeatMeter()
        var t = 0.0
        while t < 5 {
            let onBar = t.truncatingRemainder(dividingBy: 0.76) < 0.02
            let onStrum = t.truncatingRemainder(dividingBy: 0.38) < 0.012
            let level = onBar ? 0.45 : (onStrum ? 0.16 : 0.01)
            meter.push(time: t, level: level)
            t += 0.02
        }
        XCTAssertGreaterThan(meter.beat, 0.60)
        XCTAssertLessThan(meter.beat, 0.95)
    }

    func testFastPulseBeatsTheHalfTimeGrid() {
        var meter = BeatMeter()
        var t = 0.0
        while t < 5 {
            let onKick = t.truncatingRemainder(dividingBy: 0.34) < 0.01
            meter.addFlux(time: t, value: onKick ? 1 : 0)
            t += 0.005
        }
        XCTAssertLessThan(meter.beat, 0.42)
        XCTAssertGreaterThan(meter.beat, 0.28)
    }

    func testQuietPeaksStayAThinHit() {
        var meter = BeatMeter()
        _ = feedPeaks(&meter, every: 0.47, until: 2.0, level: 0.10)
        XCTAssertTrue(meter.hearing)
        XCTAssertLessThan(meter.drive, 0.40)
    }

    /// A ballad's guitar is almost even. The downbeat is only a little stronger.
    /// He should nod at the slow pulse, not pump to the strums.
    func testEvenStrumsFollowTheSlowNod() {
        var meter = BeatMeter()
        var t = 0.0
        while t < 6 {
            let bar = t.truncatingRemainder(dividingBy: 0.79)
            let strum = t.truncatingRemainder(dividingBy: 0.395)
            let level: Double
            if bar < 0.028 {
                level = 0.26
            } else if strum < 0.018 {
                level = 0.24
            } else {
                level = 0.02
            }
            meter.push(time: t, level: level)
            t += 0.01
        }
        XCTAssertGreaterThan(meter.beat, 0.62, "heard \(meter.beat), the strums")
        XCTAssertLessThan(meter.beat, 0.95)
    }

    /// Even guitar on top, bass notes on the slow pulse. The nod follows the bass.
    func testBassNotesOutvoteEvenStrums() {
        var meter = BeatMeter()
        var t = 0.0
        while t < 6 {
            let strum = t.truncatingRemainder(dividingBy: 0.395) < 0.012
            let bass = t.truncatingRemainder(dividingBy: 0.79) < 0.02
            meter.push(time: t, level: strum ? 0.24 : 0.02)
            meter.addLowFlux(time: t, value: bass ? 1 : 0)
            t += 0.01
        }
        XCTAssertGreaterThan(meter.beat, 0.62, "heard \(meter.beat), the strums")
        XCTAssertLessThan(meter.beat, 0.95)
    }

    /// A quiet verse, then a fuller chorus at the same speed. The chorus weighs more.
    func testAFullerChorusWeighsMoreThanTheVerse() {
        var meter = BeatMeter()
        var t = 0.0
        while t < 4 {
            let loud = t.truncatingRemainder(dividingBy: 0.50) < 0.06
            meter.push(time: t, level: loud ? 0.12 : 0.02)
            t += 0.02
        }
        let verse = meter.weight
        while t < 7 {
            let loud = t.truncatingRemainder(dividingBy: 0.50) < 0.06
            meter.push(time: t, level: loud ? 0.42 : 0.08)
            t += 0.02
        }
        XCTAssertGreaterThan(meter.weight, verse + 0.12, "verse \(verse) chorus \(meter.weight)")
    }

    /// Hats every 0.30 s, kicks every 0.60 s. He nods with the kick.
    func testHatGridDoesNotStealTheKick() {
        var meter = BeatMeter()
        var t = 0.0
        while t < 8 {
            let hat = t.truncatingRemainder(dividingBy: 0.30) < 0.008
            let kick = t.truncatingRemainder(dividingBy: 0.60) < 0.016
            meter.addFlux(time: t, value: hat ? 0.55 : 0)
            meter.addLowFlux(time: t, value: kick ? 1 : 0)
            meter.push(time: t, level: kick ? 0.42 : (hat ? 0.10 : 0.02))
            t += 0.005
        }
        XCTAssertGreaterThan(meter.beat, 0.50, "followed the hats at \(meter.beat)")
        XCTAssertLessThan(meter.beat, 0.75, "lost the kick at \(meter.beat)")
    }

    /// A song that has settled does not jump to half time or double time
    /// because one window preferred the other octave.
    func testASteadySongDoesNotFlipOctave() {
        var meter = BeatMeter()
        var t = 0.0
        while t < 4 {
            let kick = t.truncatingRemainder(dividingBy: 0.48) < 0.012
            meter.addFlux(time: t, value: kick ? 1 : 0)
            meter.push(time: t, level: kick ? 0.36 : 0.02)
            t += 0.005
        }
        let locked = meter.beat
        XCTAssertEqual(locked, 0.48, accuracy: 0.06)
        while t < 7.5 {
            let kick = t.truncatingRemainder(dividingBy: 0.48) < 0.012
            let hat = t.truncatingRemainder(dividingBy: 0.24) < 0.006
            meter.addFlux(time: t, value: hat ? 0.85 : (kick ? 0.35 : 0))
            meter.push(time: t, level: kick ? 0.36 : 0.02)
            t += 0.005
        }
        XCTAssertEqual(meter.beat, locked, accuracy: 0.08, "flipped to \(meter.beat)")
    }

    /// A kick near 131, and a stronger slower grouping. He nods with the kick.
    func testADanceKickBeatsASlowerGrouping() {
        var meter = BeatMeter()
        var t = 0.0
        while t < 8 {
            let kick = t.truncatingRemainder(dividingBy: 0.458) < 0.01
            let group = t.truncatingRemainder(dividingBy: 0.687) < 0.01
            let value = kick ? 1.0 : (group ? 0.85 : 0)
            meter.addFlux(time: t, value: value)
            meter.push(time: t, level: kick ? 0.35 : 0.03)
            t += 0.005
        }
        XCTAssertEqual(meter.beat, 0.458, accuracy: 0.05, "heard \(meter.beat)")
        let locked = meter.beat
        while t < 12 {
            let kick = t.truncatingRemainder(dividingBy: 0.458) < 0.01
            let group = t.truncatingRemainder(dividingBy: 0.687) < 0.01
            meter.addFlux(time: t, value: group ? 1.2 : (kick ? 0.55 : 0))
            meter.push(time: t, level: kick ? 0.35 : 0.03)
            t += 0.005
        }
        XCTAssertEqual(meter.beat, locked, accuracy: 0.06, "the slow grouping stole it, \(meter.beat)")
    }

    func testMessyPulseKeepsTheLastStableBeat() {
        var meter = BeatMeter()
        feedBumps(&meter, at: [0.0, 0.30, 0.85, 1.10, 1.70])
        XCTAssertTrue(meter.hearing)
        XCTAssertEqual(meter.beat, 0.50, accuracy: 0.001)

        var steady = BeatMeter()
        _ = feedPeaks(&steady, every: 0.40, until: 1.5)
        XCTAssertEqual(steady.beat, 0.40, accuracy: 0.05)
        feedBumps(&steady, at: [2.2, 2.55, 3.20, 3.48, 4.15])
        XCTAssertTrue(steady.hearing)
        XCTAssertEqual(steady.beat, 0.40, accuracy: 0.05)
    }
}

/// Short loud bumps of `level` 0.4, `width` 0.06, repeating every `period`.
/// Returns the time of the last loud sample.
private func feedPeaks(
    _ meter: inout BeatMeter,
    every period: Double,
    until end: Double,
    level: Double = 0.4
) -> Double {
    var t = 0.0
    var lastLoud = 0.0
    while t <= end {
        let loud = t.truncatingRemainder(dividingBy: period) < 0.06
        meter.push(time: t, level: loud ? level : 0)
        if loud { lastLoud = t }
        t += 0.02
    }
    return lastLoud
}

private func feedBumps(_ meter: inout BeatMeter, at starts: [Double]) {
    guard let last = starts.last else { return }
    var t = 0.0
    while t <= last + 0.08 {
        let loud = starts.contains { t >= $0 && t < $0 + 0.05 }
        meter.push(time: t, level: loud ? 0.4 : 0)
        t += 0.02
    }
}
