import XCTest
@testable import SlimeCore

/// The recorded moves besides the bounce. Each is pressed through the real
/// soft body by its muscles, recorded in three tempo bands and two
/// strengths, and played on the beat with physics off.
final class DanceMovesTests: XCTestCase {
    // MARK: - Sway

    func testSwayTipsHimSideToSideOnHisSeat() throws {
        let card = try playsLikeADance("sway", beats: 2, leavesTheBar: false)
        for take in card.takes {
            let lean = take.frames.map { leanRight($0.positions) }
            let range = (lean.max() ?? 0) - (lean.min() ?? 0)
            XCTAssertGreaterThan(range, 10, "\(take.name) barely sways: \(range) pt")
            // Both ways, about evenly.
            XCTAssertGreaterThan(lean.max() ?? 0, range * 0.3, "\(take.name) only tips one way")
            XCTAssertLessThan(lean.min() ?? 0, -range * 0.3, "\(take.name) only tips one way")
        }
        try strongerIsBigger(card) { frames in spread(frames.map { leanRight($0.positions) }) }
    }

    // MARK: - Hop

    func testHopLeavesTheBarTwiceALoopAndLandsOnItsSeat() throws {
        let card = try playsLikeADance("hop", beats: 2, leavesTheBar: true)
        for take in card.takes {
            let belly = take.restingBelly
            let lift = take.frames.map { ($0.positions.map(\.y).min() ?? 0) - belly }
            // Two flights a loop: off the seat, back down, off again.
            var flights = 0
            var flying = false
            for value in lift + [lift[0]] {
                if !flying, value > 3 { flights += 1; flying = true }
                if flying, value < 0.5 { flying = false }
            }
            XCTAssertEqual(flights, 2, "\(take.name) should hop big and small")
            XCTAssertGreaterThan(lift.max() ?? 0, 10, "\(take.name) hops too low")
            // Frame 0 is the kick: he is down on his seat.
            XCTAssertLessThan(lift[0], 1, "\(take.name) is not on the seat at the kick")
        }
        try strongerIsBigger(card) { frames in
            let belly = frames[0].positions.map(\.y).min() ?? 0
            return frames.map { ($0.positions.map(\.y).min() ?? 0) - belly }.max() ?? 0
        }
    }

    // MARK: - Shimmy

    func testShimmyShakesFourTimesABeat() throws {
        let card = try playsLikeADance("shimmy", beats: 1, leavesTheBar: false)
        for take in card.takes {
            let lean = take.frames.map { leanRight($0.positions) }
            // Tips one way and the other, at least three swaps a beat (a sway swaps once).
            var swaps = 0
            var sign = 0
            for value in lean where abs(value) > 1 {
                let now = value > 0 ? 1 : -1
                if sign != 0, now != sign { swaps += 1 }
                sign = now
            }
            XCTAssertGreaterThanOrEqual(swaps, 3, "\(take.name) does not shake: \(swaps) swaps")
            XCTAssertGreaterThan(spread(lean), 4, "\(take.name) barely shakes")
        }
        try strongerIsBigger(card) { frames in spread(frames.map { self.leanRight($0.positions) }) }
    }

    // MARK: - Pop

