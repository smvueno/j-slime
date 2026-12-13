public enum SlimeCoreVersion {
    public static let value = 1
}

public struct Vec2: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vec2(0, 0)

    public static func + (lhs: Vec2, rhs: Vec2) -> Vec2 {
        Vec2(lhs.x + rhs.x, lhs.y + rhs.y)
    }

    public static func - (lhs: Vec2, rhs: Vec2) -> Vec2 {
        Vec2(lhs.x - rhs.x, lhs.y - rhs.y)
    }

    public static func * (lhs: Vec2, rhs: Double) -> Vec2 {
        Vec2(lhs.x * rhs, lhs.y * rhs)
    }

    public static func / (lhs: Vec2, rhs: Double) -> Vec2 {
        Vec2(lhs.x / rhs, lhs.y / rhs)
    }

    public static prefix func - (v: Vec2) -> Vec2 {
        Vec2(-v.x, -v.y)
    }

    public func dot(_ other: Vec2) -> Double {
        x * other.x + y * other.y
    }

    public func cross(_ other: Vec2) -> Double {
        x * other.y - y * other.x
    }

    public var length: Double {
        (x * x + y * y).squareRoot()
    }

    public var normalized: Vec2 {
        let len = length
        guard len > 0 else { return Vec2.zero }
        return self / len
    }

    /// Rotated +90° (counter-clockwise).
    public var perp: Vec2 {
        Vec2(-y, x)
    }
}

public struct Box: Equatable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    public init(_ minX: Double, _ minY: Double, _ maxX: Double, _ maxY: Double) {
        self.init(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
    }

    public var width: Double { maxX - minX }
    public var height: Double { maxY - minY }

    public var center: Vec2 {
        Vec2((minX + maxX) / 2, (minY + maxY) / 2)
    }

    public func contains(_ p: Vec2) -> Bool {
        p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY
    }

    public func clamp(_ p: Vec2) -> Vec2 {
        Vec2(
            min(max(p.x, minX), maxX),
            min(max(p.y, minY), maxY)
        )
    }
}

/// Inigo Quilez rounded-box SDF; negative inside.
public func sdRoundedBox(_ p: Vec2, box: Box, radius: Double) -> Double {
    let center = box.center
    let local = p - center
    let bx = box.width / 2
    let by = box.height / 2
    let qx = abs(local.x) - bx + radius
    let qy = abs(local.y) - by + radius
    let outer = max(qx, qy)
    let inner = Vec2(max(qx, 0), max(qy, 0)).length
    return min(outer, 0) + inner - radius
}