import CoreGraphics
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers
import XCTest
import SlimeCore
@testable import SlimeRender

/// A sheet of every face, one PNG per `FaceKind` at 4x scale, plus `swap-half.png`
/// (content halfway through a swap). Normal `swift test` skips this.
/// `SLIME_FACE_SHEET=1 swift test --filter FaceSheet` writes `build/faces/`.
final class FaceSheetTests: XCTestCase {
    func testFaceSheet() throws {
        guard ProcessInfo.processInfo.environment["SLIME_FACE_SHEET"] == "1" else { return }
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let renderer = try XCTUnwrap(SlimeRenderer(device: device))
        let root = repoRoot().appendingPathComponent("build/faces", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        for kind in FaceKind.allCases {
            var state = restRenderState()
            state.faceKind = kind
            state.faceTime = 0.4
            let texture = renderer.renderToTexture(state, viewport: state.bounds, scale: 4)
            writeFaceSheetPNG(cgImage(fromFaceSheetTexture: texture), to: root.appendingPathComponent("\(kind).png"))
        }

        var swapHalf = restRenderState()
        swapHalf.faceKind = .content
        swapHalf.faceSwap = 0.5
        swapHalf.faceTime = 0.4
        let swapTexture = renderer.renderToTexture(swapHalf, viewport: swapHalf.bounds, scale: 4)
        writeFaceSheetPNG(cgImage(fromFaceSheetTexture: swapTexture), to: root.appendingPathComponent("swap-half.png"))
    }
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

private func cgImage(fromFaceSheetTexture texture: any MTLTexture) -> CGImage {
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

private func writeFaceSheetPNG(_ image: CGImage, to url: URL) {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else { return }
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}
