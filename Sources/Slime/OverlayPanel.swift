import AppKit
import Metal
import QuartzCore
import SlimeCore
import SlimeRender

struct SlimePointerHandlers {
    var mouseDown: (Vec2) -> Void
    var mouseDragged: (Vec2) -> Void
    var mouseUp: () -> Void
    var openSettings: () -> Void
}

/// One see-through panel for a single screen. The window is only the picture
/// around him, not the screen. A clear sheet over the whole display makes
/// macOS blend video in 8-bit, so high-frame-rate pictures band.
@MainActor
final class OverlayPanel: NSPanel {
    let screenBox: Box
    let scale: CGFloat
    private let metalLayer: CAMetalLayer
    private let propsLayer = PropsLayer()
    private let inputView: SlimeInputView
    private var pictureCard = PictureCard()
    /// Pictures handed to the screen and not yet finished. `nextDrawable`
    /// blocks the frame clock when all three are still out, so a new one
    /// is not requested until one of these has come back.
    private let drawSlots = DrawSlots(limit: 2)
    private(set) var cardIsVisible = false

    init(screen: NSScreen, device: any MTLDevice, handlers: SlimePointerHandlers) {
        let frame = screen.frame
        screenBox = cocoaBox(frame)
        scale = screen.backingScaleFactor
        // A 1×1 seed. placeCard grows this to the picture. Never start at
        // the full screen: that clear sheet is what bands the video.
        let seed = NSRect(x: frame.minX, y: frame.minY, width: 1, height: 1)

        let metal = CAMetalLayer()
        metal.device = device
        metal.pixelFormat = .bgra8Unorm
        metal.isOpaque = false
        metal.framebufferOnly = true
        metal.contentsScale = screen.backingScaleFactor
        metal.maximumDrawableCount = 3
        metal.allowsNextDrawableTimeout = true
        // The display link is already the vsync. Waiting again inside
        // nextDrawable holds that clock and the motion comes out in jumps.
        metal.displaySyncEnabled = false
        metal.isHidden = true
        metal.actions = [
            "bounds": NSNull(),
            "position": NSNull(),
            "frame": NSNull(),
            "hidden": NSNull(),
            "contents": NSNull(),
        ]
        metalLayer = metal
        inputView = SlimeInputView(
            frame: NSRect(origin: .zero, size: seed.size),
            metalLayer: metal,
            propsLayer: propsLayer,
            handlers: handlers
        )
        inputView.autoresizingMask = [.width, .height]

        super.init(
            contentRect: seed,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        contentView = inputView
        useWideColorSpace(screen)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // An accessory app never activates. The default would hide the panel immediately.
        hidesOnDeactivate = false
        isMovable = false
        isMovableByWindowBackground = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        // Just under the Dock, so his body shows above it and the icons draw in front.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    }

    /// The screen's own color space, extended. An 8-bit window backing store
    /// is what makes the display composite in 8-bit.
    private func useWideColorSpace(_ screen: NSScreen) {
        let base = screen.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        if let extended = CGColorSpaceCreateExtended(base) {
            colorSpace = NSColorSpace(cgColorSpace: extended)
        } else {
            colorSpace = .extendedSRGB
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Keep the panel on its own screen, including displays whose origin is negative.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    /// Moves his picture card. Returns false when he is not on this screen.
    /// Does not ask for a drawable. Call this, then commit the transaction,
    /// then `render`. Asking for a drawable inside an open transaction is
    /// what made the frame clock wait.
    func placeCard(centroid: Vec2, radius: Double) -> Bool {
        pictureCard.update(centroid: centroid, radius: radius)
        let card = pictureCard.box
        guard card.width > 0, card.height > 0, intersection(card, screenBox) != nil else {
            hideHost()
            return false
        }
        let snapped = snappedCard(card)
        guard snapped.width > 0, snapped.height > 0 else {
            hideHost()
            return false
        }
        let globalCard = Box(
            screenBox.minX + Double(snapped.minX),
            screenBox.minY + Double(snapped.minY),
            screenBox.minX + Double(snapped.maxX),
            screenBox.minY + Double(snapped.maxY)
        )
        let rawPad = PictureCard.hostPad(for: radius)
        let pad = scale > 0 ? (rawPad * Double(scale)).rounded() / Double(scale) : rawPad
        guard let host = PictureCard.hostBox(card: globalCard, screen: screenBox, pad: pad) else {
            hideHost()
            return false
        }
        fitHost(host)
        cardIsVisible = true
        if !isVisible { orderFrontRegardless() }
        if metalLayer.isHidden { metalLayer.isHidden = false }
        let metalFrame = CGRect(
            x: globalCard.minX - host.minX,
            y: globalCard.minY - host.minY,
            width: globalCard.width,
            height: globalCard.height
        )
        if metalLayer.frame != metalFrame { metalLayer.frame = metalFrame }
        if metalLayer.contentsScale != scale { metalLayer.contentsScale = scale }
        let pixels = CGSize(
            width: max(1, (snapped.width * scale).rounded()),
            height: max(1, (snapped.height * scale).rounded())
        )
        if metalLayer.drawableSize != pixels {
            metalLayer.drawableSize = pixels
        }
        return true
    }

    /// Draws into a free picture. Returns false when none is free yet, so the
    /// caller can try this same pose on the next tick instead of waiting.
    func render(
        _ state: RenderState,
        renderer: SlimeRenderer,
        queue: any MTLCommandQueue
    ) -> Bool {
        guard drawSlots.begin() else { return false }
        guard let drawable = metalLayer.nextDrawable(),
              let commandBuffer = queue.makeCommandBuffer()
        else {
            drawSlots.end()
            return false
        }
        let card = pictureCard.box
        let snapped = snappedCard(card)
        let aligned = Box(
            screenBox.minX + Double(snapped.minX),
            screenBox.minY + Double(snapped.minY),
            screenBox.minX + Double(snapped.maxX),
            screenBox.minY + Double(snapped.maxY)
        )
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        renderer.encode(state, viewport: aligned, scale: Double(scale), into: pass, commandBuffer: commandBuffer)
        let slots = drawSlots
        commandBuffer.addCompletedHandler { _ in
            slots.end()
        }
        commandBuffer.present(drawable)
        commandBuffer.commit()
        return true
    }

    func updateProps(_ props: [Prop]) {
        let origin = Vec2(Double(frame.minX), Double(frame.minY))
        if propsLayer.frame != inputView.bounds { propsLayer.frame = inputView.bounds }
        if propsLayer.contentsScale != scale { propsLayer.contentsScale = scale }
        propsLayer.update(props, origin: origin)
    }

    /// Drops the panel off this screen. An ordered-out window is not composited.
    private func hideHost() {
        metalLayer.isHidden = true
        cardIsVisible = false
        if isVisible { orderOut(nil) }
    }

    /// Moves the window onto `host` without animating. The content view is
    /// resized here so marks land in the same box before the next layout pass.
    private func fitHost(_ host: Box) {
        let rect = CGRect(x: host.minX, y: host.minY, width: host.width, height: host.height)
        if frame != rect {
            setFrame(rect, display: false, animate: false)
        }
        let local = CGRect(origin: .zero, size: rect.size)
        if inputView.frame != local {
            inputView.frame = local
        }
    }

    /// Pixel-aligned origin, with the card's size held to whole pixels so a
    /// one-point slide does not build a new picture.
    private func snappedCard(_ card: Box) -> CGRect {
        guard scale > 0 else {
            return CGRect(x: card.minX - screenBox.minX, y: card.minY - screenBox.minY, width: card.width, height: card.height)
        }
        let x = ((card.minX - screenBox.minX) * Double(scale)).rounded() / Double(scale)
        let y = ((card.minY - screenBox.minY) * Double(scale)).rounded() / Double(scale)
        let width = (card.width * Double(scale)).rounded() / Double(scale)
        let height = (card.height * Double(scale)).rounded() / Double(scale)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private func intersection(_ a: Box, _ b: Box) -> Box? {
        let minX = max(a.minX, b.minX)
        let minY = max(a.minY, b.minY)
        let maxX = min(a.maxX, b.maxX)
        let maxY = min(a.maxY, b.maxY)
        guard maxX > minX, maxY > minY else { return nil }
        return Box(minX, minY, maxX, maxY)
    }
}

@MainActor
private final class SlimeInputView: NSView {
    private let handlers: SlimePointerHandlers

    private let metalLayer: CAMetalLayer
    private let propsLayer: PropsLayer

    init(frame: NSRect, metalLayer: CAMetalLayer, propsLayer: PropsLayer, handlers: SlimePointerHandlers) {
        self.handlers = handlers
        self.metalLayer = metalLayer
        self.propsLayer = propsLayer
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        attachMetalLayer()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func makeBackingLayer() -> CALayer {
        let layer = CALayer()
        layer.isOpaque = false
        layer.backgroundColor = nil
        layer.masksToBounds = true
        // Half-float, so the clear pixels around him do not pull the
        // display composite down to 8-bit where he overlaps a video.
        layer.contentsFormat = .RGBA16Float
        return layer
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        attachMetalLayer()
    }

    override func layout() {
        super.layout()
        attachMetalLayer()
    }

    /// AppKit can replace a layer-backed view's layer when the window attaches. Put the drawable back.
    private func attachMetalLayer() {
        guard let layer else { return }
        if layer.contentsFormat != .RGBA16Float {
            layer.contentsFormat = .RGBA16Float
        }
        if metalLayer.superlayer !== layer {
            layer.addSublayer(metalLayer)
        }
        if propsLayer.superlayer !== layer {
            layer.addSublayer(propsLayer)
        }
        propsLayer.frame = bounds
        propsLayer.zPosition = 1
        metalLayer.zPosition = 0
    }

    override var isOpaque: Bool { false }

    override var acceptsFirstResponder: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        handlers.mouseDown(globalPoint(event))
    }

    override func mouseDragged(with event: NSEvent) {
        handlers.mouseDragged(globalPoint(event))
    }

    override func mouseUp(with event: NSEvent) {
        handlers.mouseUp()
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings(_:)), keyEquivalent: "")
        settings.target = self
        settings.isEnabled = true
        menu.addItem(settings)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit", action: #selector(quit(_:)), keyEquivalent: "q")
        quit.target = self
        quit.isEnabled = true
        menu.addItem(quit)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func openSettings(_ sender: Any?) {
        handlers.openSettings()
    }

    @objc private func quit(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    private func globalPoint(_ event: NSEvent) -> Vec2 {
        let point = window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
        return Vec2(Double(point.x), Double(point.y))
    }
}

/// How many pictures are still on the GPU. Safe to touch from the command
/// buffer's completion callback, which is not the main thread.
private final class DrawSlots: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private let limit: Int

    init(limit: Int) {
        self.limit = limit
    }

    func begin() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard count < limit else { return false }
        count += 1
        return true
    }

    func end() {
        lock.lock()
        if count > 0 { count -= 1 }
        lock.unlock()
    }
}