    func testPopCrouchesDeepAndFliesHighAndTall() throws {
        let card = try playsLikeADance("pop", beats: 2, leavesTheBar: true)
        let hop = try XCTUnwrap(try ClipLibrary.load(from: clipsRoot()).cards.first { $0.move == "hop" })
        for take in card.takes {
            let belly = take.restingBelly
            let lift = take.frames.map { ($0.positions.map(\.y).min() ?? 0) - belly }
            XCTAssertLessThan(lift[0], 1, "\(take.name) is not on the seat at the kick")
            // One flight a loop, higher than the hop's big one.
            var flights = 0
            var flying = false
            for value in lift + [lift[0]] {
                if !flying, value > 3 { flights += 1; flying = true }
                if flying, value < 0.5 { flying = false }
            }
            XCTAssertEqual(flights, 1, "\(take.name) should pop once a loop")
            let hopTake = try XCTUnwrap(hop.takes.first { $0.name == take.name })
            let hopLift = hopTake.frames.map { ($0.positions.map(\.y).min() ?? 0) - hopTake.restingBelly }.max() ?? 0
            XCTAssertGreaterThan(lift.max() ?? 0, hopLift, "\(take.name) pops no higher than the hop")
            // The crouch goes deep before he goes.
            let heights = take.frames.map { height($0.positions) }
            XCTAssertLessThan(heights.min() ?? 0, 0.8 * height(take.frames[0].positions) + 4, "\(take.name) hardly crouches")
            // Taller than wide somewhere in the air.
            XCTAssertTrue(take.frames.contains { height($0.positions) > width($0.positions) }, "\(take.name) never stretches tall")
        }
    }

    // MARK: - Nod

    func testNodBobsHisTopGentlerThanTheBounce() throws {
        let card = try playsLikeADance("nod", beats: 1, leavesTheBar: false)
        let bounce = try XCTUnwrap(try ClipLibrary.load(from: clipsRoot()).cards.first { $0.move == "bounce" })
        for take in card.takes {
            let heights = take.frames.map { height($0.positions) }
            XCTAssertGreaterThan(spread(heights), 2.5, "\(take.name) hardly nods")
            let bounceTake = try XCTUnwrap(bounce.takes.first { $0.name == take.name })
            let bounceHeights = bounceTake.frames.map { height($0.positions) }
            XCTAssertLessThan(spread(heights), spread(bounceHeights), "\(take.name) is as big as a bounce")
            // His top is lowest near the kick.
            let lowest = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            let near = min(lowest, heights.count - lowest)
            XCTAssertLessThanOrEqual(Double(near), 0.25 * Double(heights.count), "\(take.name) nods off the beat")
        }
        try strongerIsBigger(card) { frames in self.spread(frames.map { self.height($0.positions) }) }
    }

    // MARK: - Fist pump

    func testPumpPushesAThickFistOutOnThreeKicksThenTheOtherSide() throws {
        let card = try playsLikeADance("pump", beats: 8, leavesTheBar: false)
        let idle = try XCTUnwrap(try ClipLibrary.load(from: clipsRoot()).cards.first { $0.name == "stay-still" })
        let idleHeights = idle.takes.flatMap { $0.frames.map { height($0.positions) } }
        let sit = idleHeights.reduce(0, +) / Double(idleHeights.count)
        for take in card.takes {
            let n = take.frames.count
            let perBeat = Double(n) / 8
            func frame(_ beat: Double) -> Int { (Int((beat * perBeat).rounded()) % n + n) % n }
            // His right fist on the last three kicks of the bar, his left on the next bar's.
            for beat in [1.0, 2, 3, 5, 6, 7] {
                let side: Double = beat < 4 ? 1 : -1
                let before = frame(beat - 0.5)
                let window = (Int(((beat - 0.5) * perBeat).rounded()) ... Int(((beat + 0.5) * perBeat).rounded())).map { (($0 % n) + n) % n }
                let out = window.map { reach(take.frames[$0].positions, side: side) }
                let best = out.indices.max { out[$0] < out[$1] } ?? 0
                let peak = window[best]
                let offBeat = Double(best) / perBeat - 0.5
                XCTAssertLessThanOrEqual(abs(offBeat), 0.2, "\(take.name) beat \(beat): the fist peaks off the kick")
                // Out on the kick, back in between.
                XCTAssertGreaterThan(out[best] - reach(take.frames[before].positions, side: side), 4,
                                     "\(take.name) beat \(beat): the fist hardly shows")
                // A thick knob: several skin points push out together, not one spike.
                let wide = thickness(take.frames[before].positions, take.frames[peak].positions)
                XCTAssertGreaterThanOrEqual(wide, 5, "\(take.name) beat \(beat): the fist is a spike")
            }
            // While he changes hands, as tall as his idle sit.
            let between = take.frames.indices.filter {
                let beat = Double($0) / perBeat
                return (3.6 ..< 4.6).contains(beat) || beat >= 7.6 || beat < 0.6
            }
            let heights = between.map { height(take.frames[$0].positions) }.sorted()
            XCTAssertEqual(heights[heights.count / 2], sit, accuracy: 2, "\(take.name) sits off his idle height")
        }
        try strongerIsBigger(card) { frames in
            frames.map { max(self.reach($0.positions, side: 1), self.reach($0.positions, side: -1)) }.max() ?? 0
        }
    }

