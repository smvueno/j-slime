import XCTest
@testable import SlimeCore

/// Feel checks for the soft-body physics. The numbers come from the soft-body
/// lab (`scripts/softbody-lab/`), which runs the same rules at the same
/// substep length. If one fails, tune `SoftBodyParams` or `SlimeMaterial`,
/// not the thresholds: they encode what the owner asked for.
final class PhysicsTests: XCTestCase {
    private let dt = 1.0 / 120.0

    // MARK: Resting

    func testSettlesSnugAndWideOnTheFloor() {
        let body = settled()
        let wide = body.bounds.width / body.bounds.height
        XCTAssert((1.45 ... 1.85).contains(wide), "rest width/height \(wide), owner wants about 1.65")
        XCTAssertEqual(body.bounds.minY, 1, accuracy: 1, "sits on the floor")
        XCTAssertEqual(body.centroid.x, 500, accuracy: 1, "does not drift while resting")
    }

    func testRestingDoesNotShiver() {
        let body = settled()
        var worst = 0.0
        for _ in 0 ..< 120 {
            body.step(dt: dt, world: softBodyTestWorld)
            worst = max(worst, wobbleSpeed(body))
        }
        XCTAssertLessThan(worst, 2)
    }

    func testFallsUnderGravity() {
        let body = SoftBody(center: Vec2(500, 600), radius: 26)
        let start = body.centroid.y
        run(body, seconds: 0.2)
        let ideal = 0.5 * SoftBodyParams().weight * 0.2 * 0.2
        XCTAssertEqual(start - body.centroid.y, ideal, accuracy: ideal * 0.04)
    }

    // MARK: Hits

    func testHarderWallHitSquashesMore() {
        let soft = wallHit(speed: 1200)
        let hard = wallHit(speed: 2600)
        XCTAssertGreaterThan(hard.flattest, soft.flattest + 0.15)
        XCTAssertGreaterThan(soft.flattest, 1.4, "even a soft hit spreads him on the wall")
    }

    func testBarelyBouncesOffAWall() {
        for speed in [1200.0, 2600.0] {
            let hit = wallHit(speed: speed)
            XCTAssertLessThan(hit.rebound, speed * 0.15, "slime should not bounce like rubber")
        }
    }

    /// The Dock grows sideways into him (magnified icons). He hops off on a
    /// short flight, and does not get launched across the screen.
    func testDockGrowingIntoHisSideNudgesInsteadOfFlinging() {
        let screen = Box(0, 0, 1200, 800)
        let beside = WorldGeometry(
            screens: [screen],
            dock: DockShape(box: Box(100, 0, 400, 70), cornerRadius: 18, sink: 4)
        )
        let body = SoftBody(center: Vec2(460, 90), radius: 26)
        for _ in 0 ..< 180 {
            body.step(dt: dt, world: beside)
        }
        let start = body.centroid
        // A shallow bite: the side face is closer than the top, so he is hit sideways.
        let hitting = WorldGeometry(
            screens: [screen],
            dock: DockShape(box: Box(100, 0, start.x + 8, 70), cornerRadius: 18, sink: 4)
        )
        var peak = 0.0
        var far = start
        var highest = start.y
        for _ in 0 ..< 90 {
            body.step(dt: dt, world: hitting)
            peak = max(peak, body.velocity.length)
            highest = max(highest, body.centroid.y)
            if abs(body.centroid.x - start.x) > abs(far.x - start.x) { far = body.centroid }
        }
        let traveled = abs(far.x - start.x)
        let rise = highest - start.y
        XCTAssert((180 ... 380).contains(traveled), "side flight traveled \(traveled) at \(peak)")
        XCTAssert((40 ... 110).contains(rise), "side flight rose \(rise)")
        let deepest = body.positions.map { hitting.slimeClearance($0) }.min()!
        XCTAssertGreaterThan(deepest, 0.5, "ends clear of the Dock")
    }

