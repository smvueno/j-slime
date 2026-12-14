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

    // MARK: - Fist pumps

    /// The groove pump: feet down, a light dip on every kick, a fist up on
    /// the last three kicks of the bar, his right then his left.
    func testPumpPunchesAFistOnThreeKicksThenTheOtherSide() throws {
        let card = try playsLikeADance("pump", beats: 8, leavesTheBar: false)
        let sit = try idleSitHeight()
        for take in card.takes {
            let strong = take.name.hasSuffix("strong")
            let n = take.frames.count
            let perBeat = Double(n) / 8
            for beat in 0 ..< 8 {
                let side: Double = beat < 4 ? 1 : -1
                let window = frames(take, from: Double(beat) - 0.4, to: Double(beat) + 0.4)
                let out = window.map { fist(take.frames[$0].positions, side: side).reach }
                let best = out.indices.max { out[$0] < out[$1] } ?? 0
                if beat % 4 == 0 {
                    // He changes hands on the first kick: no fist either side.
                    let both = window.map { i in
                        max(fist(take.frames[i].positions, side: 1).reach, fist(take.frames[i].positions, side: -1).reach)
                    }
                    let atKick = both[window.firstIndex(of: frameIndex(Double(beat), n: n)) ?? 0]
                    XCTAssertLessThan(atKick, 3, "\(take.name) beat \(beat): a fist is out while he changes hands")
                    continue
                }
                let offBeat = (Double(window[best]) - Double(beat) * perBeat)
                let wrapped = offBeat - Double(n) * (offBeat / Double(n)).rounded()
                XCTAssertLessThanOrEqual(abs(wrapped) / 60, 0.05,
                                         "\(take.name) beat \(beat): the fist peaks off the kick")
                checkFist(take.frames[window[best]].positions, side: side, strong: strong, label: "\(take.name) beat \(beat)")
                // Back in between punches.
                let half = fist(take.frames[frameIndex(Double(beat) + 0.5, n: n)].positions, side: side).reach
                XCTAssertLessThan(half, 0.6 * out[best], "\(take.name) beat \(beat): the fist does not come back in")
            }
            // A light bounce: about a tenth squashed, never a pancake.
            let bodies = take.frames.map { bodyHeight($0.positions) }
            let low = bodies.min() ?? 0
            XCTAssertGreaterThan(low, 0.87 * sit, "\(take.name) squashes too much")
            XCTAssertLessThan(low, 0.95 * sit, "\(take.name) hardly bounces")
            // He stretches taller with the punch than he sits.
            let punch = frames(take, from: 2.8, to: 3.2).map { bodies[$0] }.max() ?? 0
            XCTAssertGreaterThan(punch, sit + 1, "\(take.name) does not stretch up with the punch")
            // While he changes hands, as tall as his idle sit.
            let between = frames(take, from: 3.6, to: 4.6) + frames(take, from: 7.6, to: 8.6)
            let heights = between.map { bodies[$0] }.sorted()
            XCTAssertEqual(heights[heights.count / 2], sit, accuracy: 2, "\(take.name) sits off his idle height")
        }
        try strongerIsBigger(card) { frames in
            frames.map { max(self.fist($0.positions, side: 1).reach, self.fist($0.positions, side: -1).reach) }.max() ?? 0
        }
    }

    /// The jump pump: a hop on every kick, the fist highest at the top and
    /// mostly in on landing, one hand a bar.
    func testPumpJumpShootsTheFistUpWithEachHop() throws {
        let card = try playsLikeADance("pump-jump", beats: 8, leavesTheBar: true)
        for take in card.takes {
            let strong = take.name.hasSuffix("strong")
            let n = take.frames.count
            let belly = take.restingBelly
            let lift = take.frames.map { ($0.positions.map(\.y).min() ?? 0) - belly }
            XCTAssertEqual(flights(lift), 8, "\(take.name) should hop on every beat")
            for beat in 0 ..< 8 {
                let side: Double = beat < 4 ? 1 : -1
                // Lands on the kick.
                landsOnTheKick(lift, beat: beat, label: take.name)
                let air = frames(take, from: Double(beat) - 0.6, to: Double(beat) - 0.02)
                let top = air.max { lift[$0] < lift[$1] } ?? 0
                XCTAssertGreaterThan(lift[top], 8, "\(take.name) beat \(beat): hops too low")
                XCTAssertLessThan(lift[top], 20, "\(take.name) beat \(beat): hops too high")
                // The fist is near its fullest at the top of the hop.
                let out = air.map { fist(take.frames[$0].positions, side: side).reach }
                let peak = out.max() ?? 0
                XCTAssertGreaterThan(fist(take.frames[top].positions, side: side).reach, 0.8 * peak,
                                     "\(take.name) beat \(beat): the fist is not up at the top")
                // Highest jump-side fist checks only for a clean side (no old fist).
                checkFist(take.frames[top].positions, side: side, strong: strong, label: "\(take.name) beat \(beat)")
                // Mostly in on landing, but a little still shows (except at the hand change).
                let landing = fist(take.frames[frameIndex(Double(beat) + 0.05, n: n)].positions, side: side).reach
                XCTAssertLessThan(landing, 0.6 * peak, "\(take.name) beat \(beat): the fist stays out on landing")
                if beat % 4 != 3 {
                    XCTAssertGreaterThan(landing, 1, "\(take.name) beat \(beat): the fist is all gone on landing")
                }
            }
            // Never a pancake.
            let sit = try idleSitHeight()
            XCTAssertGreaterThan(take.frames.map { bodyHeight($0.positions) }.min() ?? 0, 0.8 * sit, "\(take.name) pancakes")
            seatedHeightAtHandChange(take, sit: sit)
        }
        try strongerIsBigger(card) { frames in
            frames.map { max(self.fist($0.positions, side: 1).reach, self.fist($0.positions, side: -1).reach) }.max() ?? 0
        }
    }

    /// The drop: a hop on every kick with one fist held up the whole bar,
    /// further at each top. Never two fists at once.
    func testPumpHoldKeepsOneFistUpAndNeverTwo() throws {
        let card = try playsLikeADance("pump-hold", beats: 8, leavesTheBar: true)
        let sit = try idleSitHeight()
        for take in card.takes {
            let strong = take.name.hasSuffix("strong")
            let n = take.frames.count
            let belly = take.restingBelly
            let lift = take.frames.map { ($0.positions.map(\.y).min() ?? 0) - belly }
            XCTAssertEqual(flights(lift), 8, "\(take.name) should hop on every beat")
            for (index, frame) in take.frames.enumerated() {
                XCTAssertFalse(dip(frame.positions, side: 1) && dip(frame.positions, side: -1),
                               "\(take.name) frame \(index): two fists at once")
            }
            for beat in [1, 2, 3, 5, 6, 7] {
                let side: Double = beat < 4 ? 1 : -1
                landsOnTheKick(lift, beat: beat, label: take.name)
                // Held up all through the beat.
                for i in frames(take, from: Double(beat) - 0.6, to: Double(beat) + 0.2) {
                    XCTAssertGreaterThan(fist(take.frames[i].positions, side: side).reach, strong ? 7 : 5,
                                         "\(take.name) beat \(beat): the fist drops while held")
                }
                let air = frames(take, from: Double(beat) - 0.6, to: Double(beat) - 0.02)
                let top = air.max { lift[$0] < lift[$1] } ?? 0
                checkFist(take.frames[top].positions, side: side, strong: strong, label: "\(take.name) beat \(beat)")
            }
            XCTAssertGreaterThan(take.frames.map { bodyHeight($0.positions) }.min() ?? 0, 0.8 * sit, "\(take.name) pancakes")
            seatedHeightAtHandChange(take, sit: sit)
        }
        try strongerIsBigger(card) { frames in
            frames.map { max(self.fist($0.positions, side: 1).reach, self.fist($0.positions, side: -1).reach) }.max() ?? 0
        }
    }

    /// The hold's hand change, on its springs: the old fist is all the way
    /// in (under 5%) before the new one starts, with a clear beat-fraction
    /// of no fist at all between, on one landing.
    func testPumpHoldChangesHandsWithAFistlessMomentBetween() {
        for band in ClipStudio.danceBands {
            for size in ClipStudio.danceStrengths {
                let p = band.period
                let score = MuscleScore.pumpHold(period: p, strength: size.strength)
                let rate = 120.0
                var right = FistSpring()
                var left = FistSpring()
                var both: [(Double, Double, Double)] = []
                let scale = ClipStudio.fistScale(size.strength)
                for step in 0 ..< Int(4 * 8 * p * rate) {
                    let beats = Double(step) / rate / p
                    let goal = score.fistGoal(atBeat: beats)
                    let retract = score.fistRetractDamping ?? FistSpring.damping
                    right.step(goal: goal.right * scale, dt: 1 / rate, damping: goal.right > 0 ? FistSpring.damping : retract)
                    left.step(goal: goal.left * scale, dt: 1 / rate, damping: goal.left > 0 ? FistSpring.damping : retract)
                    if beats >= 16 { both.append((beats, right.amount, left.amount)) }
                }
                let label = "\(band.label)-\(size.label)"
                XCTAssertFalse(both.contains { abs($0.1) >= 0.05 && abs($0.2) >= 0.05 }, "\(label): two fists at once")
                for change in [20.0, 24.0] {
                    let near = both.filter { abs($0.0 - change) < 0.5 }
                    let clear = near.filter { abs($0.1) < 0.05 && abs($0.2) < 0.05 }
                    XCTAssertGreaterThanOrEqual(Double(clear.count) / rate / p, 0.1, "\(label) beat \(change): no fistless moment")
                    // On the landing: the fistless moment is right around the kick.
                    let middle = clear.map(\.0).reduce(0, +) / Double(max(clear.count, 1))
                    XCTAssertEqual(middle, change, accuracy: 0.3, "\(label): the hand change is not on the landing")
                }
            }
        }
    }

    /// The landing he changes hands on: once he is down on his seat, he
    /// sits about as tall as his idle sit.
    private func seatedHeightAtHandChange(_ take: ClipTake, sit: Double) {
        let belly = take.restingBelly
        for change in [0.0, 4.0] {
            let seated = frames(take, from: change + 0.15, to: change + 0.45).filter {
                (take.frames[$0].positions.map(\.y).min() ?? 0) - belly < 0.5
            }
            let heights = seated.map { bodyHeight(take.frames[$0].positions) }.sorted()
            guard !heights.isEmpty else { XCTFail("\(take.name): never seated at the hand change"); continue }
            XCTAssertEqual(heights[heights.count / 2], sit, accuracy: 2, "\(take.name) beat \(change): sits off his idle height")
        }
    }

    /// A good fist: reach and thickness in range, pointing up and out.
    private func checkFist(_ points: [Vec2], side: Double, strong: Bool, label: String) {
        let knob = fist(points, side: side)
        if strong {
            XCTAssertGreaterThan(knob.reach, 12, "\(label): the fist is short (\(knob.reach) pt)")
        } else {
            XCTAssertGreaterThan(knob.reach, 8, "\(label): the fist is short (\(knob.reach) pt)")
        }
        XCTAssertLessThan(knob.reach, 19, "\(label): the fist is too long (\(knob.reach) pt)")
        XCTAssertGreaterThan(knob.width, 15, "\(label): the fist is thin (\(knob.width) pt)")
        XCTAssertLessThan(knob.width, 27, "\(label): the fist is a lump (\(knob.width) pt)")
    }

    private func frameIndex(_ beat: Double, n: Int) -> Int {
        ((Int((beat * Double(n) / 8).rounded()) % n) + n) % n
    }

    /// Frames from `from` to `to` beats into an eight-beat take, wrapping.
    private func frames(_ take: ClipTake, from: Double, to: Double) -> [Int] {
        let n = take.frames.count
        let perBeat = Double(n) / 8
        return (Int((from * perBeat).rounded()) ... Int((to * perBeat).rounded())).map { (($0 % n) + n) % n }
    }

    /// His belly comes down onto the seat within 50 ms of the kick.
    private func landsOnTheKick(_ lift: [Double], beat: Int, label: String) {
        let n = lift.count
        let kick = frameIndex(Double(beat), n: n)
        var nearest = Int.max
        for offset in -12 ... 12 {
            let i = ((kick + offset) % n + n) % n
            let before = ((i - 1) % n + n) % n
            if lift[i] < 0.5, lift[before] >= 0.5, abs(offset) < abs(nearest) { nearest = offset }
        }
        XCTAssertLessThanOrEqual(abs(nearest), 3, "\(label) beat \(beat): lands \(nearest) frames off the kick")
    }

    private func flights(_ lift: [Double]) -> Int {
        var count = 0
        var flying = false
        for value in lift + [lift[0]] {
            if !flying, value > 3 { count += 1; flying = true }
            if flying, value < 0.5 { flying = false }
        }
        return count
    }

    private func idleSitHeight() throws -> Double {
        let idle = try XCTUnwrap(try ClipLibrary.load(from: clipsRoot()).cards.first { $0.name == "stay-still" })
        let heights = idle.takes.flatMap { $0.frames.map { height($0.positions) } }
        return heights.reduce(0, +) / Double(heights.count)
    }

    /// His height without a fist: the top of whichever half has none out.
    private func bodyHeight(_ points: [Vec2]) -> Double {
        let cx = points.reduce(0.0) { $0 + $1.x } / Double(max(points.count, 1))
        let low = points.map(\.y).min() ?? 0
        let right = fist(points, side: 1).reach
        let left = fist(points, side: -1).reach
        let side: Double = right > left ? 1 : -1
        let top = points.filter { ($0.x - cx) * side <= 0 }.map(\.y).max() ?? low
        return top - low
    }

    /// The knob on one side, measured against his other side mirrored:
    /// how far it stands out (reach), and how wide it is at half that.
    private func fist(_ points: [Vec2], side: Double) -> (reach: Double, width: Double) {
        let outline = SlimeShape.smoothClosed(points, subdivisions: 4)
        let cx = points.reduce(0.0) { $0 + $1.x } / Double(max(points.count, 1))
        let cy = points.reduce(0.0) { $0 + $1.y } / Double(max(points.count, 1))
        let mirror = Array(outline.map { Vec2(2 * cx - $0.x, $0.y) }.reversed())
        let tilt = FistKnob.tilt * Double.pi / 180
        let across = Vec2(Darwin.cos(tilt), -Darwin.sin(tilt) * side)
        var out: [(Vec2, Double)] = []
        for p in outline where (p.x - cx) * side > 0 && p.y > cy {
            guard !inside(p, mirror) else { continue }
            out.append((p, distance(p, mirror)))
        }
        let reach = out.map(\.1).max() ?? 0
        guard reach > 0 else { return (0, 0) }
        let wide = out.filter { $0.1 >= reach / 2 }.map { $0.0.dot(across) }
        return (reach, (wide.max() ?? 0) - (wide.min() ?? 0))
    }

    /// A knob shows as a dip in his outline between it and his head: on
    /// that side of his upper half the outline turns the wrong way. Sides are
    /// taken about the middle of his lower half, which no fist moves.
    private func dip(_ points: [Vec2], side: Double) -> Bool {
        let outline = SlimeShape.smoothClosed(points, subdivisions: 3)
        let cy = points.reduce(0.0) { $0 + $1.y } / Double(max(points.count, 1))
        let lower = points.filter { $0.y < cy }
        let c = Vec2(lower.reduce(0.0) { $0 + $1.x } / Double(max(lower.count, 1)), cy)
        let m = outline.count
        for i in 0 ..< m {
            let q = outline[i] - c
            let off = Darwin.atan2(q.x * side, q.y) * 180 / Double.pi
            guard q.y > 0, off > 15, off < 75 else { continue }
            let u = outline[i] - outline[(i - 1 + m) % m]
            let v = outline[(i + 1) % m] - outline[i]
            // Counter-clockwise outline: a dent turns clockwise.
            if Darwin.atan2(u.cross(v), u.dot(v)) * 180 / Double.pi < -3.5 { return true }
        }
        return false
    }

    private func distance(_ p: Vec2, _ poly: [Vec2]) -> Double {
        var best = Double.infinity
        for i in poly.indices {
            let a = poly[i]
            let b = poly[(i + 1) % poly.count]
            let ab = b - a
            let t = max(0, min(1, (p - a).dot(ab) / max(ab.dot(ab), 1e-12)))
            best = min(best, (a + ab * t - p).length)
        }
        return best
    }

    // MARK: - Helpers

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
        XCTAssertGreaterThan(card.weight, 0, "an approved move ships switched on")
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
