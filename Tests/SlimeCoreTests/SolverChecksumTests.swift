import XCTest
@testable import SlimeCore

/// Pins the solver's exact numbers. A speed-up of the solver loops must not
/// change a single bit of where he ends up.
final class SolverChecksumTests: XCTestCase {
    func testFixedScenarioMatchesTheRecordedChecksum() {
        let world = WorldGeometry(
            screens: [Box(0, 0, 1200, 800)],
            dock: DockShape(box: Box(200, 0, 1000, 70), cornerRadius: 18, sink: 4)
        )
        let body = SoftBody(center: Vec2(600, 200), radius: 26)
        let dt = 1.0 / 120.0
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        func mix(_ value: Double) {
            hash ^= value.bitPattern
            hash = hash &* 0x0000_0100_0000_01b3
        }
        func record() {
            for p in body.positions { mix(p.x); mix(p.y) }
            for v in body.velocities { mix(v.x); mix(v.y) }
        }

        // Fall onto the Dock and sit, posed.
        body.pose = Pose(squash: 0.3, lean: 0.2)
        for _ in 0 ..< 600 { body.step(dt: dt, world: world) }
        record()

        // Pick him up, swing him, and throw him at the right wall.
        XCTAssertTrue(body.grab(at: body.centroid))
        var target = body.centroid
        for frame in 0 ..< 240 {
            target = target + Vec2(frame < 120 ? 3 : 14, frame < 60 ? 4 : 0)
            body.drag(to: target)
            body.flushDrag(frameDt: dt)
            body.step(dt: dt, world: world)
        }
        record()
        body.release()

        // Fly, hit the wall, land, and settle with another pose and a flinch.
        body.pose = Pose(squash: -0.2, lean: -0.3)
        for step in 0 ..< 1800 {
            if step == 900 { body.nudge(index: 7, speed: 400) }
            if step == 1200 { body.push(Vec2(-1800, 900)) }
            body.step(dt: dt, world: world)
        }
        record()

        XCTAssertEqual(hash, 16_314_217_888_647_299_695, "solver checksum")
    }
}
