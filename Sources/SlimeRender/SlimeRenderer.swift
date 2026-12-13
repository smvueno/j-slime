import Metal
import simd
import SlimeCore

/// GPU layout of `SlimeShader`. Float2 fields first so Swift and Metal share offsets.
struct SlimeUniforms {
    var centroid: SIMD2<Float>
    var sheen: SIMD2<Float>
    var sheenNormal: SIMD2<Float>
    var eyeL: SIMD2<Float>
    var eyeR: SIMD2<Float>
    var shadowCenter: SIMD2<Float>
    var viewportSize: SIMD2<Float>
    var viewportPixels: SIMD2<Float>
    var radius: Float
    var pixelSize: Float
    var eyeW: Float
    var eyeH: Float
    var blink: Float
    var bodyWidth: Float
    var bodyHeight: Float
    var bodyMinY: Float
    var shadowWidth: Float
    var shadowHeight: Float
    var shadowFade: Float
    var swap: Float
    var faceTime: Float
    var outlineCount: UInt32
    var hasShadow: UInt32
    var faceKind: UInt32
}

/// Draws a `RenderState` with the signed-distance shader in `SlimeShader`.
public final class SlimeRenderer {
    private let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState
    /// Three copies, so the GPU can still be reading the last frame while the
    /// next one is filled in. Allocating a buffer every frame was showing up
    /// as a driver call on the display link.
    private var uniformRing: [any MTLBuffer] = []
    private var outlineRing: [any MTLBuffer] = []
    private var ringSlot = 0
    private let outlineCapacity = 256

    /// Compiles `SlimeShader.source`. Returns nil when the shader or pipeline fails.
    public init?(device: any MTLDevice) {
        Self.checkUniformLayout()
        self.device = device
        guard let queue = device.makeCommandQueue() else { return nil }
        self.queue = queue
        do {
            let library = try device.makeLibrary(source: SlimeShader.source, options: nil)
            guard
                let vertex = library.makeFunction(name: "slimeVertex"),
                let fragment = library.makeFunction(name: "slimeFragment")
            else { return nil }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragment
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            descriptor.colorAttachments[0].isBlendingEnabled = false
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            fputs("SlimeShader failed to compile: \(error)\n", stderr)
            return nil
        }
    }

