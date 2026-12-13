import XCTest
@testable import SlimeCore

final class PropsTests: XCTestCase {
    private let R = 26.0
    private lazy var outline: Box = {
        let pts = SlimeShape.restOutline(count: 40, radius: R)
        var x0 = Double.infinity, x1 = -Double.infinity
        var y0 = Double.infinity, y1 = -Double.infinity
        for p in pts {
            x0 = min(x0, p.x)
            x1 = max(x1, p.x)
            y0 = min(y0, p.y)
            y1 = max(y1, p.y)
        }
        return Box(minX: x0, minY: y0, maxX: x1, maxY: y1)
    }()

    private lazy var face: FaceLayout = {
        FaceLayout.fit(outline: SlimeShape.restOutline(count: 40, radius: R), radius: R, look: .zero)
    }()

    func testQuietFacesHaveNoProps() {
        for kind in [FaceKind.content, .happy, .wink, .putOut] {
            let props = PropLayout.props(kind: kind, time: 1.0, outline: outline, face: face, radius: R)
            XCTAssertEqual(props, [])
        }
    }

    func testPropsStayNearHisHead() {
        let top = outline.maxY
        let kindsWithProps: [FaceKind] = [
            .confused, .surprised, .sleepy, .love, .excited, .ouch, .determined, .sad, .dizzy,
        ]
        for kind in kindsWithProps {
            var t = 0.0
            while t < 10 {
                let props = PropLayout.props(kind: kind, time: t, outline: outline, face: face, radius: R)
                for prop in props {
                    XCTAssertGreaterThanOrEqual(prop.center.x, outline.minX - 1.4 * R)
                    XCTAssertLessThanOrEqual(prop.center.x, outline.maxX + 1.4 * R)
                    XCTAssertGreaterThanOrEqual(prop.center.y, outline.minY)
                    XCTAssertLessThanOrEqual(prop.center.y, top + 1.6 * R)
                }
                t += 0.05
            }
        }
    }

    func testPropsNeverPop() {
        let kindsWithProps: [FaceKind] = [
            .confused, .surprised, .sleepy, .love, .excited, .ouch, .determined, .sad, .dizzy,
        ]
        let dt = 1.0 / 120.0
        for kind in kindsWithProps {
            var prev = PropLayout.props(kind: kind, time: 0, outline: outline, face: face, radius: R)
            var tearAbsent = kind == .sad
            var t = dt
            while t <= 10 {
                let next = PropLayout.props(kind: kind, time: t, outline: outline, face: face, radius: R)
                if kind != .sad {
                    XCTAssertEqual(prev.count, next.count, "prop count must stay stable at t=\(t)")
                }
                let n = min(prev.count, next.count)
                for i in 0 ..< n {
                    if kind == .sad, tearAbsent {
                        if prev[i].alpha <= 0.05, next[i].alpha > 0.05 {
                            XCTAssertLessThanOrEqual(next[i].alpha, 0.12)
                            tearAbsent = false
                        }
                        if next[i].alpha <= 0.05 { continue }
                    }
                    XCTAssertLessThanOrEqual(abs(next[i].alpha - prev[i].alpha), 0.12)
                    if prev[i].alpha > 0.05, next[i].alpha > 0.05 {
                        let dx = next[i].center.x - prev[i].center.x
                        let dy = next[i].center.y - prev[i].center.y
                        XCTAssertLessThanOrEqual(sqrt(dx * dx + dy * dy), 0.1 * R + 1e-9)
                    }
                }
                if kind == .sad, next.isEmpty, !prev.isEmpty {
                    tearAbsent = true
                }
                if kind == .sad, prev.isEmpty, !next.isEmpty {
                    XCTAssertLessThanOrEqual(next[0].alpha, 0.12)
                }
                prev = next
                t += dt
            }
        }
    }

    func testTearStartsAtTheRightEye() {
        let props = PropLayout.props(kind: .sad, time: 0.01, outline: outline, face: face, radius: R)
        XCTAssertEqual(props.count, 1)
        let expectedX = face.right.x + 0.25 * face.eyeWidth
        let expectedY = face.right.y - 0.4 * face.eyeHeight
        XCTAssertLessThanOrEqual(abs(props[0].center.x - expectedX), 0.3 * face.eyeWidth)
        XCTAssertLessThanOrEqual(abs(props[0].center.y - expectedY), 0.3 * face.eyeWidth)
    }

    func testPropCounts() {
        let t = 0.5
        XCTAssertEqual(PropLayout.props(kind: .sleepy, time: t, outline: outline, face: face, radius: R).count, 3)
        XCTAssertEqual(PropLayout.props(kind: .love, time: t, outline: outline, face: face, radius: R).count, 3)
        XCTAssertEqual(PropLayout.props(kind: .excited, time: t, outline: outline, face: face, radius: R).count, 4)
        XCTAssertEqual(PropLayout.props(kind: .dizzy, time: t, outline: outline, face: face, radius: R).count, 3)
        XCTAssertEqual(PropLayout.props(kind: .ouch, time: t, outline: outline, face: face, radius: R).count, 1)
        XCTAssertEqual(PropLayout.props(kind: .determined, time: t, outline: outline, face: face, radius: R).count, 1)
        XCTAssertEqual(PropLayout.props(kind: .confused, time: t, outline: outline, face: face, radius: R).count, 1)
        XCTAssertEqual(PropLayout.props(kind: .surprised, time: t, outline: outline, face: face, radius: R).count, 1)
    }
}