    /// How many skin points stand at least 3 pt further from his middle in
    /// `after` than in `before`.
    private func thickness(_ before: [Vec2], _ after: [Vec2]) -> Int {
        func centre(_ ps: [Vec2]) -> Vec2 { ps.reduce(Vec2.zero) { $0 + $1 } / Double(max(ps.count, 1)) }
        let a = centre(before)
        let b = centre(after)
        return zip(before, after).filter { ($0.1 - b).length - ($0.0 - a).length > 3 }.count
    }

    // MARK: - Helpers

    /// How far his skin reaches up and out at 45 degrees on one side
    /// (`side` +1 his right), from the middle of his belly.
    private func reach(_ points: [Vec2], side: Double) -> Double {
        let cx = points.reduce(0.0) { $0 + $1.x } / Double(max(points.count, 1))
        let belly = points.map(\.y).min() ?? 0
        return points.map { (($0.x - cx) * side + ($0.y - belly)) * 0.5.squareRoot() }.max() ?? 0
    }

    private func height(_ points: [Vec2]) -> Double {
        let ys = points.map(\.y)
        return (ys.max() ?? 0) - (ys.min() ?? 0)
    }

    private func width(_ points: [Vec2]) -> Double {
        let xs = points.map(\.x)
        return (xs.max() ?? 0) - (xs.min() ?? 0)
    }

    /// Checks every shipped take of `move` and plays it on the seat.
    @discardableResult
    private func playsLikeADance(_ move: String, beats: Double, leavesTheBar: Bool) throws -> ClipCard {
        let library = try ClipLibrary.load(from: clipsRoot())
        let card = try XCTUnwrap(library.cards.first { $0.move == move }, "no card for \(move)")
        XCTAssertEqual(card.name, "dance-\(move)")
        XCTAssertEqual(card.situation, .dancing)
        XCTAssertEqual(card.weight, 0, "a new move ships switched off")
        XCTAssertNil(card.action)
        XCTAssertEqual(card.beats, beats)
        XCTAssertEqual(card.takes.count, 6)
        for band in ClipStudio.danceBands {
            for size in ClipStudio.danceStrengths {
                let take = try XCTUnwrap(card.takes.first { $0.name == "take-\(band.label)-\(size.label)" })
                XCTAssertEqual(take.frames.count, Int((beats * band.period * 60).rounded()), take.name)
                noPopAtTheSeam(take)
            }
        }

        // Played on the beat: physics off, on the seat, eyes inside.
        let sim = SlimeSimulation(world: w, seed: 1)
        sim.useClips(library, seed: 3)
        sim.usesRecordedDance = true
        sim.recordedDanceMove = move
        sim.placeOnDock()
        let restBelly = sim.skinPositions.map(\.y).min() ?? 0
        let seatX = sim.skinCentroid.x
        var time = 0.0
        var danced = 0
        var lifted = 0.0
        for (beat, drive) in [(0.42, 1.0), (0.56, 0.3), (0.78, 0.9), (0.47, 0.6)] {
            for _ in 0 ..< 300 {
                time += 1.0 / 60
                let phase = time / beat - floor(time / beat)
                sim.hear(hearing: true, beat: beat, drive: drive, phase: phase, weight: 1)
                let steps = sim.physicsSteps
                let wasDancing = sim.isDancingFromClips
                sim.advance(frameDt: 1.0 / 60)
                guard sim.isDancingFromClips else { continue }
                if wasDancing { XCTAssertEqual(sim.physicsSteps, steps, "\(move): physics stepped") }
                danced += 1
                let belly = sim.skinPositions.map(\.y).min() ?? 0
                lifted = max(lifted, belly - restBelly)
                XCTAssertGreaterThan(belly, restBelly - 1, "\(move): his belly sank into the Dock")
                if !leavesTheBar {
                    XCTAssertLessThan(belly, restBelly + 1, "\(move): his belly lifted off the Dock")
                }
                if belly < restBelly + 0.5 {
                    // On the seat, wherever he is in the move.
                    XCTAssertLessThan(abs(sim.skinCentroid.x - seatX), leavesTheBar ? 3 : 18, "\(move): he slid off his seat")
                }
                let state = sim.renderState
                for eye in [state.face.left, state.face.right] {
                    XCTAssertTrue(inside(eye, state.outline), "\(move): an eye left his body")
                }
            }
        }
        XCTAssertGreaterThan(danced, 1000, "\(move) hardly played")
        if leavesTheBar {
            XCTAssertGreaterThan(lifted, 8, "\(move) never left the bar")
        }
        return card
    }

