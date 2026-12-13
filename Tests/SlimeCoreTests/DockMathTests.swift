import XCTest
@testable import SlimeCore

final class DockMathTests: XCTestCase {
    func testAXToCocoa() {
        XCTAssertEqual(
            DockMath.cocoaFrame(axPosition: Vec2(660, 1018), axSize: Vec2(600, 62), primaryScreenHeight: 1080),
            Box(minX: 660, minY: 0, maxX: 1260, maxY: 62)
        )
    }

    func testFallbackFromVisibleFrame() {
        XCTAssertEqual(
            DockMath.fallbackFrame(
                screen: Box(minX: 0, minY: 0, maxX: 1920, maxY: 1080),
                visible: Box(minX: 0, minY: 62, maxX: 1920, maxY: 1055)
            ),
            Box(minX: 640, minY: 0, maxX: 1280, maxY: 62)
        )
    }

    func testFallbackNilWhenNoBottomGap() {
        XCTAssertNil(
            DockMath.fallbackFrame(
                screen: Box(minX: 0, minY: 0, maxX: 1920, maxY: 1080),
                visible: Box(minX: 0, minY: 0, maxX: 1920, maxY: 1055)
            )
        )
    }

    func testDockScreenIndex() {
        XCTAssertEqual(
            DockMath.screenIndex(
                of: Box(minX: 660, minY: 0, maxX: 1260, maxY: 62),
                screens: [
                    Box(minX: 0, minY: 0, maxX: 1920, maxY: 1080),
                    Box(minX: -1496, minY: -272, maxX: 0, maxY: 695),
                ]
            ),
            0
        )
    }

    func testSinkClamp() {
        XCTAssertEqual(DockMath.sink(radius: 26), 2.08, accuracy: 1e-9)
        XCTAssertEqual(DockMath.sink(radius: 10), 2)
        XCTAssertEqual(DockMath.sink(radius: 60), 4)
    }
}