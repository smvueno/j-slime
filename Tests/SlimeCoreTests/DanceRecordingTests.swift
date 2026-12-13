import XCTest
@testable import SlimeCore

final class DanceRecordingTests: XCTestCase {
    func testABounceTakeLoopsOnItsSeatFromTheKick() {
        let period = 0.42
        let recorded = ClipStudio.recordDanceTake(
            score: .bounce(period: period),
            period: period,
            strength: 1,
            folder: "dance-bounce",
            take: "take-b42-strong",
            world: w
        )
        let take = recorded.take
        XCTAssertEqual(take.frames.count, 25)
        XCTAssertEqual(take.fps, 60)
        XCTAssertLessThan(recorded.report.seam, 1.5, "the loop does not come back to its start")
        XCTAssertLessThan(abs(recorded.report.drift.x), 18)
        XCTAssertGreaterThan(recorded.report.squash, 0.2, "the bounce barely moves him")

        // Frame 0 is the kick: his flattest frame, and he springs up after it.
        let heights = take.frames.map { frame -> Double in
            let ys = frame.positions.map(\.y)
            return ys.max()! - ys.min()!
        }
        XCTAssertEqual(heights[0], heights.min()!, accuracy: 0.6, "the kick is not his flattest frame")
        XCTAssertGreaterThan(heights[4], heights[0] + 4, "he did not spring up after the kick")
        // His belly stays on the seat the whole loop.
        let belly = take.restingBelly
        for frame in take.frames {
            XCTAssertEqual(frame.positions.map(\.y).min()!, belly, accuracy: 1)
        }
    }

    func testTheShippedBounceCardIsADanceTheIdleStudioSkips() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/SlimeCore/Clips")
        let library = try ClipLibrary.load(from: root)
        let card = try XCTUnwrap(library.cards.first { $0.name == "dance-bounce" })
        XCTAssertEqual(card.situation, .dancing)
        XCTAssertEqual(card.move, "bounce")
        XCTAssertEqual(card.weight, 0)
        XCTAssertNil(card.action, "the idle studio records every card with an action")
        XCTAssertEqual(card.takes.count, 6)
        let idle = library.cards.filter { $0.kind == .clip && $0.action != nil }
        XCTAssertFalse(idle.contains { $0.situation == .dancing })
    }
}
