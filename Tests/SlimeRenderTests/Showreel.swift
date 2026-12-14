import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers
import XCTest
import SlimeCore
import SlimeRender

/// Marketing GIFs for the README: the real simulation and the real Metal
/// renderer, drawn onto a made-up desktop with a generic Dock.
/// Normal `swift test` skips this.
/// `SLIME_SHOWREEL=1 swift test --filter Showreel` writes `docs/media/*.gif`
/// and contact sheets in `build/showreel/`. The dance film is not for the
/// README: `SLIME_SHOWREEL_ONLY=dance-bounce,dance-sway` writes those to `build/showreel/` only.
final class ShowreelTests: XCTestCase {
    func testShowreel() throws {
        guard ProcessInfo.processInfo.environment["SLIME_SHOWREEL"] == "1" else { return }
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let renderer = try XCTUnwrap(SlimeRenderer(device: device))
        let root = reelRepoRoot()
        let work = root.appendingPathComponent("build/showreel", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let media = root.appendingPathComponent("docs/media", isDirectory: true)
        let clips = try ClipLibrary.load(from: root.appendingPathComponent("Sources/SlimeCore/Clips", isDirectory: true))
        XCTAssertFalse(clips.cards.isEmpty)

        let desk = Desk()
        let studio = ReelStudio(renderer: renderer, desk: desk, clips: clips, work: work, media: media)

        // `SLIME_SHOWREEL_ONLY=nap,throw` remakes just those scenes.
        let only = Set((ProcessInfo.processInfo.environment["SLIME_SHOWREEL_ONLY"] ?? "")
            .split(separator: ",").map(String.init))
        // A scene that is not for the README runs only when asked for by name.
        func wanted(_ name: String, readme: Bool = true) -> Bool {
            only.isEmpty ? readme : only.contains(name)
        }
        if wanted("sit") { try studio.sit() }
        if wanted("nap") { try studio.nap() }
        if wanted("throw") { try studio.throwScene() }
        if wanted("poke") { try studio.poke() }
        if wanted("happy") { try studio.pet() }
        // `SLIME_SHOWREEL_ONLY=dance-bounce` films a recorded move to a drum
        // track, into `build/showreel/` only. One scene per move.
        for move in ["bounce", "sway", "hop", "shimmy", "pop", "nod", "pump", "pump-jump", "pump-hold"] where wanted("dance-\(move)", readme: false) {
            try studio.danceFilm(move: move)
        }
        // `SLIME_SHOWREEL_ONLY=dance-mix`: the director dancing a song with shape.
        if wanted("dance-mix", readme: false) { try studio.danceMix() }
    }
}

// MARK: - The made-up desktop

/// One screen, one Dock, nine plain icons. Every scene uses this world.
private struct Desk {
    let screen = Box(0, 0, 862, 560)
    let dock: DockShape
    let icons: [Icon]
    let separatorX: Double
    let radius = 26.0

    struct Icon {
        var rect: CGRect
        var color: (Double, Double, Double)
        var glyph: Int
        var running: Bool
    }

    static let iconSize = 40.0
    static let pad = 7.0
    static let gap = 7.0
    static let separatorRoom = 12.0

    init() {
        let count = 9
        let width = 2 * Self.pad + Double(count) * Self.iconSize + Double(count - 1) * Self.gap + Self.separatorRoom
        let height = Self.iconSize + 2 * Self.pad
        let centerX = 500.0
        let minY = 4.0
        let box = Box(centerX - width / 2, minY, centerX + width / 2, minY + height)
        dock = DockMath.shape(frame: box, radius: radius)
        let colors: [(Double, Double, Double)] = [
            (1.00, 0.56, 0.50), (1.00, 0.76, 0.36), (0.42, 0.82, 0.62),
            (0.27, 0.71, 0.79), (0.40, 0.62, 0.98), (0.48, 0.47, 0.91),
            (0.70, 0.52, 0.93), (0.96, 0.53, 0.75), (0.56, 0.62, 0.70),
        ]
        var x = box.minX + Self.pad
        var icons: [Icon] = []
        var separator = 0.0
        for index in 0 ..< count {
            if index == count - 1 {
                separator = (x - Self.gap) + (Self.gap + Self.separatorRoom) / 2
                x += Self.separatorRoom
            }
            icons.append(Icon(
                rect: CGRect(x: x, y: minY + Self.pad, width: Self.iconSize, height: Self.iconSize),
                color: colors[index],
                glyph: index,
                running: [0, 2, 4, 5].contains(index)
            ))
            x += Self.iconSize + Self.gap
        }
        self.icons = icons
        separatorX = separator
    }

    var world: WorldGeometry { WorldGeometry(screens: [screen], dock: dock) }

    /// Wallpaper, bezel past the screen edge, Dock and icons, in world points.
    func draw(in context: CGContext, view: Box, pixelsPerPoint: Double) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        // Past the screen edge: the dark display border.
        context.setFillColor(rgb(0.07, 0.07, 0.08))
        context.fill(cgRect(view).insetBy(dx: -4, dy: -4))

        context.saveGState()
        let screenRect = cgRect(screen)
        context.addPath(CGPath(roundedRect: screenRect, cornerWidth: 2, cornerHeight: 2, transform: nil))
        context.clip()
        let base = CGGradient(colorsSpace: space, colors: [
            rgb(0.99, 0.82, 0.78), rgb(0.93, 0.80, 0.90), rgb(0.80, 0.79, 0.97), rgb(0.72, 0.83, 0.98),
        ] as CFArray, locations: [0, 0.18, 0.42, 1])!
        context.drawLinearGradient(base, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: screen.maxY), options: [])
        glow(context, space: space, at: CGPoint(x: 360, y: 150), radius: 300, color: (0.70, 0.93, 0.86), alpha: 0.75)
        glow(context, space: space, at: CGPoint(x: 790, y: 70), radius: 260, color: (1.00, 0.88, 0.70), alpha: 0.7)
        glow(context, space: space, at: CGPoint(x: 560, y: 260), radius: 220, color: (0.86, 0.78, 1.00), alpha: 0.55)
        // Two soft sweeping bands, like a calm system wallpaper.
        band(context, from: 196, control1: (220, 250), control2: (560, 60), to: 150, thickness: 46, alpha: 0.16)
        band(context, from: 120, control1: (300, 40), control2: (640, 210), to: 70, thickness: 30, alpha: 0.12)
        context.restoreGState()