    func testRecoversHisShapeAfterAHit() {
        let body = SoftBody(center: Vec2(800, 400), radius: 26)
        body.setVelocity(Vec2(2600, 0))
        run(body, seconds: 3)
        let wide = body.bounds.width / body.bounds.height
        XCTAssert((1.45 ... 1.85).contains(wide), "back to his resting shape, got \(wide)")
        XCTAssertEqual(body.area / body.restArea, 1, accuracy: 0.02)
    }

    func testCeilingHitFallsBackDown() {
        let body = SoftBody(center: Vec2(500, 500), radius: 26)
        body.setVelocity(Vec2(0, 2600))
        var touched = false
        for _ in 0 ..< 360 {
            body.step(dt: dt, world: softBodyTestWorld)
            if body.contactCount(kind: .ceiling) > 0 { touched = true }
        }
        XCTAssertTrue(touched)
        XCTAssertEqual(body.bounds.minY, 1, accuracy: 1.5, "ends on the floor")
    }

    func testThrowIntoACornerSettlesSmoothly() {
        let body = SoftBody(center: Vec2(700, 500), radius: 26)
        body.setVelocity(Vec2(1900, 1700))
        var sharpest = 180.0
        for _ in 0 ..< 480 {
            body.step(dt: dt, world: softBodyTestWorld)
            sharpest = min(sharpest, sharpestBend(body))
        }
        XCTAssertGreaterThan(sharpest, 100)
        XCTAssertLessThan(wobbleSpeed(body), 2)
        XCTAssertEqual(body.area / body.restArea, 1, accuracy: 0.02)
    }

    // MARK: Sliding

    func testGripChangesHowFarHeSlides() {
        let slippery = slideDistance(grip: SoftBodyParams.gripRange.lowerBound)
        let sticky = slideDistance(grip: SoftBodyParams.gripRange.upperBound)
        XCTAssertGreaterThan(slippery, sticky * 2)
    }

    // MARK: Dock end

    func testSlidesOffTheDockEndWhenMostlyOver() {
        let body = SoftBody(center: Vec2(1272, 85), radius: 26)
        runOnOwnerLayout(body, seconds: 4)
        XCTAssertLessThan(body.centroid.y, 40, "falls to the floor beside the Dock")
        XCTAssertGreaterThan(body.centroid.x, 1260)
    }

    func testHangsOnTheDockEndWhenOnlyALittleIsOver() {
        let body = SoftBody(center: Vec2(1236, 85), radius: 26)
        runOnOwnerLayout(body, seconds: 4)
        XCTAssertGreaterThan(body.bounds.maxX, 1262, "part of him droops past the end")
        XCTAssertGreaterThan(body.centroid.y, 58, "but he stays on the Dock")
    }

    // MARK: Flying

    func testFlightStretchLeansIntoTheThrow() {
        XCTAssertGreaterThan(longestFlightStretch(SoftBodyParams(flightStretch: 0.3)), 1.4)
        XCTAssertLessThan(longestFlightStretch(SoftBodyParams(flightStretch: 0)), 1.08,
                          "real physics: no stretch in free flight")
    }

    // MARK: Hand

    func testGrabDoesNotJump() {
        let body = settled()
        let before = body.centroid
        XCTAssertTrue(body.grab(at: before))
        body.step(dt: dt, world: softBodyTestWorld)
        XCTAssertLessThan((body.centroid - before).length, 1.5)
    }

    func testGrabOnlyOnHisBody() {
        let body = settled()
        XCTAssertFalse(body.grab(at: body.centroid + Vec2(200, 0)))
        XCTAssertTrue(body.grab(at: body.centroid))
    }

    func testReleaseKeepsTheThrow() {
        let body = SoftBody(center: Vec2(300, 400), radius: 26)
        XCTAssertTrue(body.grab(at: body.centroid))
        var target = body.centroid
        for _ in 0 ..< 24 {
            target = target + Vec2(1500 * dt, 0)
            body.drag(to: target)
            body.step(dt: dt, world: softBodyTestWorld)
        }
        body.release()
        let speed = avgVelocity(body).x
        XCTAssertGreaterThan(speed, 750)
        XCTAssertLessThanOrEqual(avgVelocity(body).length, SlimeMaterial.maxThrowSpeed + 1)
    }

