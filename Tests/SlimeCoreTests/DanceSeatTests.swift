import XCTest
@testable import SlimeCore

final class DanceSeatTests: XCTestCase {
    func testHearingKeepsOneBlobAndADanceSample() {
        let sim = seatedDancer()
        let blob = sim.renderState.outline.count
        XCTAssertEqual(blob, SoftBody.pointCount * 3)
        let home = sim.renderState.centroid
        sim.setPointer(home + Vec2(180, 30))

        let stepsBefore = sim.physicsSteps
        for _ in 0 ..< 12 {
            sim.advance(frameDt: 1.0 / 60)
        }

        let sample = sim.lastDance
        XCTAssertNotNil(sample?.move)
        XCTAssertFalse(sim.isGrabbed)
        XCTAssertEqual(sim.mind.activity, .idle)
        XCTAssertEqual(sim.renderState.outline.count, blob)
        XCTAssertEqual(sim.physicsSteps, stepsBefore, "the soft body stepped during the dance")
        XCTAssertEqual(sim.mind.face.look.x, sample?.look.x ?? 999, accuracy: 1e-6)
        XCTAssertEqual(sim.mind.face.look.y, sample?.look.y ?? 999, accuracy: 1e-6)
    }

    func testMediumBeatLiftsHimWithoutDroppingTheDance() {
        let sim = seatedDancer()
        let blob = sim.renderState.outline.count
        var sawLift = false
        for _ in 0 ..< 400 {
            sim.advance(frameDt: 1.0 / 60)
            let sample = sim.lastDance
            XCTAssertNotNil(sample, "the hop left the dance")
            XCTAssertFalse(sim.isGrabbed)
            XCTAssertEqual(sim.renderState.outline.count, blob)
            if let sample, sample.hopY > 1 {
                sawLift = true
                XCTAssertEqual(sample.move, .hops)
            }
        }
        XCTAssertTrue(sawLift, "a medium beat never lifted him")
        XCTAssertEqual(sim.physicsSteps, 0)
    }

    func testDanceLetsGoOfASleepyFace() {
        let sim = SlimeSimulation(world: w, seed: 1)
        sim.placeOnDock()
        sim.hear(hearing: false, beat: 0.80)
        sim.startIdle(.nap)
        for _ in 0 ..< 20 {
            sim.advance(frameDt: 1.0 / 60)
        }
        XCTAssertEqual(sim.mind.face.kind, .sleepy)

        sim.hear(hearing: true, beat: 0.80)
        for _ in 0 ..< 30 {
            sim.advance(frameDt: 1.0 / 60)
        }
        XCTAssertEqual(sim.mind.face.kind, .content)
        XCTAssertEqual(sim.mind.face.wanted, .content)
        XCTAssertNotNil(sim.lastDance)
    }

    func testADropLandsBeforeTheDanceTakesHisShape() {
        let sim = SlimeSimulation(world: w, seed: 1)
        sim.placeOnDock()
        sim.hear(hearing: true, beat: 0.50, phase: 0)
        let round = shapeRatio(sim)
        XCTAssertTrue(sim.grab(at: sim.renderState.centroid))
        let lifted = sim.renderState.centroid + Vec2(0, 280)
        for _ in 0 ..< 12 {
            sim.drag(to: lifted)
            sim.advance(frameDt: 1.0 / 60)
        }
        sim.release()

        var tallest = round
        var started = false
        var ratioAtStart = 0.0
        for _ in 0 ..< 360 {
            sim.advance(frameDt: 1.0 / 60)
            let ratio = shapeRatio(sim)
            if sim.lastDance == nil {
                tallest = max(tallest, ratio)
                continue
            }
            started = true
            ratioAtStart = ratio
            break
        }
        XCTAssertGreaterThan(tallest, round + 0.2, "he never left his sit")
        XCTAssertTrue(started, "the dance never began after the landing")
        XCTAssertEqual(ratioAtStart, round, accuracy: 0.06, "kept a stretched shape \(ratioAtStart), sit \(round)")
    }

    func testDanceSheenDoesNotFlicker() {
        let sim = seatedDancer()
        let beat = 0.36
        var phase = 0.0
        func tick() {
            phase += (1.0 / 60) / beat
            sim.hear(hearing: true, beat: beat, drive: 1, phase: phase, weight: 1.4)
            sim.advance(frameDt: 1.0 / 60)
        }
        for _ in 0 ..< 300 {
            tick()
            _ = sim.renderState
        }
        XCTAssertEqual(sim.lastDance?.move, .hops)
        var previous = sim.renderState.sheen - sim.renderState.centroid
        var maxStep = 0.0
        var flips = 0
        var lastStep = Vec2.zero
        for _ in 0 ..< 240 {
            tick()
            let state = sim.renderState
            let offset = state.sheen - state.centroid
            let step = offset - previous
            let distance = step.length
            maxStep = max(maxStep, distance)
            if distance > 2, lastStep.length > 2, step.dot(lastStep) < 0 { flips += 1 }
            if distance > 0.2 { lastStep = step }
            previous = offset
            XCTAssertLessThan(offset.x, 0, "shine left the upper-left shoulder")
            XCTAssertGreaterThan(offset.y, 0, "shine dropped below the middle")
        }
        XCTAssertLessThan(maxStep, 8, "shine jumped \(maxStep) pt in one frame")
        // A hop lifts the crown and sets it down, about one turn per kick.
        // Darting across his face would be many turns inside a single beat.
        XCTAssertLessThan(flips, 18, "shine darted \(flips) times")
    }

    func testGrabClearsTheDance() {
        let sim = seatedDancer()
        for _ in 0 ..< 8 {
            sim.advance(frameDt: 1.0 / 60)
        }
        XCTAssertNotNil(sim.lastDance)
        XCTAssertTrue(sim.grab(at: sim.renderState.centroid))
        XCTAssertNil(sim.lastDance)
        sim.advance(frameDt: 1.0 / 60)
        XCTAssertNil(sim.lastDance)
        XCTAssertTrue(sim.isGrabbed)
    }

    private func shapeRatio(_ sim: SlimeSimulation) -> Double {
        let outline = sim.renderState.outline
        let minY = outline.map(\.y).min() ?? 0
        let maxY = outline.map(\.y).max() ?? 0
        let minX = outline.map(\.x).min() ?? 0
        let maxX = outline.map(\.x).max() ?? 0
        return (maxY - minY) / max(maxX - minX, 1)
    }

    private func seatedDancer() -> SlimeSimulation {
        let sim = SlimeSimulation(world: w, seed: 1)
        sim.placeOnDock()
        sim.hear(hearing: true, beat: 0.50)
        return sim
    }
}
