import CoreGraphics
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers
import XCTest
@testable import SlimeCore
@testable import SlimeRender

/// Pictures and timings for cheaper body parts. Skipped unless `SLIME_PERF=1`.
/// Writes `build/cpu-look/`.
final class CPULookTests: XCTestCase {
    func testCPULook() throws {
        guard ProcessInfo.processInfo.environment["SLIME_PERF"] == "1" else { return }
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let renderer = try XCTUnwrap(SlimeRenderer(device: device))
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("build/cpu-look", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let screen = Box(0, 0, 1600, 900)
        let dock = DockShape(box: Box(400, 0, 1200, 70), cornerRadius: 18, sink: 4)
        let world = WorldGeometry(screens: [screen], dock: dock)

        let cases: [(String, SolverRecipe)] = [
            ("baseline", SolverRecipe()),
            ("folds-2", recipe { $0.slideFolds = 2 }),
            ("folds-0", recipe { $0.slideFolds = 0 }),
            ("folds-core-1", recipe { $0.coreFolds = 1; $0.slideFolds = 0 }),
            ("skin-half", recipe { $0.skin = 0.5 }),
            ("skin-off", recipe { $0.skin = 0 }),
            ("pressure-half", recipe { $0.pressure = 0.5 }),
            ("pressure-off", recipe { $0.pressure = 0 }),
            ("memory-half", recipe { $0.memory = 0.5 }),
            ("memory-off", recipe { $0.memory = 0 }),
        ]

        fputs("name            ms/s   %core   sitW/H   landW/H   sitBend  landBend\n", stderr)
        for (name, recipe) in cases {
            fputs("start \(name)\n", stderr)
            let sit = try shootSit(world: world, recipe: recipe)
            let land = try shootLand(world: world, recipe: recipe)
            let wall = try shootWall(world: world, screen: screen, recipe: recipe)
            let cost = timeSit(world: world, recipe: recipe)
            try save(renderer, sit, root.appendingPathComponent("sit-\(name).png"))
            try save(renderer, land, root.appendingPathComponent("land-\(name).png"))
            try save(renderer, wall, root.appendingPathComponent("wall-\(name).png"))
            let sitBox = sit.bounds
            let landBox = land.bounds
            fputs(
                "\(name)  \(String(format: "%.2f", cost)) ms/s  " +
                "sit \(String(format: "%.0f", sitBox.width))x\(String(format: "%.0f", sitBox.height))  " +
                "land \(String(format: "%.0f", landBox.width))x\(String(format: "%.0f", landBox.height))  " +
                "bend \(String(format: "%.0f", bend(sit.outline))) / \(String(format: "%.0f", bend(land.outline)))\n",
                stderr
            )
        }
    }

    private func shootSit(world: WorldGeometry, recipe: SolverRecipe) throws -> RenderState {
        let sim = SlimeSimulation(world: world, seed: 3)
        sim.solverRecipe = recipe
        sim.placeOnDock()
        for _ in 0 ..< 120 { sim.advance(frameDt: 1.0 / 60.0) }
        return sim.renderState
    }

    private func shootLand(world: WorldGeometry, recipe: SolverRecipe) throws -> RenderState {
        let sim = SlimeSimulation(world: world, seed: 3)
        sim.solverRecipe = recipe
        sim.placeOnDock()
        for _ in 0 ..< 30 { sim.advance(frameDt: 1.0 / 60.0) }
        let seat = sim.renderState.centroid
        XCTAssertTrue(sim.grab(at: seat))
        for step in 1 ... 18 {
            sim.drag(to: Vec2(seat.x, seat.y + Double(step) * 16))
            sim.advance(frameDt: 1.0 / 60.0)
        }
        sim.release()
        var flattest = sim.renderState
        var flattestHeight = flattest.bounds.height
        for _ in 0 ..< 45 {
            sim.advance(frameDt: 1.0 / 60.0)
            let state = sim.renderState
            if state.bounds.height < flattestHeight {
                flattestHeight = state.bounds.height
                flattest = state
            }
        }
        return flattest
    }

    private func shootWall(world: WorldGeometry, screen: Box, recipe: SolverRecipe) throws -> RenderState {
        let sim = SlimeSimulation(world: world, seed: 3)
        sim.solverRecipe = recipe
        sim.placeOnDock()
        for _ in 0 ..< 20 { sim.advance(frameDt: 1.0 / 60.0) }
        let seat = sim.renderState.centroid
        XCTAssertTrue(sim.grab(at: seat))
        for step in 1 ... 12 {
            sim.drag(to: Vec2(seat.x + Double(step) * 40, seat.y + 280))
            sim.advance(frameDt: 1.0 / 60.0)
        }
        for step in 1 ... 6 {
            let x = seat.x + 480 + Double(step) * ((screen.maxX - 20 - (seat.x + 480)) / 6)
            sim.drag(to: Vec2(x, seat.y + 260))
            sim.advance(frameDt: 1.0 / 60.0)
        }
        sim.release()
        var hit = sim.renderState
        for _ in 0 ..< 20 {
            sim.advance(frameDt: 1.0 / 60.0)
            let state = sim.renderState
            if state.bounds.width > hit.bounds.width { hit = state }
        }
        return hit
    }

    private func timeSit(world: WorldGeometry, recipe: SolverRecipe) -> Double {
        let sim = SlimeSimulation(world: world, seed: 3)
        sim.solverRecipe = recipe
        sim.placeOnDock()
        for _ in 0 ..< 60 { sim.advance(frameDt: 1.0 / 60.0) }
        let frames = 300
        let t0 = CFAbsoluteTimeGetCurrent()
        for _ in 0 ..< frames { sim.advance(frameDt: 1.0 / 60.0) }
        return (CFAbsoluteTimeGetCurrent() - t0) * 1000 / (Double(frames) / 60.0)
    }

    private func save(_ renderer: SlimeRenderer, _ state: RenderState, _ url: URL) throws {
        let c = state.centroid
        fputs("    save \(url.lastPathComponent) outline \(state.outline.count)\n", stderr)
        let view = Box(c.x - 160, c.y - 90, c.x + 160, c.y + 200)
        let texture = renderer.renderToTexture(state, viewport: view, scale: 2)
        fputs("    rendered \(texture.width)x\(texture.height)\n", stderr)
        let image = cgImage(from: texture)
        fputs("    image\n", stderr)
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil
        ) else {
            XCTFail("could not write \(url.lastPathComponent)")
            return
        }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }

    /// Sharpest corner on the outline, in degrees. 180 is a straight side.
    private func bend(_ outline: [Vec2]) -> Double {
        guard outline.count >= 3 else { return 180 }
        var sharpest = 180.0
        let n = outline.count
        for i in 0 ..< n {
            let a = outline[(i - 1 + n) % n] - outline[i]
            let b = outline[(i + 1) % n] - outline[i]
            let la = a.length, lb = b.length
            guard la > 1e-6, lb > 1e-6 else { continue }
            let cosine = min(max(a.dot(b) / (la * lb), -1), 1)
            let degrees = acos(cosine) * 180 / .pi
            sharpest = min(sharpest, degrees)
        }
        return sharpest
    }
}

private func recipe(_ edit: (inout SolverRecipe) -> Void) -> SolverRecipe {
    var recipe = SolverRecipe()
    edit(&recipe)
    return recipe
}

private func cgImage(from texture: any MTLTexture) -> CGImage {
    let width = texture.width
    let height = texture.height
    let rowBytes = width * 4
    var bytes = [UInt8](repeating: 0, count: rowBytes * height)
    texture.getBytes(&bytes, bytesPerRow: rowBytes, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
    let bitmapInfo = CGBitmapInfo.byteOrder32Little.union(
        CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
    )
    let context = CGContext(
        data: &bytes, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: rowBytes, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: bitmapInfo.rawValue
    )!
    return context.makeImage()!
}
