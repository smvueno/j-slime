import XCTest
@testable import SlimeCore

final class MusicDanceTests: XCTestCase {
    private let dt = 1.0 / 60.0

    func testOpensWithEyesThenJoinsWithinABeat() throws {
        var dance = MusicDance()
        var t = 0.0
        var joined = -1.0
        while t < 4 {
            let sample = try XCTUnwrap(dance.step(dt: dt, beat: 0.50, hearing: true, phase: t / 0.50))
            if t < 1.0 {
                XCTAssertEqual(sample.move, .eyes)
                XCTAssertEqual(sample.hopY, 0, accuracy: 0.05)
                XCTAssertEqual(sample.pump, 0, accuracy: 1e-6)
            }
            if sample.move != .eyes, joined < 0 { joined = t }
            t += dt
        }
        XCTAssertGreaterThan(joined, 1.5, "he started before he had listened, at \(joined)")
        XCTAssertLessThan(joined, 2.7, "he waited \(joined)s to dance")
    }

    func testNothingGrowsAHorn() throws {
        for beat in [0.32, 0.40, 0.50, 0.63, 0.84] {
            var dance = MusicDance()
            var t = 0.0
            var phase = 0.0
            while t < 6 {
                phase += dt / beat
                let sample = try XCTUnwrap(dance.step(dt: dt, beat: beat, hearing: true, drive: 0.9, phase: phase, weight: 1.4))
                XCTAssertLessThanOrEqual(sample.pump, 1.05, "a horn grew at beat \(beat), pump \(sample.pump)")
                if sample.pump > 0.2 {
                    XCTAssertGreaterThan(abs(sample.pumpSide), 0.2)
                }
                XCTAssertLessThan(abs(sample.hopX + sample.shuffleX), 16, "he slid \(sample.hopX) at beat \(beat)")
                t += dt
            }
        }
    }

    func testSlowSongLeansAndStaysALean() throws {
        var dance = MusicDance()
        var t = 0.0
        var phase = 0.0
        var minX = 0.0
        var maxX = 0.0
        var saw = false
        let beat = 0.84
        while t < 12 {
            phase += dt / beat
            let sample = try XCTUnwrap(dance.step(dt: dt, beat: beat, hearing: true, phase: phase))
            XCTAssertTrue(sample.move == .eyes || sample.move == .lean)
            if sample.move == .lean {
                saw = true
                minX = min(minX, sample.hopX)
                maxX = max(maxX, sample.hopX)
                XCTAssertLessThan(sample.hopY, 2.5, "a lean hopped")
                if sample.hopX < -4 {
                    XCTAssertLessThan(sample.look.x, -0.15, "eyes ignored the lean")
                }
                if sample.hopX > 4 {
                    XCTAssertGreaterThan(sample.look.x, 0.15, "eyes ignored the lean")
                }
            }
            t += dt
        }
        XCTAssertTrue(saw)
        XCTAssertLessThan(minX, -6)
        XCTAssertGreaterThan(maxX, 6)
    }

    func testMediumHopLandsOnTheKick() throws {
        var dance = MusicDance()
        var t = 0.0
        var phase = 0.0
        let beat = 0.50
        var landings = 0
        var airBeforeHit = 0
        var sawHop = false
        var previousPhase = 0.0
        while t < 8 {
            phase += dt / beat
            let sample = try XCTUnwrap(dance.step(dt: dt, beat: beat, hearing: true, phase: phase))
            if sample.move == .hops {
                sawHop = true
                let unit = phase - floor(phase)
                if previousPhase > 0.82, unit < 0.12 {
                    XCTAssertLessThan(sample.hopY, 3, "still in the air on the kick, y=\(sample.hopY)")
                    XCTAssertGreaterThan(sample.squash, 0.08, "no weight on the kick")
                    landings += 1
                }
                if unit > 0.78, unit < 0.92, sample.hopY > 6 {
                    airBeforeHit += 1
                }
            }
            previousPhase = phase - floor(phase)
            t += dt
        }
        XCTAssertTrue(sawHop)
        XCTAssertGreaterThanOrEqual(landings, 4, "landings \(landings)")
        XCTAssertGreaterThan(airBeforeHit, 3, "he never hung before the kick")
    }

