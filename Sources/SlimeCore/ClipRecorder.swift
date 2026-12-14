import Foundation

/// One drawn frame of a take. The pet does not play this. The GIF does,
/// so the owner can see the performance before it sits on the Dock.
public struct ClipPreviewFrame: Sendable {
    public var outline: [Vec2]
    public var face: FaceLayout
    public var blink: Double

    public init(outline: [Vec2], face: FaceLayout, blink: Double) {
        self.outline = outline
        self.face = face
        self.blink = blink
    }
}

public struct ClipPreview: Sendable {
    public var folder: String
    public var take: String
    public var dockTop: Double
    public var frames: [ClipPreviewFrame]
    public var drift: Vec2
    public var landed: Bool

    public init(
        folder: String,
        take: String,
        dockTop: Double,
        frames: [ClipPreviewFrame],
        drift: Vec2,
        landed: Bool
    ) {
        self.folder = folder
        self.take = take
        self.dockTop = dockTop
        self.frames = frames
        self.drift = drift
        self.landed = landed
    }
}

/// Records left-alone takes with the same body and the same mind as the pet.
/// One step is 1/120 s. A frame is saved every other step, which is 60 fps.
public enum ClipStudio {
    public static func recordTakes(
        in root: URL,
        world: WorldGeometry,
        takes: Int = 3,
        onTake: (ClipPreview) -> Void = { _ in }
    ) throws {
        let library = try ClipLibrary.load(from: root)
        let clipCards = library.cards
            .filter { $0.kind == .clip && $0.action != nil }
            .sorted { $0.name < $1.name }
        let dockTop = world.dock?.solidBox.maxY ?? 0
        let sim = SlimeSimulation(world: world, radius: 26, seed: 11)
        for card in clipCards {
            guard let action = card.action else { continue }
            let folder = root.appendingPathComponent(card.name, isDirectory: true)
            for index in 1 ... takes {
                let captured = recordLanding(
                    action: action,
                    folder: card.name,
                    take: "take-\(index)",
                    dockTop: dockTop,
                    sim: sim
                )
                let url = folder.appendingPathComponent("take-\(index)")
                try captured.take.write(to: url)
                onTake(captured.preview)
                if !captured.preview.landed {
                    sim.placeOnDock()
                }
            }
        }
    }

    /// Short of the mind's own idle timer, so the next action does not start
    /// halfway through the take.
    static func seconds(for action: ClipAction) -> Double {
        switch action {
        case .stayStill: 1.8
        case .lookAround: 0.8
        case .wiggle: 1.0
        case .nap: 3.2
        case .happyBounce: 1.15
        case .excitedHop: 1.75
        }
    }
}

private struct CapturedTake {
    var preview: ClipPreview
    var take: ClipTake
}

private func recordLanding(
    action: ClipAction,
    folder: String,
    take: String,
    dockTop: Double,
    sim: SlimeSimulation
) -> CapturedTake {
    var best: CapturedTake?
    var bestScore = Double.infinity
    for attempt in 0 ..< 4 {
        if attempt > 0 { sim.placeOnDock() }
        let captured = capture(
            action: action,
            folder: folder,
            take: take,
            dockTop: dockTop,
            sim: sim
        )
        if captured.preview.landed { return captured }
        let score = abs(captured.preview.drift.x) + abs(captured.preview.drift.y)
        if score < bestScore {
            bestScore = score
            best = captured
        }
    }
    return best ?? CapturedTake(
        preview: ClipPreview(
            folder: folder,
            take: take,
            dockTop: dockTop,
            frames: [],
            drift: .zero,
            landed: false
        ),
        take: ClipTake(name: take, frames: [])
    )
}