    func testShakeStretchesWithoutCorners() {
        let body = settled()
        XCTAssertTrue(body.grab(at: body.centroid))
        let center = body.centroid + Vec2(0, 200)
        var sharpest = 180.0
        var smallest = 1.0
        var longest = 1.0
        for k in 0 ..< 200 {
            let t = Double(k) * dt
            let target = t < 0.3 ? body.centroid + (center - body.centroid) * 0.2
                : center + Vec2(90 * sin(2 * Double.pi * 4 * t), 0)
            body.drag(to: target)
            body.step(dt: dt, world: softBodyTestWorld)
            sharpest = min(sharpest, sharpestBend(body))
            smallest = min(smallest, body.area / body.restArea)
            longest = max(longest, body.bounds.width / body.bounds.height,
                          body.bounds.height / body.bounds.width)
        }
        XCTAssertGreaterThan(sharpest, 120, "stays one smooth piece")
        XCTAssertGreaterThan(smallest, 0.97, "keeps his size")
        XCTAssertGreaterThan(longest, 1.1, "but he does stretch")
    }

    func testDraggingIntoTheFloorIsSteady() {
        assertSteadyDrag(to: Vec2(500, -200), "floor")
    }

    func testDraggingIntoTheCeilingIsSteady() {
        assertSteadyDrag(to: Vec2(500, 1000), "ceiling")
    }

    func testDraggingIntoACornerIsSteady() {
        assertSteadyDrag(to: Vec2(1100, -100), "corner")
    }

    // MARK: Safety

    func testEverySettingIsSafeAtBothEnds() {
        for slider in TuningSlider.all {
            for value in [slider.lower, slider.upper] {
                var params = SoftBodyParams()
                slider.write(&params, value)
                let report = rough(params)
                let label = "\(slider.id) = \(value)"
                XCTAssertGreaterThan(report.sharpest, 95, label)
                XCTAssert((0.93 ... 1.03).contains(report.smallestSize), "\(label) size \(report.smallestSize)")
                XCTAssertGreaterThan(report.deepest, -0.5, "\(label) went into a wall")
            }
        }
    }