    func testTheDownbeatIsBiggerThanTheOffbeats() throws {
        var dance = MusicDance()
        var t = 0.0
        var phase = 0.0
        let beat = 0.50
        var peaks: [Double] = []
        var high = false
        while t < 10 {
            phase += dt / beat
            let sample = try XCTUnwrap(dance.step(dt: dt, beat: beat, hearing: true, phase: phase, weight: 1))
            if sample.move == .hops {
                if sample.hopY > 8 {
                    if !high { peaks.append(sample.hopY); high = true }
                    else { peaks[peaks.count - 1] = max(peaks[peaks.count - 1], sample.hopY) }
                } else if sample.hopY < 2 {
                    high = false
                }
            }
            t += dt
        }
        XCTAssertGreaterThanOrEqual(peaks.count, 4, "peaks \(peaks)")
        let tallest = peaks.max() ?? 0
        let shortest = peaks.min() ?? 0
        XCTAssertGreaterThan(tallest, shortest + 1.5, "downbeat \(tallest) offbeat \(shortest)")
    }

    /// Direction and the fist change once a bar, not on every beat.
    func testHeDoesNotFlipOrPokeEveryBeat() throws {
        var dance = MusicDance()
        var t = 0.0
        var phase = 0.0
        let beat = 0.46
        var lastSide = 0.0
        var sideChanges: [Double] = []
        var pokeStarts: [Double] = []
        var poking = false
        while t < 12 {
            phase += dt / beat
            let sample = try XCTUnwrap(dance.step(dt: dt, beat: beat, hearing: true, phase: phase))
            if sample.move == .hops, abs(sample.hopX) > 4 {
                let side: Double = sample.hopX > 0 ? 1 : -1
                if lastSide != 0, side != lastSide { sideChanges.append(t) }
                lastSide = side
            }
            if sample.pump > 0.55 {
                if !poking { pokeStarts.append(t) }
                poking = true
            } else if sample.pump < 0.2 {
                poking = false
            }
            t += dt
        }
        let sideGaps = zip(sideChanges, sideChanges.dropFirst()).map { $1 - $0 }
        let pokeGaps = zip(pokeStarts, pokeStarts.dropFirst()).map { $1 - $0 }
        XCTAssertFalse(sideGaps.contains { $0 < 1.2 }, "he flipped \(sideGaps)")
        XCTAssertFalse(pokeGaps.contains { $0 < 1.0 }, "fists came every \(pokeGaps)")
        XCTAssertGreaterThanOrEqual(pokeStarts.count, 2)
    }

    /// A jump has to hang. At a dance tempo, and if the detector flips to
    /// double time, he still falls. He does not pop up and down in a blink.
    func testJumpHasGravityEvenWhenTheBeatIsTooFast() throws {
        for beat in [0.46, 0.30] {
            var dance = MusicDance()
            var t = 0.0
            var phase = 0.0
            var airStart: Double?
            var airs: [Double] = []
            var sawGround = false
            while t < 8 {
                phase += dt / beat
                let sample = try XCTUnwrap(dance.step(dt: dt, beat: beat, hearing: true, phase: phase))
                if t > 3 {
                    if sample.hopY > 4 {
                        if sawGround, airStart == nil { airStart = t }
                    } else {
                        sawGround = true
                        if let start = airStart {
                            airs.append(t - start)
                            airStart = nil
                        }
                    }
                }
                t += dt
            }
            let shortest = airs.min() ?? 0
            XCTAssertGreaterThan(shortest, 0.24, "beat \(beat) air \(airs)")
        }
    }

    /// 131 BPM, the tempo of a disco-house track. He grooves: he leaves the
    /// ground, steps, and still puts his weight down on the kick.
    func testElectronicGrooveFollowsTheKick() throws {
        let beat = 60.0 / 131.0
        var dance = MusicDance()
        var t = 0.0
        var phase = 0.0
        var peakY = 0.0
        var minX = 0.0
        var maxX = 0.0
        var heavy = false
        var air = false
        var sawLeft = false
        var sawRight = false
        var landings = 0
        var previous = 1.0
        while t < 16 {
            phase += dt / beat
            let sample = try XCTUnwrap(dance.step(dt: dt, beat: beat, hearing: true, drive: 0.8, phase: phase))
            XCTAssertLessThanOrEqual(sample.pump, 1.05)
            XCTAssertTrue(sample.move == .eyes || sample.move == .hops)
            if sample.move == .hops {
                peakY = max(peakY, sample.hopY)
                minX = min(minX, sample.hopX)
                maxX = max(maxX, sample.hopX)
                if sample.pump > 0.5, sample.hopY < 2 { heavy = true }
                if sample.hopY > 6 {
                    air = true
                    XCTAssertLessThan(abs(sample.look.x), 0.30, "eyes flung sideways in the air")
                    XCTAssertLessThan(sample.look.y, 0.32, "eyes climbed out of the face")
                }
                if sample.pump > 0.4, sample.pumpSide < -0.35 { sawLeft = true }
                if sample.pump > 0.4, sample.pumpSide > 0.35 { sawRight = true }
                let unit = phase - floor(phase)
                if previous > 0.82, unit < 0.12 {
                    XCTAssertLessThan(sample.hopY, 3.5, "in the air on the kick")
                    XCTAssertGreaterThan(sample.squash, 0.06, "no weight on the kick")
                    landings += 1
                }
            }
            previous = phase - floor(phase)
            t += dt
        }
        XCTAssertGreaterThan(peakY, 8, "he never left the dock, peak \(peakY)")
        XCTAssertLessThan(minX, -5, "he never stepped left")
        XCTAssertGreaterThan(maxX, 5, "he never stepped right")
        XCTAssertTrue(air)
        XCTAssertTrue(heavy, "every beat was the same shape")
        XCTAssertTrue(sawLeft, "the left hand never went up")
        XCTAssertTrue(sawRight, "the right hand never went up")
        XCTAssertGreaterThanOrEqual(landings, 6)
    }

