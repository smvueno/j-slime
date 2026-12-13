import XCTest
@testable import SlimeCore

final class DanceMuscleTests: XCTestCase {
    func testAPressSquashesHimThroughPhysicsAndHeComesBack() {
        let sim = SlimeSimulation(world: w, seed: 1)
        sim.placeOnDock()
        let rest = box(sim.skinPositions)
        let steps = sim.physicsSteps
        let period = 0.56
        sim.prepareDanceTake(.bounce(period: period), period: period, strength: 1)

        var lowest = rest.height
        var widest = rest.width
        var biggestJump = 0.0
        var previous = sim.skinPositions
        for _ in 0 ..< Int(period * 120) {
            sim.advance(frameDt: 1.0 / 120)
            let now = sim.skinPositions
            let shape = box(now)
            lowest = min(lowest, shape.height)
            widest = max(widest, shape.width)
            for (a, b) in zip(previous, now) {
                biggestJump = max(biggestJump, (a - b).length)
            }
            previous = now
        }
        XCTAssertGreaterThan(sim.physicsSteps, steps + Int(period * 100), "the press did not run the soft body")
        XCTAssertLessThan(lowest, rest.height * 0.82, "a press barely flattened him: \(lowest) of \(rest.height)")
        XCTAssertGreaterThan(widest, rest.width * 1.08, "his sides did not bulge: \(widest) of \(rest.width)")
        // The spring back is fast, but it is motion, not a jump to a new place.
        XCTAssertLessThan(biggestJump, 8, "a skin point jumped \(biggestJump) pt in one step")

        sim.finishDanceTake()
        for _ in 0 ..< 240 {
            sim.advance(frameDt: 1.0 / 120)
        }
        let after = box(sim.skinPositions)
        XCTAssertEqual(after.height, rest.height, accuracy: rest.height * 0.06, "he did not come back to his sit")
        XCTAssertEqual(after.minY, rest.minY, accuracy: 1, "his belly left the seat")
    }

    func testAPressOnlyPosesHimAndWeighsHimDown() {
        var driver = MuscleDriver(score: .bounce(period: 0.42), period: 0.42)
        var deepest = 0.0
        for _ in 0 ..< 120 {
            let out = driver.step(dt: 1.0 / 120, radius: 26)
            XCTAssertEqual(out.push.x, 0)
            XCTAssertLessThanOrEqual(out.push.y, 0, "a press never lifts him")
            XCTAssertTrue(out.nudges.isEmpty)
            XCTAssertTrue(Pose.squashRange.contains(out.pose.squash))
            deepest = max(deepest, out.pose.squash)
        }
        XCTAssertGreaterThan(deepest, 0.3)
    }

    private func box(_ points: [Vec2]) -> Box {
        var b = Box(points[0].x, points[0].y, points[0].x, points[0].y)
        for p in points {
            b.minX = min(b.minX, p.x)
            b.minY = min(b.minY, p.y)
            b.maxX = max(b.maxX, p.x)
            b.maxY = max(b.maxY, p.y)
        }
        return b
    }
}
