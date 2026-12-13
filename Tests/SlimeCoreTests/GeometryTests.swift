import XCTest
@testable import SlimeCore

final class GeometryTests: XCTestCase {
    let dell = Box(0, 0, 1920, 1080)
    let laptop = Box(-1496, -272, 0, 695)
    let dock = DockShape(box: Box(660, 0, 1260, 62), cornerRadius: 18, sink: 4)
    lazy var world = WorldGeometry(screens: [dell, laptop], dock: dock)

    func testVecBasics() {
        XCTAssertEqual(Vec2(3, 4).length, 5)
        XCTAssertEqual(Vec2(3, 4).normalized.length, 1, accuracy: 1e-9)
    }

    func testRoundedBoxDistance() {
        let b = Box(minX: 0, minY: 0, maxX: 100, maxY: 50)
        XCTAssertEqual(sdRoundedBox(Vec2(50, 60), box: b, radius: 10), 10, accuracy: 1e-6)
        XCTAssertLessThan(sdRoundedBox(Vec2(50, 25), box: b, radius: 10), 0)
        XCTAssertEqual(sdRoundedBox(Vec2(-3, 53), box: b, radius: 10), 18.3848 - 10, accuracy: 1e-3)
    }

    func testFreePointHasNoContact() {
        XCTAssertNil(world.resolve(Vec2(100, 100)))
    }

    func testCornerEdgesLeaveTheFreeAxisAlone() {
        let screen = WorldGeometry(screens: [Box(0, 0, 1000, 800)], dock: nil)
        let edges = screen.cornerEdges(Vec2(1040, -30))!
        XCTAssertEqual(edges.vertical.position.x, 1000, accuracy: 0.01)
        XCTAssertEqual(edges.vertical.position.y, 0, accuracy: 0.01)
        XCTAssertEqual(edges.horizontal.position.y, 0, accuracy: 0.01)
        XCTAssertEqual(edges.horizontal.position.x, 1000, accuracy: 0.01)
        let dockWorld = WorldGeometry(
            screens: [Box(0, 0, 1000, 800)],
            dock: DockShape(box: Box(100, 0, 480, 62), cornerRadius: 18, sink: 4)
        )
        XCTAssertEqual(dockWorld.dockAside(Vec2(330, 40))?.x ?? 0, 1, accuracy: 0.01)
        XCTAssertNil(dockWorld.dockAside(Vec2(330, 80)))
        XCTAssertNil(dockWorld.dockAside(Vec2(110, 40)))
        XCTAssertEqual(dockWorld.dockShadowFade(at: 300, halfWidth: 30), 1, accuracy: 0.01)
        XCTAssertEqual(dockWorld.dockShadowFade(at: 480 - 18, halfWidth: 30), 0, accuracy: 0.01)
        XCTAssertLessThan(dockWorld.dockShadowFade(at: 480 - 18 - 12, halfWidth: 30), 0.5)
        XCTAssertEqual(edges.vertical.kind, .wall)
        XCTAssertEqual(edges.horizontal.kind, .floor)
        XCTAssertNil(screen.cornerEdges(Vec2(500, -5)))
        XCTAssertNil(screen.cornerEdges(Vec2(100, 100)))
    }

    func testFloorContact() {
        let c = world.resolve(Vec2(500, -5))!
        XCTAssertEqual(c.position, Vec2(500, 0))
        XCTAssertEqual(c.kind, .floor)
    }

    func testCeilingContact() {
        XCTAssertEqual(world.resolve(Vec2(500, 1085))!.kind, .ceiling)
    }

    func testSharedEdgeIsOpen() {
        XCTAssertNil(world.resolve(Vec2(-10, 300)))
        XCTAssertNil(world.resolve(Vec2(5, 300)))
    }

    func testDellLeftAboveLaptopIsWall() {
        let c = world.resolve(Vec2(-5, 900))!
        XCTAssertEqual(c.position, Vec2(0, 900))
        XCTAssertEqual(c.normal, Vec2(1, 0))
        XCTAssertEqual(c.kind, .wall)
    }

    func testLaptopRightBelowDellIsWall() {
        let c = world.resolve(Vec2(5, -100))!
        XCTAssertEqual(c.position, Vec2(0, -100))
        XCTAssertEqual(c.kind, .wall)
    }

    func testDockTopPushesUpToSinkLevel() {
        let c = world.resolve(Vec2(900, 55))!
        XCTAssertEqual(c.position.y, 58, accuracy: 0.05)
        XCTAssertEqual(c.kind, .dock)
    }

    func testDockSidePushesOut() {
        XCTAssertEqual(world.resolve(Vec2(662, 20))!.position.x, 660, accuracy: 0.05)
    }

    func testDockInteriorPushesUpNotDown() {
        let c = world.resolve(Vec2(900, 20))!
        XCTAssertEqual(c.position.y, 58, accuracy: 0.5)
        XCTAssertGreaterThan(c.normal.y, 0.7)
    }

    func testDockCornerPocketIsBlocked() {
        let c = world.resolve(Vec2(663, 57))
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.kind, .dock)
    }
}