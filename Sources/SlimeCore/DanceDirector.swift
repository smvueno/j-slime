import Foundation

/// What a recorded dance move is for, from its card's `role:`.
public enum DanceRole: String, Sendable {
    /// Held for a few bars while the song stays at its energy.
    case groove
    /// One loop on top of the groove, landing on the next bar.
    case accent
    /// What he breaks into when the song drops. Also a groove at the top.
    case drop
}

/// What the director wants at the coming bar line.
enum DancePlan: Equatable {
    case keep
    /// The move starts on the bar line.
    case change(to: Int)
    /// The accent fills the last two beats before the bar line, then `then`
    /// starts on it.
    case accent(Int, then: Int)
}

/// Picks the recorded move he dances, bar by bar, from how loud and full the
/// music is. It only reads the cards: each move's energy range, role and
/// weight. Seeded, so a test sees the same dance every time.
///
/// The caller asks once a bar, three beats before the bar line, so an
/// accent still has its two beats. No allocation happens after `init`.
struct DanceDirector {
    struct Move: Equatable {
        var name: String
        var loopBeats: Double
        var energy: ClosedRange<Double>
        var role: DanceRole
        var weight: Double
    }

    let moves: [Move]
    /// The move playing now (after the last plan), or -1 before the opener.
    private(set) var current = -1
    /// The groove he left last. He does not go straight back to it.
    private(set) var previous = -1
    /// Beat count the current move started on.
    private(set) var startBeat = 0.0
    /// How long he means to hold the current move, in beats.
    private(set) var holdBeats = 8.0

    /// The song's energy, 0 to 1, a few seconds slow. Moves are matched to it.
    private(set) var level = 0.0
    /// The same, under half a second slow. Takes' size and a drop follow it.
    private(set) var fast = 0.0
    /// The quietest the song has been lately. A drop is a jump above it.
    private(set) var lull = 0.0
    private var heard = false
    /// Seconds since the last drop, and since the current move stopped fitting.
    private var sinceDrop = 1e9
    private var misfitFor = 0.0
    /// A drop heard and not yet danced.
    private(set) var dropPending = false
    /// Beat count of the last accent.
    private var lastAccentBeat = -1e9
    private var rng: SeededRandom

    static let levelSeconds = 2.0
    static let fastSeconds = 0.4
    static let lullRiseSeconds = 10.0
    static let lullFallSeconds = 0.3
    /// A drop: the fast energy this far over the lull, and at least this loud.
    static let dropRise = 0.3
    static let dropFloor = 0.7
    static let dropRefractory = 12.0
    /// How far outside its range the level may sit before a move must go.
    static let fitMargin = 0.05
    static let misfitMargin = 0.08
    static let misfitSeconds = 0.5
    /// The longest he holds one move while another fits.
    static let longestHold = 16.0
    /// Beats between accents that are not drops.
    static let accentSpacing = 32.0

    init(moves: [Move], seed: UInt64) {
        self.moves = moves
        rng = SeededRandom(seed: seed == 0 ? 1 : seed)
    }

    /// Moves from the dancing cards that have a range and a weight.
    init(cards: [ClipCard], seed: UInt64) {
        let moves = cards.compactMap { card -> Move? in
            guard card.situation == .dancing, card.weight > 0,
                  let name = card.move, let energy = card.energy, let role = card.role
            else { return nil }
            return Move(name: name, loopBeats: card.beats ?? 1, energy: energy, role: role, weight: card.weight)
        }
        self.init(moves: moves, seed: seed)
    }

    var currentName: String? { moves.indices.contains(current) ? moves[current].name : nil }

    /// How hard the music is right now, from the speakers' kick strength
    /// and how full it is next to the last few seconds.
    static func energy(drive: Double, weight: Double) -> Double {
        let w = min(1.35, max(0.8, weight.isFinite ? weight : 1))
        let d = min(1, max(0, drive.isFinite ? drive : 0))
        return min(1, d * (0.6 + 0.4 * w))
    }

    /// Follows the music every frame he hears it, dancing or still listening.
    mutating func listen(dt: Double, drive: Double, weight: Double) {
        let e = Self.energy(drive: drive, weight: weight)
        let dt = (dt.isFinite && dt > 0) ? min(dt, 0.25) : 0
        guard heard else {
            heard = true
            level = e
            fast = e
            lull = e
            return
        }
        fast += (e - fast) * (1 - Darwin.exp(-dt / Self.fastSeconds))
        level += (e - level) * (1 - Darwin.exp(-dt / Self.levelSeconds))
        let lullSeconds = fast < lull ? Self.lullFallSeconds : Self.lullRiseSeconds
        lull += (fast - lull) * (1 - Darwin.exp(-dt / lullSeconds))
        sinceDrop += dt
        if fast - lull > Self.dropRise, fast >= Self.dropFloor, sinceDrop >= Self.dropRefractory {
            dropPending = true
            sinceDrop = 0
        }
        if current >= 0, distance(level, moves[current].energy) > Self.misfitMargin {
            misfitFor += dt
        } else {
            misfitFor = 0
        }
    }

    /// Forgets the song. The next one is heard fresh.
    mutating func reset() {
        heard = false
        current = -1
        previous = -1
        dropPending = false
        misfitFor = 0
        sinceDrop = 1e9
        lastAccentBeat = -1e9
    }

    /// The first move, on beat count `beat`.
    mutating func opener(beat: Double) -> Int {
        dropPending = false
        let pick = choose(excluding: -1, -1, gap: { _ in 0 })
        begin(pick, at: beat)
        return pick
    }

