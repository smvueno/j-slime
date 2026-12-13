import CoreGraphics
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers
import XCTest
import SlimeCore
@testable import SlimeRender

/// Viewport of the render state the pixel helpers map into. `restRenderState()`
/// sets this, and the pixel test draws that same box. Tests run on one thread.
private final class SampleViewport: @unchecked Sendable {
    var box = Box(0, 0, 1, 1)
}

private let sampleViewport = SampleViewport()

/// A slime on one 400×300 screen, seated and advanced until he has settled.
func restRenderState() -> RenderState {
    let world = WorldGeometry(screens: [Box(0, 0, 400, 300)], dock: nil)
    let sim = SlimeSimulation(world: world, seed: 1)
    sim.placeOnDock()
    for _ in 0 ..< 120 {
        sim.advance(frameDt: 1.0 / 60.0)
    }
    let state = sim.renderState
    sampleViewport.box = state.bounds
    return state
}

private func sample(_ texture: any MTLTexture, at point: Vec2) -> (r: Double, g: Double, b: Double, a: Double) {
    let viewport = sampleViewport.box
    let u = (point.x - viewport.minX) / viewport.width
    let v = (point.y - viewport.minY) / viewport.height
    var x = Int((u * Double(texture.width)).rounded(.down))
    var y = Int(((1 - v) * Double(texture.height)).rounded(.down))
    x = min(max(x, 0), texture.width - 1)
    y = min(max(y, 0), texture.height - 1)
    var pixel = [UInt8](repeating: 0, count: 4)
    texture.getBytes(&pixel, bytesPerRow: 4, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: 0)
    return (
        Double(pixel[2]) / 255,
        Double(pixel[1]) / 255,
        Double(pixel[0]) / 255,
        Double(pixel[3]) / 255
    )
}

func alpha(_ texture: any MTLTexture, at point: Vec2) -> Double {
    sample(texture, at: point).a
}

func luminance(_ texture: any MTLTexture, at point: Vec2) -> Double {
    let pixel = sample(texture, at: point)
    return 0.2126 * pixel.r + 0.7152 * pixel.g + 0.0722 * pixel.b
}

private func stagePNGURL() -> URL {
    var directory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    for _ in 0 ..< 6 {
        if FileManager.default.fileExists(atPath: directory.appendingPathComponent("Package.swift").path) {
            return directory.appendingPathComponent("build/stage1-render.png")
        }
        directory.deleteLastPathComponent()
    }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("build/stage1-render.png")
}

private func writeRestPNG(_ texture: any MTLTexture) {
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
    guard let context = CGContext(
        data: &bytes,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: rowBytes,
        space: colorSpace,
        bitmapInfo: bitmapInfo.rawValue
    ), let image = context.makeImage() else { return }

    let url = stagePNGURL()
    try? FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else { return }
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}

final class SlimeRendererTests: XCTestCase {
    private var renderer: SlimeRenderer!

    override func setUp() {
        super.setUp()
        renderer = SlimeRenderer(device: MTLCreateSystemDefaultDevice()!)
    }

    func testShaderCompiles() { XCTAssertNotNil(SlimeRenderer(device: MTLCreateSystemDefaultDevice()!)) }

    func testPixelsInsideOutsideAndEyes() {
        let st = restRenderState() // SlimeSimulation on a single 400x300 screen, settled, render state
        let tex = renderer.renderToTexture(st, viewport: st.bounds, scale: 2)
        XCTAssertGreaterThan(alpha(tex, at: st.centroid - Vec2(0, st.radius * 0.4)), 0.95) // body interior below the eyes
        XCTAssertLessThan(alpha(tex, at: Vec2(st.bounds.minX + 1, st.bounds.maxY - 1)), 0.01) // empty corner
        XCTAssertGreaterThan(luminance(tex, at: st.face.left), 0.8) // glowing eye
        if ProcessInfo.processInfo.environment["SLIME_WRITE_PNG"] == "1" {
            writeRestPNG(tex)
        }
    }

    /// No eye shape, at any face kind, ever draws a bright pixel outside the body outline.
    func testEveryFaceStaysInsideTheBody() {
        for kind in FaceKind.allCases {
            var state = restRenderState()
            state.faceKind = kind
            state.faceTime = 0.4
            let texture = renderer.renderToTexture(state, viewport: state.bounds, scale: 2)
            let offenders = brightPixelsOutsideBody(texture, viewport: state.bounds, outline: state.outline)
            XCTAssertTrue(
                offenders.isEmpty,
                "\(kind) has \(offenders.count) bright pixel(s) outside the body, e.g. \(offenders.first ?? .zero)"
            )
        }
    }

