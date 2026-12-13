import XCTest
@testable import SlimeCore

final class SimulationTests: XCTestCase {
    func testFixedStepAccumulatorCapsSteps() {
        let sim = SlimeSimulation(world: w, seed: 1)
        sim.placeOnDock()
        sim.advance(frameDt: 1.0 / 60)
        XCTAssertEqual(sim.lastStepCount, 2)
        sim.advance(frameDt: 0.5)
        XCTAssertEqual(sim.lastStepCount, 12)
        XCTAssertGreaterThanOrEqual(sim.renderState.outline.map(\.y).min()!, 57) // never through the Dock (top 58)
    }

    func testHopsFromTheFloorOntoTheDock() {
        let sim = SlimeSimulation(world: w, seed: 2)
        sim.place(at: Vec2(600, 400))
        let dock = w.dock!
        XCTAssertLessThan(sim.renderState.centroid.x, dock.box.minX, "starts beside the Dock")
        advanceSim(sim, seconds: 14)
        let end = sim.renderState.centroid
        let top = dock.solidBox.maxY
        XCTAssertGreaterThan(end.y, top, "landed on the shelf, y \(end.y) top \(top)")
        XCTAssertGreaterThan(end.x, dock.box.minX + dock.cornerRadius)
        XCTAssertLessThan(end.x, dock.box.maxX - dock.cornerRadius)
        XCTAssertLessThan(sim.renderState.outline.map(\.y).min()! - top, 8)
    }

    /// Thrown into the far end of the screen that has no Dock. That wall
    /// faces home, so he must leave it and hop toward the Dock.
    func testThrownToTheFarScreenHeadsForTheDock() {
        let world = WorldGeometry(
            screens: [
                Box(0, 0, 900, 500),
                Box(900, 240, 1800, 1000),
            ],
            dock: DockShape(box: Box(1100, 240, 1500, 310), cornerRadius: 18, sink: 4)
        )
        let sim = SlimeSimulation(world: world, seed: 2)
        sim.place(at: Vec2(180, 200))
        let start = sim.renderState.centroid
        XCTAssertTrue(sim.grab(at: start))
        let frame = 1.0 / 60.0
        let steps = 8
        for i in 1 ... steps {
            sim.drag(to: start + Vec2(-140 * Double(i) / Double(steps), 0))
            sim.advance(frameDt: frame)
        }
        sim.release()
        advanceSim(sim, seconds: 10)
        XCTAssertGreaterThan(
            sim.renderState.centroid.x,
            start.x + 80,
            "he leaves the far end and heads for the Dock, x \(sim.renderState.centroid.x)"
        )
    }

    func testStartsSittingOnDock() {
        let sim = SlimeSimulation(world: w, seed: 1)
        sim.placeOnDock()
        for _ in 0 ..< 60 { sim.advance(frameDt: 1.0 / 60) }
        XCTAssertEqual(sim.renderState.outline.map(\.y).min()!, 58, accuracy: 1.5)
        XCTAssert((660 ... 1260).contains(sim.renderState.centroid.x))
    }

    func testRenderStateOutlineSmoothed() {
        let sim = SlimeSimulation(world: w, seed: 1)
        sim.placeOnDock()
        XCTAssertEqual(sim.renderState.outline.count, SoftBody.pointCount * 3)
    }

    func testSheenFacesUpperLeftLight() {
        let s = settledSim().renderState
        XCTAssertLessThan(s.sheen.x, s.centroid.x)
        XCTAssertGreaterThan(s.sheen.y, s.centroid.y)
    }

    func testShadowOnDockWhenSitting() {
        // His own mind now moves him on its own (an idle hop, a happy bounce, ...),
        // so the shadow is only snug once he settles back to a calm, resting moment.
        let sim = settledSim()
        waitUntilCalm(sim)
        let s = sim.renderState
        XCTAssertEqual(s.shadow!.groundY, 58, accuracy: 1)
        XCTAssertLessThan(s.shadow!.heightAbove, 1.5)
    }

    func testHitTestInsideJustOutsideAndOverDock() {
        let sim = settledSim()
        let r = sim.renderState
        XCTAssertTrue(sim.hitTest(r.centroid))
        XCTAssertFalse(sim.hitTest(Vec2(r.outline.map(\.x).max()! + 3, r.centroid.y)))
        XCTAssertFalse(sim.hitTest(Vec2(r.centroid.x, 60))) // inside his sunk bottom AND the Dock frame → click-through
    }

