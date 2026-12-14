import Foundation

/// What a card offers itself for. The chooser, not the card, knows which of
/// these wins when several are true at once.
public enum ClipSituation: String, CaseIterable, Sendable {
    case grabbed
    case pointerPushingDock
    case dockHitsHim
    case worldMoved
    case leftTheSeat
    case leftAlone
    /// Music is playing. A dance card offers a recorded move, and the beat,
    /// not the chooser's order, decides when it plays.
    case dancing

    /// First match wins. Grab beats a wiggle, and a wiggle never has to say so.
    public static let winningOrder: [ClipSituation] = [
        .grabbed,
        .pointerPushingDock,
        .dockHitsHim,
        .worldMoved,
        .leftTheSeat,
        .leftAlone,
    ]
}

/// Which idle motion a clip card is a recording of. The face follows this
/// while the clip plays. The body is the recording.
public enum ClipAction: String, CaseIterable, Sendable {
    case lookAround
    case excitedHop
    case wiggle
    case nap
    case happyBounce
    case stayStill
}

public enum ClipKind: String, Sendable {
    case clip
    case physics
}

/// One moment, as the chooser sees it. Several flags may be true. The winning
/// situation is the earliest one in `ClipSituation.winningOrder`.
public struct ClipMoment: Equatable, Sendable {
    public var grabbed: Bool
    public var pointerPushingDock: Bool
    public var dockHitsHim: Bool
    public var worldMoved: Bool
    public var leftTheSeat: Bool
    public var leftAlone: Bool

    public init(
        grabbed: Bool = false,
        pointerPushingDock: Bool = false,
        dockHitsHim: Bool = false,
        worldMoved: Bool = false,
        leftTheSeat: Bool = false,
        leftAlone: Bool = false
    ) {
        self.grabbed = grabbed
        self.pointerPushingDock = pointerPushingDock
        self.dockHitsHim = dockHitsHim
        self.worldMoved = worldMoved
        self.leftTheSeat = leftTheSeat
        self.leftAlone = leftAlone
    }

    public var winningSituation: ClipSituation? {
        for situation in ClipSituation.winningOrder {
            if isSet(situation) { return situation }
        }
        return nil
    }

    private func isSet(_ situation: ClipSituation) -> Bool {
        switch situation {
        case .grabbed: grabbed
        case .pointerPushingDock: pointerPushingDock
        case .dockHitsHim: dockHitsHim
        case .worldMoved: worldMoved
        case .leftTheSeat: leftTheSeat
        case .leftAlone: leftAlone
        case .dancing: false
        }
    }
}

/// One skin sample, relative to the seat he was recorded on, plus the
/// velocities he had. Relative to that seat, not to each frame's own
/// centroid, so a hop still rises and the same take can sit anywhere.
public struct ClipFrame: Equatable, Sendable {
    public var positions: [Vec2]
    public var velocities: [Vec2]

    public init(positions: [Vec2], velocities: [Vec2]) {
        self.positions = positions
        self.velocities = velocities
    }
}

public struct ClipTake: Equatable, Sendable {
    public var name: String
    public var fps: Int
    public var frames: [ClipFrame]

    public init(name: String, fps: Int = 60, frames: [ClipFrame]) {
        self.name = name
        self.fps = fps
        self.frames = frames
    }

    public var duration: Double {
        guard fps > 0 else { return 0 }
        return Double(frames.count) / Double(fps)
    }

    /// Belly height of the landed pose, relative to the seat the take was
    /// recorded on. The first frame is that pose in every shipped take.
    var restingBelly: Double {
        frames.first?.positions.map(\.y).min() ?? 0
    }

    /// World positions and velocities at `time` seconds, seated on `seat`.
    public func placed(at seat: Vec2, time: Double) -> (positions: [Vec2], velocities: [Vec2]) {
        guard let first = frames.first, first.positions.count == first.velocities.count else {
            return ([], [])
        }
        let scaled = max(0, time) * Double(fps)
        let index = min(frames.count - 1, Int(scaled))
        let next = min(frames.count - 1, index + 1)
        let mix = min(max(scaled - Double(index), 0), 1)
        let a = frames[index]
        let b = frames[next]
        let positions = zip(a.positions, b.positions).map { seat + $0 + ($1 - $0) * mix }
        let velocities = zip(a.velocities, b.velocities).map { $0 + ($1 - $0) * mix }
        return (positions, velocities)
    }

