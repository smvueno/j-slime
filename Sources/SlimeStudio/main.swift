import CoreGraphics
import Foundation
import ImageIO
import SlimeCore
import UniformTypeIdentifiers

let root = repoRoot()
let clips = root.appendingPathComponent("Sources/SlimeCore/Clips", isDirectory: true)
let gifs = root.appendingPathComponent("build/studio", isDirectory: true)
try FileManager.default.createDirectory(at: gifs, withIntermediateDirectories: true)

let screen = Box(0, 0, 1600, 900)
let dock = DockShape(box: Box(300, 0, 1100, 70), cornerRadius: 18, sink: 4)
let world = WorldGeometry(screens: [screen], dock: dock)

// `SlimeStudio dances` records only the dance takes. No argument records both.
// `SlimeStudio dances sway hop` records only those moves.
let arguments = Set(CommandLine.arguments.dropFirst())
let idleWanted = arguments.isEmpty || arguments.contains("idle")
let dancesWanted = arguments.isEmpty || arguments.contains("dances")
let movesWanted = arguments.subtracting(["idle", "dances"])

if idleWanted {
    print("Recording idle clips into \(clips.path)")
    try ClipStudio.recordTakes(in: clips, world: world) { preview in
        let drift = String(format: "(%.1f, %.1f)", preview.drift.x, preview.drift.y)
        let mark = preview.landed ? "landed" : "kept closest"
        print("\(preview.folder) \(preview.take)  frames=\(preview.frames.count)  drift=\(drift)  \(mark)")
        saveGIF(preview)
    }
}
if dancesWanted {
    print("Recording dance takes into \(clips.path)")
    try ClipStudio.recordDances(in: clips, world: world, moves: movesWanted) { report in
        let line = String(
            format: "%@ %@  frames=%d  seam=%.2f pt  drift=(%.1f, %.1f)  loop drift=(%.2f, %.2f)  squash=%.0f%%",
            report.folder, report.take, report.preview.frames.count, report.seam,
            report.drift.x, report.drift.y, report.loopDrift.x, report.loopDrift.y, report.squash * 100
        )
        print(line)
        if report.seam >= 1 { print("  seam is over 1 pt") }
        saveGIF(report.preview)
    }
}
print("GIFs are in \(gifs.path)")

func saveGIF(_ preview: ClipPreview) {
    let url = gifs.appendingPathComponent("\(preview.folder)-\(preview.take).gif")
    do {
        try writeGIF(preview, to: url)
    } catch {
        fputs("GIF \(url.lastPathComponent): \(error)\n", stderr)
    }
}

func repoRoot() -> URL {
    var url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    while url.path != "/" {
        if FileManager.default.fileExists(atPath: url.appendingPathComponent("Package.swift").path) {
            return url
        }
        url.deleteLastPathComponent()
    }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
}

func writeGIF(_ preview: ClipPreview, to url: URL) throws {
    let width = 360
    let height = 280
    guard !preview.frames.isEmpty else { return }
    var minX = Double.infinity
    var minY = Double.infinity
    var maxX = -Double.infinity
    var maxY = -Double.infinity
    for frame in preview.frames {
        for point in frame.outline {
            minX = min(minX, point.x)
            minY = min(minY, point.y)
            maxX = max(maxX, point.x)
            maxY = max(maxY, point.y)
        }
    }
    minY = min(minY, preview.dockTop)
    maxY = max(maxY, preview.dockTop)
    let spanX = max(maxX - minX, 1)
    let spanY = max(maxY - minY, 1)
    let scale = min(Double(width - 36) / spanX, Double(height - 36) / spanY)
    let originX = (Double(width) - spanX * scale) / 2 - minX * scale
    let originY = (Double(height) - spanY * scale) / 2 - minY * scale
    func map(_ point: Vec2) -> CGPoint {
        CGPoint(x: point.x * scale + originX, y: point.y * scale + originY)
    }

    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.gif.identifier as CFString,
        preview.frames.count,
        nil
    ) else { throw StudioError.gif }
    let loop: [CFString: Any] = [
        kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
    ]
    CGImageDestinationSetProperties(destination, loop as CFDictionary)
    let delay: [CFString: Any] = [
        kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1.0 / 60.0],
    ]
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    for frame in preview.frames {
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { continue }
        context.setFillColor(CGColor(red: 0.93, green: 0.93, blue: 0.91, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setStrokeColor(CGColor(red: 0.75, green: 0.75, blue: 0.72, alpha: 1))
        context.setLineWidth(2)
        context.move(to: map(Vec2(minX - 20, preview.dockTop)))
        context.addLine(to: map(Vec2(maxX + 20, preview.dockTop)))
        context.strokePath()
        context.beginPath()
        guard let first = frame.outline.first else { continue }
        context.move(to: map(first))
        for point in frame.outline.dropFirst() {
            context.addLine(to: map(point))
        }
        context.closePath()
        context.setFillColor(CGColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1))
        context.fillPath()
        let open = max(0.15, 1 - frame.blink)
        drawEye(frame.face.left, frame.face.eyeWidth, frame.face.eyeHeight * open, in: context, map: map)
        drawEye(frame.face.right, frame.face.eyeWidth, frame.face.eyeHeight * open, in: context, map: map)
        guard let image = context.makeImage() else { continue }
        CGImageDestinationAddImage(destination, image, delay as CFDictionary)
    }
    if !CGImageDestinationFinalize(destination) { throw StudioError.gif }
}

func drawEye(_ center: Vec2, _ width: Double, _ height: Double, in context: CGContext, map: (Vec2) -> CGPoint) {
    let origin = map(center)
    let radius = map(Vec2(center.x + width / 2, center.y))
    let rx = abs(radius.x - origin.x)
    let ry = max(1, abs(map(Vec2(center.x, center.y + height / 2)).y - origin.y))
    context.setFillColor(CGColor(red: 0.96, green: 0.96, blue: 0.94, alpha: 1))
    context.fillEllipse(in: CGRect(x: origin.x - rx, y: origin.y - ry, width: rx * 2, height: ry * 2))
}

enum StudioError: Error {
    case gif
}