    func testWorldChangeReprojectsBody() {
        let sim = settledSim()
        sim.setWorld(WorldGeometry(screens: [Box(minX: -1496, minY: -272, maxX: 0, maxY: 695)], dock: nil))
        sim.advance(frameDt: 1.0 / 60)
        let c = sim.renderState.centroid
        XCTAssert(Box(minX: -1496, minY: -272, maxX: 0, maxY: 695).contains(c))
    }

    func testWorldChangeKeepsARealBody() {
        let sim = settledSim()
        let laptop = Box(minX: -1496, minY: -272, maxX: 0, maxY: 695)
        sim.setWorld(WorldGeometry(screens: [laptop], dock: nil))
        let r = sim.renderState
        let minX = r.outline.map(\.x).min()!
        let maxX = r.outline.map(\.x).max()!
        XCTAssertGreaterThan(maxX - minX, 20)
        XCTAssertLessThan(r.centroid.x, -1)
        XCTAssert(laptop.contains(r.centroid))
    }

    // MARK: - The mind, wired in

    func testPointerInDockDucksHim() {
        let sim = settledSim()
        waitUntilCalm(sim)
        let before = outlineHeight(sim)

        let home = sim.renderState.centroid
        let dock = w.dock!.box
        sim.setPointer(Vec2(home.x - 30, (dock.minY + dock.maxY) / 2))
        advanceSim(sim, seconds: 1.2)
        let moved = sim.renderState.centroid.x - home.x
        XCTAssertGreaterThan(moved, 8, "a few hops aside")
        // Thirty points away is the high hop, whose sideways push is 220.
        XCTAssertLessThan(moved, 250, "one hop aside, not a run along the Dock")
        XCTAssertGreaterThan(outlineHeight(sim), before * 0.7, "a jump, not a flatten")
    }

    func testNoDuckWhenOffTheDock() {
        let sim = settledSim()
        sim.place(at: Vec2(300, 300)) // the floor of screen 0, off the Dock (660...1260)
        let before = outlineHeight(sim)

        sim.setPointer(w.dock!.box.center)
        advanceSim(sim, seconds: 0.6)
        XCTAssertFalse(sim.isDucking)
        // He hops home on his own. That is a squash-then-push, not a duck held flat.
        XCTAssertGreaterThan(outlineHeight(sim), before * 0.55)
    }

    func testLongDuckStaysPutAndStill() {
        let sim = settledSim()
        waitUntilCalm(sim)
        let home = sim.renderState.centroid
        let dock = w.dock!.box
        sim.setPointer(Vec2(home.x - 30, (dock.minY + dock.maxY) / 2))
        advanceSim(sim, seconds: 2)
        let landed = sim.renderState.centroid
        let moved = abs(landed.x - home.x)
        XCTAssertGreaterThan(moved, 8, "the hops actually move him")
        XCTAssertLessThan(moved, 280, "he does not flee across the Dock")

        sim.setPointer(Vec2(home.x - 400, (dock.minY + dock.maxY) / 2))
        advanceSim(sim, seconds: 1.2)
        XCTAssertLessThan(abs(sim.renderState.centroid.x - landed.x), 25, "once the pointer is far, he stops")
    }

    /// A hard drop from this Dock, with this world's gravity, needs almost
    /// his full throw speed to land hard enough to splat, which also grazes
    /// the ceiling on the way up (setting `hurt`). A settling micro-bounce
    /// right after the splat lands used to be able to wipe its recovery
    /// (controller ruling R16); this checks the rendered `faceKind` itself
    /// carries the full sequence through regardless.
    func testHardDropShowsDizzyThenOuch() {
        let sim = settledSim()
        waitUntilCalm(sim)
        let start = sim.renderState.centroid
        XCTAssertTrue(sim.grab(at: start))

        let frame = 1.0 / 60.0
        let steps = Int((0.3 / frame).rounded())
        for i in 1 ... steps {
            sim.drag(to: start + Vec2(0, 520 * Double(i) / Double(steps)))
            sim.advance(frameDt: frame)
            assertEyesInside(sim)
        }
        sim.release()

        var sawDizzy = false
        var sawDizzyThenOuch = false
        var lastKind = sim.renderState.faceKind
        for _ in 0 ..< Int(5.0 / frame) {
            sim.advance(frameDt: frame)
            let r = sim.renderState
            if r.faceKind == .dizzy { sawDizzy = true }
            if sawDizzy, r.faceKind == .ouch { sawDizzyThenOuch = true }
            lastKind = r.faceKind
            assertEyesInside(sim)
        }
        XCTAssertTrue(sawDizzyThenOuch, "dizzy, then ouch, on the way back from a hard drop")
        XCTAssertEqual(lastKind, .content, "settled back to content")
    }