    public func write(to url: URL) throws {
        var data = Data()
        data.append(contentsOf: [0x53, 0x4C, 0x4D, 0x31]) // SLM1
        appendUInt16(UInt16(SoftBody.pointCount), to: &data)
        appendUInt16(UInt16(fps), to: &data)
        appendUInt32(UInt32(frames.count), to: &data)
        for frame in frames {
            guard frame.positions.count == SoftBody.pointCount,
                  frame.velocities.count == SoftBody.pointCount
            else { throw ClipFileError.badFrame }
            for point in frame.positions {
                appendFloat(point.x, to: &data)
                appendFloat(point.y, to: &data)
            }
            for velocity in frame.velocities {
                appendFloat(velocity.x, to: &data)
                appendFloat(velocity.y, to: &data)
            }
        }
        try data.write(to: url, options: .atomic)
    }

    public static func read(from url: URL, name: String) throws -> ClipTake {
        let data = try Data(contentsOf: url)
        var index = 0
        guard data.count >= 12,
              data[0] == 0x53, data[1] == 0x4C, data[2] == 0x4D, data[3] == 0x31
        else { throw ClipFileError.badHeader }
        index = 4
        let points = Int(try readUInt16(data, &index))
        let fps = Int(try readUInt16(data, &index))
        let frameCount = Int(try readUInt32(data, &index))
        guard points == SoftBody.pointCount, fps > 0, frameCount >= 0 else {
            throw ClipFileError.badHeader
        }
        let frameBytes = points * 4 * 4
        guard data.count == 12 + frameCount * frameBytes else { throw ClipFileError.short }
        var frames: [ClipFrame] = []
        frames.reserveCapacity(frameCount)
        for _ in 0 ..< frameCount {
            var positions: [Vec2] = []
            var velocities: [Vec2] = []
            positions.reserveCapacity(points)
            velocities.reserveCapacity(points)
            for _ in 0 ..< points {
                let x = try readFloat(data, &index)
                let y = try readFloat(data, &index)
                positions.append(Vec2(x, y))
            }
            for _ in 0 ..< points {
                let x = try readFloat(data, &index)
                let y = try readFloat(data, &index)
                velocities.append(Vec2(x, y))
            }
            frames.append(ClipFrame(positions: positions, velocities: velocities))
        }
        return ClipTake(name: name, fps: fps, frames: frames)
    }
}

public enum ClipFileError: Error, Equatable {
    case badHeader
    case badFrame
    case short
}

public struct ClipCard: Equatable, Sendable {
    public var name: String
    public var kind: ClipKind
    public var situation: ClipSituation
    public var weight: Double
    public var allowsRepeat: Bool
    public var action: ClipAction?
    public var takes: [ClipTake]
    /// A dance card names its move instead of an idle action.
    public var move: String?
    /// How many beats one take covers before it loops.
    public var beats: Double?
    /// Beat inside the take where the kick lands. Frame 0 when it is 0.
    public var hit: Double?
    /// How loud and full the music is when this move fits, 0 to 1
    /// (`energy: 0.3-0.7`). Dance cards only.
    public var energy: ClosedRange<Double>?
    /// What the move is for in a song (`role: groove`). Dance cards only.
    public var role: DanceRole?

    public init(
        name: String,
        kind: ClipKind,
        situation: ClipSituation,
        weight: Double,
        allowsRepeat: Bool,
        action: ClipAction?,
        takes: [ClipTake],
        move: String? = nil,
        beats: Double? = nil,
        hit: Double? = nil,
        energy: ClosedRange<Double>? = nil,
        role: DanceRole? = nil
    ) {
        self.name = name
        self.kind = kind
        self.situation = situation
        self.weight = weight
        self.allowsRepeat = allowsRepeat
        self.action = action
        self.takes = takes
        self.move = move
        self.beats = beats
        self.hit = hit
        self.energy = energy
        self.role = role
    }
}

public struct ClipLibrary: Sendable {
    public var cards: [ClipCard]

    public init(cards: [ClipCard]) {
        self.cards = cards
    }

    /// Cards that fit one situation. A clip card with no takes yet is skipped,
    /// so its folder can exist before the studio has recorded it.
    public func cards(for situation: ClipSituation) -> [ClipCard] {
        cards.filter { card in
            guard card.situation == situation, card.weight > 0 else { return false }
            if card.kind == .clip { return !card.takes.isEmpty }
            return true
        }
    }