        drawDock(in: context, space: space, pixelsPerPoint: pixelsPerPoint)
    }

    private func drawDock(in context: CGContext, space: CGColorSpace, pixelsPerPoint: Double) {
        let rect = cgRect(dock.box)
        let path = CGPath(roundedRect: rect, cornerWidth: dock.cornerRadius, cornerHeight: dock.cornerRadius, transform: nil)
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -2 * pixelsPerPoint),
            blur: 10 * pixelsPerPoint,
            color: rgb(0.25, 0.18, 0.35, 0.18)
        )
        context.addPath(path)
        context.setFillColor(rgb(1, 1, 1, 0.40))
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(path)
        context.clip()
        let frost = CGGradient(colorsSpace: space, colors: [
            rgb(1, 1, 1, 0.22), rgb(1, 1, 1, 0.06),
        ] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(frost, start: CGPoint(x: 0, y: rect.maxY), end: CGPoint(x: 0, y: rect.minY), options: [])
        context.restoreGState()

        // Thin highlight along the top, faint rim around the rest.
        context.saveGState()
        context.addPath(path)
        context.setStrokeColor(rgb(0.30, 0.22, 0.40, 0.16))
        context.setLineWidth(0.6)
        context.strokePath()
        let inner = rect.insetBy(dx: 0.7, dy: 0.7)
        let innerPath = CGPath(
            roundedRect: inner,
            cornerWidth: dock.cornerRadius - 0.7,
            cornerHeight: dock.cornerRadius - 0.7,
            transform: nil
        )
        context.addPath(innerPath)
        context.clip(to: CGRect(x: rect.minX, y: rect.maxY - dock.cornerRadius, width: rect.width, height: dock.cornerRadius))
        context.addPath(innerPath)
        context.setStrokeColor(rgb(1, 1, 1, 0.75))
        context.setLineWidth(0.7)
        context.strokePath()
        context.restoreGState()

        context.setStrokeColor(rgb(0.30, 0.25, 0.40, 0.22))
        context.setLineWidth(0.8)
        context.move(to: CGPoint(x: separatorX, y: rect.minY + 9))
        context.addLine(to: CGPoint(x: separatorX, y: rect.maxY - 9))
        context.strokePath()

        for icon in icons {
            drawIcon(icon, in: context, space: space, pixelsPerPoint: pixelsPerPoint)
        }
    }

    private func drawIcon(_ icon: Icon, in context: CGContext, space: CGColorSpace, pixelsPerPoint: Double) {
        let r = icon.rect
        let corner = r.width * 0.225
        let path = CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil)
        let (red, green, blue) = icon.color
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -1 * pixelsPerPoint), blur: 2.5 * pixelsPerPoint, color: rgb(0.1, 0.05, 0.2, 0.22))
        context.addPath(path)
        context.setFillColor(rgb(red, green, blue))
        context.fillPath()
        context.restoreGState()

        context.saveGState()
        context.addPath(path)
        context.clip()
        let shade = CGGradient(colorsSpace: space, colors: [
            rgb(min(1, red + 0.12), min(1, green + 0.12), min(1, blue + 0.12)),
            rgb(red * 0.86, green * 0.86, blue * 0.86),
        ] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(shade, start: CGPoint(x: 0, y: r.maxY), end: CGPoint(x: 0, y: r.minY), options: [])
        context.restoreGState()

        let c = CGPoint(x: r.midX, y: r.midY)
        let s = r.width
        let white = rgb(1, 1, 1, 0.95)
        context.setFillColor(white)
        context.setStrokeColor(white)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        switch icon.glyph {
        case 0:
            context.fillEllipse(in: CGRect(x: c.x - 0.17 * s, y: c.y - 0.17 * s, width: 0.34 * s, height: 0.34 * s))
        case 1:
            context.setLineWidth(0.07 * s)
            for (i, w) in [0.44, 0.30, 0.38].enumerated() {
                let y = c.y + 0.14 * s - Double(i) * 0.14 * s
                context.move(to: CGPoint(x: c.x - 0.22 * s, y: y))
                context.addLine(to: CGPoint(x: c.x - 0.22 * s + w * s, y: y))
            }
            context.strokePath()
        case 2:
            context.setLineWidth(0.08 * s)
            context.strokeEllipse(in: CGRect(x: c.x - 0.2 * s, y: c.y - 0.2 * s, width: 0.4 * s, height: 0.4 * s))
        case 3:
            context.move(to: CGPoint(x: c.x - 0.12 * s, y: c.y + 0.2 * s))
            context.addLine(to: CGPoint(x: c.x + 0.2 * s, y: c.y))
            context.addLine(to: CGPoint(x: c.x - 0.12 * s, y: c.y - 0.2 * s))
            context.closePath()
            context.fillPath()
        case 4:
            for dx in [-0.11, 0.11] {
                for dy in [-0.11, 0.11] {
                    context.fillEllipse(in: CGRect(x: c.x + dx * s - 0.075 * s, y: c.y + dy * s - 0.075 * s, width: 0.15 * s, height: 0.15 * s))
                }
            }
        case 5:
            context.setLineWidth(0.075 * s)
            let box = CGRect(x: c.x - 0.18 * s, y: c.y - 0.18 * s, width: 0.36 * s, height: 0.36 * s)
            context.addPath(CGPath(roundedRect: box, cornerWidth: 0.07 * s, cornerHeight: 0.07 * s, transform: nil))
            context.strokePath()
        case 6:
            context.setLineWidth(0.075 * s)
            context.move(to: CGPoint(x: c.x - 0.22 * s, y: c.y))
            context.addCurve(
                to: CGPoint(x: c.x + 0.22 * s, y: c.y),
                control1: CGPoint(x: c.x - 0.08 * s, y: c.y + 0.24 * s),
                control2: CGPoint(x: c.x + 0.08 * s, y: c.y - 0.24 * s)
            )
            context.strokePath()
        case 7:
            context.move(to: CGPoint(x: c.x, y: c.y + 0.22 * s))
            context.addLine(to: CGPoint(x: c.x + 0.2 * s, y: c.y))
            context.addLine(to: CGPoint(x: c.x, y: c.y - 0.22 * s))
            context.addLine(to: CGPoint(x: c.x - 0.2 * s, y: c.y))
            context.closePath()
            context.fillPath()
        default:
            context.setLineWidth(0.08 * s)
            context.move(to: CGPoint(x: c.x - 0.18 * s, y: c.y))
            context.addLine(to: CGPoint(x: c.x + 0.18 * s, y: c.y))
            context.move(to: CGPoint(x: c.x, y: c.y - 0.18 * s))
            context.addLine(to: CGPoint(x: c.x, y: c.y + 0.18 * s))
            context.strokePath()
        }

        if icon.running {
            context.setFillColor(rgb(0.25, 0.22, 0.32, 0.55))
            let y = dock.box.minY + 2.6
            context.fillEllipse(in: CGRect(x: r.midX - 1.4, y: y - 1.4, width: 2.8, height: 2.8))
        }
    }

    private func glow(_ context: CGContext, space: CGColorSpace, at point: CGPoint, radius: Double, color: (Double, Double, Double), alpha: Double) {
        let gradient = CGGradient(colorsSpace: space, colors: [
            rgb(color.0, color.1, color.2, alpha), rgb(color.0, color.1, color.2, 0),
        ] as CFArray, locations: [0, 1])!
        context.drawRadialGradient(gradient, startCenter: point, startRadius: 0, endCenter: point, endRadius: radius, options: [])
    }

    private func band(
        _ context: CGContext,
        from y0: Double,
        control1: (Double, Double),
        control2: (Double, Double),
        to y1: Double,
        thickness: Double,
        alpha: Double
    ) {
        let w = screen.maxX
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: y0))
        path.addCurve(
            to: CGPoint(x: w, y: y1),
            control1: CGPoint(x: control1.0, y: control1.1),
            control2: CGPoint(x: control2.0, y: control2.1)
        )
        path.addLine(to: CGPoint(x: w, y: y1 - thickness))
        path.addCurve(
            to: CGPoint(x: 0, y: y0 - thickness * 1.4),
            control1: CGPoint(x: control2.0, y: control2.1 - thickness * 1.3),
            control2: CGPoint(x: control1.0, y: control1.1 - thickness * 0.8)
        )
        path.closeSubpath()
        context.addPath(path)
        context.setFillColor(rgb(1, 1, 1, alpha))
        context.fillPath()
    }
}

// MARK: - Scenes

private let tick = 1.0 / 60.0
/// Every third simulated frame goes into the GIF: 20 fps.
private let stride3 = 3
private let gifFPS = 20.0

private struct Shot {
    var state: RenderState
    var cursor: Vec2?
    var pressed: Bool
    var activity: Activity
}

/// Drives one simulation with a pretend mouse and keeps every frame.
private final class Rig {
    let sim: SlimeSimulation
    private(set) var shots: [Shot] = []
    private(set) var cursor: Vec2?
    private(set) var holding = false
    var recording = true

    init(desk: Desk, clips: ClipLibrary, seed: UInt64) {
        sim = SlimeSimulation(world: desk.world, radius: desk.radius, seed: seed, params: SoftBodyParams())
        sim.useClips(clips, seed: seed &* 7919 &+ 3)
    }

    func step() {
        if holding, let cursor { sim.drag(to: cursor) }
        sim.setPointer(cursor)
        sim.advance(frameDt: tick)
        guard recording else { return }
        shots.append(Shot(state: sim.renderState, cursor: cursor, pressed: holding, activity: sim.mind.activity))
    }

    func wait(_ seconds: Double) {
        for _ in 0 ..< frames(seconds) { step() }
    }

    /// Runs until `done` is true or `limit` seconds pass. True if it happened.
    @discardableResult
    func wait(upTo limit: Double, until done: (SlimeSimulation) -> Bool) -> Bool {
        for _ in 0 ..< frames(limit) {
            step()
            if done(sim) { return true }
        }
        return false
    }

    func appear(at point: Vec2) { cursor = point }
    func vanish() { cursor = nil }

    /// Eased glide with a slight arc, like a hand moving a mouse.
    func glide(to target: Vec2, seconds: Double, arc: Double = 0) {
        guard let from = cursor else { cursor = target; return }
        let n = max(1, frames(seconds))
        let along = target - from
        let side = along.length > 0 ? along.normalized.perp : Vec2.zero
        for i in 1 ... n {
            let t = Double(i) / Double(n)
            let eased = t * t * (3 - 2 * t)
            cursor = from + along * eased + side * (arc * Darwin.sin(Double.pi * eased))
            step()
        }
    }

    /// Straight, unsmoothed move: a flick.
    func flick(to target: Vec2, seconds: Double) {
        guard let from = cursor else { return }
        let n = max(1, frames(seconds))
        for i in 1 ... n {
            let t = Double(i) / Double(n)
            cursor = from + (target - from) * (t * t)
            step()
        }
    }

    func press() throws {
        guard let cursor, sim.grab(at: cursor) else { throw ReelError.missedGrab }
        holding = true
    }

    func release() {
        sim.release()
        holding = false
    }

    private func frames(_ seconds: Double) -> Int { Int((seconds / tick).rounded()) }
}

private enum ReelError: Error, CustomStringConvertible {
    case missedGrab
    case noTake(String)
    case gif(String)

    var description: String {
        switch self {
        case .missedGrab: return "The pretend mouse missed him."
        case .noTake(let name): return "No usable take for \(name)."
        case .gif(let name): return "Could not write \(name)."
        }
    }
}

private final class ReelStudio {
    let renderer: SlimeRenderer
    let desk: Desk
    let clips: ClipLibrary
    let work: URL
    let media: URL

    init(renderer: SlimeRenderer, desk: Desk, clips: ClipLibrary, work: URL, media: URL) {
        self.renderer = renderer
        self.desk = desk
        self.clips = clips
        self.work = work
        self.media = media
    }

    private func view(centerX: Double) -> Box {
        // A strip of the display border shows under the screen's bottom edge.
        Box(centerX - 160, -8, centerX + 160, 172)
    }

    private func fresh(seed: UInt64, warmup: Double = 2) -> Rig {
        let rig = Rig(desk: desk, clips: clips, seed: seed)
        rig.recording = false
        rig.wait(warmup)
        rig.recording = true
        return rig
    }

    // 1. Sitting: the best stretch of a calm minute that holds a look-around,
    // a blink and a wiggle, and ends where it began.
    func sit() throws {
        var best: (score: Double, shots: [Shot], range: Range<Int>)?
        for seed in UInt64(1) ... 8 {
            let rig = fresh(seed: seed)
            rig.wait(50)
            let shots = rig.shots
            guard let pick = bestWindow(shots, length: 330 ... 420, scoring: { range in
                var score = 0.0
                let acts = shots[range].map(\.activity)
                if !acts.contains(.wiggling) { score += 40 }
                if !acts.contains(.lookingAround) { score += 15 }
                if !shots[range].contains(where: { $0.state.blink > 0.6 }) { score += 8 }
                return score
            }) else { continue }
            if best == nil || pick.score < best!.score {
                best = (pick.score, shots, pick.range)
            }
        }
        guard let best else { throw ReelError.noTake("sit") }
        fputs(String(format: "sit: score %.2f\n", best.score), stderr)
        try write("sit", shots: Array(best.shots[best.range]), view: view(centerX: meanX(best.shots[best.range])))
    }