    func testGrabMidHopCancelsPoseAndHop() {
        let sim = settledSim()
        waitUntilCalm(sim)
        sim.startIdle(.excitedHop)
        advanceSim(sim, seconds: 0.05) // mid squash, before the 0.12 s hop lands

        let grabPoint = sim.renderState.centroid
        XCTAssertTrue(sim.grab(at: grabPoint))
        var worstRise = 0.0
        for _ in 0 ..< 30 {
            sim.drag(to: grabPoint)
            sim.advance(frameDt: 1.0 / 60)
            worstRise = max(worstRise, sim.renderState.centroid.y - grabPoint.y)
        }
        XCTAssertLessThanOrEqual(worstRise, 2, "the cancelled hop never pushed him above the hand")
        XCTAssertEqual(sim.mind.behaviorPoseGoal, .neutral)
    }

    func testWorldChangeMidHopResets() {
        let sim = settledSim()
        waitUntilCalm(sim)
        sim.startIdle(.excitedHop)
        sim.advance(frameDt: 1.0 / 60) // still mid squash
        XCTAssertEqual(sim.mind.activity, .hopping)

        var movedDock = w.dock!
        movedDock.box = Box(
            movedDock.box.minX + 300, movedDock.box.minY,
            movedDock.box.maxX + 300, movedDock.box.maxY
        )
        sim.setWorld(WorldGeometry(screens: w.screens, dock: movedDock))

        XCTAssertEqual(sim.mind.activity, .idle)
        XCTAssertEqual(sim.mind.behaviorPoseGoal, .neutral)

        // The bar slid out from under him, so a later hop toward it is a new
        // trip home. The cancelled hop would have been straight up.
        var straightUp = false
        for _ in 0 ..< Int(0.25 * 60) {
            sim.advance(frameDt: 1.0 / 60)
            if sim.lastMindPush.y > 1, abs(sim.lastMindPush.x) < 1 {
                straightUp = true
            }
        }
        XCTAssertFalse(straightUp, "the hop that was in progress must not fire after the world changes")
    }

    func testLongIdleStaysOnTheDockAndNeverLoops() {
        let sim = SlimeSimulation(world: w, seed: 11)
        sim.placeOnDock()
        let dockBox = w.dock!.box

        var heights: [Double] = []
        var times: [Double] = []
        let frame = 1.0 / 60.0
        let sampleEvery = 0.25
        var sinceSample = 0.0
        var t = 0.0
        while t < 600 {
            sim.advance(frameDt: frame)
            t += frame
            sinceSample += frame
            guard sinceSample >= sampleEvery else { continue }
            sinceSample -= sampleEvery

            let r = sim.renderState
            XCTAssertTrue(r.centroid.x.isFinite && r.centroid.y.isFinite, "at \(t)s")
            XCTAssertTrue(r.outline.allSatisfy { $0.x.isFinite && $0.y.isFinite }, "at \(t)s")
            XCTAssertTrue((dockBox.minX ... dockBox.maxX).contains(r.centroid.x), "left the Dock at \(t)s")
            assertEyesInside(sim, "at \(t)s")

            heights.append(r.bounds.height)
            times.append(t)
        }

        var gaps: [Double] = []
        var lastMaxTime: Double?
        for i in 1 ..< heights.count - 1 where heights[i] > heights[i - 1] && heights[i] >= heights[i + 1] {
            if let last = lastMaxTime { gaps.append(times[i] - last) }
            lastMaxTime = times[i]
        }
        XCTAssertGreaterThan(gaps.count, 5, "need enough local maxima to judge variety")
        let mean = gaps.reduce(0, +) / Double(gaps.count)
        XCTAssertGreaterThan(stddev(gaps) / mean, 0.15, "a real mix, not a loop")
    }

