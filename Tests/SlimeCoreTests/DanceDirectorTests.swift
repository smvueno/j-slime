import XCTest
@testable import SlimeCore

/// The dance director: which recorded move, when, from the song's energy.
final class DanceDirectorTests: XCTestCase {
    func testADanceCardCarriesItsEnergyAndRole() {
        let text = "name: dance-x\nkind: clip\nsituation: dancing\nweight: 2\nrepeat: yes\nmove: x\nbeats: 2\nhit: 0\nenergy: 0.3-0.7\nrole: accent\n"
        let card = parseCard(text, folder: URL(fileURLWithPath: "/nowhere/dance-x"))
        XCTAssertEqual(card?.energy, 0.3 ... 0.7)
        XCTAssertEqual(card?.role, .accent)
        let bad = parseCard(text.replacingOccurrences(of: "0.3-0.7", with: "0.7-0.3"), folder: URL(fileURLWithPath: "/nowhere/dance-x"))
        XCTAssertNil(bad?.energy)
    }

    func testEveryShippedDanceCardIsOnWithARangeAndARole() throws {
        let library = try ClipLibrary.load(from: clipsRoot())
        let dances = library.cards.filter { $0.situation == .dancing }
        XCTAssertEqual(dances.count, 9)
        for card in dances {
            XCTAssertGreaterThan(card.weight, 0, card.name)
            XCTAssertNotNil(card.energy, card.name)
            XCTAssertNotNil(card.role, card.name)
        }
        XCTAssertEqual(dances.first { $0.move == "pop" }?.role, .accent)
        XCTAssertEqual(dances.first { $0.move == "pump-hold" }?.role, .drop)
    }

    func testQuietMusicNodsAndSways() throws {
        let played = try dance(seconds: 120) { _ in 0.15 }
        XCTAssertTrue(Set(played.map(\.name)).isSubset(of: ["nod", "sway"]), "\(Set(played.map(\.name)))")
    }

    func testASteadyGrooveBouncesSwaysShimmiesAndPumps() throws {
        let played = try dance(seconds: 180) { _ in 0.55 }
        let names = Set(played.map(\.name))
        XCTAssertTrue(names.isSubset(of: ["bounce", "sway", "shimmy", "pump"]), "\(names)")
        XCTAssertGreaterThanOrEqual(names.count, 3, "\(names)")
    }

    func testStrongMusicHopsAndJumpsWithPops() throws {
        let played = try dance(seconds: 180) { _ in 0.92 }
        let names = Set(played.map(\.name))
        XCTAssertTrue(names.isSubset(of: ["hop", "pump-jump", "pump-hold", "pop"]), "\(names)")
        XCTAssertTrue(names.contains("pop"), "no accent in a strong song")
        // A pop is one loop, then a groove move.
        for (a, b) in zip(played, played.dropFirst()) where a.name == "pop" {
            XCTAssertEqual(b.start - a.start, 2, accuracy: 1e-6)
            XCTAssertNotEqual(b.name, "pop")
        }
    }

    func testADropBreaksIntoThePumpHoldWithAPop() throws {
        let played = try dance(seconds: 60) { $0 < 30 ? 0.4 : 0.95 }
        let after = played.filter { $0.start >= 30 / 0.5 }
        XCTAssertGreaterThanOrEqual(after.count, 2)
        XCTAssertEqual(after.first?.name, "pop", "\(after.map(\.name))")
        XCTAssertEqual(after.dropFirst().first?.name, "pump-hold")
        XCTAssertLessThan(after[0].start - 60, 8, "the drop was danced late")
    }

    func testMovesChangeOnBarLinesHoldAFewBarsAndVary() throws {
        let played = try dance(seconds: 300) { _ in 0.55 }
        for (a, b) in zip(played, played.dropFirst()) {
            XCTAssertEqual(b.start.truncatingRemainder(dividingBy: 4), 0, accuracy: 1e-6, "\(b.name) began off the bar")
            XCTAssertLessThanOrEqual(b.start - a.start, 16, "\(a.name) held too long")
            XCTAssertGreaterThanOrEqual(b.start - a.start, 8, "\(a.name) left too soon")
        }
        for (a, c) in zip(played, played.dropFirst(2)) {
            XCTAssertNotEqual(a.name, c.name, "went straight back to \(a.name)")
        }
    }

    func testAClearChangeInTheSongChangesTheMoveSoon() throws {
        let played = try dance(seconds: 60) { $0 < 30 ? 0.6 : 0.1 }
        let quiet = try XCTUnwrap(played.first { $0.start >= 60 && ["nod", "sway"].contains($0.name) })
        XCTAssertLessThan(quiet.start * 0.5 - 30, 7, "he kept grooving after the song went quiet")
    }

    func testTheSameSeedDancesTheSameWay() throws {
        let a = try dance(seconds: 120, seed: 4) { _ in 0.6 }
        let b = try dance(seconds: 120, seed: 4) { _ in 0.6 }
        let c = try dance(seconds: 120, seed: 9) { _ in 0.6 }
        XCTAssertEqual(a.map(\.name), b.map(\.name))
        XCTAssertNotEqual(a.map(\.name), c.map(\.name))
    }

    // MARK: - Helpers

    /// Plays the director at 120 BPM, asking three beats before each bar line.
    private func dance(seconds: Double, seed: UInt64 = 1, drive: (Double) -> Double) throws -> [(name: String, start: Double)] {
        let library = try ClipLibrary.load(from: clipsRoot())
        var director = DanceDirector(cards: library.cards, seed: seed)
        let beat = 0.5
        let dt = 1.0 / 60
        director.listen(dt: dt, drive: drive(0), weight: 1)
        var played: [(name: String, start: Double)] = [(director.moves[director.opener(beat: 0)].name, 0)]
        var nextBar = 4.0
        var t = 0.0
        while t < seconds {
            t += dt
            director.listen(dt: dt, drive: drive(t), weight: 1)
            if t / beat >= nextBar - 3 {
                switch director.plan(bar: nextBar, gap: { _ in 0 }) {
                case .keep: break
                case .change(let to): played.append((director.moves[to].name, nextBar))
                case .accent(let pop, let then):
                    played.append((director.moves[pop].name, nextBar - 2))
                    played.append((director.moves[then].name, nextBar))
                }
                nextBar += 4
            }
        }
        return played
    }

    private func clipsRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/SlimeCore/Clips")
    }
}
