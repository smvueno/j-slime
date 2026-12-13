import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers
import XCTest
import SlimeCore
@testable import SlimeRender

/// Off-screen films of the live feel. Normal `swift test` skips this.
/// `SLIME_FEEL_FILM=1 swift test --filter FeelFilm` writes `build/sim/`.
final class FeelFilmTests: XCTestCase {
    func testFeelFilm() throws {
        guard ProcessInfo.processInfo.environment["SLIME_FEEL_FILM"] == "1" else { return }
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let renderer = try XCTUnwrap(SlimeRenderer(device: device))
        let root = repoRoot().appendingPathComponent("build/sim", isDirectory: true)
        if FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.removeItem(at: root)
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let screen = Box(0, 0, 1600, 900)
        let dock = DockShape(box: Box(300, 0, 1100, 70), cornerRadius: 18, sink: 4)
        let world = WorldGeometry(screens: [screen], dock: dock)
        let studio = Studio(
            renderer: renderer,
            world: world,
            screen: screen,
            dock: dock,
            params: savedTuning(),
            root: root
        )

        try studio.film("01-sitting-on-the-dock", "He is put on the Dock and left alone.") { take in
            take.rest(45)
        }
        try studio.film("06-idle-life", "Left alone for half a minute of idle faces and motion.", seed: 11) { take in
            take.rest(1800)
        }
        try studio.film("07-hard-drop-faces", "Held near 520 pt, then dropped to read splat and recovery faces.") { take in
            try take.lift(to: Vec2(800, 520), frames: 22)
            try take.settleHand(18)
            take.release()
            take.rest(240)
        }
        try studio.film("02-violent-throw-at-the-wall", "Lifted, then yanked hard into the right wall.") { take in
            try take.lift(to: Vec2(420, 480), frames: 18)
            try take.yank(to: Vec2(1560, 470), frames: 7)
            take.release()
            take.rest(130)
        }
        try studio.film("03-violent-shake", "Held in the air and whipped back and forth.") { take in
            try take.lift(to: Vec2(800, 520), frames: 16)
            try take.shake()
            take.rest(24)
        }
        try studio.film("04-shake-then-drop", "Whipped, then let go so he falls.") { take in
            try take.lift(to: Vec2(800, 560), frames: 16)
            try take.shake()
            take.release()
            take.rest(140)
        }
        try studio.film("05-throw-into-a-screen-corner", "Thrown down into the bottom-left corner of the screen.") { take in
            try take.lift(to: Vec2(460, 460), frames: 16)
            try take.yank(to: Vec2(-40, -30), frames: 8)
            take.release()
            take.rest(150)
        }
        try studio.film("06-on-the-dock-corner", "Lowered onto the lip of the Dock's right end.") { take in
            try take.lift(to: Vec2(1094, 160), frames: 24)
            try take.settleHand(14)
            take.release()
            take.rest(150)
        }
        try studio.film("06b-slide-off-the-dock-corner", "Shoved along the Dock so he reaches the right end.") { take in
            try take.lift(to: Vec2(640, 130), frames: 14)
            try take.settleHand(12)
            try take.yank(to: Vec2(1140, 120), frames: 16)
            take.release()
            take.rest(130)
        }
        try studio.film("07-throw-at-the-ceiling", "Thrown straight up into the ceiling.") { take in
            try take.lift(to: Vec2(800, 360), frames: 14)
            try take.yank(to: Vec2(800, 1100), frames: 7)
            take.release()
            take.rest(140)
        }
        try studio.film("08-hard-drop", "Held high, hand stopped, then dropped.") { take in
            try take.lift(to: Vec2(800, 760), frames: 22)
            try take.settleHand(20)
            take.release()
            take.rest(140)
        }
        try studio.film("09-soft-drop", "Held just above the Dock, hand stopped, then dropped.") { take in
            try take.lift(to: Vec2(800, 150), frames: 16)
            try take.settleHand(20)
            take.release()
            take.rest(80)
        }
        try studio.film("10-fast-throw-in-the-air", "A fast sideways throw with nothing to hit.") { take in
            try take.lift(to: Vec2(280, 520), frames: 14)
            try take.yank(to: Vec2(980, 500), frames: 6)
            take.release()
            take.rest(70)
        }
        try studio.film("11-slow-toss-in-the-air", "A short gentle toss with nothing to hit.") { take in
            try take.lift(to: Vec2(420, 480), frames: 16)
            try take.yank(to: Vec2(560, 500), frames: 16)
            take.release()
            take.rest(80)
        }

        try studio.film("12-hit-the-edge-at-an-angle", "Yanked up and right into the right edge.") { take in
            try take.lift(to: Vec2(1200, 300), frames: 16)
            try take.yank(to: Vec2(1640, 700), frames: 7)
            take.release()
            take.rest(140)
        }
        try studio.film("13-drag-into-the-floor", "Pushed down past the floor, held, then dragged along it.") { take in
            try take.lift(to: Vec2(1400, 200), frames: 14)
            try take.yank(to: Vec2(1400, -80), frames: 14)
            try take.settleHand(40)
            try take.yank(to: Vec2(1500, -80), frames: 30)
            take.release()
            take.rest(60)
        }
        try studio.film("14-drag-into-a-corner", "Shoved deep into the bottom-right corner and held.") { take in
            try take.lift(to: Vec2(1450, 250), frames: 16)
            try take.yank(to: Vec2(1660, -60), frames: 18)
            try take.settleHand(40)
            try take.yank(to: Vec2(1500, 150), frames: 16)
            take.release()
            take.rest(60)
        }
        try studio.film("15-drag-into-the-ceiling", "Pushed up past the ceiling, held, then let go.") { take in
            try take.lift(to: Vec2(800, 700), frames: 24)
            try take.yank(to: Vec2(800, 960), frames: 12)
            try take.settleHand(30)
            take.release()
            take.rest(120)
        }

        try studio.writeIndex()
        XCTAssertEqual(studio.reels.count, 18)
        for reel in studio.reels {
            XCTAssertGreaterThan(reel.frames, 10, reel.name)
        }
    }
}