    func testRenderStateCarriesFaceAndFadedProps() {
        let sim = settledSim()
        waitUntilCalm(sim)
        sim.startIdle(.nap)
        advanceSim(sim, seconds: 0.3) // past the face swap into .sleepy

        let r = sim.renderState
        XCTAssertEqual(r.faceKind, .sleepy)
        XCTAssertFalse(r.props.isEmpty)
        for p in r.props {
            XCTAssertLessThanOrEqual(p.alpha, 1 - r.faceSwap + 1e-9)
        }
    }

    func testCalmOnlyWhenRestingFree() {
        let sim = settledSim()
        var sawCalm = false
        for _ in 0 ..< 180 {
            sim.advance(frameDt: 1.0 / 60)
            if sim.isCalm {
                sawCalm = true
                break
            }
        }
        XCTAssertTrue(sawCalm, "should settle calm within 3 s")
    }

    func testBellySitsOnTheDock() {
        let sim = settledSim()
        advanceSim(sim, seconds: 2)
        let dockTop = w.dock!.solidBox.maxY
        let belly = sim.renderState.outline.map(\.y).min()!
        XCTAssertLessThan(belly - dockTop, 0.75, "belly floats \(belly - dockTop) pt above the Dock")
        XCTAssertGreaterThan(belly - dockTop, -3, "belly sank \(dockTop - belly) pt into the Dock")
    }

    func testScreenCornerLeavesAlmostNoAir() {
        let screen = Box(0, 0, 800, 600)
        let sim = SlimeSimulation(world: WorldGeometry(screens: [screen], dock: nil), seed: 1)
        sim.place(at: Vec2(80, 80))
        let start = sim.renderState.centroid
        XCTAssertTrue(sim.grab(at: start))
        sim.drag(to: Vec2(8, 8))
        advanceSim(sim, seconds: 1.5)
        let outline = sim.renderState.outline
        let minX = outline.map(\.x).min()! - screen.minX
        let minY = outline.map(\.y).min()! - screen.minY
        XCTAssertLessThan(minX, 2, "left-wall air \(minX) pt")
        XCTAssertLessThan(minY, 2, "floor air \(minY) pt")
    }

    func testGrabbedSlimeIsNotCalm() {
        let held = settledSim()
        waitUntilCalm(held)
        let grabPoint = held.renderState.centroid
        XCTAssertTrue(held.grab(at: grabPoint))
        for _ in 0 ..< 180 {
            held.drag(to: grabPoint)
            held.advance(frameDt: 1.0 / 60)
            XCTAssertFalse(held.isCalm)
        }
    }

    // MARK: - Helpers

    private func advanceSim(_ sim: SlimeSimulation, seconds: Double, frame: Double = 1.0 / 60) {
        for _ in 0 ..< Int((seconds / frame).rounded()) {
            sim.advance(frameDt: frame)
        }
    }

    /// Advances until `sim.isCalm`, or fails if `max` seconds pass first.
    private func waitUntilCalm(
        _ sim: SlimeSimulation,
        max: Double = 6,
        frame: Double = 1.0 / 60,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        var waited = 0.0
        while !sim.isCalm, waited < max {
            sim.advance(frameDt: frame)
            waited += frame
        }
        XCTAssertTrue(sim.isCalm, "never became calm", file: file, line: line)
    }

    /// His actual visible height, from the outline; controller ruling R19
    /// accepts this instead of padded `renderState.bounds` for duck depth.
    /// `renderState.bounds` adds
    /// a fixed cosmetic margin (for the glow) on top of this, which would
    /// hide a squash: at this radius, that margin alone is bigger than the
    /// whole gap a squash of 0.5 (his duck, and the most Pose allows) can
    /// ever close.
    private func outlineHeight(_ sim: SlimeSimulation) -> Double {
        let ys = sim.renderState.outline.map(\.y)
        return ys.max()! - ys.min()!
    }

    private func assertEyesInside(_ sim: SlimeSimulation, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        let r = sim.renderState
        for p in ellipseSamples(r.face) {
            XCTAssertTrue(pointInPolygon(p, r.outline), "eye outside body \(message)", file: file, line: line)
        }
    }
}
