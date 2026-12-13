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
/// and contact sheets in `build/showreel/`.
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
        func wanted(_ name: String) -> Bool { only.isEmpty || only.contains(name) }
        if wanted("sit") { try studio.sit() }
        if wanted("nap") { try studio.nap() }
        if wanted("throw") { try studio.throwScene() }
        if wanted("poke") { try studio.poke() }
        if wanted("happy") { try studio.pet() }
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
    let outWidth = 640
    let outHeight = 360
    let supersample = 2
    private let marks = MarkPainter()
    private let space = CGColorSpace(name: CGColorSpace.sRGB)!

    init(renderer: SlimeRenderer, desk: Desk, view: Box) {
        self.renderer = renderer
        self.desk = desk
        self.view = view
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