    // 2. Nap: left alone for well over a minute (fast-forwarded, not drawn),
    // until the mind's own nap comes up. Awake, asleep, awake again.
    func nap() throws {
        var best: (score: Double, shots: [Shot], range: Range<Int>)?
        for seed in UInt64(1) ... 8 {
            let rig = Rig(desk: desk, clips: clips, seed: seed)
            rig.recording = false
            rig.wait(58)
            rig.recording = true
            guard rig.wait(upTo: 400, until: { $0.mind.activity == .napping }) else { continue }
            rig.wait(upTo: 30, until: { $0.mind.activity != .napping })
            rig.wait(3)
            let shots = rig.shots
            guard let start = shots.firstIndex(where: { $0.activity == .napping }),
                  let end = shots.lastIndex(where: { $0.activity == .napping })
            else { continue }
            let napSeconds = Double(end - start) * tick
            var localBest: (Double, Range<Int>)?
            for s in Swift.stride(from: max(0, start - 75), through: max(0, start - 21), by: 3) {
                for e in Swift.stride(from: s + 3, to: shots.count, by: 3) where e > end + 18 && e < end + 140 {
                    let score = seam(shots[s], shots[e]) + Double(e - s) * tick * 0.4
                    if localBest == nil || score < localBest!.0 { localBest = (score, s ..< e) }
                }
            }
            guard let localBest else { continue }
            // A longer nap reads better.
            let score = localBest.0 - napSeconds * 2
            fputs(String(format: "nap seed %d: nap %.1fs score %.2f\n", seed, napSeconds, score), stderr)
            if best == nil || score < best!.score { best = (score, shots, localBest.1) }
        }
        guard let best else { throw ReelError.noTake("nap") }
        try write("nap", shots: Array(best.shots[best.range]), view: view(centerX: meanX(best.shots[best.range])))
    }

    // 3. Grabbed, stretched and thrown down beside the Dock. He splats,
    // looks dizzy and put out, then hops home onto the Dock. The take starts
    // where his hop home lands, so the loop closes.
    func throwScene() throws {
        var best: (score: Double, shots: [Shot], range: Range<Int>, home: Vec2)?
        for seed in UInt64(1) ... 6 {
            var seat = desk.dock.solidBox.maxX - 2.5 * desk.radius
            for round in 0 ..< 4 {
                let take = try throwTake(seed: seed, seat: seat)
                fputs(String(format: "throw seed %d round %d: seat %.0f lands %.0f splat %@ score %.2f len %.1fs\n",
                             seed, round, seat, take.landed, take.splat ? "yes" : "no", take.score, Double(take.range.count) * tick), stderr)
                if take.splat, best == nil || take.score < best!.score {
                    best = (take.score, take.shots, take.range, take.home)
                }
                if abs(take.landed - seat) < 1.5 { break }
                seat = take.landed
            }
        }
        guard let best else { throw ReelError.noTake("throw") }
        let right = desk.screen.maxX + 14
        let left = min(best.home.x - 64, right - 320)
        let width = right - left
        try write("throw", shots: Array(best.shots[best.range]), view: Box(left, -8, right, -8 + width * 9 / 16))
    }

    private func throwTake(seed: UInt64, seat: Double) throws -> (shots: [Shot], range: Range<Int>, score: Double, landed: Double, splat: Bool, home: Vec2) {
        // Unfilmed: carry him to his seat and let him settle there.
        let rig = Rig(desk: desk, clips: clips, seed: seed)
        rig.recording = false
        rig.wait(1.5)
        rig.appear(at: rig.sim.renderState.centroid + Vec2(0, 6))
        try rig.press()
        rig.glide(to: Vec2(seat, 112), seconds: 1.0)
        rig.wait(0.4)
        rig.release()
        rig.vanish()
        rig.wait(5)
        rig.recording = true

        rig.wait(1.0)
        let home = rig.sim.renderState.centroid
        rig.appear(at: Vec2(home.x + 300, 250))
        rig.glide(to: home + Vec2(4, 12), seconds: 0.8, arc: 30)
        rig.wait(0.2)
        try rig.press()
        rig.wait(0.12)
        rig.glide(to: home + Vec2(-24, 80), seconds: 0.6, arc: -10)
        rig.wait(0.25)
        // Thrown down and to the right, let go in mid-air.
        let reach = Vec2(desk.dock.box.maxX + 2, 90)
        rig.flick(to: reach, seconds: 0.1)
        rig.release()
        rig.wait(0.1)
        rig.vanish()
        rig.wait(upTo: 14, until: { sim in
            let c = sim.renderState.centroid
            return sim.mind.isCalm && c.x < self.desk.dock.box.maxX - 20 && c.y > home.y - 4
        })
        rig.wait(1.5)
        let landed = rig.sim.renderState.centroid.x
        rig.wait(1.5)
        let shots = rig.shots
        let splat = shots.contains { $0.activity == .splat }
        let lastCursor = shots.lastIndex(where: { $0.cursor != nil }) ?? 0
        var localBest: (Double, Int)?
        for e in Swift.stride(from: 3, to: shots.count, by: 3) where e > lastCursor + 60 {
            let score = seam(shots[0], shots[e]) + Double(e) * tick * 0.15
            if localBest == nil || score < localBest!.0 { localBest = (score, e) }
        }
        let pick = localBest ?? (999, shots.count)
        return (shots, 0 ..< pick.1, pick.0, landed, splat, home)
    }

    // 4. The pointer comes by; his eyes follow it. It dips onto the Dock
    // beside him and he hops out of the way, then back the other way.
    func poke() throws {
        var best: (score: Double, shots: [Shot], range: Range<Int>)?
        for seed in UInt64(1) ... 6 {
            let rig = fresh(seed: seed)
            rig.wait(0.3)
            let start = rig.sim.renderState.centroid
            rig.appear(at: Vec2(start.x + 260, 290))
            rig.glide(to: Vec2(start.x + 80, 118), seconds: 0.9, arc: 20)
            rig.glide(to: Vec2(start.x + 55, 128), seconds: 0.5, arc: 6)
            rig.wait(0.3)
            rig.glide(to: Vec2(start.x + 62, 30), seconds: 0.45, arc: -8)
            rig.wait(1.7)
            let away = rig.sim.renderState.centroid
            rig.glide(to: Vec2(away.x + 20, 150), seconds: 0.7, arc: 18)
            rig.glide(to: Vec2(away.x - 70, 128), seconds: 0.6, arc: 10)
            rig.wait(0.25)
            rig.glide(to: Vec2(away.x - 58, 30), seconds: 0.45, arc: 8)
            rig.wait(1.9)
            rig.glide(to: Vec2(away.x - 260, -120), seconds: 0.8, arc: -20)
            rig.vanish()
            rig.wait(3)
            let shots = rig.shots
            guard let lastCursor = shots.lastIndex(where: { $0.cursor != nil }) else { continue }
            let hops = zip(shots, shots.dropFirst()).filter { $0.activity != .hopping && $1.activity == .hopping }.count
            let maxTop = shots.map(\.state.bounds.maxY).max() ?? 0
            var localBest: (Double, Int)?
            for e in Swift.stride(from: 3, to: shots.count, by: 3) where e > lastCursor + 15 {
                let score = seam(shots[0], shots[e]) + Double(e) * tick * 0.15
                if localBest == nil || score < localBest!.0 { localBest = (score, e) }
            }
            guard let localBest else { continue }
            let score = localBest.0 + (hops >= 3 ? 0 : 20) + (maxTop > 175 ? 30 : 0)
            fputs(String(format: "poke seed %d: hops %d top %.0f score %.2f\n", seed, hops, maxTop, score), stderr)
            if best == nil || score < best!.score { best = (score, shots, 0 ..< localBest.1) }
        }
        guard let best else { throw ReelError.noTake("poke") }
        let xs = best.shots[best.range].map(\.state.centroid.x)
        let mid = ((xs.min() ?? 500) + (xs.max() ?? 500)) / 2
        try write("poke", shots: Array(best.shots[best.range]), view: view(centerX: mid + 8))
    }

    // 5. Petting: the pointer rests on him and strokes; he smiles.
    func pet() throws {
        var best: (score: Double, shots: [Shot], range: Range<Int>)?
        for seed in UInt64(1) ... 8 {
            let rig = fresh(seed: seed)
            rig.wait(0.5)
            let start = rig.sim.renderState
            // Stroke the top of his head, just inside the skin, so the arrow
            // stays off his eyes.
            func crown(_ dx: Double) -> Vec2 {
                let x = start.centroid.x + dx
                let near = start.outline.filter { abs($0.x - x) < 3 }
                return Vec2(x, (near.map(\.y).max() ?? start.centroid.y) - 4)
            }
            rig.appear(at: Vec2(start.centroid.x + 250, 300))
            rig.glide(to: crown(26), seconds: 0.9, arc: 24)
            for _ in 0 ..< 3 {
                rig.glide(to: crown(12), seconds: 0.45, arc: -3)
                rig.glide(to: crown(26), seconds: 0.45, arc: -3)
            }
            rig.wait(0.3)
            rig.glide(to: Vec2(start.centroid.x + 270, 290), seconds: 0.8, arc: -20)
            rig.vanish()
            rig.wait(1.6)
            let shots = rig.shots
            guard let lastCursor = shots.lastIndex(where: { $0.cursor != nil }) else { continue }
            let happy = shots.filter { $0.state.faceKind == .happy }.count
            let wiggle = shots.contains { $0.activity == .wiggling }
            var localBest: (Double, Int)?
            for e in Swift.stride(from: 3, to: shots.count, by: 3) where e > lastCursor + 15 {
                let score = seam(shots[0], shots[e]) + Double(e) * tick * 0.15
                if localBest == nil || score < localBest!.0 { localBest = (score, e) }
            }
            guard let localBest else { continue }
            let score = localBest.0 - Double(happy) * tick * 3 + (wiggle ? -4 : 0)
            fputs(String(format: "pet seed %d: happy %.1fs wiggle %@ score %.2f\n", seed, Double(happy) * tick, wiggle ? "yes" : "no", score), stderr)
            if best == nil || score < best!.score { best = (score, shots, 0 ..< localBest.1) }
        }
        guard let best else { throw ReelError.noTake("pet") }
        try write("happy", shots: Array(best.shots[best.range]), view: view(centerX: meanX(best.shots[best.range])))
    }

    // MARK: Loop picking

    private func meanX(_ shots: ArraySlice<Shot>) -> Double {
        shots.map(\.state.centroid.x).reduce(0, +) / Double(max(shots.count, 1))
    }

    /// How visible the jump is when the GIF wraps from `a` back to `b`.
    private func seam(_ a: Shot, _ b: Shot) -> Double {
        let pa = a.state.outline
        let pb = b.state.outline
        var skin = 50.0
        if pa.count == pb.count, !pa.isEmpty {
            skin = zip(pa, pb).reduce(0.0) { $0 + ($1.0 - $1.1).length } / Double(pa.count)
        }
        let eyes = (a.state.face.left - b.state.face.left).length + (a.state.face.right - b.state.face.right).length
        var score = skin + 0.5 * eyes + 6 * abs(a.state.blink - b.state.blink) + 4 * abs(a.state.faceSwap - b.state.faceSwap)
        if a.state.faceKind != b.state.faceKind { score += 8 }
        switch (a.cursor, b.cursor) {
        case (nil, nil): break
        case let (x?, y?): score += (x - y).length / 4
        default: score += 30
        }
        return score
    }