    public var hasSeatedClip: Bool {
        !cards(for: .leftAlone).isEmpty
    }

    public static func load(from root: URL) throws -> ClipLibrary {
        let folders = try FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        var cards: [ClipCard] = []
        for folder in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let isDirectory = (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDirectory else { continue }
            let cardURL = folder.appendingPathComponent("card")
            guard FileManager.default.fileExists(atPath: cardURL.path),
                  let text = try? String(contentsOf: cardURL, encoding: .utf8),
                  let card = parseCard(text, folder: folder)
            else { continue }
            cards.append(card)
        }
        return ClipLibrary(cards: cards)
    }

    /// The library shipped beside the app. Nil when no clips have been recorded yet.
    /// Looks next to the executable and in the package build folder. It does not
    /// call `Bundle.module`, because that traps when the build folder is gone.
    public static func bundled() -> ClipLibrary? {
        for url in candidateFolders() {
            guard FileManager.default.fileExists(atPath: url.path),
                  let library = try? load(from: url),
                  !library.cards.isEmpty
            else { continue }
            return library
        }
        return nil
    }

    private static func candidateFolders() -> [URL] {
        let bundleName = "Slime_SlimeCore.bundle"
        var roots: [URL] = [Bundle.main.bundleURL]
        if let executable = Bundle.main.executableURL?.deletingLastPathComponent() {
            roots.append(executable)
        }
        if let resources = Bundle.main.resourceURL {
            roots.append(resources)
        }
        roots.append(Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS"))
        roots.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Resources"))
        var folders = roots.map {
            $0.appendingPathComponent(bundleName).appendingPathComponent("Clips")
        }
        if let resources = Bundle.main.resourceURL {
            folders.append(resources.appendingPathComponent("Clips"))
        }
        folders.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Clips"))
        let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        for config in ["debug", "release"] {
            folders.append(
                cwd.appendingPathComponent(".build/arm64-apple-macosx/\(config)/\(bundleName)/Clips")
            )
        }
        return folders
    }
}

/// Picks among the cards that say yes. It does not keep its own list of animations.
public struct ClipChooser: Sendable {
    public private(set) var lastClipName: String?
    private var lastTakeName: String?
    private var rng: SeededRandom

    public init(seed: UInt64) {
        rng = SeededRandom(seed: seed == 0 ? 1 : seed)
    }

    public mutating func pick(
        from library: ClipLibrary,
        situation: ClipSituation,
        napAllowed: Bool = true
    ) -> ClipCard? {
        var cards = library.cards(for: situation)
        if situation == .leftAlone {
            cards = cards.filter { card in
                switch card.action {
                case .excitedHop, .happyBounce:
                    return false
                case .nap:
                    return napAllowed
                default:
                    return true
                }
            }
        }
        guard !cards.isEmpty else { return nil }
        var choice = weighted(cards)
        var attempts = 0
        while choice.name == lastClipName, !choice.allowsRepeat, attempts < 40 {
            choice = weighted(cards)
            attempts += 1
        }
        if choice.name == lastClipName, !choice.allowsRepeat {
            if let fallback = cards.first(where: { $0.allowsRepeat }) ?? cards.first(where: { $0.name != choice.name }) {
                choice = fallback
            }
        }
        return choice
    }

    public mutating func pickTake(from card: ClipCard) -> ClipTake? {
        guard let first = card.takes.first else { return nil }
        if card.takes.count == 1 {
            lastTakeName = first.name
            return first
        }
        var choice = card.takes.randomElement(using: &rng) ?? first
        var attempts = 0
        while choice.name == lastTakeName, attempts < 12 {
            choice = card.takes.randomElement(using: &rng) ?? first
            attempts += 1
        }
        lastTakeName = choice.name
        return choice
    }

    public mutating func noteClip(_ name: String) {
        lastClipName = name
    }

