import XCTest
@testable import SlimeCore

/// The shipped dance: the director picks recorded moves from the song and
/// joins them without a pop.
final class DanceMixTests: XCTestCase {
    func testTheShippedAppDancesFromRecordings() throws {
        let sim = try dancer()
        XCTAssertTrue(sim.usesRecordedDance)
        var clock = Clock()
        for _ in 0 ..< 240 { clock.tick(sim, beat: 0.56, drive: 0.6) }
        XCTAssertTrue(sim.isDancingFromClips)
        XCTAssertNotNil(sim.danceMoveName)
        XCTAssertEqual(sim.displayBudget, .animate(fps: PresentationRate.minimum), "a dance draws at 30")
    }

    /// A song that goes quiet, grooves, drops and changes tempo: several
    /// moves, physics off, eyes inside, on his seat, every join smooth.
    func testASongWithShapeChangesMovesWithoutAPop() throws {
        let sim = try dancer()
        let restBelly = sim.skinPositions.map(\.y).min() ?? 0
        let seatX = sim.skinCentroid.x
        var clock = Clock()
        var names = Set<String>()
        var fastest = 0.0
        var previous: [Vec2]?
        let parts: [(beat: Double, drive: Double, seconds: Double)] = [
            (0.56, 0.15, 14), (0.56, 0.55, 18), (0.56, 0.95, 16), (0.43, 0.6, 14), (0.75, 0.4, 12),
        ]
        for part in parts {
            for _ in 0 ..< Int(part.seconds * 60) {
                let steps = sim.physicsSteps
                let was = sim.isDancingFromClips
                clock.tick(sim, beat: part.beat, drive: part.drive)
                guard sim.isDancingFromClips else { previous = nil; continue }
                if was { XCTAssertEqual(sim.physicsSteps, steps, "physics stepped during the dance") }
                if let name = sim.danceMoveName { names.insert(name) }
                let skin = sim.skinPositions
                if let previous {
                    fastest = max(fastest, zip(previous, skin).map { ($0 - $1).length }.max() ?? 0)
                }
                previous = skin
                let belly = skin.map(\.y).min() ?? 0
                XCTAssertGreaterThan(belly, restBelly - 1, "his belly sank into the Dock")
                if belly < restBelly + 0.5 {
                    XCTAssertLessThan(abs(sim.skinCentroid.x - seatX), 18, "he wandered off his seat")
                }
                let state = sim.renderState
                for eye in [state.face.left, state.face.right] {
                    XCTAssertTrue(inside(eye, state.outline), "an eye left his body during \(sim.danceMoveName ?? "")")
                }
            }
        }
        XCTAssertGreaterThanOrEqual(names.count, 5, "\(names)")
        XCTAssertTrue(names.contains("nod") || names.contains("sway"), "\(names)")
        XCTAssertTrue(names.contains("pump-hold") || names.contains("hop") || names.contains("pump-jump"), "\(names)")
        let switches = sim.danceSwitches
        XCTAssertGreaterThan(switches.count, 6)
        for change in switches {
            XCTAssertLessThan(change.step, 1.5, "\(change.from) to \(change.to): \(change.step) pt a frame on top of the move")
            XCTAssertLessThanOrEqual(change.step, fastest, "the join moved faster than any move")
        }
    }

    func testTheDanceEndsSoonAfterTheMusicAndSettles() throws {
        for drive in [0.2, 0.6, 0.95] {
            let sim = try dancer()
            var clock = Clock()
            for _ in 0 ..< 900 { clock.tick(sim, beat: 0.5, drive: drive) }
            XCTAssertTrue(sim.isDancingFromClips)
            let lastKick = floor(clock.time / 0.5) * 0.5
            var time = clock.time
            var ended: Double?
            while time < lastKick + 3 {
                time += 1.0 / 60
                sim.hear(hearing: true, beat: 0.5, drive: drive, phase: -1, weight: 1, sinceKick: time - lastKick)
                sim.advance(frameDt: 1.0 / 60)
                if ended == nil, !sim.isDancingFromClips { ended = time }
            }
            let stop = try XCTUnwrap(ended, "drive \(drive): he kept dancing") - (lastKick + 0.5)
            XCTAssertLessThan(stop, 0.8, "drive \(drive): he danced \(stop) s past the end")
        }
    }

    func testAGrabStopsTheMixAtOnce() throws {
        let sim = try dancer()
        var clock = Clock()
        for _ in 0 ..< 600 { clock.tick(sim, beat: 0.5, drive: 0.9) }
        XCTAssertTrue(sim.isDancingFromClips)
        XCTAssertTrue(sim.grab(at: sim.skinCentroid))
        XCTAssertFalse(sim.isDancingFromClips)
        let steps = sim.physicsSteps
        clock.tick(sim, beat: 0.5, drive: 0.9)
        XCTAssertGreaterThan(sim.physicsSteps, steps)
    }

    // MARK: - Helpers

    private struct Clock {
        var time = 0.0

        mutating func tick(_ sim: SlimeSimulation, beat: Double, drive: Double) {
            time += 1.0 / 60
            let phase = time / beat - floor(time / beat)
            sim.hear(hearing: true, beat: beat, drive: drive, phase: phase, weight: 1)
            sim.advance(frameDt: 1.0 / 60)
        }
    }

    private func dancer() throws -> SlimeSimulation {
        let sim = SlimeSimulation(world: w, seed: 1)
        sim.useClips(try ClipLibrary.load(from: clipsRoot()), seed: 3)
        sim.placeOnDock()
        return sim
    }

    private func clipsRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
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
