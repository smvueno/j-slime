import AppKit
import Metal
import QuartzCore
import SlimeCore
import SlimeRender

/// One overlay panel per screen, and the click-through decision for all of them.
@MainActor
final class OverlayController {
    private let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let renderer: SlimeRenderer
    private let sim: SlimeSimulation
    private var panels: [OverlayPanel] = []
    private var screenFrames: [(NSRect, CGFloat)] = []
    private(set) var isDragging = false
    private var behindDock = false
    /// Last picture actually sent to the screen. A still sit reuses it.
    private var drawnPicture: RenderState?

    /// Optional fade while ducking; panels always stay at `dockWindow − 1`.
    private static let useOpacityDuck = false
    private static let duckFallbackOpacity = 0.35
    var onSettings: () -> Void = {}

    init(sim: SlimeSimulation, renderer: SlimeRenderer, device: any MTLDevice, queue: any MTLCommandQueue) {
        self.sim = sim
        self.renderer = renderer
        self.device = device
        self.queue = queue
    }

    func sync(screens: [NSScreen]) {
        let next = screens.map { ($0.frame, $0.backingScaleFactor) }
        if next.count == screenFrames.count,
           zip(next, screenFrames).allSatisfy({ $0.0.equalTo($1.0) && $0.1 == $1.1 }) {
            return
        }
        for panel in panels {
            panel.close()
        }
        panels = screens.map { screen in
            let panel = OverlayPanel(screen: screen, device: device, handlers: pointerHandlers())
            panel.orderFrontRegardless()
            return panel
        }
        screenFrames = next
        drawnPicture = nil
        applyDuckOpacity()
    }

    /// Positions each screen's Metal layer on `state.bounds` and draws only the overlapping piece.
    /// A frame that would look the same as the last one is not sent to the GPU.
    /// Draws when the picture changed. Returns false when the body was not sent.
    /// Floating marks can move without encoding the body again.
    @discardableResult
    func present(_ state: RenderState) -> Bool {
        let bodySame = bodyUnchanged(state)
        let propsSame = drawnPicture.map { $0.props == state.props } ?? false
        if bodySame, propsSame { return false }
        if bodySame {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for panel in panels {
                panel.updateProps(state.props)
            }
            CATransaction.commit()
            drawnPicture = state
            return false
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var placed = false
        for panel in panels {
            if panel.placeCard(centroid: state.centroid, radius: state.radius) {
                placed = true
            }
            panel.updateProps(state.props)
        }
        CATransaction.commit()
        guard placed else { return false }
        var drew = false
        for panel in panels where panel.cardIsVisible {
            if panel.render(state, renderer: renderer, queue: queue) {
                drew = true
            }
        }
        if drew { drawnPicture = state }
        return drew
    }

    /// True when the body, face, and shadow would not move a pixel.
    /// Faces that pulse or spin from time alone are never treated as still.
    /// Drifting marks are compared on their own, so they do not encode him again.
    private func bodyUnchanged(_ state: RenderState) -> Bool {
        guard let drawn = drawnPicture else { return false }
        if state.faceKind != drawn.faceKind || state.faceKind.tracksTime { return false }
        if abs(state.blink - drawn.blink) > 0.004 { return false }
        if abs(state.faceSwap - drawn.faceSwap) > 0.004 { return false }
        if !sameBox(state.bounds, drawn.bounds, within: 0.08) { return false }
        if !samePoint(state.sheen, drawn.sheen, within: 0.08) { return false }
        if !samePoint(state.sheenNormal, drawn.sheenNormal, within: 0.02) { return false }
        if !sameFace(state.face, drawn.face, within: 0.08) { return false }
        if state.outline.count != drawn.outline.count { return false }
        for (next, previous) in zip(state.outline, drawn.outline) {
            if abs(next.x - previous.x) > 0.08 || abs(next.y - previous.y) > 0.08 { return false }
        }
        switch (state.shadow, drawn.shadow) {
        case (nil, nil):
            return true
        case let (next?, previous?):
            return abs(next.centerX - previous.centerX) <= 0.08
                && abs(next.groundY - previous.groundY) <= 0.08
                && abs(next.width - previous.width) <= 0.08
                && abs(next.heightAbove - previous.heightAbove) <= 0.08
                && abs(next.fade - previous.fade) <= 0.02
        default:
            return false
        }
    }

    private func sameBox(_ a: Box, _ b: Box, within slack: Double) -> Bool {
        abs(a.minX - b.minX) <= slack
            && abs(a.minY - b.minY) <= slack
            && abs(a.maxX - b.maxX) <= slack
            && abs(a.maxY - b.maxY) <= slack
    }

    private func samePoint(_ a: Vec2, _ b: Vec2, within slack: Double) -> Bool {
        abs(a.x - b.x) <= slack && abs(a.y - b.y) <= slack
    }

    private func sameFace(_ a: FaceLayout, _ b: FaceLayout, within slack: Double) -> Bool {
        samePoint(a.left, b.left, within: slack)
            && samePoint(a.right, b.right, within: slack)
            && abs(a.eyeWidth - b.eyeWidth) <= slack
            && abs(a.eyeHeight - b.eyeHeight) <= slack
    }

    /// Called while the mind ducks (physical squash). Panels always sit at `dockWindow − 1`, so Dock
    /// icons already draw in front. Only applies the opacity fallback when `useOpacityDuck` is true.
    func setBehindDock(_ behind: Bool) {
        guard Self.useOpacityDuck else { return }
        guard behind != behindDock else { return }
        behindDock = behind
        applyDuckOpacity()
    }

    private func applyDuckOpacity() {
        guard Self.useOpacityDuck else { return }
        for panel in panels {
            panel.alphaValue = behindDock ? Self.duckFallbackOpacity : 1
        }
    }

    /// The full-screen panels catch the mouse only on his body, or while a grab is in progress.
    func updateClickThrough() {
        if isDragging, (NSEvent.pressedMouseButtons & 1) == 0 {
            sim.release()
            isDragging = false
        }
        let mouse = NSEvent.mouseLocation
        let hit = sim.hitTest(Vec2(Double(mouse.x), Double(mouse.y)))
        let ignores = !(hit || isDragging)
        for panel in panels where panel.ignoresMouseEvents != ignores {
            panel.ignoresMouseEvents = ignores
        }
    }

    private func pointerHandlers() -> SlimePointerHandlers {
        SlimePointerHandlers(
            mouseDown: { [weak self] point in
                guard let self else { return }
                if self.sim.grab(at: point) {
                    self.isDragging = true
                }
            },
            mouseDragged: { [weak self] point in
                self?.sim.drag(to: point)
            },
            mouseUp: { [weak self] in
                self?.sim.release()
                self?.isDragging = false
            },
            openSettings: { [weak self] in
                self?.onSettings()
            }
        )
    }
}
