import XCTest
@testable import SlimeCore

/// The bounce, played from its recorded takes on the beat.
final class DanceClipTests: XCTestCase {
    func testDanceNeverLeavesTheSeat() throws {
        let sim = try recordedDancer()
        let restBelly = belly(sim)
        let seatX = sim.skinCentroid.x
        var clock = Clock()
        var danced = 0
        // About 20 s across the three bands, with a hard and a thin stretch.
        for (beat, drive) in [(0.42, 1.0), (0.56, 0.3), (0.78, 0.9), (0.47, 0.6)] {
            for _ in 0 ..< 300 {
                clock.tick(sim, beat: beat, drive: drive)
                guard sim.isDancingFromClips else { continue }
                danced += 1
                XCTAssertGreaterThan(belly(sim), restBelly - 1, "his belly sank into the Dock")
                XCTAssertLessThan(belly(sim), restBelly + 1, "his belly lifted off the Dock")
                XCTAssertLessThan(abs(sim.skinCentroid.x - seatX), 18, "he wandered off his seat")
            }
        }
        XCTAssertGreaterThan(danced, 1000, "the recorded dance hardly played")
    }

    func testLoopSeamHasNoPop() throws {
        let card = try bounceCard()
        XCTAssertEqual(card.takes.count, 6)
        for take in card.takes {
            let frames = take.frames
            func jump(_ a: Int, _ b: Int) -> Double {
                zip(frames[a].positions, frames[b].positions).reduce(0.0) { $0 + ($1.0 - $1.1).length }
                    / Double(frames[a].positions.count)
            }
            let n = frames.count
            // The gap the loop closed before its blend is checked when it is
            // recorded (`DanceRecordingTests`). Here: the wrap from the last
            // frame to frame 0 moves no more than the frames around it.
            let seam = jump(n - 1, 0)
            let around = [jump(n - 3, n - 2), jump(n - 2, n - 1), jump(0, 1), jump(1, 2)]
            let median = around.sorted()[around.count / 2]
            XCTAssertLessThanOrEqual(seam, 1.5 * median + 0.05, "\(take.name) pops at the seam: \(seam) vs \(around)")
        }
    }

    func testDancePlaysWithoutSteppingPhysics() throws {
        let sim = try recordedDancer()
        var clock = Clock()
        XCTAssertTrue(clock.run(sim, beat: 0.56, until: { $0.isDancingFromClips }), "the dance never began")
        let steps = sim.physicsSteps
        for _ in 0 ..< 240 {
            clock.tick(sim, beat: 0.56)
            XCTAssertTrue(sim.isDancingFromClips)
            XCTAssertEqual(sim.lastStepCount, 0)
        }
        XCTAssertEqual(sim.physicsSteps, steps, "the soft body stepped during the recorded dance")
    }

    func testKickLandsOnTheHitFrame() throws {
        for beat in [0.40, 0.50, 0.62, 0.78, 0.92] {
            let sim = try recordedDancer()
            var clock = Clock()
            XCTAssertTrue(clock.run(sim, beat: beat, until: { $0.isDancingFromClips }), "no dance at \(beat)")
            // Let the clock settle onto the heard phase, then check every kick.
            for _ in 0 ..< 180 { clock.tick(sim, beat: beat) }
            var kicks = 0
            for _ in 0 ..< 600 {
                let before = floor(clock.time / beat)
                clock.tick(sim, beat: beat)
                guard floor(clock.time / beat) > before, let frame = sim.danceFrame else { continue }
                // How far into the beat this frame is, in take frames.
                let count = Double(recordedFrames(sim, beat: beat))
                let late = (clock.time / beat - floor(clock.time / beat)) * count
                var off = frame - late
                if off > count / 2 { off -= count }
                if off < -count / 2 { off += count }
                XCTAssertLessThanOrEqual(abs(off), 1, "beat \(beat): kick landed \(off) frames from the hit")
                kicks += 1
            }
            XCTAssertGreaterThan(kicks, 5)
        }
    }

    func testEyesStayInsideTheDancingBody() throws {
        let sim = try recordedDancer()
        var clock = Clock()
        for _ in 0 ..< 600 {
            clock.tick(sim, beat: 0.42, drive: 1)
            guard sim.isDancingFromClips else { continue }
            let state = sim.renderState
            for eye in [state.face.left, state.face.right] {
                XCTAssertTrue(inside(eye, state.outline), "an eye left his body")
            }
        }
    }

    func testAGrabHandsOverTheFramesRealMotion() throws {
        let sim = try recordedDancer()
        var clock = Clock()
        XCTAssertTrue(clock.run(sim, beat: 0.56, until: { $0.isDancingFromClips }))
        for _ in 0 ..< 50 { clock.tick(sim, beat: 0.56, drive: 1) }
        let positions = sim.skinPositions
        let velocities = sim.skinVelocities
        XCTAssertGreaterThan(velocities.map(\.length).max() ?? 0, 1, "the played frame has no motion")
        XCTAssertTrue(sim.grab(at: sim.skinCentroid))
        XCTAssertFalse(sim.isPlayingClip)
        XCTAssertEqual(sim.skinPositions, positions)
        XCTAssertEqual(sim.skinVelocities, velocities)
    }