private let filmDt = 1.0 / 60.0

private final class Studio {
    let renderer: SlimeRenderer
    let world: WorldGeometry
    let screen: Box
    let dock: DockShape
    let params: SoftBodyParams
    let root: URL
    private(set) var reels: [Reel] = []

    init(
        renderer: SlimeRenderer,
        world: WorldGeometry,
        screen: Box,
        dock: DockShape,
        params: SoftBodyParams,
        root: URL
    ) {
        self.renderer = renderer
        self.world = world
        self.screen = screen
        self.dock = dock
        self.params = params
        self.root = root
    }

    func film(_ name: String, _ about: String, seed: UInt64 = 1, _ scene: (Take) throws -> Void) throws {
        let folder = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let sim = SlimeSimulation(world: world, seed: seed, params: params)
        for _ in 0 ..< 20 {
            sim.advance(frameDt: filmDt)
        }
        let reel = Reel(name: name, about: about, folder: folder)
        let take = Take(
            sim: sim,
            camera: LeadCamera(screen: screen, focus: sim.renderState.centroid),
            reel: reel,
            renderer: renderer,
            screen: screen,
            dock: dock
        )
        try scene(take)
        try reel.finish()
        reels.append(reel)
        fputs("\(name): \(reel.frames) frames\n", stderr)
    }