    private mutating func weighted(_ cards: [ClipCard]) -> ClipCard {
        let total = cards.reduce(0.0) { $0 + max($1.weight, 0) }
        guard total > 0, let first = cards.first else { return cards[0] }
        var cursor = Double.random(in: 0 ..< total, using: &rng)
        for card in cards {
            let weight = max(card.weight, 0)
            if cursor < weight { return card }
            cursor -= weight
        }
        return first
    }
}

// MARK: - Cards and bytes

func parseCard(_ text: String, folder: URL) -> ClipCard? {
    var fields: [String: String] = [:]
    for raw in text.split(whereSeparator: \.isNewline) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty || line.hasPrefix("#") { continue }
        let parts = line.split(separator: ":", maxSplits: 1).map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard parts.count == 2, !parts[0].isEmpty else { continue }
        fields[parts[0]] = parts[1]
    }
    let folderName = folder.lastPathComponent
    guard fields["name"] == folderName,
          let kind = fields["kind"].flatMap(ClipKind.init(rawValue:)),
          let situation = fields["situation"].flatMap(ClipSituation.init(rawValue:)),
          let weight = fields["weight"].flatMap(Double.init),
          weight.isFinite,
          let repeatFlag = fields["repeat"]
    else { return nil }
    let allowsRepeat = repeatFlag == "yes"
    guard allowsRepeat || repeatFlag == "no" else { return nil }
    let action = fields["action"].flatMap(ClipAction.init(rawValue:))
    let move = fields["move"].flatMap { $0.isEmpty ? nil : $0 }
    if kind == .clip, action == nil, move == nil { return nil }
    let beats = fields["beats"].flatMap(Double.init).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    let hit = fields["hit"].flatMap(Double.init).flatMap { $0.isFinite ? $0 : nil }
    let energy = fields["energy"].flatMap(parseEnergy)
    let role = fields["role"].flatMap(DanceRole.init(rawValue:))
    var takes: [ClipTake] = []
    if kind == .clip {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )) ?? []
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = file.lastPathComponent
            guard name.hasPrefix("take-") else { continue }
            guard let take = try? ClipTake.read(from: file, name: name) else { continue }
            takes.append(take)
        }
    }
    return ClipCard(
        name: folderName,
        kind: kind,
        situation: situation,
        weight: weight,
        allowsRepeat: allowsRepeat,
        action: action,
        takes: takes,
        move: move,
        beats: beats,
        hit: hit,
        energy: energy,
        role: role
    )
}

/// `0.3-0.7`: two numbers from 0 to 1, the first not above the second.
private func parseEnergy(_ text: String) -> ClosedRange<Double>? {
    let parts = text.split(separator: "-", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
    guard parts.count == 2, let lo = Double(parts[0]), let hi = Double(parts[1]),
          lo.isFinite, hi.isFinite, lo >= 0, hi <= 1, lo <= hi
    else { return nil }
    return lo ... hi
}

private func appendUInt16(_ value: UInt16, to data: inout Data) {
    data.append(UInt8(value & 0xFF))
    data.append(UInt8(value >> 8))
}

private func appendUInt32(_ value: UInt32, to data: inout Data) {
    data.append(UInt8(value & 0xFF))
    data.append(UInt8((value >> 8) & 0xFF))
    data.append(UInt8((value >> 16) & 0xFF))
    data.append(UInt8((value >> 24) & 0xFF))
}

private func appendFloat(_ value: Double, to data: inout Data) {
    var bits = Float(value).bitPattern.littleEndian
    withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
}

private func readUInt16(_ data: Data, _ index: inout Int) throws -> UInt16 {
    guard index + 2 <= data.count else { throw ClipFileError.short }
    let value = UInt16(data[index]) | (UInt16(data[index + 1]) << 8)
    index += 2
    return value
}

private func readUInt32(_ data: Data, _ index: inout Int) throws -> UInt32 {
    guard index + 4 <= data.count else { throw ClipFileError.short }
    let value = UInt32(data[index])
        | (UInt32(data[index + 1]) << 8)
        | (UInt32(data[index + 2]) << 16)
        | (UInt32(data[index + 3]) << 24)
    index += 4
    return value
}

extension ClipAction {
    var idleAction: SlimeMind.IdleAction {
        switch self {
        case .lookAround: .lookAround
        case .excitedHop: .excitedHop
        case .wiggle: .wiggle
        case .nap: .nap
        case .happyBounce: .happyBounce
        case .stayStill: .stayStill
        }
    }
}

private func readFloat(_ data: Data, _ index: inout Int) throws -> Double {
    guard index + 4 <= data.count else { throw ClipFileError.short }
    let bits = UInt32(data[index])
        | (UInt32(data[index + 1]) << 8)
        | (UInt32(data[index + 2]) << 16)
        | (UInt32(data[index + 3]) << 24)
    index += 4
    return Double(Float(bitPattern: bits))
}