private func capture(
    action: ClipAction,
    folder: String,
    take: String,
    dockTop: Double,
    sim: SlimeSimulation
) -> CapturedTake {
    sim.prepareIdleTake(action)
    let home = sim.skinCentroid
    let steps = Int((ClipStudio.seconds(for: action) * 120).rounded())
    var samples: [ClipFrame] = []
    var pictures: [ClipPreviewFrame] = []
    var index = 0
    while index <= steps {
        if index % 2 == 0 {
            samples.append(ClipFrame(
                positions: sim.skinPositions.map { $0 - home },
                velocities: sim.skinVelocities
            ))
            let state = sim.renderState
            pictures.append(ClipPreviewFrame(
                outline: state.outline,
                face: state.face,
                blink: state.blink
            ))
        }
        if index == steps { break }
        sim.advance(frameDt: 1.0 / 120.0)
        index += 1
    }
    let drift = sim.skinCentroid - home
    let landed = sim.touchingDock && abs(drift.x) < 18 && abs(drift.y) < 18
    return CapturedTake(
        preview: ClipPreview(
            folder: folder,
            take: take,
            dockTop: dockTop,
            frames: pictures,
            drift: drift,
            landed: landed
        ),
        take: ClipTake(name: take, frames: samples)
    )
}

// MARK: - Dance takes

/// How one recorded dance take came out.
public struct DanceTakeReport: Sendable {
    public var folder: String
    public var take: String
    /// Mean skin gap, in points, between the end of the steady loop and its
    /// first frame, before the baked blend closes it.
    public var seam: Double
    /// Where the hit frame's centroid sits against the seat he started on.
    public var drift: Vec2
    /// How far his centroid moved over the kept loop, before the blend closes it.
    public var loopDrift: Vec2
    /// Height of the flattest frame against the tallest, 0 to 1.
    public var squash: Double
    public var preview: ClipPreview
}

extension ClipStudio {
    /// Seconds per beat each dance band is recorded at. Playback stretches
    /// a band by at most 0.8 to 1.25 times.
    public static let danceBands: [(label: String, period: Double)] = [
        ("b42", 0.42), ("b56", 0.56), ("b78", 0.78),
    ]
    /// Same timing, two sizes, so the frames line up and can be mixed.
    public static let danceStrengths: [(label: String, strength: Double)] = [
        ("soft", 0.7), ("strong", 1.0),
    ]
    /// A take runs this many loops of the score before a loop may be kept,
    /// so the motion has settled into a steady repeat. The next few loops
    /// are candidates, and the one that closes best is kept. A move that
    /// leaves the bar lands a little differently each time, so there are many.
    static let danceLoops = 6
    static let danceCandidates = 16

    /// Kick times, in seconds, of the loops a take may be cut from.
    static func danceKicks(loop: Double) -> [Double] {
        (0 ..< danceCandidates).map { Double(danceLoops - 1 + $0) * loop }
    }
    /// Places in the loop, evenly spread, that a take may be cut at.
    static let danceCutPhases = 8
    /// Frames at the end of a take that are bent onto frame 0.
    static let danceSeamFrames = 4

    /// Records every dancing card whose move has a score. Idle cards are left alone.
    /// `moves` limits the recording to those moves. Empty records them all.
    public static func recordDances(
        in root: URL,
        world: WorldGeometry,
        moves: Set<String> = [],
        onTake: (DanceTakeReport) -> Void = { _ in }
    ) throws {
        let library = try ClipLibrary.load(from: root)
        let cards = library.cards
            .filter { $0.kind == .clip && $0.situation == .dancing && $0.move != nil }
            .filter { moves.isEmpty || moves.contains($0.move ?? "") }
            .sorted { $0.name < $1.name }
        for card in cards {
            guard let move = card.move, let score = danceScore(move) else { continue }
            let folder = root.appendingPathComponent(card.name, isDirectory: true)
            for band in danceBands {
                for size in danceStrengths {
                    let name = "take-\(band.label)-\(size.label)"
                    let recorded = recordDanceTake(
                        score: score(band.period, size.strength),
                        period: band.period,
                        strength: size.strength,
                        folder: card.name,
                        take: name,
                        world: world
                    )
                    try recorded.take.write(to: folder.appendingPathComponent(name))
                    onTake(recorded.report)
                }
            }
        }
    }

