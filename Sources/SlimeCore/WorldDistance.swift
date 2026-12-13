import Foundation

/// How far a point is from the nearest solid, which way is out, and what it touched.
public struct SlimeDistance: Sendable {
    /// Positive in free space, negative inside a solid (or off every screen).
    public var distance: Double
    /// Unit vector pointing away from the nearest solid.
    public var normal: Vec2
    public var kind: SurfaceKind
}

extension WorldGeometry {
    /// A hair of curve so a skin point cannot stick in a perfect 90 degree
    /// corner. Small enough that he still looks snug against the corner.
    static let screenCornerRounding = 2.0

    /// Distance field the soft body collides with: the inside of the screens
    /// (shared edges between screens stay open) minus the solid Dock.
    public func slimeDistance(_ p: Vec2) -> SlimeDistance {
        let (distance, onDock) = freeDistance(p)
        let e = 0.25
        let gx = freeDistance(Vec2(p.x + e, p.y)).0 - freeDistance(Vec2(p.x - e, p.y)).0
        let gy = freeDistance(Vec2(p.x, p.y + e)).0 - freeDistance(Vec2(p.x, p.y - e)).0
        var normal = Vec2(gx, gy)
        let length = normal.length
        if length > 1e-9 {
            normal = normal / length
        } else if let fallback = screens.first {
            normal = (fallback.center - p).normalized
        } else {
            normal = Vec2(0, 1)
        }
        let kind: SurfaceKind
        if onDock {
            kind = .dock
        } else if normal.y > 0.7 {
            kind = .floor
        } else if normal.y < -0.7 {
            kind = .ceiling
        } else {
            kind = .wall
        }
        return SlimeDistance(distance: distance, normal: normal, kind: kind)
    }

    /// Just the distance, without the normal. Cheap enough to check every skin point.
    public func slimeClearance(_ p: Vec2) -> Double {
        freeDistance(p).0
    }

    /// The raw distance, and whether the Dock is the nearest solid.
    private func freeDistance(_ p: Vec2) -> (Double, Bool) {
        var screenDistance = -Double.infinity
        var insideAny = false
        for screen in screens where screen.contains(p) {
            insideAny = true
            screenDistance = max(screenDistance, insideDistance(p, screen))
        }
        if !insideAny {
            let nearest = clampToWorld(p)
            screenDistance = -(nearest - p).length
        }
        guard let dock else { return (screenDistance, false) }
        let solid = dock.solidBox
        // The Dock is a solid block down past the screen, so there is no
        // underside to slip into.
        let block = Box(minX: solid.minX, minY: solid.minY - 400, maxX: solid.maxX, maxY: solid.maxY)
        let dockDistance = sdRoundedBox(p, box: block, radius: dock.cornerRadius)
        return dockDistance < screenDistance ? (dockDistance, true) : (screenDistance, false)
    }

    /// Distance to the walls of one screen. An edge another screen continues
    /// past is open, not a wall.
    private func insideDistance(_ p: Vec2, _ s: Box) -> Double {
        let probe = 0.5
        let left = isOpen(Vec2(s.minX - probe, p.y)) ? Double.infinity : p.x - s.minX
        let right = isOpen(Vec2(s.maxX + probe, p.y)) ? Double.infinity : s.maxX - p.x
        let bottom = isOpen(Vec2(p.x, s.minY - probe)) ? Double.infinity : p.y - s.minY
        let top = isOpen(Vec2(p.x, s.maxY + probe)) ? Double.infinity : s.maxY - p.y
        let dx = min(left, right)
        let dy = min(bottom, top)
        let r = Self.screenCornerRounding
        if dx < r, dy < r {
            let ox = r - dx
            let oy = r - dy
            return r - (ox * ox + oy * oy).squareRoot()
        }
        return min(dx, dy)
    }

    private func isOpen(_ p: Vec2) -> Bool {
        screens.contains { $0.contains(p) }
    }
}