    private func bestWindow(_ shots: [Shot], length: ClosedRange<Int>, scoring: (Range<Int>) -> Double) -> (score: Double, range: Range<Int>)? {
        var best: (Double, Range<Int>)?
        for s in Swift.stride(from: 0, to: shots.count - length.lowerBound, by: 3) {
            let head = shots[s]
            guard head.state.blink < 0.01, head.state.faceSwap < 0.01 else { continue }
            for e in Swift.stride(from: s + length.lowerBound, through: min(shots.count - 1, s + length.upperBound), by: 3) {
                let wrap = seam(head, shots[e])
                guard best == nil || wrap < best!.0 else { continue }
                let score = wrap + scoring(s ..< e)
                if best == nil || score < best!.0 { best = (score, s ..< e) }
            }
        }
        return best.map { ($0.0, $0.1) }
    }

    // MARK: Output

    private func write(_ name: String, shots: [Shot], view: Box) throws {
        let folder = work.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let compositor = Compositor(renderer: renderer, desk: desk, view: view)
        var frames: [CGImage] = []
        for index in Swift.stride(from: 0, to: shots.count, by: stride3) {
            let image = compositor.frame(shots[index])
            writeReelPNG(image, to: folder.appendingPathComponent(String(format: "frame-%04d.png", frames.count)))
            frames.append(image)
        }
        let gif = media.appendingPathComponent("\(name).gif")
        try encodeGIF(frames: frames, folder: folder, to: gif, name: name)
        let picks = (0 ..< 16).map { Int((Double($0) * Double(frames.count - 1) / 15).rounded()) }
        writeReelPNG(contactSheet(picks.map { frames[$0] }), to: work.appendingPathComponent("\(name)-sheet.png"))
        let size = (try? FileManager.default.attributesOfItem(atPath: gif.path)[.size] as? Int) ?? 0
        fputs(String(format: "%@: %d frames, %.1fs, %.0f KB\n", name, frames.count, Double(frames.count) / gifFPS, Double(size) / 1024), stderr)
    }

    private func encodeGIF(frames: [CGImage], folder: URL, to gif: URL, name: String) throws {
        try? FileManager.default.removeItem(at: gif)
        let candidates = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
        if let ffmpeg = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: ffmpeg)
            process.arguments = [
                "-v", "error", "-y",
                "-framerate", String(Int(gifFPS)),
                "-i", folder.appendingPathComponent("frame-%04d.png").path,
                "-filter_complex",
                "[0:v]split[a][b];[a]palettegen=max_colors=256:stats_mode=full[p];[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle",
                "-loop", "0",
                gif.path,
            ]
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus == 0 { return }
        }
        // Fallback without ffmpeg: ImageIO's own GIF writer.
        guard let destination = CGImageDestinationCreateWithURL(gif as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else {
            throw ReelError.gif(name)
        }
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / gifFPS]] as CFDictionary
        for frame in frames { CGImageDestinationAddImage(destination, frame, delay) }
        guard CGImageDestinationFinalize(destination) else { throw ReelError.gif(name) }
    }
}

// MARK: - Compositing

/// Desktop, then the Metal slime, then his floating marks, then the pointer.
/// Drawn at twice the GIF size and scaled down for smooth edges.
private final class Compositor {
    let renderer: SlimeRenderer
    let desk: Desk
    let view: Box
    let outWidth: Int
    let outHeight: Int
    let supersample = 2
    private let marks = MarkPainter()
    private let space = CGColorSpace(name: CGColorSpace.sRGB)!

    init(renderer: SlimeRenderer, desk: Desk, view: Box, outWidth: Int = 640, outHeight: Int = 360) {
        self.renderer = renderer
        self.desk = desk
        self.view = view
        self.outWidth = outWidth
        self.outHeight = outHeight
    }

    func frame(_ shot: Shot) -> CGImage {
        let width = outWidth * supersample
        let height = outHeight * supersample
        let scale = Double(width) / view.width
        let context = makeContext(width: width, height: height)
        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -view.minX, y: -view.minY)
        desk.draw(in: context, view: view, pixelsPerPoint: scale)
        context.restoreGState()

        let texture = renderer.renderToTexture(shot.state, viewport: view, scale: scale)
        context.draw(reelImage(from: texture), in: CGRect(x: 0, y: 0, width: width, height: height))

        context.saveGState()
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -view.minX, y: -view.minY)
        for prop in shot.state.props where prop.alpha > 0.001 {
            marks.draw(prop, in: context)
        }
        if let cursor = shot.cursor {
            drawPointer(at: cursor, pressed: shot.pressed, in: context, pixelsPerPoint: scale)
        }
        context.restoreGState()

        let big = context.makeImage()!
        let small = makeContext(width: outWidth, height: outHeight)
        small.interpolationQuality = .high
        small.draw(big, in: CGRect(x: 0, y: 0, width: outWidth, height: outHeight))
        return small.makeImage()!
    }

    /// A plain arrow pointer, black with a white rim, tip at `point`.
    private func drawPointer(at point: Vec2, pressed: Bool, in context: CGContext, pixelsPerPoint: Double) {
        let shape: [(Double, Double)] = [
            (0, 0), (0, 17.2), (4.1, 13.3), (6.9, 19.6), (9.7, 18.4), (6.9, 12.2), (12.5, 12.2),
        ]
        let size = pressed ? 0.92 : 1.0
        let path = CGMutablePath()
        for (i, p) in shape.enumerated() {
            let q = CGPoint(x: point.x + p.0 * size, y: point.y - p.1 * size)
            if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
        }
        path.closeSubpath()
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -1 * pixelsPerPoint), blur: 2.5 * pixelsPerPoint, color: rgb(0, 0, 0, 0.35))
        context.addPath(path)
        context.setStrokeColor(rgb(1, 1, 1))
        context.setLineWidth(2.2)
        context.setLineJoin(.round)
        context.strokePath()
        context.restoreGState()
        context.addPath(path)
        context.setFillColor(rgb(0.05, 0.05, 0.06))
        context.fillPath()
    }

    private func makeContext(width: Int, height: Int) -> CGContext {
        CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        )!
    }
}

/// The app's floating marks (`PropsLayer`), redrawn with Core Graphics:
/// sleep z's, the "!" and "?", hearts, stars and sweat drops.
private final class MarkPainter {
    private var glyphs: [Character: CGPath] = [:]

    func draw(_ prop: Prop, in context: CGContext) {
        let size = CGFloat(prop.size)
        context.saveGState()
        context.setAlpha(CGFloat(prop.alpha))
        context.translateBy(x: prop.center.x, y: prop.center.y)
        context.rotate(by: CGFloat(prop.rotation))
        switch prop.shape {
        case .glyph(let character):
            // Same white glyph and dark rim as the app. The rim goes under
            // the fill here, so a small z stays white instead of turning grey.
            let path = centered(glyphPath(character, size: size))
            context.addPath(path)
            context.setStrokeColor(rgb(12 / 255, 12 / 255, 18 / 255, 0.65))
            context.setLineWidth(0.2 * size)
            context.setLineJoin(.round)
            context.strokePath()
            context.addPath(path)
            context.setFillColor(rgb(1, 1, 1))
            context.fillPath()
        case .heart:
            context.addPath(centered(heartPath(size)))
            context.setFillColor(hex(0xFF6F9F))
            context.fillPath()
        case let .star(points, innerRatio):
            context.addPath(centered(starPath(points, outer: size, inner: size * CGFloat(innerRatio))))
            context.setFillColor(hex(0xFFE27A))
            context.fillPath()
        case .drop:
            drawDrop(size: size, in: context)
        }
        context.restoreGState()
    }

    private func drawDrop(size s: CGFloat, in context: CGContext) {
        let path = centered(teardropPath(s))
        let box = path.boundingBox
        context.saveGState()
        context.addPath(path)
        context.clip()
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [hex(0xF0FAFF), hex(0x6FB8FF)] as CFArray, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: box.maxY), end: CGPoint(x: 0, y: box.minY), options: [])
        context.restoreGState()
        context.addPath(path)
        context.setStrokeColor(rgb(25 / 255, 55 / 255, 105 / 255, 0.5))
        context.setLineWidth(max(0.8, 0.08 * s))
        context.strokePath()
        context.saveGState()
        context.translateBy(x: -0.24 * s, y: -0.2 * s)
        context.rotate(by: 0.35)
        context.setFillColor(rgb(1, 1, 1, 0.95))
        context.fillEllipse(in: CGRect(x: -0.11 * s, y: -0.2 * s, width: 0.22 * s, height: 0.4 * s))
        context.restoreGState()
    }

    private func centered(_ path: CGPath) -> CGPath {
        let box = path.boundingBox
        var shift = CGAffineTransform(translationX: -box.midX, y: -box.midY)
        return path.copy(using: &shift) ?? path
    }

    private func glyphPath(_ character: Character, size: CGFloat) -> CGPath {
        let base: CGPath
        if let cached = glyphs[character] {
            base = cached
        } else {
            let fontSize: CGFloat = 1000
            let system = NSFont.systemFont(ofSize: fontSize, weight: .bold)
            let descriptor = system.fontDescriptor.withDesign(.rounded) ?? system.fontDescriptor
            let font = NSFont(descriptor: descriptor, size: fontSize) ?? system
            let ctFont = CTFontCreateWithFontDescriptor(font.fontDescriptor as CTFontDescriptor, fontSize, nil)
            var units = Array(String(character).utf16)
            var glyph = [CGGlyph](repeating: 0, count: units.count)
            CTFontGetGlyphsForCharacters(ctFont, &units, &glyph, units.count)
            base = centered(CTFontCreatePathForGlyph(ctFont, glyph[0], nil) ?? CGMutablePath())
            glyphs[character] = base
        }
        var scale = CGAffineTransform(scaleX: size / 1000, y: size / 1000)
        return base.copy(using: &scale) ?? base
    }

    private func heartPath(_ s: CGFloat) -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: -0.38 * s))
        path.addCurve(to: CGPoint(x: 0, y: 0.32 * s), control1: CGPoint(x: -0.95 * s, y: 0.18 * s), control2: CGPoint(x: -0.45 * s, y: 0.88 * s))
        path.addCurve(to: CGPoint(x: 0, y: -0.38 * s), control1: CGPoint(x: 0.45 * s, y: 0.88 * s), control2: CGPoint(x: 0.95 * s, y: 0.18 * s))
        path.closeSubpath()
        return path
    }

    private func starPath(_ n: Int, outer: CGFloat, inner: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for i in 0 ..< n * 2 {
            let radius = i % 2 == 0 ? outer : inner
            let angle = CGFloat.pi / 2 + CGFloat(i) * .pi / CGFloat(n)
            let point = CGPoint(x: cos(angle) * radius, y: sin(angle) * radius)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    private func teardropPath(_ s: CGFloat) -> CGPath {
        let canvas = CGMutablePath()
        canvas.move(to: CGPoint(x: 0, y: -s))
        canvas.addCurve(to: CGPoint(x: s * 0.62, y: s * 0.3), control1: CGPoint(x: s * 0.12, y: -s * 0.55), control2: CGPoint(x: s * 0.62, y: -s * 0.12))
        canvas.addArc(center: CGPoint(x: 0, y: s * 0.3), radius: s * 0.62, startAngle: 0, endAngle: .pi, clockwise: false)
        canvas.addCurve(to: CGPoint(x: 0, y: -s), control1: CGPoint(x: -s * 0.62, y: -s * 0.12), control2: CGPoint(x: -s * 0.12, y: -s * 0.55))
        canvas.closeSubpath()
        var flip = CGAffineTransform(scaleX: 1, y: -1)
        return canvas.copy(using: &flip) ?? canvas
    }
}

// MARK: - Helpers

private func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [r, g, b, a])!
}

