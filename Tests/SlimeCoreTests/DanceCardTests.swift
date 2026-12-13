import XCTest
@testable import SlimeCore

final class DanceCardTests: XCTestCase {
    func testADanceCardReadsItsMoveBeatsAndHit() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("slime-dance-\(UUID().uuidString)")
        let folder = root.appendingPathComponent("dance-bounce")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try """
        name: dance-bounce
        kind: clip
        situation: dancing
        weight: 0
        repeat: yes
        move: bounce
        beats: 1
        hit: 0
        """.write(to: folder.appendingPathComponent("card"), atomically: true, encoding: .utf8)
        let frame = ClipFrame(
            positions: Array(repeating: Vec2(1, 2), count: SoftBody.pointCount),
            velocities: Array(repeating: .zero, count: SoftBody.pointCount)
        )
        try ClipTake(name: "take-b56-strong", frames: [frame, frame]).write(to: folder.appendingPathComponent("take-b56-strong"))

        let library = try ClipLibrary.load(from: root)
        let card = try XCTUnwrap(library.cards.first)
        XCTAssertEqual(card.situation, .dancing)
        XCTAssertEqual(card.move, "bounce")
        XCTAssertNil(card.action)
        XCTAssertEqual(card.beats, 1)
        XCTAssertEqual(card.hit, 0)
        XCTAssertEqual(card.takes.map(\.name), ["take-b56-strong"])
        // Weight 0: the app does not use it yet, and the idle mix never sees it.
        XCTAssertTrue(library.cards(for: .dancing).isEmpty)
        XCTAssertFalse(library.hasSeatedClip)
    }

    func testAClipCardStillNeedsAnActionOrAMove() {
        let folder = URL(fileURLWithPath: "/tmp/dance-nothing")
        let text = """
        name: dance-nothing
        kind: clip
        situation: dancing
        weight: 1
        repeat: yes
        """
        XCTAssertNil(parseCard(text, folder: folder))
    }
}
