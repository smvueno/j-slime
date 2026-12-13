import Darwin

public enum SlimeShape {
    /// Counter-clockwise slime silhouette, centered on (0, 0).
    public static func restOutline(count: Int, radius: Double) -> [Vec2] {
        guard count > 0 else { return [] }
        var points: [Vec2] = []
        points.reserveCapacity(count)
        let turn = 2 * Double.pi
        for i in 0 ..< count {
            let theta = turn * Double(i) / Double(count)
            let s = sin(theta)
            let c = cos(theta)
            let sag = pow(max(0, -s), 1.6)
            let x = c * radius * 1.25 * (1 + 0.22 * sag)
            let yScale = s > 0 ? 1.05 : 1 - 0.22 * 0.3 * (-s)
            let y = s * radius * 0.8 * yScale
            points.append(Vec2(x, y))
        }
        return points
    }

    /// Centripetal Catmull-Rom on a closed loop.
    /// `subdivisions` is the number of samples emitted per input edge, including the start vertex.
    public static func smoothClosed(_ pts: [Vec2], subdivisions: Int) -> [Vec2] {
        let n = pts.count
        guard n > 0, subdivisions > 0 else { return [] }
        if n == 1 {
            return Array(repeating: pts[0], count: subdivisions)
        }
        var out: [Vec2] = []
        out.reserveCapacity(n * subdivisions)
        for i in 0 ..< n {
            let p0 = pts[(i - 1 + n) % n]
            let p1 = pts[i]
            let p2 = pts[(i + 1) % n]
            let p3 = pts[(i + 2) % n]
            for sample in 0 ..< subdivisions {
                let u = Double(sample) / Double(subdivisions)
                out.append(centripetal(p0, p1, p2, p3, u))
            }
        }
        return out
    }

    private static func centripetal(_ p0: Vec2, _ p1: Vec2, _ p2: Vec2, _ p3: Vec2, _ u: Double) -> Vec2 {
        if u <= 0 { return p1 }
        if u >= 1 { return p2 }

        func knot(_ ti: Double, _ a: Vec2, _ b: Vec2) -> Double {
            ti + max((b - a).length, 1e-8).squareRoot()
        }

        let t0 = 0.0
        let t1 = knot(t0, p0, p1)
        let t2 = knot(t1, p1, p2)
        let t3 = knot(t2, p2, p3)
        let t = t1 + (t2 - t1) * u

        func mix(_ a: Vec2, _ b: Vec2, _ ta: Double, _ tb: Double) -> Vec2 {
            let span = tb - ta
            let f = span > 1e-12 ? (t - ta) / span : 0
            return a * (1 - f) + b * f
        }

        let a1 = mix(p0, p1, t0, t1)
        let a2 = mix(p1, p2, t1, t2)
        let a3 = mix(p2, p3, t2, t3)
        let b1 = mix(a1, a2, t0, t2)
        let b2 = mix(a2, a3, t1, t3)
        return mix(b1, b2, t1, t2)
    }
}