    /// One quad covering `viewport` (global points, y up). The outline buffer is viewport-local.
    public func encode(
        _ state: RenderState,
        viewport: Box,
        scale: Double,
        into pass: MTLRenderPassDescriptor,
        commandBuffer: any MTLCommandBuffer
    ) {
        guard viewport.width > 0, viewport.height > 0 else { return }
        guard let attachment = pass.colorAttachments[0].texture else { return }
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setViewport(MTLViewport(
            originX: 0,
            originY: 0,
            width: Double(attachment.width),
            height: Double(attachment.height),
            znear: 0,
            zfar: 1
        ))

        var uniforms = Self.uniforms(state, viewport: viewport, scale: scale, attachment: attachment)
        let outline = Self.localOutline(state.outline, viewport: viewport)
        guard let (uniformBuffer, outlineBuffer) = buffers(for: outline.count) else {
            encoder.endEncoding()
            return
        }
        withUnsafeBytes(of: &uniforms) { raw in
            uniformBuffer.contents().copyMemory(from: raw.baseAddress!, byteCount: MemoryLayout<SlimeUniforms>.stride)
        }
        outline.withUnsafeBytes { raw in
            outlineBuffer.contents().copyMemory(from: raw.baseAddress!, byteCount: raw.count)
        }

        encoder.setVertexBuffer(uniformBuffer, offset: 0, index: 0)
        encoder.setFragmentBuffer(uniformBuffer, offset: 0, index: 0)
        encoder.setFragmentBuffer(outlineBuffer, offset: 0, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
    }

    /// The shared buffers for this frame. A one-off pair is used only if the
    /// outline is longer than the ring was built for.
    private func buffers(for outlineCount: Int) -> (any MTLBuffer, any MTLBuffer)? {
        let count = max(outlineCount, 1)
        if count <= outlineCapacity, let ring = ringBuffers() {
            return ring
        }
        let outlineBytes = count * MemoryLayout<SIMD2<Float>>.stride
        guard let uniforms = device.makeBuffer(
            length: MemoryLayout<SlimeUniforms>.stride,
            options: .storageModeShared
        ), let outline = device.makeBuffer(length: outlineBytes, options: .storageModeShared) else {
            return nil
        }
        return (uniforms, outline)
    }

    private func ringBuffers() -> (any MTLBuffer, any MTLBuffer)? {
        if uniformRing.count < 3 {
            uniformRing.removeAll()
            outlineRing.removeAll()
            let outlineBytes = outlineCapacity * MemoryLayout<SIMD2<Float>>.stride
            for _ in 0 ..< 3 {
                guard let uniforms = device.makeBuffer(
                    length: MemoryLayout<SlimeUniforms>.stride,
                    options: .storageModeShared
                ), let outline = device.makeBuffer(length: outlineBytes, options: .storageModeShared) else {
                    return nil
                }
                uniformRing.append(uniforms)
                outlineRing.append(outline)
            }
        }
        let slot = ringSlot
        ringSlot = (ringSlot + 1) % uniformRing.count
        return (uniformRing[slot], outlineRing[slot])
    }

    /// Offscreen frame of `viewport` at `scale` device pixels per point. Premultiplied `.bgra8Unorm`.
    public func renderToTexture(_ state: RenderState, viewport: Box, scale: Double) -> any MTLTexture {
        let width = max(1, Int((viewport.width * scale).rounded()))
        let height = max(1, Int((viewport.height * scale).rounded()))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            preconditionFailure("Could not allocate the slime texture")
        }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        guard let commandBuffer = queue.makeCommandBuffer() else {
            preconditionFailure("Could not make a slime command buffer")
        }
        encode(state, viewport: viewport, scale: scale, into: pass, commandBuffer: commandBuffer)
        if descriptor.storageMode == .managed, let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.synchronize(resource: texture)
            blit.endEncoding()
        }
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        if let error = commandBuffer.error {
            fputs("Slime render failed: \(error)\n", stderr)
        }
        return texture
    }

    private static func uniforms(
        _ state: RenderState,
        viewport: Box,
        scale: Double,
        attachment: any MTLTexture
    ) -> SlimeUniforms {
        let origin = SIMD2<Float>(Float(viewport.minX), Float(viewport.minY))
        func local(_ p: Vec2) -> SIMD2<Float> {
            SIMD2(Float(p.x) - origin.x, Float(p.y) - origin.y)
        }
        let box = bounds(of: state.outline)
        let shadow = state.shadow
        return SlimeUniforms(
            centroid: local(state.centroid),
            sheen: local(state.sheen),
            sheenNormal: SIMD2(Float(state.sheenNormal.x), Float(state.sheenNormal.y)),
            eyeL: local(state.face.left),
            eyeR: local(state.face.right),
            shadowCenter: shadow.map { local(Vec2($0.centerX, $0.groundY)) } ?? .zero,
            viewportSize: SIMD2(Float(viewport.width), Float(viewport.height)),
            viewportPixels: SIMD2(Float(attachment.width), Float(attachment.height)),
            radius: Float(state.radius),
            pixelSize: Float(scale > 0 ? 1.0 / scale : 1),
            eyeW: Float(state.face.eyeWidth),
            eyeH: Float(state.face.eyeHeight),
            blink: Float(state.blink),
            bodyWidth: Float(box.width),
            bodyHeight: Float(box.height),
            bodyMinY: Float(box.minY) - origin.y,
            shadowWidth: Float(shadow?.width ?? 0),
            shadowHeight: Float(shadow?.heightAbove ?? 0),
            shadowFade: Float(shadow?.fade ?? 0),
            swap: Float(state.faceSwap),
            faceTime: Float(state.faceTime.truncatingRemainder(dividingBy: 3600)),
            outlineCount: UInt32(state.outline.count),
            hasShadow: shadow == nil ? 0 : 1,
            faceKind: state.faceKind.rawValue
        )
    }

    private static func localOutline(_ points: [Vec2], viewport: Box) -> [SIMD2<Float>] {
        if points.isEmpty { return [SIMD2(0, 0)] }
        return points.map {
            SIMD2(Float($0.x - viewport.minX), Float($0.y - viewport.minY))
        }
    }

    private static func bounds(of points: [Vec2]) -> Box {
        guard let first = points.first else { return Box(0, 0, 0, 0) }
        var box = Box(first.x, first.y, first.x, first.y)
        for point in points.dropFirst() {
            box.minX = min(box.minX, point.x)
            box.minY = min(box.minY, point.y)
            box.maxX = max(box.maxX, point.x)
            box.maxY = max(box.maxY, point.y)
        }
        return box
    }

    private static func checkUniformLayout() {
        func offset(_ key: PartialKeyPath<SlimeUniforms>) -> Int {
            MemoryLayout<SlimeUniforms>.offset(of: key) ?? -1
        }
        precondition(offset(\.centroid) == 0, "centroid \(offset(\.centroid))")
        precondition(offset(\.viewportPixels) == 56, "pixels \(offset(\.viewportPixels))")
        precondition(offset(\.radius) == 64, "radius \(offset(\.radius))")
        precondition(offset(\.pixelSize) == 68, "pixel \(offset(\.pixelSize))")
        precondition(offset(\.swap) == 108, "swap \(offset(\.swap))")
        precondition(offset(\.faceTime) == 112, "faceTime \(offset(\.faceTime))")
        precondition(offset(\.outlineCount) == 116, "count \(offset(\.outlineCount))")
        precondition(offset(\.hasShadow) == 120, "hasShadow \(offset(\.hasShadow))")
        precondition(offset(\.faceKind) == 124, "faceKind \(offset(\.faceKind))")
        precondition(MemoryLayout<SlimeUniforms>.stride == 128, "stride \(MemoryLayout<SlimeUniforms>.stride)")
    }
}