    func testALouderChorusIsBigger() throws {
        func reach(_ weight: Double) throws -> Double {
            var dance = MusicDance()
            var t = 0.0
            var phase = 0.0
            var span = 0.0
            while t < 8 {
                phase += dt / 0.84
                let sample = try XCTUnwrap(dance.step(dt: dt, beat: 0.84, hearing: true, phase: phase, weight: weight))
                if sample.move == .lean { span = max(span, abs(sample.hopX)) }
                t += dt
            }
            return span
        }
        let quiet = try reach(0.85)
        let full = try reach(1.40)
        XCTAssertGreaterThan(full, quiet + 1.5, "quiet \(quiet) full \(full)")
    }

    func testDanceGrowsOutOfQuiet() throws {
        var dance = MusicDance()
        var t = 0.0
        var phase = 0.0
        var leanTime = 0.0
        var early = 0.0
        var later = 0.0
        while t < 8 {
            phase += dt / 0.84
            let sample = try XCTUnwrap(dance.step(dt: dt, beat: 0.84, hearing: true, phase: phase))
            if sample.move == .lean {
                if leanTime < 0.12 { early = max(early, abs(sample.hopX)) }
                if leanTime > 0.9 { later = max(later, abs(sample.hopX)) }
                leanTime += dt
            }
            t += dt
        }
        XCTAssertLessThan(early, 4, "he flicked in at \(early)")
        XCTAssertGreaterThan(later, 7, "he never arrived, peak \(later)")
    }

    func testLivePhaseChangesDoNotJump() throws {
        var dance = MusicDance()
        var previous: DanceSample?
        var t = 0.0
        var phase = 0.0
        let beat = 0.80
        while t < 10 {
            phase += dt / beat
            let sample = try XCTUnwrap(dance.step(dt: dt, beat: beat, hearing: true, phase: phase))
            if let previous {
                XCTAssertLessThan(abs(sample.hopX - previous.hopX), 5, "hop jumped at \(t)")
                XCTAssertLessThan(abs(sample.hopY - previous.hopY), 6, "lift jumped at \(t)")
            }
            previous = sample
            t += dt
        }
    }

    func testALongFrameDoesNotFlickTheBody() throws {
        var dance = MusicDance()
        var t = 0.0
        var phase = 0.0
        let beat = 0.80
        var previous = 0.0
        var saw = false
        while t < 6 {
            let step = saw ? 0.20 : dt
            phase += step / beat
            let sample = try XCTUnwrap(dance.step(dt: step, beat: beat, hearing: true, phase: phase))
            if sample.move == .lean {
                if saw {
                    XCTAssertLessThan(abs(sample.hopX - previous), 6, "a long frame jumped \(sample.hopX - previous)")
                    return
                }
                saw = true
                previous = sample.hopX
            }
            t += step
        }
        XCTFail("lean never started")
    }

    func testLookDoesNotFlick() {
        var dance = MusicDance()
        var previous: (x: Double, y: Double)?
        var t = 0.0
        while t < 16 {
            let beat: Double
            let hearing: Bool
            if t < 5 {
                beat = 0.50
                hearing = true
            } else if t < 10 {
                beat = 0.85
                hearing = true
            } else if t < 14 {
                beat = 0.36
                hearing = true
            } else {
                beat = 0.50
                hearing = false
            }
            let sample = dance.step(dt: dt, beat: beat, hearing: hearing, phase: hearing ? t / beat : -1)
            if let sample, let previous {
                let dx = sample.look.x - previous.x
                let dy = sample.look.y - previous.y
                XCTAssertLessThanOrEqual((dx * dx + dy * dy).squareRoot(), 0.35, "look jumped at t=\(t)")
            }
            if let sample { previous = sample.look }
            t += dt
        }
    }