private func hex(_ value: UInt32) -> CGColor {
    rgb(Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
}

private func cgRect(_ box: Box) -> CGRect {
    CGRect(x: box.minX, y: box.minY, width: box.width, height: box.height)
}

private func reelRepoRoot() -> URL {
    var directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    for _ in 0 ..< 6 {
        if FileManager.default.fileExists(atPath: directory.appendingPathComponent("Package.swift").path) {
            return directory
        }
        directory.deleteLastPathComponent()
    }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
}

private func reelImage(from texture: any MTLTexture) -> CGImage {
    let width = texture.width
    let height = texture.height
    let rowBytes = width * 4
    var bytes = [UInt8](repeating: 0, count: rowBytes * height)
    texture.getBytes(&bytes, bytesPerRow: rowBytes, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    let context = CGContext(
        data: &bytes,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: rowBytes,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    )!
    return context.makeImage()!
}

private func writeReelPNG(_ image: CGImage, to url: URL) {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}

/// Sixteen evenly spaced frames, four by four, at half size.
private func contactSheet(_ frames: [CGImage]) -> CGImage {
    let cellW = 320
    let cellH = 180
    let columns = 4
    let rows = (frames.count + columns - 1) / columns
    let gap = 6
    let width = columns * cellW + (columns + 1) * gap
    let height = rows * cellH + (rows + 1) * gap
    let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
    )!
    context.setFillColor(rgb(0.12, 0.12, 0.13))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.interpolationQuality = .high
    for (index, frame) in frames.enumerated() {
        let column = index % columns
        let row = rows - 1 - index / columns
        context.draw(frame, in: CGRect(x: gap + column * (cellW + gap), y: gap + row * (cellH + gap), width: cellW, height: cellH))
    }
    return context.makeImage()!
}

// MARK: - Dance film

/// A plain drum track: a kick on every beat (louder on the bar), a softer
/// hat between. Mono, 48 kHz. The same beat times drive the slime, through
/// the same meter the app uses, so the detection lag is in the film.
private struct DrumTrack {
    static let rate = 48_000.0

    struct Section {
        var bpm: Double
        var bars: Int
        var start: Double
        var end: Double
        var beat: Double { 60 / bpm }
    }

    struct Kick {
        var time: Double
        var section: Int
        var bar: Int
        var onBar: Bool
    }

    var samples: [Float]
    var sections: [Section] = []
    var kicks: [Kick] = []

    /// After the first `strongBars` bars of each part the kick is thin.
    /// 0 keeps every bar full.
    var strongBars = 0

    /// True in the full-kick bars of a part.
    func isStrong(at time: Double) -> Bool {
        guard let kick = kicks.last(where: { $0.time <= time }) else { return true }
        return strongBars == 0 || kick.bar < strongBars
    }

    init(lead: Double, parts: [(bpm: Double, bars: Int)], tail: Double, strongBars: Int = 0) {
        self.strongBars = strongBars
        var time = lead
        for part in parts {
            let beat = 60 / part.bpm
            let section = Section(bpm: part.bpm, bars: part.bars, start: time, end: time + Double(part.bars * 4) * beat)
            for index in 0 ..< part.bars * 4 {
                kicks.append(Kick(time: time + Double(index) * beat, section: sections.count, bar: index / 4, onBar: index % 4 == 0))
            }
            sections.append(section)
            time = section.end
        }
        let length = Int(((time + tail) * Self.rate).rounded())
        var mix = [Float](repeating: 0, count: length)
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        func noise() -> Float {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(Double(seed >> 11) / Double(1 << 53)) * 2 - 1
        }
        func add(_ wave: [Float], at time: Double, gain: Float) {
            let first = Int((time * Self.rate).rounded())
            for (offset, value) in wave.enumerated() where first + offset < length {
                mix[first + offset] += value * gain
            }
        }
        // Kick: a pitch drop from 160 Hz to 48 Hz with a quick click.
        var kickWave: [Float] = []
        var angle = 0.0
        for n in 0 ..< Int(0.38 * Self.rate) {
            let t = Double(n) / Self.rate
            let frequency = 48 + 112 * Darwin.exp(-t / 0.035)
            angle += 2 * .pi * frequency / Self.rate
            let body = Darwin.sin(angle) * Darwin.exp(-t / 0.16) * (1 - Darwin.exp(-t / 0.0015))
            let click = Darwin.exp(-t / 0.004) * 0.4
            kickWave.append(Float(body + click * Darwin.sin(2 * .pi * 1800 * t)))
        }
        // Hat: bright noise, 30 ms.
        var hatWave: [Float] = []
        var previous: Float = 0
        for n in 0 ..< Int(0.09 * Self.rate) {
            let t = Double(n) / Self.rate
            let raw = noise()
            hatWave.append((raw - previous) * Float(Darwin.exp(-t / 0.022)))
            previous = raw
        }
        for kick in kicks {
            let thin: Float = strongBars > 0 && kick.bar >= strongBars ? 0.45 : 1
            add(kickWave, at: kick.time, gain: (kick.onBar ? 0.85 : 0.55) * thin)
            add(hatWave, at: kick.time + 0.5 * sections[kick.section].beat, gain: 0.16)
        }
        samples = mix.map { max(-0.98, min(0.98, $0)) }
    }

    /// One part of a song with shape. Gains ramp across the part.
    struct MixPart {
        var name: String
        var bpm: Double
        var bars: Int
        var kick: (Double, Double)
        var hat: Double
        /// Snare on two and four, or a rolling snare that speeds up.
        var snare: Double = 0
        var roll: (Double, Double)? = nil
        var bass: Double = 0
    }

    var partNames: [String] = []

    init(lead: Double, mix: [MixPart], tail: Double) {
        var time = lead
        var events: [(time: Double, kind: Int, gain: Float)] = []
        for part in mix {
            let beat = 60 / part.bpm
            let count = part.bars * 4
            let section = Section(bpm: part.bpm, bars: part.bars, start: time, end: time + Double(count) * beat)
            for index in 0 ..< count {
                let at = time + Double(index) * beat
                let ramp = Double(index) / Double(max(count - 1, 1))
                kicks.append(Kick(time: at, section: sections.count, bar: index / 4, onBar: index % 4 == 0))
                let kick = part.kick.0 + (part.kick.1 - part.kick.0) * ramp
                events.append((at, 0, Float(kick * (index % 4 == 0 ? 1.1 : 1))))
                events.append((at + 0.5 * beat, 1, Float(part.hat)))
                if part.snare > 0, index % 2 == 1 { events.append((at, 2, Float(part.snare))) }
                if part.bass > 0 { events.append((at, 3, Float(part.bass))) }
                if let roll = part.roll {
                    let gain = Float(roll.0 + (roll.1 - roll.0) * ramp)
                    let hits = index >= count / 2 ? 4 : 2
                    for k in 1 ..< hits { events.append((at + Double(k) * beat / Double(hits), 2, gain)) }
                }
            }
            sections.append(section)
            partNames.append(part.name)
            time = section.end
        }
        let length = Int(((time + tail) * Self.rate).rounded())
        var mixed = [Float](repeating: 0, count: length)
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        func noise() -> Float {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(Double(seed >> 11) / Double(1 << 53)) * 2 - 1
        }
        var waves: [[Float]] = [[], [], [], []]
        var angle = 0.0
        for n in 0 ..< Int(0.38 * Self.rate) {
            let t = Double(n) / Self.rate
            angle += 2 * .pi * (48 + 112 * Darwin.exp(-t / 0.035)) / Self.rate
            let body = Darwin.sin(angle) * Darwin.exp(-t / 0.16) * (1 - Darwin.exp(-t / 0.0015))
            waves[0].append(Float(body + Darwin.exp(-t / 0.004) * 0.4 * Darwin.sin(2 * .pi * 1800 * t)))
        }
        var previous: Float = 0
        for n in 0 ..< Int(0.09 * Self.rate) {
            let raw = noise()
            waves[1].append((raw - previous) * Float(Darwin.exp(-Double(n) / Self.rate / 0.022)))
            previous = raw
        }
        for n in 0 ..< Int(0.14 * Self.rate) {
            let t = Double(n) / Self.rate
            waves[2].append(Float((Double(noise()) * 0.7 + 0.5 * Darwin.sin(2 * .pi * 190 * t)) * Darwin.exp(-t / 0.05)))
        }
        for n in 0 ..< Int(0.4 * Self.rate) {
            let t = Double(n) / Self.rate
            waves[3].append(Float(Darwin.sin(2 * .pi * 55 * t) * Darwin.exp(-t / 0.25) * (1 - Darwin.exp(-t / 0.01))))
        }
        for event in events {
            let first = Int((event.time * Self.rate).rounded())
            for (offset, value) in waves[event.kind].enumerated() where first + offset < length {
                mixed[first + offset] += value * event.gain
            }
        }
        samples = mixed.map { max(-0.98, min(0.98, $0)) }
    }

    func writeWAV(to url: URL) throws {
        var data = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8))
        u32(UInt32(36 + samples.count * 2))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        u32(16); u16(1); u16(1); u32(UInt32(Self.rate)); u32(UInt32(Self.rate) * 2); u16(2); u16(16)
        data.append(contentsOf: Array("data".utf8))
        u32(UInt32(samples.count * 2))
        for sample in samples { u16(UInt16(bitPattern: Int16(sample * 32767))) }
        try data.write(to: url)
    }
}

