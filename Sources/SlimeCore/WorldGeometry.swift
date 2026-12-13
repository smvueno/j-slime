public enum SurfaceKind: Sendable {
    case floor
    case wall
    case ceiling
    case dock
}

public struct CornerEdges: Sendable {
    public var vertical: Contact
    public var horizontal: Contact

    public init(vertical: Contact, horizontal: Contact) {
        self.vertical = vertical
        self.horizontal = horizontal
    }
}

public struct Contact: Sendable {
    public var position: Vec2
    public var normal: Vec2
    public var kind: SurfaceKind

    public init(position: Vec2, normal: Vec2, kind: SurfaceKind) {
        self.position = position
        self.normal = normal
        self.kind = kind
    }
}

public struct DockShape: Equatable, Sendable {
    public var box: Box
    public var cornerRadius: Double
    public var sink: Double

    public init(box: Box, cornerRadius: Double, sink: Double) {
        self.box = box
        self.cornerRadius = cornerRadius
        self.sink = sink
    }

    public var solidBox: Box {
        Box(minX: box.minX, minY: box.minY, maxX: box.maxX, maxY: box.maxY - sink)
    }
}

public struct WorldGeometry: Sendable {
    public var screens: [Box]
    public var dock: DockShape?

    public init(screens: [Box], dock: DockShape?) {
        self.screens = screens
        self.dock = dock
    }

    public func resolve(_ p: Vec2) -> Contact? {
        let insideAny = screens.contains { $0.contains(p) }

        if !insideAny {
            var bestProjected: Vec2?
            var bestDistSq = Double.infinity
            for screen in screens {
                let projected = screen.clamp(p)
                let d = (projected - p).length
                let distSq = d * d
                if distSq < bestDistSq {
                    bestDistSq = distSq
                    bestProjected = projected
                }
            }
            guard let projected = bestProjected else { return nil }
            let delta = projected - p
            let len = delta.length
            guard len > 0 else { return nil }
            let normal = delta / len
            let kind = surfaceKind(for: normal)
            return Contact(position: projected, normal: normal, kind: kind)
        }

        if let dock {
            let solid = dock.solidBox
            let insideFootprint = p.x > solid.minX && p.x < solid.maxX
                && p.y < solid.maxY && p.y >= solid.minY
            if insideFootprint {
                // The Dock is a solid block down to the screen. There is no pocket to crawl into.
                let fromTop = solid.maxY - p.y
                let fromLeft = p.x - solid.minX
                let fromRight = solid.maxX - p.x
                if fromLeft <= fromTop && fromLeft <= fromRight {
                    return Contact(position: Vec2(solid.minX, p.y), normal: Vec2(-1, 0), kind: .dock)
                }
                if fromRight <= fromTop && fromRight <= fromLeft {
                    return Contact(position: Vec2(solid.maxX, p.y), normal: Vec2(1, 0), kind: .dock)
                }
                return Contact(position: Vec2(p.x, solid.maxY), normal: Vec2(0, 1), kind: .dock)
            }
        }

        return nil
    }

    /// The two screen edges that meet when `p` is outside a corner.
    /// Each contact leaves the other axis where it is, so a drag can slide off the point.
    public func cornerEdges(_ p: Vec2) -> CornerEdges? {
        if screens.contains(where: { $0.contains(p) }) { return nil }
        var best: Box?
        var bestDist = Double.infinity
        for screen in screens {
            let projected = screen.clamp(p)
            let dist = (projected - p).length
            if dist < bestDist {
                bestDist = dist
                best = screen
            }
        }
        guard let screen = best else { return nil }
        let pastX = p.x < screen.minX || p.x > screen.maxX
        let pastY = p.y < screen.minY || p.y > screen.maxY
        guard pastX, pastY else { return nil }
        let clamped = screen.clamp(p)
        let vertical = Contact(
            position: Vec2(clamped.x, min(max(p.y, screen.minY), screen.maxY)),
            normal: Vec2(p.x < screen.minX ? 1 : -1, 0),
            kind: .wall
        )
        let normalY = p.y < screen.minY ? 1.0 : -1.0
        let horizontal = Contact(
            position: Vec2(min(max(p.x, screen.minX), screen.maxX), clamped.y),
            normal: Vec2(0, normalY),
            kind: normalY > 0 ? .floor : .ceiling
        )
        return CornerEdges(vertical: vertical, horizontal: horizontal)
    }

