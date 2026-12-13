import XCTest
@testable import SlimeCore

final class FaceTests: XCTestCase {
    func testPutOutIsLastAndBlinksWithoutMovingMarks() {
        XCTAssertEqual(FaceKind.putOut.rawValue, FaceKind.dizzy.rawValue + 1)
        XCTAssertEqual(FaceKind.allCases.last, .putOut)
        XCTAssertTrue(FaceKind.putOut.blinks)
        XCTAssertFalse(FaceKind.putOut.tracksTime)
        XCTAssertFalse(FaceKind.putOut.propsFollowTime)
    }

    func testRestEyesUseSpecSizes() {
        let f = FaceLayout.fit(outline: SlimeShape.restOutline(count: 40, radius: 26), radius: 26, look: .zero)
        XCTAssertEqual(f.eyeWidth, 7.8, accuracy: 0.01)
        XCTAssertEqual(f.eyeHeight, 10.92, accuracy: 0.01)
        XCTAssertEqual(f.right.x - f.left.x, 19.24, accuracy: 0.6)
    }

    func testEyesStayInsideSquashedOutline() {
        let o = SlimeShape.restOutline(count: 40, radius: 26).map { Vec2($0.x * 0.45, $0.y * 1.3) }
        let f = FaceLayout.fit(outline: o, radius: 26, look: Vec2(1, 0))
        XCTAssertLessThan(f.eyeWidth, 7.8)
        XCTAssert(ellipseSamples(f).allSatisfy { pointInPolygon($0, o) })
    }

    func testLookingUpRaisesTheEyesAndKeepsThemInside() {
        let outline = SlimeShape.restOutline(count: 40, radius: 26)
        let level = FaceLayout.fit(outline: outline, radius: 26, look: .zero)
        let up = FaceLayout.fit(outline: outline, radius: 26, look: Vec2(0, 1))
        XCTAssertGreaterThan(up.left.y, level.left.y + 4)
        XCTAssert(ellipseSamples(up).allSatisfy { pointInPolygon($0, outline) })
    }

    func testDiagonalLookStaysInsideACircle() {
        let outline = SlimeShape.restOutline(count: 40, radius: 26)
        let level = FaceLayout.fit(outline: outline, radius: 26, look: .zero)
        let right = FaceLayout.fit(outline: outline, radius: 26, look: Vec2(1, 0))
        let up = FaceLayout.fit(outline: outline, radius: 26, look: Vec2(0, 1))
        let corner = FaceLayout.fit(outline: outline, radius: 26, look: Vec2(1, 1))
        let midX = { (layout: FaceLayout) in (layout.left.x + layout.right.x) / 2 }
        let center = midX(level)
        XCTAssertLessThan(abs(midX(corner) - center), abs(midX(right) - center))
        XCTAssertLessThan(corner.left.y, up.left.y)
        XCTAssert(ellipseSamples(corner).allSatisfy { pointInPolygon($0, outline) })
    }

    func testBlinkIntervalsAreIrregular() {
        var rng = SeededRandom(seed: 42)
        var c = BlinkClock()
        let gaps = blinkGaps(&c, &rng, seconds: 120)
        XCTAssertGreaterThan(stddev(gaps), 0.4)
        XCTAssert(gaps.allSatisfy { (0.2 ... 5.2).contains($0) })
        let doubles = Double(gaps.filter { $0 < 0.4 }.count) / Double(gaps.count)
        XCTAssert((0.05 ... 0.40).contains(doubles))
    }

    func testOverrideExpiresBackToBase() {
        let dt = 1.0 / 120.0
        var rng = SeededRandom(seed: 1)
        var face = FaceState(base: .content)
        face.show(.ouch, for: 1.0)
        runSteps(&face, &rng, seconds: 0.5, dt: dt)
        XCTAssertEqual(face.wanted, .ouch)
        runSteps(&face, &rng, seconds: 0.8, dt: dt)
        XCTAssertEqual(face.kind, .content)
    }

    func testFaceChangesInsideAClosedSwap() {
        let dt = 1.0 / 120.0
        var rng = SeededRandom(seed: 2)
        var face = FaceState(base: .content)
        face.base = .happy
        var prev = face.kind
        var t = 0.0
        while t < 1.0 {
            face.advance(dt: dt, using: &rng)
            if face.kind != prev {
                XCTAssertGreaterThanOrEqual(face.swap, 0.9)
                return
            }
            prev = face.kind
            t += dt
        }
        XCTFail("kind never changed")
    }

    func testSpreadEasesAndNeverJumps() {
        let dt = 1.0 / 120.0
        var rng = SeededRandom(seed: 3)
        var face = FaceState(base: .content)
        face.base = .excited
        let target = FaceKind.excited.spread
        let maxStep = 12 * dt * abs(target - 1) + 1e-9
        var elapsed = 0.0
        var prevSpread = face.spread
        while elapsed < 0.6 {
            face.advance(dt: dt, using: &rng)
            XCTAssertLessThanOrEqual(abs(face.spread - prevSpread), maxStep + 1e-9)
            prevSpread = face.spread
            elapsed += dt
        }
        XCTAssertEqual(face.spread, target, accuracy: target * 0.02)
    }

    func testNoRandomBlinkOnFacesThatDontBlink() {
        let dt = 1.0 / 120.0
        var rng = SeededRandom(seed: 4)
        var face = FaceState(base: .happy)
        var elapsed = 0.0
        while elapsed < 30 {
            face.advance(dt: dt, using: &rng)
            XCTAssertEqual(face.blink, 0, accuracy: 1e-12)
            elapsed += dt
        }
    }

    func testLookEasesTowardTarget() {
        let dt = 1.0 / 120.0
        var rng = SeededRandom(seed: 5)
        var face = FaceState()
        face.lookTarget = Vec2(1, 0)
        runSteps(&face, &rng, seconds: 0.1, dt: dt)
        XCTAssertGreaterThanOrEqual(face.look.x, 0.5)
        XCTAssertLessThanOrEqual(face.look.x, 0.8)
        runSteps(&face, &rng, seconds: 0.4, dt: dt)
        XCTAssertGreaterThan(face.look.x, 0.98)
    }

    func testSpreadWidensEyesButKeepsThemInside() {
        let outline = SlimeShape.restOutline(count: 40, radius: 26)
        let base = FaceLayout.fit(outline: outline, radius: 26, look: .zero, spread: 1)
        let wide = FaceLayout.fit(outline: outline, radius: 26, look: .zero, spread: 1.34)
        let baseDist = base.right.x - base.left.x
        let wideDist = wide.right.x - wide.left.x
        XCTAssertGreaterThanOrEqual(wideDist / baseDist, 1.25)
        XCTAssert(ellipseSamples(wide).allSatisfy { pointInPolygon($0, outline) })
    }

    private func runSteps(
        _ face: inout FaceState,
        _ rng: inout SeededRandom,
        seconds: Double,
        dt: Double
    ) {
        var elapsed = 0.0
        while elapsed < seconds {
            face.advance(dt: dt, using: &rng)
            elapsed += dt
        }
    }
}