    func writeIndex() throws {
        var body = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <title>Slime feel film</title>
        <style>
          body { margin: 0; background: #111; color: #eee; font: 16px -apple-system, sans-serif; }
          section { padding: 28px 32px 8px; border-top: 1px solid #333; }
          h1 { padding: 28px 32px 0; font-size: 22px; font-weight: 600; }
          h2 { font-size: 18px; margin: 0 0 6px; }
          p { margin: 0 0 12px; color: #bbb; }
          img.still { background: #000; max-width: min(960px, 100%); height: auto; display: block; }
          input { width: min(960px, 100%); margin-top: 8px; }
          .count { color: #888; font-size: 13px; margin-top: 4px; }
        </style>
        </head>
        <body>
        <h1>Slime feel film</h1>
        <p style="padding: 0 32px 12px;">Each film is every frame the screen would show, 60 per second. Drag the slider to step through a hit.</p>
        """
        for reel in reels {
            let title = reel.name.split(separator: "-", maxSplits: 1).last.map(String.init) ?? reel.name
            body += """
            <section>
              <h2>\(title.replacingOccurrences(of: "-", with: " "))</h2>
              <p>\(reel.about)</p>
              <img class="still" id="\(reel.name)" alt="">
              <input type="range" min="0" max="\(reel.frames - 1)" value="0" data-film="\(reel.name)" data-count="\(reel.frames)">
              <div class="count" id="\(reel.name)-n">frame 1 of \(reel.frames)</div>
            </section>
            """
        }
        body += """
        <script>
        function pad(n) { return String(n).padStart(4, "0"); }
        function show(input) {
          const name = input.dataset.film;
          const frame = Number(input.value);
          const img = document.getElementById(name);
          img.src = name + "/frame-" + pad(frame) + ".png";
          document.getElementById(name + "-n").textContent = "frame " + (frame + 1) + " of " + input.dataset.count;
        }
        for (const input of document.querySelectorAll("input[type=range]")) {
          show(input);
          input.addEventListener("input", () => show(input));
        }
        </script>
        </body></html>
        """
        try body.write(to: root.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
    }
}

private final class Take {
    let sim: SlimeSimulation
    let camera: LeadCamera
    let reel: Reel
    let renderer: SlimeRenderer
    let screen: Box
    let dock: DockShape
    private var holding = false
    private var cursor = Vec2.zero

    init(
        sim: SlimeSimulation,
        camera: LeadCamera,
        reel: Reel,
        renderer: SlimeRenderer,
        screen: Box,
        dock: DockShape
    ) {
        self.sim = sim
        self.camera = camera
        self.reel = reel
        self.renderer = renderer
        self.screen = screen
        self.dock = dock
    }

    func rest(_ frames: Int) {
        for _ in 0 ..< frames {
            sim.advance(frameDt: filmDt)
            snap()
        }
    }

    func lift(to target: Vec2, frames: Int) throws {
        let start = sim.renderState.centroid
        guard sim.grab(at: start) else {
            throw FilmError.missedGrab(reel.name)
        }
        holding = true
        cursor = start
        snap()
        try move(to: target, frames: frames)
    }

    func yank(to target: Vec2, frames: Int) throws {
        guard holding else { throw FilmError.missedGrab(reel.name) }
        try move(to: target, frames: frames)
    }

    func settleHand(_ frames: Int) throws {
        guard holding else { throw FilmError.missedGrab(reel.name) }
        for _ in 0 ..< frames {
            sim.drag(to: cursor)
            sim.advance(frameDt: filmDt)
            snap()
        }
    }

    func shake() throws {
        guard holding else { throw FilmError.missedGrab(reel.name) }
        let kicks = [
            Vec2(130, 40), Vec2(-170, -30), Vec2(120, -90), Vec2(-150, 80),
            Vec2(160, -20), Vec2(-140, 60), Vec2(100, -110), Vec2(-180, 20),
        ]
        for kick in kicks {
            try move(to: cursor + kick, frames: 3)
        }
    }

    func release() {
        sim.release()
        holding = false
        snap()
    }

    private func move(to target: Vec2, frames: Int) throws {
        let from = cursor
        guard frames > 0 else { return }
        for step in 1 ... frames {
            let t = Double(step) / Double(frames)
            cursor = from + (target - from) * t
            sim.drag(to: cursor)
            sim.advance(frameDt: filmDt)
            snap()
        }
    }

    private func snap() {
        let state = sim.renderState
        camera.track(state.centroid)
        let view = camera.view
        let texture = renderer.renderToTexture(state, viewport: view, scale: 2)
        let image = composite(
            slime: cgImage(from: texture),
            view: view,
            cursor: holding ? cursor : nil,
            label: String(format: "%@   %0.2fs", reel.name, Double(reel.frames) * filmDt)
        )
        reel.add(image)
    }
}

private final class LeadCamera {
    let screen: Box
    let width = 520.0
    let height = 380.0
    var view: Box

    init(screen: Box, focus: Vec2) {
        self.screen = screen
        view = Box(focus.x - width / 2, focus.y - height / 2, focus.x + width / 2, focus.y + height / 2)
        pin(near: focus)
    }

    func track(_ point: Vec2) {
        let marginX = width * 0.30
        let marginY = height * 0.30
        var dx = 0.0
        var dy = 0.0
        if point.x < view.minX + marginX { dx = point.x - (view.minX + marginX) }
        if point.x > view.maxX - marginX { dx = point.x - (view.maxX - marginX) }
        if point.y < view.minY + marginY { dy = point.y - (view.minY + marginY) }
        if point.y > view.maxY - marginY { dy = point.y - (view.maxY - marginY) }
        view = Box(view.minX + dx, view.minY + dy, view.maxX + dx, view.maxY + dy)
        pin(near: point)
    }

    private func pin(near point: Vec2) {
        let pad = 36.0
        let reach = 170.0
        if point.x < screen.minX + reach {
            view = Box(screen.minX - pad, view.minY, screen.minX - pad + width, view.maxY)
        } else if point.x > screen.maxX - reach {
            view = Box(screen.maxX + pad - width, view.minY, screen.maxX + pad, view.maxY)
        }
        if point.y < screen.minY + reach {
            view = Box(view.minX, screen.minY - pad, view.maxX, screen.minY - pad + height)
        } else if point.y > screen.maxY - reach {
            view = Box(view.minX, screen.maxY + pad - height, view.maxX, screen.maxY + pad)
        }
    }
}

private final class Reel {
    let name: String
    let about: String
    let folder: URL
    private(set) var frames = 0
    private let gif: CGImageDestination
    private var thumbs: [CGImage] = []

    init(name: String, about: String, folder: URL) {
        self.name = name
        self.about = about
        self.folder = folder
        let gifURL = folder.deletingLastPathComponent().appendingPathComponent("\(name).gif")
        gif = CGImageDestinationCreateWithURL(gifURL as CFURL, UTType.gif.identifier as CFString, 800, nil)!
        CGImageDestinationSetProperties(gif, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
        ] as CFDictionary)
    }

    func add(_ image: CGImage) {
        let url = folder.appendingPathComponent(String(format: "frame-%04d.png", frames))
        writePNG(image, to: url)
        let frameProps = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: filmDt],
        ] as CFDictionary
        CGImageDestinationAddImage(gif, image, frameProps)
        thumbs.append(thumbnail(image, width: 180))
        frames += 1
    }

    func finish() throws {
        guard CGImageDestinationFinalize(gif) else {
            throw FilmError.gifFailed(name)
        }
        let sheet = contactSheet(thumbs, columns: 8)
        writePNG(sheet, to: folder.deletingLastPathComponent().appendingPathComponent("\(name)-sheet.png"))
    }
}

private enum FilmError: Error, CustomStringConvertible {
    case missedGrab(String)
    case gifFailed(String)

    var description: String {
        switch self {
        case .missedGrab(let name): return "Could not grab him at the start of \(name)"
        case .gifFailed(let name): return "Could not write the film \(name)"
        }
    }
}

private func savedTuning() -> SoftBodyParams {
    let url = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        .appendingPathComponent("Library/Application Support/Slime/tuning.json")
    guard let data = try? Data(contentsOf: url) else {
        fputs("Feel film using the built-in feel.\n", stderr)
        return SoftBodyParams()
    }
    let params = SoftBodyParams.tuning(fromJSON: data)
    fputs("Feel film using your saved settings.\n", stderr)
    return params
}

private func repoRoot() -> URL {
    var directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    for _ in 0 ..< 6 {
        if FileManager.default.fileExists(atPath: directory.appendingPathComponent("Package.swift").path) {
            return directory
        }
        directory.deleteLastPathComponent()
    }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
}

private func composite(slime: CGImage, view: Box, cursor: Vec2?, label: String) -> CGImage {
    let width = slime.width
    let height = slime.height
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGBitmapInfo.byteOrder32Little.union(
        CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
    )
    let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo.rawValue
    )!
    context.setFillColor(CGColor(red: 0.09, green: 0.09, blue: 0.10, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))

    context.saveGState()
    let scale = Double(width) / view.width
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
    func rect(_ box: Box) -> CGRect {
        CGRect(
            x: box.minX - view.minX,
            y: view.maxY - box.maxY,
            width: box.width,
            height: box.height
        )
    }
    let screen = Box(0, 0, 1600, 900)
    context.setFillColor(CGColor(red: 0.16, green: 0.16, blue: 0.18, alpha: 1))
    context.fill(rect(screen))
    let dock = DockShape(box: Box(300, 0, 1100, 70), cornerRadius: 18, sink: 4)
    context.setFillColor(CGColor(red: 0.28, green: 0.28, blue: 0.30, alpha: 1))
    let dockRect = rect(dock.box)
    let path = CGPath(
        roundedRect: dockRect,
        cornerWidth: dock.cornerRadius,
        cornerHeight: dock.cornerRadius,
        transform: nil
    )
    context.addPath(path)
    context.fillPath()
    context.setStrokeColor(CGColor(red: 0.62, green: 0.62, blue: 0.66, alpha: 1))
    context.setLineWidth(2 / scale)
    context.stroke(rect(screen))
    if let cursor {
        let point = CGPoint(x: cursor.x - view.minX, y: view.maxY - cursor.y)
        context.setStrokeColor(CGColor(red: 1, green: 0.82, blue: 0.35, alpha: 1))
        context.setLineWidth(2 / scale)
        context.strokeEllipse(in: CGRect(x: point.x - 8, y: point.y - 8, width: 16, height: 16))
    }
    context.restoreGState()

    context.draw(slime, in: CGRect(x: 0, y: 0, width: width, height: height))
    drawLabel(label, in: context, width: width, height: height)
    return context.makeImage()!
}

private func drawLabel(_ text: String, in context: CGContext, width: Int, height: Int) {
    let font = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: CGColor(gray: 1, alpha: 0.92),
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    context.saveGState()
    context.textPosition = CGPoint(x: 12, y: CGFloat(height) - 28)
    CTLineDraw(line, context)
    context.restoreGState()
}

private func cgImage(from texture: any MTLTexture) -> CGImage {
    let width = texture.width
    let height = texture.height
    let rowBytes = width * 4
    var bytes = [UInt8](repeating: 0, count: rowBytes * height)
    texture.getBytes(
        &bytes,
        bytesPerRow: rowBytes,
        from: MTLRegionMake2D(0, 0, width, height),
        mipmapLevel: 0
    )
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGBitmapInfo.byteOrder32Little.union(
        CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
    )
    let context = CGContext(
        data: &bytes,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: rowBytes,
        space: colorSpace,
        bitmapInfo: bitmapInfo.rawValue
    )!
    return context.makeImage()!
}

private func writePNG(_ image: CGImage, to url: URL) {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else { return }
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}

private func thumbnail(_ image: CGImage, width: Int) -> CGImage {
    let height = max(1, Int((Double(width) * Double(image.height) / Double(image.width)).rounded()))
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGBitmapInfo.byteOrder32Little.union(
        CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
    )
    let context = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo.rawValue
    )!
    context.interpolationQuality = .medium
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage()!
}

private func contactSheet(_ thumbs: [CGImage], columns: Int) -> CGImage {
    guard let first = thumbs.first else {
        let context = CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return context.makeImage()!
    }
    let cellW = first.width
    let cellH = first.height
    let rows = (thumbs.count + columns - 1) / columns
    let gap = 6
    let sheetW = columns * cellW + (columns + 1) * gap
    let sheetH = rows * cellH + (rows + 1) * gap
    let context = CGContext(
        data: nil,
        width: sheetW,
        height: sheetH,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo.byteOrder32Little.union(
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
        )
    )!
    context.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: sheetW, height: sheetH))
    for (index, thumb) in thumbs.enumerated() {
        let column = index % columns
        let rowFromTop = index / columns
        let row = rows - 1 - rowFromTop
        let x = gap + column * (cellW + gap)
        let y = gap + row * (cellH + gap)
        context.draw(thumb, in: CGRect(x: x, y: y, width: cellW, height: cellH))
    }
    return context.makeImage()!
}
