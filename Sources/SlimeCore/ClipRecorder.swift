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
