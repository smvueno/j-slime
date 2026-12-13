import XCTest
@testable import SlimeCore

final class PictureCardTests: XCTestCase {
    private let radius = 26.0

    func testCardStaysWideEnoughForASidewaysStretch() {
        var card = PictureCard()
        card.update(centroid: .zero, radius: radius)
        XCTAssertEqual(card.box.width, PictureCard.width(for: radius), accuracy: 1e-9)
        XCTAssertEqual(card.box.height, PictureCard.height(for: radius), accuracy: 1e-9)
        XCTAssertGreaterThan(card.box.width, card.box.height)

        // His center can sit at the edge of the dead zone and a flat body
        // (about twice as wide as round) still lands inside the card.
        let slack = PictureCard.slack(for: radius)
        let center = Vec2(slack.x, 0)
        let flatHalfWidth = radius * 2.8
        XCTAssertLessThanOrEqual(center.x + flatHalfWidth, card.box.maxX)
        XCTAssertGreaterThanOrEqual(center.x - flatHalfWidth, card.box.minX)
    }

    func testSmallShiftDoesNotMoveTheCard() {
        var card = PictureCard()
        card.update(centroid: .zero, radius: radius)
        let placed = card.box
        card.update(centroid: Vec2(3, -2), radius: radius)
        XCTAssertEqual(card.box.minX, placed.minX, accuracy: 1e-9)
        XCTAssertEqual(card.box.minY, placed.minY, accuracy: 1e-9)
        XCTAssertEqual(card.box.width, placed.width, accuracy: 1e-9)
    }

    func testNearingTheEdgeSlidesTheCard() {
        var card = PictureCard()
        card.update(centroid: .zero, radius: radius)
        let before = card.box.minX
        card.update(centroid: Vec2(160, 0), radius: radius)
        XCTAssertGreaterThan(card.box.minX, before)
        XCTAssertEqual(card.box.width, PictureCard.width(for: radius), accuracy: 1e-9)
        let slack = PictureCard.slack(for: radius)
        XCTAssertEqual(card.box.center.x, 160 - slack.x, accuracy: 1e-6)
    }

    func testHostStaysAroundTheCard() throws {
        var card = PictureCard()
        card.update(centroid: Vec2(800, 400), radius: radius)
        let screen = Box(0, 0, 3024, 1964)
        let pad = PictureCard.hostPad(for: radius)
        let host = try XCTUnwrap(PictureCard.hostBox(card: card.box, screen: screen, pad: pad))
        XCTAssertLessThan(host.width, screen.width * 0.25)
        XCTAssertLessThan(host.height, screen.height * 0.25)
        XCTAssertLessThanOrEqual(host.minX, card.box.minX - pad + 0.01)
        XCTAssertGreaterThanOrEqual(host.maxX, card.box.maxX + pad - 0.01)
        XCTAssertLessThanOrEqual(host.minY, card.box.minY - pad + 0.01)
        XCTAssertGreaterThanOrEqual(host.maxY, card.box.maxY + pad - 0.01)
        XCTAssertGreaterThan(host.minX, screen.minX)
        XCTAssertLessThan(host.maxY, screen.maxY)
    }

    func testHostClipsAtTheScreenEdge() throws {
        var card = PictureCard()
        card.update(centroid: .zero, radius: radius)
        let screen = Box(0, 0, 1000, 800)
        let host = try XCTUnwrap(
            PictureCard.hostBox(card: card.box, screen: screen, pad: PictureCard.hostPad(for: radius))
        )
        XCTAssertEqual(host.minX, 0, accuracy: 1e-9)
        XCTAssertEqual(host.minY, 0, accuracy: 1e-9)
        XCTAssertLessThan(host.maxX, screen.maxX)
        XCTAssertGreaterThan(host.maxX, card.box.maxX)
    }

    func testAWobblingStretchDoesNotMoveOrResizeTheCard() {
        var card = PictureCard()
        card.update(centroid: .zero, radius: radius)
        let placed = card.box
        // Speed and outline size used to resize the card and shove him to the edge.
        for _ in 0 ..< 8 {
            card.update(centroid: Vec2(4, -1), radius: radius)
            card.update(centroid: Vec2(-3, 2), radius: radius)
        }
        XCTAssertEqual(card.box.minX, placed.minX, accuracy: 1e-9)
        XCTAssertEqual(card.box.minY, placed.minY, accuracy: 1e-9)
        XCTAssertEqual(card.box.width, placed.width, accuracy: 1e-9)
        XCTAssertEqual(card.box.height, placed.height, accuracy: 1e-9)
    }
}