    func testMusicStoppingFinishesTheLoopThenPhysicsTakesOver() throws {
        let sim = try recordedDancer()
        var clock = Clock()
        XCTAssertTrue(clock.run(sim, beat: 0.56, until: { $0.isDancingFromClips }))
        for _ in 0 ..< 40 { clock.tick(sim, beat: 0.56) }
        sim.hear(hearing: false, beat: 0.56)
        var frames = 0
        while sim.isDancingFromClips, frames < 120 {
            sim.advance(frameDt: 1.0 / 60)
            frames += 1
        }
        XCTAssertFalse(sim.isDancingFromClips)
        XCTAssertLessThanOrEqual(frames, 36, "he kept dancing after the music")
        let steps = sim.physicsSteps
        sim.advance(frameDt: 1.0 / 60)
        XCTAssertGreaterThan(sim.physicsSteps, steps)
    }

    /// The song ends: no kick comes on the next beat. He stops within 0.7 s
    /// of where that kick should have been, long before the speakers' 1.5 s
    /// of silence, and settles into his sit without springing up past it.
    func testAMissedKickEndsTheDanceSoonAndHeSettles() throws {
        for beat in [0.42, 0.56, 0.78] {
            let sim = try recordedDancer()
            let sit = sitHeight(sim)
            var clock = Clock()
            XCTAssertTrue(clock.run(sim, beat: beat, until: { $0.isDancingFromClips }))
            for _ in 0 ..< 120 { clock.tick(sim, beat: beat, drive: 1) }
            // The last kick was the last whole beat. Hearing holds on.
            let lastKick = floor(clock.time / beat) * beat
            var time = clock.time
            var ended: Double?
            var heights: [Double] = []
            while time < lastKick + beat + 2.0 {
                time += 1.0 / 60
                sim.hear(hearing: true, beat: beat, drive: 1, phase: -1, weight: 1, sinceKick: time - lastKick)
                sim.advance(frameDt: 1.0 / 60)
                if ended == nil, !sim.isDancingFromClips { ended = time }
                // His settle, before an idle take may begin a move of its own.
                if let ended, time < ended + 0.6 { heights.append(height(sim.renderState.outline)) }
            }
            let stop = try XCTUnwrap(ended, "beat \(beat): he kept dancing") - (lastKick + beat)
            XCTAssertLessThan(stop, 0.7, "beat \(beat): he danced \(stop) s past the end")
            let tallest = heights.max() ?? 0
            XCTAssertLessThan(tallest, sit + 2, "beat \(beat): he sprang up to \(tallest) after the dance (sit \(sit))")
            var step = 0.0
            for (a, b) in zip(heights, heights.dropFirst()) { step = max(step, abs(a - b)) }
            XCTAssertLessThan(step, 1.5, "beat \(beat): his height jumped \(step) pt in a frame after the dance")
        }
    }

    /// The formula dance still works behind the switch, until it is deleted.
    func testTheFormulaDanceStillPlaysWithTheSwitchOff() throws {
        let sim = SlimeSimulation(world: w, seed: 1)
        sim.useClips(try ClipLibrary.load(from: clipsRoot()), seed: 3)
        sim.usesRecordedDance = false
        sim.placeOnDock()
        var clock = Clock()
        for _ in 0 ..< 240 { clock.tick(sim, beat: 0.56) }
        XCTAssertFalse(sim.isDancingFromClips)
        XCTAssertNotNil(sim.lastDance)
    }

    // MARK: - Helpers

    /// A steady song: phase rises from 0 on each kick, the way `BeatMeter` reports it.
    private struct Clock {
        var time = 0.0

        mutating func tick(_ sim: SlimeSimulation, beat: Double, drive: Double = 0.8) {
            time += 1.0 / 60
            let phase = time / beat - floor(time / beat)
            sim.hear(hearing: true, beat: beat, drive: drive, phase: phase, weight: 1)
            sim.advance(frameDt: 1.0 / 60)
        }

        mutating func run(_ sim: SlimeSimulation, beat: Double, until done: (SlimeSimulation) -> Bool) -> Bool {
            for _ in 0 ..< 600 {
                tick(sim, beat: beat)
                if done(sim) { return true }
            }
            return false
        }
    }

    private func recordedFrames(_ sim: SlimeSimulation, beat: Double) -> Int {
        let bands = ClipStudio.danceBands.map(\.period)
        let band = bands.min { abs(log(beat / $0)) < abs(log(beat / $1)) }!
        return Int((band * 60).rounded())
    }

    private func recordedDancer() throws -> SlimeSimulation {
        let sim = SlimeSimulation(world: w, seed: 1)
        sim.useClips(try ClipLibrary.load(from: clipsRoot()), seed: 3)
        sim.usesRecordedDance = true
        sim.recordedDanceMove = "bounce"
        sim.placeOnDock()
        return sim
    }

    private func bounceCard() throws -> ClipCard {
        let library = try ClipLibrary.load(from: clipsRoot())
        return try XCTUnwrap(library.cards.first { $0.name == "dance-bounce" })
    }

    private func clipsRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/SlimeCore/Clips")
    }

    private func height(_ outline: [Vec2]) -> Double {
        let ys = outline.map(\.y)
        return (ys.max() ?? 0) - (ys.min() ?? 0)
    }

    /// His idle sit height, from the shipped still takes.
    private func sitHeight(_ sim: SlimeSimulation) -> Double {
        let library = try? ClipLibrary.load(from: clipsRoot())
        let card = library?.cards.first { $0.name == "stay-still" }
        let heights = card?.takes.flatMap { $0.frames.map { height($0.positions) } } ?? []
        return heights.reduce(0, +) / Double(max(heights.count, 1))
    }

    private func belly(_ sim: SlimeSimulation) -> Double {
        sim.skinPositions.map(\.y).min() ?? 0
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