    /// True on the flat top, in from the rounded ends. The ends are a lip he can hang over.
    public func onDockShelf(_ p: Vec2) -> Bool {
        guard let dock else { return false }
        let solid = dock.solidBox
        let inset = min(max(dock.cornerRadius, 0), solid.width * 0.5)
        return p.x >= solid.minX + inset && p.x <= solid.maxX - inset
    }

    /// Horizontal step toward the nearer end while `p` is buried in the straight middle.
    /// Nil on the rounded ends, so sitting or sliding there does not shove him off.
    public func dockAside(_ p: Vec2) -> Vec2? {
        guard let dock, onDockShelf(p) else { return nil }
        let solid = dock.solidBox
        guard sdRoundedBox(p, box: solid, radius: dock.cornerRadius) < -8 else { return nil }
        let toLeft = p.x - solid.minX
        let toRight = solid.maxX - p.x
        guard toLeft > 0 || toRight > 0 else { return nil }
        return Vec2(toLeft < toRight ? -1 : 1, 0)
    }

    /// 1 in the middle of the Dock. 0 once his center reaches a rounded end, so the
    /// shadow can fade instead of hanging off the lip in a cut-off oval.
    public func dockShadowFade(at x: Double, halfWidth: Double) -> Double {
        guard let dock else { return 1 }
        let solid = dock.solidBox
        let inset = min(max(dock.cornerRadius, 0), solid.width * 0.5)
        let room = min(x - (solid.minX + inset), (solid.maxX - inset) - x)
        return min(1, max(0, room / max(halfWidth, 1)))
    }

    public func clampToWorld(_ p: Vec2) -> Vec2 {
        if screens.contains(where: { $0.contains(p) }) {
            return p
        }
        var bestProjected = p
        var bestDistSq = Double.infinity
        for screen in screens {
            let projected = screen.clamp(p)
            let d = (projected - p).length
            let distSq = d * d
            if distSq < bestDistSq {
                bestDistSq = distSq
                bestProjected = projected
            }
        }
        return bestProjected
    }

    private func surfaceKind(for normal: Vec2) -> SurfaceKind {
        if normal.y > 0.7 { return .floor }
        if normal.y < -0.7 { return .ceiling }
        return .wall
    }

    private func pushOutOfDock(_ p: Vec2, dock: DockShape) -> (Vec2, Vec2) {
        let h = 0.01
        var current = p
        for _ in 0 ..< 8 {
            let d = sdRoundedBox(current, box: dock.solidBox, radius: dock.cornerRadius)
            if abs(d) < 1e-6 { break }
            let grad = dockSDFGradient(current, dock: dock, h: h)
            let glen = grad.length
            guard glen > 1e-12 else { break }
            let normal = grad / glen
            current = current - normal * d
        }
        let grad = dockSDFGradient(current, dock: dock, h: h)
        let normal = grad.normalized
        // The Dock's underside is the screen edge, not a way out. A particle
        // that falls in among the icons is pushed back up onto the top.
        if normal.y < -0.25, onDockShelf(p) {
            return (Vec2(p.x, dock.solidBox.maxY), Vec2(0, 1))
        }
        return (current, normal)
    }

    private func dockSDFGradient(_ p: Vec2, dock: DockShape, h: Double) -> Vec2 {
        let dx = (
            sdRoundedBox(Vec2(p.x + h, p.y), box: dock.solidBox, radius: dock.cornerRadius)
                - sdRoundedBox(Vec2(p.x - h, p.y), box: dock.solidBox, radius: dock.cornerRadius)
        ) / (2 * h)
        let dy = (
            sdRoundedBox(Vec2(p.x, p.y + h), box: dock.solidBox, radius: dock.cornerRadius)
                - sdRoundedBox(Vec2(p.x, p.y - h), box: dock.solidBox, radius: dock.cornerRadius)
        ) / (2 * h)
        return Vec2(dx, dy)
    }
}