    /// What happens at the bar line on beat count `bar`. `gap(i)` is how far
    /// move `i` would be from the current one where they would join, in pt.
    mutating func plan(bar: Double, gap: (Int) -> Double) -> DancePlan {
        guard moves.indices.contains(current) else { return .keep }
        let move = moves[current]
        let into = bar - startBeat
        let loopEnd = isWhole(into / move.loopBeats)
        let short = move.loopBeats <= 2
        let accent = moves.firstIndex { $0.role == .accent }
        let dropMove = moves.firstIndex { $0.role == .drop }

        if dropPending, let dropMove, current != dropMove {
            dropPending = false
            if let accent, short, current != accent {
                beginAccent(accent, at: bar - 2)
                begin(dropMove, at: bar, hold: 2 * moves[dropMove].loopBeats)
                return .accent(accent, then: dropMove)
            }
            begin(dropMove, at: bar, hold: 2 * moves[dropMove].loopBeats)
            return .change(to: dropMove)
        }
        dropPending = false

        // The song moved clearly out of this move's range: go at this bar line.
        if misfitFor >= Self.misfitSeconds, !(move.role == .drop && into < holdBeats) {
            let pick = choose(excluding: current, previous, gap: gap)
            guard pick != current else { return .keep }
            begin(pick, at: bar)
            return .change(to: pick)
        }
        guard loopEnd else { return .keep }

        let done = into >= holdBeats
        // A big moment on top of a lively groove: an accent lands on the phrase.
        if let accent, short, current != accent, level >= moves[accent].energy.lowerBound,
           bar - lastAccentBeat >= Self.accentSpacing, phraseEnds(bar), unit() < 0.6
        {
            var next = current
            if done {
                next = choose(excluding: current, previous, gap: gap)
            }
            beginAccent(accent, at: bar - 2)
            if next == current {
                startBeat = bar
            } else {
                begin(next, at: bar)
            }
            return .accent(accent, then: next)
        }
        guard done else { return .keep }
        let pick = choose(excluding: current, previous, gap: gap)
        if pick == current {
            return .keep
        }
        // Over the longest hold, any other move that fits goes. Under it, a
        // steady song may keep him in this one a little longer.
        if into < Self.longestHold, steady, unit() < 0.25, fits(current) {
            return .keep
        }
        begin(pick, at: bar)
        return .change(to: pick)
    }

    // MARK: - Choosing

    private var steady: Bool { abs(fast - level) < 0.06 }

    /// Every fourth bar line counted from the move he started on. The caller
    /// keeps bar lines four beats apart from that start.
    private var phraseOrigin = 0.0

    private func phraseEnds(_ bar: Double) -> Bool {
        isWhole((bar - phraseOrigin) / 16)
    }

    private func fits(_ index: Int) -> Bool {
        distance(level, moves[index].energy) <= Self.fitMargin
    }

    private func distance(_ value: Double, _ range: ClosedRange<Double>) -> Double {
        if value < range.lowerBound { return range.lowerBound - value }
        if value > range.upperBound { return value - range.upperBound }
        return 0
    }

    /// A groove (or a drop move, at its level) that fits the song, by
    /// weight, nearer the middle of its range and closer to his shape
    /// preferred. Not `a`, and not `b` while another one fits.
    private mutating func choose(excluding a: Int, _ b: Int, gap: (Int) -> Double) -> Int {
        var total = 0.0
        var anyFits = false
        for pass in 0 ..< 2 {
            total = 0
            for index in moves.indices where eligible(index, a, b, strict: pass == 0) {
                total += score(index, gap: gap)
                anyFits = true
            }
            if anyFits { break }
        }
        if anyFits, total > 0 {
            var cursor = unit() * total
            let strict = moves.indices.contains { eligible($0, a, b, strict: true) }
            for index in moves.indices where eligible(index, a, b, strict: strict) {
                cursor -= score(index, gap: gap)
                if cursor <= 0 { return index }
            }
        }
        // Nothing fits: the closest groove that is not the current one.
        var best = a
        var bestDistance = Double.infinity
        for index in moves.indices where moves[index].role != .accent && index != a {
            let d = distance(level, moves[index].energy)
            if d < bestDistance {
                bestDistance = d
                best = index
            }
        }
        return best >= 0 ? best : 0
    }

    private func eligible(_ index: Int, _ a: Int, _ b: Int, strict: Bool) -> Bool {
        let move = moves[index]
        guard move.role != .accent, move.weight > 0, index != a, fits(index) else { return false }
        return !(strict && index == b)
    }

    private func score(_ index: Int, gap: (Int) -> Double) -> Double {
        let move = moves[index]
        let half = max(0.05, (move.energy.upperBound - move.energy.lowerBound) / 2)
        let middle = (move.energy.upperBound + move.energy.lowerBound) / 2
        let centred = max(0, 1 - abs(level - middle) / half)
        let near = Darwin.exp(-max(0, gap(index)) / 6)
        return move.weight * (0.4 + centred) * near
    }

    private mutating func begin(_ index: Int, at beat: Double, hold: Double? = nil) {
        if current >= 0, current != index, moves[current].role != .accent {
            previous = current
        }
        if current < 0 { phraseOrigin = beat }
        current = index
        startBeat = beat
        misfitFor = 0
        let loop = moves[index].loopBeats
        if let hold {
            holdBeats = hold
        } else {
            let bars: [Double] = steady ? [3, 4] : [2, 3]
            let beats = 4 * bars[Int(unit() * 2) % 2]
            holdBeats = max(loop, (beats / loop).rounded(.up) * loop)
        }
    }

    private mutating func beginAccent(_ index: Int, at beat: Double) {
        lastAccentBeat = beat
    }

    private mutating func unit() -> Double {
        Double(rng.next() >> 11) / Double(1 << 53)
    }

    private func isWhole(_ value: Double) -> Bool {
        abs(value - value.rounded()) < 1e-6
    }
}