    /// The wrap from the last frame to frame 0 moves no more than the frames around it.
    private func noPopAtTheSeam(_ take: ClipTake) {
        let frames = take.frames
        func jump(_ a: Int, _ b: Int) -> Double {
            zip(frames[a].positions, frames[b].positions).reduce(0.0) { $0 + ($1.0 - $1.1).length }
                / Double(frames[a].positions.count)
        }
        let n = frames.count
        let seam = jump(n - 1, 0)
        let around = [jump(n - 3, n - 2), jump(n - 2, n - 1), jump(0, 1), jump(1, 2)]
        let median = around.sorted()[around.count / 2]
        XCTAssertLessThanOrEqual(seam, 1.5 * median + 0.05, "\(take.name) pops at the seam: \(seam) vs \(around)")
    }

    /// In every band the strong take moves more than the soft one.
    private func strongerIsBigger(_ card: ClipCard, size: ([ClipFrame]) -> Double) throws {
        for band in ClipStudio.danceBands {
            let soft = try XCTUnwrap(card.takes.first { $0.name == "take-\(band.label)-soft" })
            let strong = try XCTUnwrap(card.takes.first { $0.name == "take-\(band.label)-strong" })
            XCTAssertGreaterThan(size(strong.frames), size(soft.frames), "\(card.name) \(band.label): strong is not bigger")
        }
    }

    private func spread(_ values: [Double]) -> Double {
        (values.max() ?? 0) - (values.min() ?? 0)
    }

    /// His top half's mean x minus his bottom's: positive is tipped to his right.
    private func leanRight(_ points: [Vec2]) -> Double {
        let ys = points.map(\.y)
        let lo = ys.min() ?? 0
        let hi = ys.max() ?? 0
        let mid = (lo + hi) / 2
        let top = points.filter { $0.y > mid + (hi - mid) * 0.4 }
        let bottom = points.filter { $0.y < lo + (mid - lo) * 0.6 }
        func meanX(_ ps: [Vec2]) -> Double { ps.reduce(0.0) { $0 + $1.x } / Double(max(ps.count, 1)) }
        return meanX(top) - meanX(bottom)
    }

    private func clipsRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/SlimeCore/Clips")
    }

    private func inside(_ p: Vec2, _ outline: [Vec2]) -> Bool {
        var result = false
        var j = outline.count - 1
        for i in outline.indices {
            let a = outline[i]
            let b = outline[j]
            if (a.y > p.y) != (b.y > p.y), p.x < a.x + (b.x - a.x) * (p.y - a.y) / (b.y - a.y) {
                result.toggle()
            }
            j = i
        }
        return result
    }
}
