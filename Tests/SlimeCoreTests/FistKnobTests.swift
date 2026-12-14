import XCTest
@testable import SlimeCore

/// The fist drawn onto a recorded outline.
final class FistKnobTests: XCTestCase {
    /// His idle sit, settled on the Dock.
    private func sitting() -> [Vec2] {
        let sim = SlimeSimulation(world: w, seed: 1)
        sim.placeOnDock()
        let home = sim.skinCentroid
        return sim.skinPositions.map { $0 - home }
    }

    func testTheFistPointsUpAndOutAt38DegreesFromHisShoulder() {
        let body = sitting()
        for side in [1.0, -1.0] {
            let fisted = FistKnob.apply(body, right: side > 0 ? 1 : 0, left: side < 0 ? 1 : 0, radius: 26)
            // The point pushed furthest, and which way it went.
            let moves = zip(body, fisted).map { $1 - $0 }
            let tip = moves.indices.max { moves[$0].length < moves[$1].length } ?? 0
            let push = moves[tip]
            let angle = Darwin.atan2(push.x * side, push.y) * 180 / Double.pi
            XCTAssertEqual(angle, FistKnob.tilt, accuracy: 6, "side \(side): the fist points \(angle) degrees off vertical")
            XCTAssertGreaterThan(push.length, 12)
            XCTAssertLessThan(push.length, 19)
            // It grows from the shoulder on its own side.
            XCTAssertGreaterThan(body[tip].x * side, 5)
            XCTAssertGreaterThan(body[tip].y, 5)
        }
    }

    func testTheFarSideOfHisDomeIsLeftAlone() {
        let body = sitting()
        let fisted = FistKnob.apply(body, right: 1.2, left: 0, radius: 26)
        for (index, (a, b)) in zip(body, fisted).enumerated() where a.x < -4 || a.y < -6 {
            XCTAssertLessThan((a - b).length, 0.05, "point \(index) moved on his far side")
        }
        XCTAssertEqual(FistKnob.apply(body, right: 0, left: 0, radius: 26), body)
    }

    /// Drawn from the 48 skin points, the knob has no corner, no pinch
    /// and no thin neck: the outline turns smoothly all the way round.
    func testTheFistIsRoundAndBlunt() {
        let body = sitting()
        for amount in [0.3, 0.7, 1.0, 1.25] {
            let outline = SlimeShape.smoothClosed(FistKnob.apply(body, right: amount, left: 0, radius: 26), subdivisions: 3)
            let m = outline.count
            var sharpest = 0.0
            for i in 0 ..< m {
                let a = (outline[i] - outline[(i - 1 + m) % m]).normalized
                let b = (outline[(i + 1) % m] - outline[i]).normalized
                sharpest = max(sharpest, Darwin.acos(max(-1, min(1, a.dot(b)))) * 180 / Double.pi)
            }
            XCTAssertLessThan(sharpest, 25, "amount \(amount): a corner of \(sharpest) degrees")
        }
    }
}