    func testHearingFalseFinishesOnTheSeat() throws {
        var dance = MusicDance()
        var found = false
        var airY = 0.0
        var phase = 0.0
        for _ in 0 ..< 800 {
            phase += dt / 0.50
            let sample = try XCTUnwrap(dance.step(dt: dt, beat: 0.50, hearing: true, phase: phase))
            if sample.move == .hops, sample.hopY > 8 {
                airY = sample.hopY
                found = true
                break
            }
        }
        XCTAssertTrue(found)
        var last: DanceSample?
        var previousY = airY
        var finished = false
        for _ in 0 ..< 600 {
            if let sample = dance.step(dt: dt, beat: 0.50, hearing: false) {
                XCTAssertLessThan(abs(sample.hopY - previousY), 3.2, "cut the hop")
                previousY = sample.hopY
                last = sample
            } else {
                finished = true
                break
            }
        }
        XCTAssertTrue(finished)
        let landed = try XCTUnwrap(last)
        XCTAssertLessThan(landed.hopY, 0.5)
        XCTAssertEqual(landed.hopX, 0, accuracy: 0.2)
        XCTAssertNil(dance.step(dt: dt, beat: 0.50, hearing: false))
        let again = try XCTUnwrap(dance.step(dt: dt, beat: 0.50, hearing: true))
        XCTAssertEqual(again.move, .eyes)
    }

    func testQuietUntilHeHearsMusic() {
        var dance = MusicDance()
        XCTAssertNil(dance.step(dt: dt, beat: 0.50, hearing: false))
        XCTAssertNil(dance.step(dt: dt, beat: 0.50, hearing: false))
    }

    func testSongsStaySmoothWhenTheBeatWobbles() throws {
        try playSmooth(beat: 60.0 / 149.0, seconds: 8, name: "fast")
        try playSmooth(beat: 0.50, seconds: 8, name: "medium")
        try playSmooth(beat: 0.84, seconds: 8, name: "slow")
    }

    func testBeatChoosesOneDance() {
        XCTAssertEqual(bodyAfterEyes(0.84), .lean)
        XCTAssertEqual(bodyAfterEyes(0.50), .hops)
        XCTAssertEqual(bodyAfterEyes(0.63), .hops)
        XCTAssertEqual(bodyAfterEyes(60.0 / 131.0), .hops)
        XCTAssertEqual(bodyAfterEyes(0.40), .hops)
        XCTAssertEqual(bodyAfterEyes(0.47, drive: 0.9), .hops)
    }

    private func bodyAfterEyes(_ beat: Double, drive: Double = 0) -> DanceMove? {
        var dance = MusicDance()
        var t = 0.0
        var phase = 0.0
        while t < 4 {
            phase += dt / beat
            guard let sample = dance.step(dt: dt, beat: beat, hearing: true, drive: drive, phase: phase) else { return nil }
            if sample.move != .eyes { return sample.move }
            t += dt
        }
        return nil
    }

    private func playSmooth(beat: Double, seconds: Double, name: String) throws {
        var dance = MusicDance()
        var phase = 0.0
        var noise = UInt64(0xA97)
        func wobble() -> Double {
            noise = noise &* 6364136223846793005 &+ 1442695040888963407
            let unit = Double((noise >> 33) % 10_001) / 10_000
            return (unit - 0.5) * 0.06
        }
        var previous: DanceSample?
        var t = 0.0
        while t < seconds {
            phase += dt / beat
            let sample = try XCTUnwrap(dance.step(
                dt: dt, beat: beat, hearing: true, phase: phase + wobble(), weight: 1
            ))
            if let previous {
                XCTAssertLessThan(abs((sample.hopX + sample.shuffleX) - (previous.hopX + previous.shuffleX)), 4, "\(name) slid at \(t)")
                XCTAssertLessThan(abs(sample.hopY - previous.hopY), 4.5, "\(name) popped at \(t)")
                XCTAssertLessThanOrEqual(sample.pump, 1.05)
                XCTAssertLessThan(abs(sample.pump - previous.pump), 0.22, "\(name) arm popped at \(t)")
            }
            previous = sample
            t += dt
        }
    }
}