/// What `SpeakerTap` does with each buffer: one loudness per buffer, then
/// an onset and a bass onset every 5 ms, stamped when the buffer arrives.
private struct TapFeed {
    private var consumed = 0
    private var lastSlice = 0.0
    private var lowMemory = 0.0
    private var lastLow = 0.0
    private let buffer = 480
    private let slice = 240
    private let lowCoef = 0.018

    mutating func feed(_ track: DrumTrack, until time: Double, into meter: inout BeatMeter) {
        let rate = DrumTrack.rate
        while Double(consumed + buffer) / rate <= time {
            let end = min(consumed + buffer, track.samples.count)
            let arrived = Double(consumed + buffer) / rate
            var sum = 0.0
            var sliceSum = 0.0
            var lowSum = 0.0
            var inSlice = 0
            var fluxes: [(Double, Double, Double)] = []
            for index in consumed ..< consumed + buffer {
                let sample = index < end ? Double(track.samples[index]) : 0
                lowMemory += lowCoef * (sample - lowMemory)
                sum += sample * sample
                sliceSum += sample * sample
                lowSum += lowMemory * lowMemory
                inSlice += 1
                if inSlice == slice {
                    let rms = (sliceSum / Double(slice)).squareRoot()
                    let low = (lowSum / Double(slice)).squareRoot()
                    let at = arrived - Double(consumed + buffer - index - 1) / rate
                    fluxes.append((at, max(0, rms - lastSlice), max(0, low - lastLow)))
                    lastSlice = rms
                    lastLow = low
                    sliceSum = 0
                    lowSum = 0
                    inSlice = 0
                }
            }
            meter.push(time: arrived, level: (sum / Double(buffer)).squareRoot())
            for flux in fluxes { meter.addFlux(time: flux.0, value: flux.1) }
            for flux in fluxes { meter.addLowFlux(time: flux.0, value: flux.2) }
            consumed += buffer
        }
    }
}

/// What each move's sync is measured on: a number from his outline that
/// peaks once a loop. Where it peaks in the strong take, against the kick,
/// is where it should peak in the film. The film's error is the sync.
private enum DanceSignature {
    /// Flattest: the bounce and the nod.
    case flattest
    /// Highest centroid: the top of a hop or a pop.
    case highest
    /// His top swinging through upright toward his right: the sway and
    /// the shimmy. A lean is held, so its peak is a plateau; the moment it
    /// swings through the middle is sharp.
    case leanRight

    /// The fist pump: how far his skin reaches up and out at 45 degrees on
    /// either side, from the middle of his belly.
    case fistReach

    /// The jump pumps: his belly coming down onto the seat, on every kick.
    /// The value is his lowest point, upside down, so a landing is a rising
    /// crossing near the top of its range.
    case landing

    /// True when the moment is a rising crossing, not a peak.
    var crosses: Bool { self == .leanRight || self == .landing }

    /// Where between the lowest and highest value the crossing is taken.
    var crossLevel: Double { self == .landing ? 0.85 : 0.5 }

    /// How many alike moments one take holds.
    var repeatsInTake: Int { self == .fistReach || self == .landing ? 8 : 1 }

    init(move: String) {
        switch move {
        case "hop", "pop": self = .highest
        case "sway", "shimmy": self = .leanRight
        case "pump": self = .fistReach
        case "pump-jump", "pump-hold": self = .landing
        default: self = .flattest
        }
    }

    func value(_ points: [Vec2]) -> Double {
        guard !points.isEmpty else { return 0 }
        var lo = Vec2(Double.infinity, Double.infinity)
        var hi = Vec2(-Double.infinity, -Double.infinity)
        var sum = Vec2.zero
        for p in points {
            lo = Vec2(min(lo.x, p.x), min(lo.y, p.y))
            hi = Vec2(max(hi.x, p.x), max(hi.y, p.y))
            sum = sum + p
        }
        let c = sum / Double(points.count)
        switch self {
        case .flattest:
            return -(hi.y - lo.y)
        case .highest:
            return c.y
        case .leanRight:
            let mid = (lo.y + hi.y) / 2
            let top = points.filter { $0.y > mid + (hi.y - mid) * 0.4 }
            let bottom = points.filter { $0.y < lo.y + (mid - lo.y) * 0.6 }
            func meanX(_ ps: [Vec2]) -> Double { ps.isEmpty ? c.x : ps.reduce(0.0) { $0 + $1.x } / Double(ps.count) }
            return meanX(top) - meanX(bottom)
        case .fistReach:
            let half = 0.5.squareRoot()
            return points.map { (abs($0.x - c.x) + $0.y - lo.y) * half }.max() ?? 0
        case .landing:
            return -lo.y
        }
    }
}

