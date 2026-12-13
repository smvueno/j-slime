import Darwin
import Foundation

public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

public struct FaceLayout: Equatable, Sendable {
    public var left: Vec2
    public var right: Vec2
    public var eyeWidth: Double
    public var eyeHeight: Double

    public init(left: Vec2, right: Vec2, eyeWidth: Double, eyeHeight: Double) {
        self.left = left
        self.right = right
        self.eyeWidth = eyeWidth
        self.eyeHeight = eyeHeight
    }

    public static func fit(outline: [Vec2], radius: Double, look: Vec2, spread: Double = 1) -> FaceLayout {
        guard !outline.isEmpty else {
            return FaceLayout(left: .zero, right: .zero, eyeWidth: 0, eyeHeight: 0)
        }

        var x0 = Double.infinity, x1 = -Double.infinity
        var y0 = Double.infinity, y1 = -Double.infinity
        for p in outline {
            x0 = min(x0, p.x)
            x1 = max(x1, p.x)
            y0 = min(y0, p.y)
            y1 = max(y1, p.y)
        }
        let w = x1 - x0
        let h = y1 - y0
        let cx = (x0 + x1) / 2

        let rest = SlimeShape.restOutline(count: 40, radius: radius)
        var rx0 = Double.infinity, rx1 = -Double.infinity
        for p in rest {
            rx0 = min(rx0, p.x)
            rx1 = max(rx1, p.x)
        }
        let restW = rx1 - rx0
        let wq = outlineWidthRatio(w, restWidth: restW)

        let baseW = 0.30 * radius
        let baseH = 0.42 * radius
        var sp = 0.37 * radius * wq * spread
        var es = 1.0
        if w < restW {
            es = max(0.4, w / restW)
        }

        // A square look box puts the diagonal too close to his round outline.
        // Keep the glance inside a circle instead.
        var lx = look.x
        var ly = look.y
        let lookLength = (lx * lx + ly * ly).squareRoot()
        if lookLength > 1 {
            lx /= lookLength
            ly /= lookLength
        }
        var ex = cx + lx * 0.36 * radius
        var ey = y0 + h * 0.47 + ly * 0.32 * radius

        let vRoom = h - radius * 0.14
        if baseH * es * 1.3 > vRoom, vRoom > 0 {
            es = max(0.42, vRoom / (baseH * 1.3))
        }

        let e2 = baseH * es
        let lo = y0 + e2 * 0.62 + radius * 0.05
        let hi = y1 - e2 * 0.62 - radius * 0.08
        if lo < hi {
            ey = min(max(ey, lo), hi)
        } else {
            ey = (y0 + y1) / 2
        }

        let span = horizontalSpan(outline, y: ey)
        var half = (span.1 - span.0) / 2
        if half < 0 { half = 0 }

        var ew = baseW * es
        let need = sp + ew * 0.72
        if need > half, half > 0 {
            let k = max(0.4, half / need)
            es = min(es, k)
            sp *= k
            ew = baseW * es
        }

        let margin = sp + ew * 0.72
        let a = span.0 + margin
        let b = span.1 - margin
        if a < b {
            ex = min(max(ex, a), b)
        } else {
            ex = (span.0 + span.1) / 2
        }

        var eh = baseH * es
        var layout = faceAt(ex: ex, ey: ey, sp: sp, ew: ew, eh: eh)
        while es > 0.4, !eyesInside(layout, in: outline) {
            let k = 0.95
            es = max(0.4, es * k)
            sp *= k
            ew = baseW * es
            eh = baseH * es
            layout = faceAt(ex: ex, ey: ey, sp: sp, ew: ew, eh: eh)
        }
        return layout
    }

    private static func faceAt(ex: Double, ey: Double, sp: Double, ew: Double, eh: Double) -> FaceLayout {
        FaceLayout(
            left: Vec2(ex - sp, ey),
            right: Vec2(ex + sp, ey),
            eyeWidth: ew,
            eyeHeight: eh
        )
    }

    private static func eyesInside(_ layout: FaceLayout, in outline: [Vec2]) -> Bool {
        for sample in ellipseBoundary(layout) {
            if !pointInside(sample, outline) { return false }
        }
        return true
    }

    private static func ellipseBoundary(_ layout: FaceLayout) -> [Vec2] {
        func ring(_ c: Vec2) -> [Vec2] {
            (0 ..< 8).map { i in
                let a = Double(i) / 8.0 * 2 * Double.pi
                return Vec2(
                    c.x + cos(a) * layout.eyeWidth / 2,
                    c.y + sin(a) * layout.eyeHeight / 2
                )
            }
        }
        return ring(layout.left) + ring(layout.right)
    }

    private static func pointInside(_ p: Vec2, _ poly: [Vec2]) -> Bool {
        guard poly.count >= 3 else { return false }
        var inside = false
        var j = poly.count - 1
        for i in 0 ..< poly.count {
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

    private static func outlineWidthRatio(_ width: Double, restWidth: Double) -> Double {
        guard restWidth > 0 else { return 1 }
        return min(1.6, max(0.7, width / restWidth))
    }

    private static func horizontalSpan(_ poly: [Vec2], y: Double) -> (Double, Double) {
        var l = Double.infinity
        var r = -Double.infinity
        let n = poly.count
        guard n > 0 else { return (0, 0) }
        for i in 0 ..< n {
            let a = poly[i]
            let b = poly[(i + 1) % n]
            if (a.y - y) * (b.y - y) <= 0, a.y != b.y {
                let x = a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x)
                l = min(l, x)
                r = max(r, x)
            }
        }
        if l < r { return (l, r) }
        return (0, 0)
    }
}

public struct BlinkClock: Sendable {
    private var blinkRemaining: Double = 0
    private var nextBlink: Double = 2.0

    public init() {}

    /// Seconds until the next blink starts. `0` while one is on screen.
    var idleDelay: Double {
        blinkRemaining > 0 ? 0 : max(0, nextBlink)
    }

    public mutating func advance(dt: Double, using rng: inout some RandomNumberGenerator) -> Double {
        // The wait keeps running during a blink, same as a 1/120 step.
        // A calm sit can also jump several seconds. Only the time past the
        // blink's start belongs to the blink, or that jump swallows it.
        let waiting = blinkRemaining <= 0
        let dueAt = nextBlink
        nextBlink -= dt
        let started = waiting && nextBlink <= 0
        if nextBlink <= 0 {
            blinkRemaining = 0.16
            if Double.random(in: 0 ..< 1, using: &rng) < 0.2 {
                nextBlink = 0.28
            } else {
                nextBlink = Double.random(in: 2 ... 5, using: &rng)
            }
        }

        var amount = 0.0
        if blinkRemaining > 0 {
            if started, dt > 1.0 / 30.0 {
                let overshoot = dt - max(dueAt, 0)
                if overshoot > 0 { blinkRemaining -= overshoot }
            } else {
                blinkRemaining -= dt
            }
            let t = max(0, min(1, 1 - blinkRemaining / 0.16))
            amount = sin(t * Double.pi)
        }
        return amount
    }
}