    /// The score for a move at a tempo and a strength. Most moves scale with
    /// the driver's strength. A hop's height also sets its timing, so the
    /// hop scores are written per strength.
    static func danceScore(_ move: String) -> ((Double, Double) -> MuscleScore)? {
        switch move {
        case "bounce": { period, _ in .bounce(period: period) }
        case "sway": { period, _ in .sway(period: period) }
        case "hop": { period, strength in .hop(period: period, strength: strength) }
        case "shimmy": { period, _ in .shimmy(period: period) }
        case "pop": { period, strength in .pop(period: period, strength: strength) }
        case "nod": { period, _ in .nod(period: period) }
        case "pump": { period, strength in .pump(period: period, strength: strength) }
        case "pump-jump": { period, strength in .pumpJump(period: period, strength: strength) }
        case "pump-hold": { period, strength in .pumpHold(period: period, strength: strength) }
        default: nil
        }
    }

    /// One take: a fresh seat, the score for six loops, then the last loop
    /// cut from his flattest frame (the kick) and resampled to 60 fps.
    static func recordDanceTake(
        score: MuscleScore,
        period: Double,
        strength: Double,
        folder: String,
        take: String,
        world: WorldGeometry
    ) -> (take: ClipTake, report: DanceTakeReport) {
        let sim = SlimeSimulation(world: world, radius: 26, seed: 11)
        sim.prepareDanceTake(score, period: period, strength: strength)
        let home = sim.skinCentroid
        let rate = 120.0
        let loop = score.loopBeats * period
        let total = Int(((danceKicks(loop: loop).last ?? 0) + loop * 1.4) * rate)
        var positions: [[Vec2]] = [sim.skinPositions.map { $0 - home }]
        var velocities: [[Vec2]] = [sim.skinVelocities]
        // Fists are drawn onto the recorded body, driven by their springs.
        var right = FistSpring()
        var left = FistSpring()
        let fistSize = fistScale(strength)
        let seatBelly = positions[0].map(\.y).min() ?? 0
        for step in 0 ..< total {
            sim.advance(frameDt: 1 / rate)
            let skin = sim.skinVelocities
            if !score.fists.isEmpty {
                let before = velocities[velocities.count - 1]
                // Only a landing shakes a fist: he was in the air and falling.
                let belly = positions[positions.count - 1].map(\.y).min() ?? 0
                let landing = belly > seatBelly + 0.5 && meanY(before) < 0
                let lift = landing ? (meanY(skin) - meanY(before)) * rate : 0
                let goal = score.fistGoal(atBeat: Double(step) / rate / period)
                let retract = score.fistRetractDamping ?? FistSpring.damping
                right.step(goal: goal.right * fistSize, dt: 1 / rate,
                           damping: goal.right > 0 ? FistSpring.damping : retract, bodyLift: lift)
                left.step(goal: goal.left * fistSize, dt: 1 / rate,
                          damping: goal.left > 0 ? FistSpring.damping : retract, bodyLift: lift)
            }
            var here = sim.skinPositions.map { $0 - home }
            if !score.fists.isEmpty {
                here = FistKnob.apply(here, right: right.amount, left: left.amount, radius: 26)
            }
            positions.append(here)
            velocities.append(skin)
        }
        sim.finishDanceTake()

        let count = max(2, Int((loop * 60).rounded()))
        func sample(_ time: Double) -> ClipFrame {
            let at = time * rate
            let i = min(positions.count - 2, Int(at))
            let mix = min(1, max(0, at - Double(i)))
            return ClipFrame(
                positions: zip(positions[i], positions[i + 1]).map { $0 + ($1 - $0) * mix },
                velocities: zip(velocities[i], velocities[i + 1]).map { $0 + ($1 - $0) * mix }
            )
        }
        func gap(_ a: [Vec2], _ b: [Vec2]) -> Double {
            zip(a, b).reduce(0.0) { $0 + ($1.0 - $1.1).length } / Double(max(a.count, 1))
        }
        // A soft body never repeats exactly, so the loop that closes best
        // wins. It may be cut anywhere in the loop, at whole frames from a
        // kick: a cut in a calm moment closes far better than one in the
        // middle of a landing. The frames are then turned round so frame 0
        // is still the kick.
        var start = 0.0
        var shift = 0
        var seam = Double.infinity
        for kick in danceKicks(loop: loop) {
            for part in 0 ..< danceCutPhases {
                let offset = Int((Double(part) / Double(danceCutPhases) * Double(count)).rounded()) % count
                let cut = kick + Double(offset) * loop / Double(count)
                let closes = gap(sample(cut + loop).positions, sample(cut).positions)
                if closes < seam - 1e-9 {
                    seam = closes
                    start = cut
                    shift = offset
                }
            }
        }
        var frames = (0 ..< count).map { sample(start + Double($0) * loop / Double(count)) }
        var end = sample(start + loop)
        func centre(_ ps: [Vec2]) -> Vec2 { ps.reduce(Vec2.zero) { $0 + $1 } / Double(max(ps.count, 1)) }
        let loopDrift = centre(end.positions) - centre(frames[0].positions)
        // A lean or a hop can leave him a little to one side of where he
        // began. The loop is centred on the seat, so playback pins it there.
        let across = frames.reduce(0.0) { sum, frame in
            sum + frame.positions.reduce(0.0) { $0 + $1.x } / Double(max(frame.positions.count, 1))
        } / Double(max(frames.count, 1))
        for index in frames.indices {
            frames[index].positions = frames[index].positions.map { Vec2($0.x - across, $0.y) }
        }
        end.positions = end.positions.map { Vec2($0.x - across, $0.y) }
        let cutFirst = frames[0]
        // Bend the last few frames onto the cut's first, so the wrap has no step.
        let blend = min(danceSeamFrames, count - 1)
        for j in 0 ..< blend {
            let index = count - blend + j
            let t = Double(j + 1) / Double(blend + 1)
            let weight = t * t * (3 - 2 * t)
            frames[index].positions = zip(frames[index].positions, zip(cutFirst.positions, end.positions))
                .map { $0 + ($1.0 - $1.1) * weight }
            frames[index].velocities = zip(frames[index].velocities, zip(cutFirst.velocities, end.velocities))
                .map { $0 + ($1.0 - $1.1) * weight }
        }
        // Frame `count - shift` of the cut is the kick.
        let kickIndex = (count - shift) % count
        frames = Array(frames[kickIndex...] + frames[..<kickIndex])
        let first = frames[0]
        let clip = ClipTake(name: take, fps: 60, frames: frames)

        let heights = frames.map { height($0.positions) }
        let tallest = heights.max() ?? 1
        let squash = 1 - (heights.min() ?? tallest) / max(tallest, 1e-6)
        let centroid = first.positions.reduce(Vec2.zero) { $0 + $1 } / Double(first.positions.count)
        var pictures: [ClipPreviewFrame] = []
        for frame in frames {
            sim.installSkin(positions: frame.positions.map { $0 + home }, velocities: frame.velocities)
            let state = sim.renderState
            pictures.append(ClipPreviewFrame(outline: state.outline, face: state.face, blink: state.blink))
        }
        let report = DanceTakeReport(
            folder: folder,
            take: take,
            seam: seam,
            drift: centroid,
            loopDrift: loopDrift,
            squash: squash,
            preview: ClipPreview(
                folder: folder,
                take: take,
                dockTop: world.dock?.solidBox.maxY ?? 0,
                frames: pictures,
                drift: centroid,
                landed: abs(centroid.x) < 18 && abs(centroid.y) < 18
            )
        )
        return (clip, report)
    }

    /// A soft take's fists are a little smaller than a strong one's.
    static func fistScale(_ strength: Double) -> Double {
        1 - (1 - min(1, max(0, strength))) * 0.67
    }

    private static func meanY(_ points: [Vec2]) -> Double {
        points.reduce(0.0) { $0 + $1.y } / Double(max(points.count, 1))
    }

    private static func height(_ points: [Vec2]) -> Double {
        var lo = Double.infinity
        var hi = -Double.infinity
        for p in points {
            lo = min(lo, p.y)
            hi = max(hi, p.y)
        }
        return hi - lo
    }
}