    func testNoNaNUnderAnExtremeThrow() {
        let body = settled()
        body.setVelocity(Vec2(1e6, -1e6))
        run(body, seconds: 1)
        XCTAssert(body.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        XCTAssert(body.positions.allSatisfy { softBodyTestWorld.slimeClearance($0) > -1 })
    }

    func testParamsAreAlwaysClamped() {
        let body = settled()
        body.params = SoftBodyParams(grip: 9, weight: -5)
        XCTAssertEqual(body.params.grip, SoftBodyParams.gripRange.upperBound)
        XCTAssertEqual(body.params.weight, SoftBodyParams.weightRange.lowerBound)
    }

    // MARK: - Helpers

    private func wallHit(speed: Double) -> (flattest: Double, rebound: Double) {
        let body = SoftBody(center: Vec2(800, 400), radius: 26)
        body.setVelocity(Vec2(speed, 0))
        var flattest = 0.0
        var rebound = 0.0
        for _ in 0 ..< 120 {
            body.step(dt: dt, world: softBodyTestWorld)
            flattest = max(flattest, body.bounds.height / body.bounds.width)
            rebound = max(rebound, -avgVelocity(body).x)
        }
        return (flattest, rebound)
    }

    private func slideDistance(grip: Double) -> Double {
        let body = SoftBody(center: Vec2(300, 300), radius: 26, params: SoftBodyParams(grip: grip))
        run(body, seconds: 2)
        let start = body.centroid.x
        body.setVelocity(avgVelocity(body) + Vec2(600, 0))
        run(body, seconds: 2)
        return body.centroid.x - start
    }

    private func longestFlightStretch(_ params: SoftBodyParams) -> Double {
        let body = SoftBody(center: Vec2(100, 400), radius: 26, params: params)
        body.setVelocity(Vec2(2600, 0))
        var longest = 0.0
        for _ in 0 ..< 30 {
            body.step(dt: dt, world: softBodyTestWorld)
            let v = avgVelocity(body)
            guard v.length > 1 else { continue }
            let along = v.normalized
            let across = along.perp
            let c = body.centroid
            let a = body.positions.map { ($0 - c).dot(along) }
            let b = body.positions.map { ($0 - c).dot(across) }
            let ratio = (a.max()! - a.min()!) / (b.max()! - b.min()!)
            longest = max(longest, ratio)
        }
        return longest
    }

    private func assertSteadyDrag(to target: Vec2, _ label: String) {
        let body = settled()
        XCTAssertTrue(body.grab(at: body.centroid))
        var shiver = 0.0
        var smallest = 1.0
        var deepest = Double.infinity
        var sharpest = 180.0
        for k in 0 ..< 240 {
            body.drag(to: target)
            body.step(dt: dt, world: softBodyTestWorld)
            if k > 120 { shiver = max(shiver, wobbleSpeed(body)) }
            smallest = min(smallest, body.area / body.restArea)
            deepest = min(deepest, body.positions.map { softBodyTestWorld.slimeClearance($0) }.min()!)
            sharpest = min(sharpest, sharpestBend(body))
        }
        XCTAssertLessThan(shiver, 20, "\(label): no jitter while held against it")
        XCTAssertGreaterThan(smallest, 0.96, "\(label): not crushed")
        XCTAssertGreaterThan(deepest, 0.5, "\(label): never inside it")
        XCTAssertGreaterThan(sharpest, 120, "\(label): no sharp corners")
    }

    /// A rough day for him: a wall hit, a shake, and a shove into a corner.
    private func rough(_ params: SoftBodyParams) -> (sharpest: Double, smallestSize: Double, deepest: Double) {
        var sharpest = 180.0
        var smallest = 1.0
        var deepest = Double.infinity
        func watch(_ body: SoftBody) {
            sharpest = min(sharpest, sharpestBend(body))
            smallest = min(smallest, body.area / body.restArea)
            deepest = min(deepest, body.positions.map { softBodyTestWorld.slimeClearance($0) }.min()!)
        }
        let thrown = SoftBody(center: Vec2(700, 400), radius: 26, params: params)
        thrown.setVelocity(Vec2(2600, 300))
        for _ in 0 ..< 240 {
            thrown.step(dt: dt, world: softBodyTestWorld)
            watch(thrown)
        }
        let held = SoftBody(center: Vec2(500, 300), radius: 26, params: params)
        run(held, seconds: 1)
        _ = held.grab(at: held.centroid)
        let center = held.centroid + Vec2(0, 200)
        for k in 0 ..< 200 {
            let t = Double(k) * dt
            held.drag(to: center + Vec2(90 * sin(2 * Double.pi * 4 * t), 0))
            held.step(dt: dt, world: softBodyTestWorld)
            watch(held)
        }
        for _ in 0 ..< 120 {
            held.drag(to: Vec2(1100, -100))
            held.step(dt: dt, world: softBodyTestWorld)
            watch(held)
        }
        return (sharpest, smallest, deepest)
    }

    private func runOnOwnerLayout(_ body: SoftBody, seconds: Double) {
        for _ in 0 ..< Int((seconds / dt).rounded()) {
            body.step(dt: dt, world: w)
        }
    }

    /// How fast his skin moves relative to his own middle.
    private func wobbleSpeed(_ body: SoftBody) -> Double {
        let mean = avgVelocity(body)
        let total = body.velocities.reduce(0.0) { $0 + ($1 - mean).length }
        return total / Double(max(body.velocities.count, 1))
    }

    /// The sharpest bend along his outline, in degrees. 180 is flat.
    private func sharpestBend(_ body: SoftBody) -> Double {
        let p = body.positions
        let n = p.count
        var sharpest = 180.0
        for i in 0 ..< n {
            let a = p[(i - 1 + n) % n] - p[i]
            let b = p[(i + 1) % n] - p[i]
            let la = a.length
            let lb = b.length
            guard la > 1e-9, lb > 1e-9 else { continue }
            let cosine = min(max(a.dot(b) / (la * lb), -1), 1)
            sharpest = min(sharpest, acos(cosine) * 180 / Double.pi)
        }
        return sharpest
    }
}
