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

    /// At a slow tempo he does not stand still between kicks: the spring up,
    /// its settle and the small bounce on the "and" keep him moving.
    func testASlowBounceKeepsMovingBetweenKicks() throws {
        let card = try shippedCard("dance-bounce")
        for name in ["take-b78-soft", "take-b78-strong"] {
            let take = try XCTUnwrap(card.takes.first { $0.name == name })
            let speed = betweenKicksSpeed(take)
            XCTAssertGreaterThan(speed, 20, "\(name) holds still between kicks: \(speed) pt/s")
        }
    }

    /// Between kicks he is as tall as his idle sit, so starting and ending
    /// the dance has no step in his height.
    func testTheBounceSitsAsTallAsHisIdleSit() throws {
        let card = try shippedCard("dance-bounce")
        let idle = try shippedCard("stay-still")
        let idleHeights = idle.takes.flatMap { $0.frames.map { height($0.positions) } }
        let sit = idleHeights.reduce(0, +) / Double(idleHeights.count)
        for take in card.takes {
            let heights = take.frames.map { height($0.positions) }.sorted()
            let middle = heights[heights.count / 2]
            XCTAssertEqual(middle, sit, accuracy: 2, "\(take.name) sits at \(middle), idle at \(sit)")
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
        XCTAssertGreaterThan(card.weight, 0, "the approved bounce ships switched on")
        XCTAssertNil(card.action, "the idle studio records every card with an action")
        XCTAssertEqual(card.takes.count, 6)
        let idle = library.cards.filter { $0.kind == .clip && $0.action != nil }
        XCTAssertFalse(idle.contains { $0.situation == .dancing })
    }

    private func shippedCard(_ name: String) throws -> ClipCard {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/SlimeCore/Clips")
        let library = try ClipLibrary.load(from: root)
        return try XCTUnwrap(library.cards.first { $0.name == name })
    }

    private func height(_ points: [Vec2]) -> Double {
        let ys = points.map(\.y)
        return (ys.max() ?? 0) - (ys.min() ?? 0)
    }

    /// Mean skin speed, in points per second, from a third of the way
    /// into the beat to 85% of it.
    private func betweenKicksSpeed(_ take: ClipTake) -> Double {
        let frames = take.frames
        let n = frames.count
        let lo = Int(Double(n) * 0.35)
        let hi = Int(Double(n) * 0.85)
        var sum = 0.0
        for i in lo ..< hi {
            let a = frames[i].positions
            let b = frames[i + 1].positions
            sum += zip(a, b).reduce(0.0) { $0 + ($1.0 - $1.1).length } / Double(a.count) * Double(take.fps)
        }
        return sum / Double(hi - lo)
    }
}