extension ReelStudio {
    /// A recorded dance move to a drum track at about 77, 107 and 143 BPM.
    /// Each tempo plays four strong bars, then four soft ones (a thin kick),
    /// so a change of tempo is heard on full kicks.
    /// Writes `dance-<move>.gif`, an MP4 with the drums, a contact sheet
    /// (one row per tempo and strength), and the sync of each loop's peak.
    func danceFilm(move: String) throws {
        let name = "dance-\(move)"
        let fps = 60.0
        let barsPerHalf = 4
        let track = DrumTrack(
            lead: 1.0,
            parts: [(77, 2 * barsPerHalf), (107, 2 * barsPerHalf), (143, 2 * barsPerHalf)],
            tail: 3.0,
            strongBars: barsPerHalf
        )
        let wav = work.appendingPathComponent("\(name).wav")
        try track.writeWAV(to: wav)
        guard let card = clips.cards.first(where: { $0.move == move }) else {
            throw ReelError.gif("no \(name) card")
        }
        let signature = DanceSignature(move: move)
        // The fist pump's fists, one on most kicks, look alike to the
        // signature, so its sync repeats every beat.
        let takeBeats = (card.beats ?? 1) / Double(signature.repeatsInTake)
        let loopKicks = max(1, Int(takeBeats.rounded()))

        let rig = Rig(desk: desk, clips: clips, seed: 5)
        rig.sim.usesRecordedDance = true
        rig.sim.recordedDanceMove = move
        rig.recording = false
        rig.wait(2)

        var meter = BeatMeter()
        var tap = TapFeed()
        var shots: [Shot] = []
        var heights: [Double] = []
        var signal: [Double] = []
        var dancing: [Bool] = []
        var frameLog = "time,height,signal,dancing,hearing,beat,phase,drive,sinceKick\n"
        let total = Int((Double(track.samples.count) / DrumTrack.rate * fps).rounded(.down))
        for frame in 0 ..< total {
            let now = Double(frame + 1) / fps
            tap.feed(track, until: now, into: &meter)
            // The size of the move follows the bar: thin kicks soft, full kicks strong.
            let strong = track.isStrong(at: now)
            let drive = meter.hearing ? (strong ? 1.0 : 0.2) : 0
            rig.sim.hear(
                hearing: meter.hearing, beat: meter.beat, drive: drive, phase: meter.phase,
                weight: meter.weight, sinceKick: meter.sinceKick
            )
            rig.sim.setPointer(nil)
            rig.sim.advance(frameDt: 1 / fps)
            let state = rig.sim.renderState
            shots.append(Shot(state: state, cursor: nil, pressed: false, activity: rig.sim.mind.activity))
            let ys = state.outline.map(\.y)
            heights.append((ys.max() ?? 0) - (ys.min() ?? 0))
            signal.append(signature.value(state.outline))
            dancing.append(rig.sim.isDancingFromClips)
            frameLog += String(
                format: "%.4f,%.2f,%.3f,%d,%d,%.4f,%.3f,%.2f,%.3f\n", now, heights.last!, signal.last!, dancing.last! ? 1 : 0,
                meter.hearing ? 1 : 0, meter.beat, meter.phase, drive, meter.sinceKick
            )
        }
        try frameLog.write(to: work.appendingPathComponent("\(name)-frames.csv"), atomically: true, encoding: .utf8)
        // Frame k shows the moment (k + 1) / fps.
        func frameTime(_ index: Double) -> Double { (index + 1) / fps }

        // Where the signature peaks in the band's take shown (soft or strong), in beats after the hit.
        func expectedBeat(for bpm: Double, strong: Bool) -> Double {
            let band = ["b42": 0.42, "b56": 0.56, "b78": 0.78].min { abs(log(60 / bpm / $0.value)) < abs(log(60 / bpm / $1.value)) }!.key
            guard let take = card.takes.first(where: { $0.name == "take-\(band)-\(strong ? "strong" : "soft")" }) else { return 0 }
            let values = take.frames.map { signature.value($0.positions) }
            if signature.crosses {
                let lowest = values.min() ?? 0
                let mid = lowest + ((values.max() ?? 0) - lowest) * signature.crossLevel
                // The rising crossing that follows the take's biggest swing.
                let n = values.count
                var best = 0.0
                var steepest = -Double.infinity
                for i in 0 ..< n {
                    let a = values[i] - mid
                    let b = values[(i + 1) % n] - mid
                    guard a < 0, b >= 0, b - a > steepest else { continue }
                    steepest = b - a
                    best = Double(i) + a / (a - b)
                }
                return (best / Double(n) * takeBeats * Double(signature.repeatsInTake)).truncatingRemainder(dividingBy: takeBeats)
            }
            let best = values.indices.max { values[$0] < values[$1] } ?? 0
            let beat = Double(best) / Double(take.frames.count) * takeBeats * Double(signature.repeatsInTake)
            return beat.truncatingRemainder(dividingBy: takeBeats)
        }

        // Sync: each loop's peak against where the take puts it after the kick.
        var report = "\(name): the \(signature) moment of each loop against where the take shown puts it after its kick.\n"
        report += "tempo  part    loops  mean(ms)  mean|.|(ms)  worst(ms)\n"
        var kickLog = "\nEvery loop (kick time s, tempo, bar, peak minus where the take puts it):\n"
        var sectionLines: [String] = []
        for (index, section) in track.sections.enumerated() {
            var expect = expectedBeat(for: section.bpm, strong: true) * section.beat
            let kicks = track.kicks.filter { $0.section == index }
            // The moment of one loop, searched around where the take puts it after this kick.
            func peak(_ kick: DrumTrack.Kick) -> (at: Double, value: Double)? {
                let centre = kick.time + expect
                let half = 0.3 * section.beat * Double(loopKicks)
                let lo = max(0, Int(((centre - half) * fps).rounded()) - 1)
                let hi = min(signal.count - 1, Int(((centre + half) * fps).rounded()) - 1)
                guard lo < hi, dancing[lo ... hi].allSatisfy({ $0 }) else { return nil }
                if signature.crosses {
                    let window = signal[lo ... hi]
                    let bottom = window.min() ?? 0
                    let mid = bottom + ((window.max() ?? 0) - bottom) * signature.crossLevel
                    var found: (at: Double, value: Double)?
                    for k in lo ..< hi {
                        let a = signal[k] - mid
                        let b = signal[k + 1] - mid
                        guard a < 0, b >= 0 else { continue }
                        let at = frameTime(Double(k) + a / (a - b))
                        if found == nil || abs(at - centre) < abs(found!.at - centre) { found = (at, b - a) }
                    }
                    return found
                }
                var best = lo
                for k in lo ... hi where signal[k] > signal[best] { best = k }
                var at = Double(best)
                if best > 0, best < signal.count - 1 {
                    let a = signal[best - 1], b = signal[best], c = signal[best + 1]
                    let curve = a - 2 * b + c
                    if curve < -1e-9 { at += max(-0.5, min(0.5, 0.5 * (a - c) / curve)) }
                }
                return (frameTime(at), signal[best])
            }
            for (label, strongHalf) in [("strong", true), ("soft", false)] {
                expect = expectedBeat(for: section.bpm, strong: strongHalf) * section.beat
                // A two-beat move peaks after every other kick: the kicks of this part whose peaks are clearer.
                var parity = 0
                if loopKicks > 1 {
                    var scores = [Double](repeating: 0, count: loopKicks)
                    for (k, kick) in kicks.enumerated() where (kick.bar < barsPerHalf) == strongHalf {
                        guard let found = peak(kick) else { continue }
                        if signature == .fistReach {
                            // His fists start on whichever kick the dance began on:
                            // the kicks whose fists land nearest where the take puts them.
                            scores[k % loopKicks] -= abs(found.at - (kick.time + expect))
                        } else {
                            scores[k % loopKicks] += found.value
                        }
                    }
                    parity = scores.indices.max { scores[$0] < scores[$1] } ?? 0
                }
                var offsets: [Double] = []
                // The fist pump rests one kick a bar while he changes hands:
                // only the kicks with a fist out count.
                var fistLine = -Double.infinity
                if signature == .fistReach {
                    let values = kicks.filter { ($0.bar < barsPerHalf) == strongHalf }.compactMap { peak($0)?.value }
                    if let hi = values.max(), let lo = values.min() { fistLine = (hi + lo) / 2 }
                }
                for (k, kick) in kicks.enumerated() where k % loopKicks == parity {
                    let barInHalf = strongHalf ? kick.bar : kick.bar - barsPerHalf
                    guard (kick.bar < barsPerHalf) == strongHalf else { continue }
                    guard let found = peak(kick) else {
                        kickLog += String(format: "%7.3f  %3.0f BPM  bar %d  not dancing, or no moment found\n", kick.time, section.bpm, kick.bar + 1)
                        continue
                    }
                    if found.value < fistLine { continue }
                    let offset = (found.at - (kick.time + expect)) * 1000
                    kickLog += String(format: "%7.3f  %3.0f BPM  bar %d  %@  %+6.1f ms\n", kick.time, section.bpm, kick.bar + 1, label, offset)
                    // The first two bars of each part settle the size and the clock.
                    guard barInHalf >= 2 else { continue }
                    offsets.append(offset)
                }
                guard !offsets.isEmpty else { continue }
                let mean = offsets.reduce(0, +) / Double(offsets.count)
                let meanAbs = offsets.map(abs).reduce(0, +) / Double(offsets.count)
                let worst = offsets.map(abs).max() ?? 0
                let line = String(format: "%3.0f BPM  %-6@  %3d  %+7.1f  %7.1f  %7.1f", section.bpm, label, offsets.count, mean, meanAbs, worst)
                report += line + "\n"
                sectionLines.append(line)
            }
        }
        // When the music stops: the end is where the next kick would have been.
        let musicEnd = (track.kicks.last?.time ?? 0) + (track.sections.last?.beat ?? 0.5)
        let endIndex = dancing.lastIndex(of: true) ?? 0
        let stopped = frameTime(Double(endIndex + 1)) - musicEnd
        var after: [Double] = []
        for k in (endIndex + 1) ..< min(heights.count, endIndex + 1 + Int(0.6 * fps)) { after.append(heights[k]) }
        var largestStep = 0.0
        for (a, b) in zip(after, after.dropFirst()) { largestStep = max(largestStep, abs(a - b)) }
        let before = Array(heights[max(0, endIndex - Int(fps)) ... endIndex])
        report += String(
            format: "\nMusic ends %.2f s; he stops dancing %.2f s later. Height in the 0.6 s after: %.1f to %.1f pt, largest step %.2f pt/frame. Last second of dance: %.1f to %.1f pt.\n",
            musicEnd, stopped, after.min() ?? 0, after.max() ?? 0, largestStep, before.min() ?? 0, before.max() ?? 0
        )
        try (report + kickLog).write(to: work.appendingPathComponent("\(name)-sync.txt"), atomically: true, encoding: .utf8)
        fputs("\(name) sync (after the first two bars of each part):\n\(report)", stderr)

        // Pictures: the whole run to the MP4, the strong bars to the GIF.
        let view = Box(500 - 128, -6, 500 + 128, 138)
        let compositor = Compositor(renderer: renderer, desk: desk, view: view)
        let folder = work.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let movie = work.appendingPathComponent("\(name).mp4")
        let encoder = try MovieEncoder(to: movie, audio: wav, width: compositor.outWidth, height: compositor.outHeight, fps: Int(fps))

        func sectionIndex(at time: Double) -> Int? {
            track.sections.firstIndex { time >= $0.start && time < $0.end }
        }
        func lastKick(before time: Double) -> DrumTrack.Kick? {
            track.kicks.last { $0.time <= time }
        }
        var gifCount = 0
        // Sheet: one row per tempo and strength, four moments through one loop.
        var sheetWanted: [Int: (cell: Int, caption: String)] = [:]
        for index in track.sections.indices {
            let part = track.sections[index]
            for (half, label) in [(0, "strong"), (1, "soft")] {
                let bar = half * barsPerHalf + 2
                let kick = track.kicks.filter { $0.section == index && $0.bar == bar }[0]
                let row = index * 2 + half
                for column in 0 ..< 4 {
                    let phase = Double(column) / 4 * takeBeats
                    let frame = Int(((kick.time + phase * part.beat) * fps).rounded()) - 1
                    sheetWanted[frame] = (row * 4 + column, String(format: "%.0f BPM %@  %+.2f beat", part.bpm, label, phase))
                }
            }
        }
        var sheetCells: [Int: CGImage] = [:]

        for (index, shot) in shots.enumerated() {
            let time = frameTime(Double(index))
            let section = sectionIndex(at: time)
            var label = ""
            if let section {
                let strong = track.isStrong(at: time)
                label = String(format: "%@  %.0f BPM  %@", move, track.sections[section].bpm, strong ? "strong" : "soft")
            }
            if !dancing[index], section != nil { label += "  listening" }
            var flash = 0.0
            if let kick = lastKick(before: time) {
                flash = max(0, 1 - (time - kick.time) / 0.12)
            }
            let image = decorate(compositor.frame(shot), label: label, flash: flash)
            try encoder.add(image)
            if let section, track.isStrong(at: time),
               track.kicks.contains(where: { $0.section == section && $0.bar >= 2 && $0.time <= time }),
               index % stride3 == 0
            {
                writeReelPNG(image, to: folder.appendingPathComponent(String(format: "frame-%04d.png", gifCount)))
                gifCount += 1
            }
            if let wanted = sheetWanted[index] {
                sheetCells[wanted.cell] = decorate(compositor.frame(shot), label: wanted.caption, flash: 0)
            }
        }
        try encoder.finish()
        let gif = work.appendingPathComponent("\(name).gif")
        try encodeGIF(frames: [], folder: folder, to: gif, name: name)
        writeReelPNG(contactSheet(sheetCells.keys.sorted().compactMap { sheetCells[$0] }), to: work.appendingPathComponent("\(name)-sheet.png"))
        let size = (try? FileManager.default.attributesOfItem(atPath: gif.path)[.size] as? Int) ?? 0
        fputs(String(format: "%@: %d GIF frames, %.0f KB; movie %@\n", name, gifCount, Double(size) / 1024, movie.lastPathComponent), stderr)
    }

