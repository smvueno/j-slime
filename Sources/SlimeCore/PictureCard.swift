import Foundation

/// The picture around him.
///
/// One fixed size, wide enough for a full sideways stretch and tall enough
/// for a hop. It follows his center, and only when he has moved far enough
/// to get near the edge. His outline wobbles every frame while he slides or
/// flies. The card ignores that wobble, so the picture does not jump.
public struct PictureCard: Equatable, Sendable {
    public private(set) var box: Box

    public init() {
        box = Box(0, 0, 0, 0)
    }

    public var isPlaced: Bool { box.width > 0 && box.height > 0 }

    /// Room for his flattest shape, the soft edge, and space to travel
    /// before the card has to slide.
    public static func width(for radius: Double) -> Double {
        radius * 10
    }

    public static func height(for radius: Double) -> Double {
        radius * 6
    }

    /// How far his center may wander from the middle of the card before it slides.
    /// The rest of the card is reserved for his stretched body.
    public static func slack(for radius: Double) -> Vec2 {
        Vec2(radius * 1.6, radius * 1.0)
    }

    /// Room around the picture for floating marks. The overlay window is
    /// the card plus this pad, clipped to the screen. It stays this small
    /// so a video is not blended through a clear sheet the size of the display.
    public static func hostPad(for radius: Double) -> Double {
        radius * 2.4
    }

    /// `card` expanded by `pad`, then clipped to `screen`.
    /// Nil when none of that box lands on the screen.
    public static func hostBox(card: Box, screen: Box, pad: Double) -> Box? {
        guard pad.isFinite, pad >= 0,
              card.width > 0, card.height > 0,
              screen.width > 0, screen.height > 0
        else { return nil }
        let minX = max(card.minX - pad, screen.minX)
        let minY = max(card.minY - pad, screen.minY)
        let maxX = min(card.maxX + pad, screen.maxX)
        let maxY = min(card.maxY + pad, screen.maxY)
        guard maxX > minX, maxY > minY else { return nil }
        return Box(minX, minY, maxX, maxY)
    }

    public mutating func update(centroid: Vec2, radius: Double) {
        guard radius > 0, radius.isFinite, centroid.x.isFinite, centroid.y.isFinite else { return }
        let size = Vec2(Self.width(for: radius), Self.height(for: radius))
        let slack = Self.slack(for: radius)
        guard isPlaced, abs(box.width - size.x) < 0.01, abs(box.height - size.y) < 0.01 else {
            box = Self.rect(center: centroid, size: size)
            return
        }

        var center = box.center
        let dx = centroid.x - center.x
        if abs(dx) > slack.x {
            center.x += dx - slack.x * (dx > 0 ? 1 : -1)
        }
        let dy = centroid.y - center.y
        if abs(dy) > slack.y {
            center.y += dy - slack.y * (dy > 0 ? 1 : -1)
        }
        box = Self.rect(center: center, size: size)
    }

    private static func rect(center: Vec2, size: Vec2) -> Box {
        Box(
            center.x - size.x / 2,
            center.y - size.y / 2,
            center.x + size.x / 2,
            center.y + size.y / 2
        )
    }
}