    func testFaceColors() {
        func eyeColor(_ kind: FaceKind) -> (r: Double, g: Double, b: Double, a: Double) {
            var state = restRenderState()
            state.faceKind = kind
            state.faceTime = 0.4
            let texture = renderer.renderToTexture(state, viewport: state.bounds, scale: 2)
            return sample(texture, at: state.face.left)
        }

        let excited = eyeColor(.excited)
        XCTAssertGreaterThan(excited.r, 0.8)
        XCTAssertGreaterThan(excited.g, 0.7)
        XCTAssertLessThan(excited.b, 0.6)

        let love = eyeColor(.love)
        XCTAssertGreaterThan(love.r, 0.8)
        XCTAssertLessThan(love.g, 0.6)

        let content = eyeColor(.content)
        XCTAssertGreaterThan(content.r, 0.8)
        XCTAssertGreaterThan(content.g, 0.8)
        XCTAssertGreaterThan(content.b, 0.8)
    }

    func testHappyEyeIsAnArc() {
        var state = restRenderState()
        state.faceKind = .happy
        state.faceTime = 0.4
        let texture = renderer.renderToTexture(state, viewport: state.bounds, scale: 2)
        let center = state.face.left
        let ew = state.face.eyeWidth
        let eh = state.face.eyeHeight
        XCTAssertLessThan(luminance(texture, at: center), 0.35)
        let onArc = Vec2(center.x, center.y - 0.16 * eh + 0.6 * ew)
        XCTAssertGreaterThan(luminance(texture, at: onArc), 0.6)
    }

    func testSwapClosesEveryShape() {
        for kind in FaceKind.allCases {
            var state = restRenderState()
            state.faceKind = kind
            state.faceSwap = 1
            state.faceTime = 0.4
            let texture = renderer.renderToTexture(state, viewport: state.bounds, scale: 2)
            let eh = state.face.eyeHeight
            for eye in [state.face.left, state.face.right] {
                let above = Vec2(eye.x, eye.y + 0.35 * eh)
                let below = Vec2(eye.x, eye.y - 0.35 * eh)
                XCTAssertLessThan(luminance(texture, at: above), 0.4, "\(kind) above")
                XCTAssertLessThan(luminance(texture, at: below), 0.4, "\(kind) below")
            }
        }
    }

    func testPutOutFaceUsesTheSadLid() {
        XCTAssertTrue(
            SlimeShader.source.contains("case 12u:"),
            "putOut is raw value 12 and needs its own eye"
        )
        XCTAssertTrue(SlimeShader.source.contains("putOut: the sad lid"))
    }

    func testUniformStrideIs128() {
        XCTAssertEqual(MemoryLayout<SlimeUniforms>.stride, 128)
    }
}

/// Reads back every pixel and reports bright ones (luminance > 0.55) lying outside `outline`.
private func brightPixelsOutsideBody(_ texture: any MTLTexture, viewport: Box, outline: [Vec2]) -> [Vec2] {
    let width = texture.width
    let height = texture.height
    let rowBytes = width * 4
    var bytes = [UInt8](repeating: 0, count: rowBytes * height)
    texture.getBytes(&bytes, bytesPerRow: rowBytes, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    var offenders: [Vec2] = []
    for y in 0 ..< height {
        for x in 0 ..< width {
            let o = y * rowBytes + x * 4
            let b = Double(bytes[o]) / 255
            let g = Double(bytes[o + 1]) / 255
            let r = Double(bytes[o + 2]) / 255
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            guard lum > 0.55 else { continue }
            let u = (Double(x) + 0.5) / Double(width)
            let v = (Double(y) + 0.5) / Double(height)
            let p = Vec2(
                viewport.minX + u * viewport.width,
                viewport.minY + (1 - v) * viewport.height
            )
            if !pointInPolygon(p, outline) {
                offenders.append(p)
            }
        }
    }
    return offenders
}

private func pointInPolygon(_ p: Vec2, _ poly: [Vec2]) -> Bool {
    guard poly.count >= 3 else { return false }
    var inside = false
    var j = poly.count - 1
    for i in poly.indices {
        let a = poly[i]
        let b = poly[j]
        if (a.y > p.y) != (b.y > p.y),
           p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x
        {
            inside.toggle()
        }
        j = i
    }
    return inside
}