    /// The director dancing a song with shape: a quiet intro, a groove, a
    /// build, a loud drop, a groove at another tempo, then silence.
    func danceMix() throws {
        let name = "dance-mix"
        let fps = 60.0
        let track = DrumTrack(lead: 1.0, mix: [
            .init(name: "intro", bpm: 112, bars: 6, kick: (0.2, 0.24), hat: 0.06),
            .init(name: "groove", bpm: 112, bars: 8, kick: (0.6, 0.6), hat: 0.14, snare: 0.22),
            .init(name: "build", bpm: 112, bars: 4, kick: (0.45, 0.75), hat: 0.16, roll: (0.06, 0.25)),
            .init(name: "drop", bpm: 112, bars: 8, kick: (0.95, 0.95), hat: 0.2, snare: 0.32, bass: 0.35),
            .init(name: "groove 140", bpm: 140, bars: 6, kick: (0.6, 0.6), hat: 0.14, snare: 0.22),
        ], tail: 3.0)
        let wav = work.appendingPathComponent("\(name).wav")
        try track.writeWAV(to: wav)
        let rig = Rig(desk: desk, clips: clips, seed: 5)
        rig.recording = false
        rig.wait(2)
        var meter = BeatMeter()
        var tap = TapFeed()
        var shots: [Shot] = []
        var moves: [String?] = []
        var energies: [Double] = []
        var heights: [Double] = []
        var phaseErrors: [[Double]] = Array(repeating: [], count: track.sections.count)
        var csv = "time,move,energy,drive,weight,beat,phase,hearing\n"
        let total = Int((Double(track.samples.count) / DrumTrack.rate * fps).rounded(.down))
        var nextKick = 0
        for frame in 0 ..< total {
            let now = Double(frame + 1) / fps
            tap.feed(track, until: now, into: &meter)
            rig.sim.hear(
                hearing: meter.hearing, beat: meter.beat, drive: meter.drive, phase: meter.phase,
                weight: meter.weight, sinceKick: meter.sinceKick
            )
            rig.sim.setPointer(nil)
            rig.sim.advance(frameDt: 1 / fps)
            let state = rig.sim.renderState
            shots.append(Shot(state: state, cursor: nil, pressed: false, activity: rig.sim.mind.activity))
            moves.append(rig.sim.danceMoveName)
            energies.append(rig.sim.danceEnergy)
            let ys = state.outline.map(\.y)
            heights.append((ys.max() ?? 0) - (ys.min() ?? 0))
            // Sync: the heard phase at each kick (0 is on the kick), while dancing.
            while nextKick < track.kicks.count, track.kicks[nextKick].time <= now {
                let kick = track.kicks[nextKick]
                if rig.sim.isDancingFromClips, meter.hearing {
                    var error = meter.phase * meter.beat - (now - kick.time)
                    if error > meter.beat / 2 { error -= meter.beat }
                    phaseErrors[kick.section].append(error * 1000)
                }
                nextKick += 1
            }
            csv += String(format: "%.3f,%@,%.3f,%.3f,%.3f,%.3f,%.3f,%d\n", now, rig.sim.danceMoveName ?? "-",
                          rig.sim.danceEnergy, meter.drive, meter.weight, meter.beat, meter.phase, meter.hearing ? 1 : 0)
        }
        try csv.write(to: work.appendingPathComponent("\(name)-frames.csv"), atomically: true, encoding: .utf8)

        // `SLIME_SOCIAL_AT=21.5,30`: 1280x640 stills of the dance at those
        // seconds, with room on the left, for link previews. Skips the film.
        if let times = ProcessInfo.processInfo.environment["SLIME_SOCIAL_AT"] {
            let still = Compositor(renderer: renderer, desk: desk, view: Box(500 - 200, 0, 500 + 80, 140), outWidth: 1280, outHeight: 640)
            for time in times.split(separator: ",").compactMap({ Double($0) }) {
                let index = min(shots.count - 1, max(0, Int((time * fps).rounded()) - 1))
                writeReelPNG(still.frame(shots[index]), to: work.appendingPathComponent(String(format: "social-%.2f.png", time)))
            }
            return
        }

        var report = "dance-mix: the director dancing a synthesized song.\n\nSync per section (heard phase at each kick while dancing, ms; + is early):\n"
        for (index, section) in track.sections.enumerated() {
            let errors = phaseErrors[index]
            let mean = errors.isEmpty ? 0 : errors.reduce(0, +) / Double(errors.count)
            let meanAbs = errors.isEmpty ? 0 : errors.map(abs).reduce(0, +) / Double(errors.count)
            let used = moves.enumerated().filter { i, _ in
                let t = Double(i + 1) / fps
                return t >= section.start && t < section.end
            }.compactMap(\.element)
            var counts: [String: Int] = [:]
            for m in used { counts[m, default: 0] += 1 }
            let share = counts.sorted { $0.value > $1.value }.map { String(format: "%@ %.0f%%", $0.key, 100 * Double($0.value) / Double(max(used.count, 1))) }
            report += String(format: "%-11@ %3.0f BPM  %2d kicks  mean %+6.1f  mean|.| %5.1f   moves: %@\n",
                             track.partNames[index], section.bpm, errors.count, mean, meanAbs, share.joined(separator: ", "))
        }
        report += "\nMoves chosen (start time s, move, energy):\n"
        var last: String?
        for (i, m) in moves.enumerated() where m != last {
            report += String(format: "%7.2f  %@  %.2f\n", Double(i + 1) / fps, m ?? "(not dancing)", energies[i])
            last = m
        }
        report += "\nSwitches (beat, from, to, gap pt, fade ms, largest step on top of the move pt/frame):\n"
        for change in rig.sim.danceSwitches {
            report += String(format: "%7.1f  %@ -> %@  gap %.2f  fade %.0f  step %.2f\n", change.beat, change.from, change.to, change.gap, change.fade * 1000, change.step)
        }
        let largest = rig.sim.danceSwitches.map(\.step).max() ?? 0
        let musicEnd = (track.kicks.last?.time ?? 0) + (track.sections.last?.beat ?? 0.5)
        let endIndex = moves.lastIndex { $0 != nil } ?? 0
        let stopped = Double(endIndex + 2) / fps - musicEnd
        var after: [Double] = []
        for k in (endIndex + 1) ..< min(heights.count, endIndex + 1 + Int(0.6 * fps)) { after.append(heights[k]) }
        var settleStep = 0.0
        for (a, b) in zip(after, after.dropFirst()) { settleStep = max(settleStep, abs(a - b)) }
        report += String(format: "\nLargest switch step %.2f pt/frame (%d switches kept in the log).\nMusic ends %.2f s (where the next kick would be); he stops dancing %.2f s later. Largest height step in the 0.6 s after: %.2f pt/frame.\n",
                         largest, rig.sim.danceSwitches.count, musicEnd, stopped, settleStep)
        try report.write(to: work.appendingPathComponent("\(name)-sync.txt"), atomically: true, encoding: .utf8)
        fputs(report, stderr)

        let view = Box(500 - 128, -6, 500 + 128, 138)
        let compositor = Compositor(renderer: renderer, desk: desk, view: view)
        let movie = work.appendingPathComponent("\(name).mp4")
        let encoder = try MovieEncoder(to: movie, audio: wav, width: compositor.outWidth, height: compositor.outHeight, fps: Int(fps))
        // Sheet: one frame a bar, half a beat after its first kick.
        var wanted: [Int: String] = [:]
        for kick in track.kicks where kick.onBar {
            let section = track.sections[kick.section]
            let frame = Int(((kick.time + 0.5 * section.beat) * fps).rounded()) - 1
            guard frame >= 0, frame < shots.count else { continue }
            wanted[frame] = String(format: "%@ b%d  %@  e%.2f", track.partNames[kick.section], kick.bar + 1, moves[frame] ?? "-", energies[frame])
        }
        var cells: [CGImage] = []
        for (index, shot) in shots.enumerated() {
            let time = Double(index + 1) / fps
            let section = track.sections.firstIndex { time >= $0.start && time < $0.end }
            var label = moves[index] ?? "-"
            if let section { label = String(format: "%@  %.0f BPM  %@  e%.2f", track.partNames[section], track.sections[section].bpm, label, energies[index]) }
            var flash = 0.0
            if let kick = track.kicks.last(where: { $0.time <= time }) { flash = max(0, 1 - (time - kick.time) / 0.12) }
            let image = decorate(compositor.frame(shot), label: label, flash: flash)
            try encoder.add(image)
            if let caption = wanted[index] { cells.append(decorate(compositor.frame(shot), label: caption, flash: 0)) }
        }
        try encoder.finish()
        writeReelPNG(contactSheet(cells), to: work.appendingPathComponent("\(name)-sheet.png"))
    }

    /// The tempo in the corner and a dot that lights on each drum kick.
    private func decorate(_ image: CGImage, label: String, flash: Double) -> CGImage {
        let width = image.width
        let height = image.height
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        )!
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 15, nil)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: CGColor(gray: 0.15, alpha: 0.8)]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: attributes))
        context.textPosition = CGPoint(x: 14, y: CGFloat(height) - 26)
        CTLineDraw(line, context)
        let dot = CGRect(x: CGFloat(width) - 30, y: CGFloat(height) - 30, width: 14, height: 14)
        context.setFillColor(CGColor(red: 0.2, green: 0.2, blue: 0.25, alpha: 0.18))
        context.fillEllipse(in: dot)
        if flash > 0 {
            context.setFillColor(CGColor(red: 1, green: 0.42, blue: 0.35, alpha: flash))
            context.fillEllipse(in: dot)
        }
        return context.makeImage()!
    }
}

/// Raw frames into ffmpeg's stdin, muxed with a WAV into an H.264 MP4.
private final class MovieEncoder {
    private let process = Process()
    private let input = Pipe()
    private let width: Int
    private let height: Int

    init(to url: URL, audio: URL, width: Int, height: Int, fps: Int) throws {
        self.width = width
        self.height = height
        let candidates = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
        guard let ffmpeg = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw ReelError.gif(url.lastPathComponent)
        }
        try? FileManager.default.removeItem(at: url)
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        process.arguments = [
            "-v", "error", "-y",
            "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(width)x\(height)", "-r", "\(fps)", "-i", "-",
            "-i", audio.path,
            "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "18", "-preset", "medium",
            "-c:a", "aac", "-b:a", "192k", "-shortest", "-movflags", "+faststart",
            url.path,
        ]
        process.standardInput = input
        try process.run()
    }

    func add(_ image: CGImage) throws {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { raw in
            let context = CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            )!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        try input.fileHandleForWriting.write(contentsOf: Data(bytes))
    }

    func finish() throws {
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        if process.terminationStatus != 0 { throw ReelError.gif("movie") }
    }
}
