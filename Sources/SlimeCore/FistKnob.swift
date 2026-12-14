import Foundation

/// A fist held up from his shoulder, baked onto a recorded outline.
///
/// His skin smooths away any small local knob, so a fist cannot be pushed
/// out of the real body. The studio records the body with real physics and
/// then draws the fist onto each recorded frame: a thick, blunt knob that
/// grows out of the shoulder and points `tilt` degrees off vertical. It
/// rides the recorded outline, so it squashes and stretches with him, and
/// it leaves the far side of his dome alone.
enum FistKnob {
    /// Degrees off vertical the fist points.
    static let tilt = 38.0
    /// Its base sits this many degrees further round the side than it points.
    static let rootDrop = 5.0
    /// How far the knob reaches at amplitude 1, in radii.
    static let reach = 0.55
    /// Half-width of the knob along the skin, in radii (about 8 pt).
    static let spread = 0.4
    /// 2 is a bell. Higher is a fuller, blunter head.
    static let profile = 3.5
    /// Share of the push along the skin normal. The rest is the fist's own way.
    static let normalShare = 0.1
    /// Rounding passes after the knob: a blunt fist and a soft dip, no corners.
    static let rounding = 6
    /// Samples per skin edge the knob is drawn on before it goes back to the skin points.
    static let fine = 5
    /// A spring dipping below zero pulls the shoulder in only this much.
    static let dent = 0.35

    /// `right` and `left` are each fist's amplitude (1 is a fist at full reach).
    /// Point 0 is his right, point 12 his top (`SoftBody` order).
    static func apply(_ points: [Vec2], right: Double, left: Double, radius: Double) -> [Vec2] {
        let n = points.count
        guard n >= 8 else { return points }
        let amounts = [(1.0, right), (-1.0, left)].filter { abs($0.1) > 1e-4 }
        guard !amounts.isEmpty else { return points }
        var outline = SlimeShape.smoothClosed(points, subdivisions: fine)
        let m = outline.count
        let centre = points.reduce(Vec2.zero) { $0 + $1 } / Double(n)
        // Arc length round the outline.
        var along = [Double](repeating: 0, count: m)
        for i in 1 ..< m { along[i] = along[i - 1] + (outline[i] - outline[i - 1]).length }
        let total = along[m - 1] + (outline[0] - outline[m - 1]).length
        var normals = [Vec2](repeating: .zero, count: m)
        for i in 0 ..< m {
            let t = outline[(i + 1) % m] - outline[(i - 1 + m) % m]
            normals[i] = Vec2(t.y, -t.x).normalized
        }
        let width = spread * radius
        var shift = [Vec2](repeating: .zero, count: m)
        var mask = [Double](repeating: 0, count: m)
        for (side, raw) in amounts {
            let amount = raw > 0 ? raw : dent * raw
            let want = Double.pi / 2 - (tilt + rootDrop) * Double.pi / 180 * side
            var root = 0
            var closest = Double.infinity
            for i in 0 ..< m {
                let q = outline[i] - centre
                var d = Darwin.atan2(q.y, q.x) - want
                d = Darwin.remainder(d, 2 * Double.pi)
                if abs(d) < closest { closest = abs(d); root = i }
            }
            let tiltRad = tilt * Double.pi / 180
            let way = Vec2(Darwin.sin(tiltRad) * side, Darwin.cos(tiltRad))
            for i in 0 ..< m {
                let s = Darwin.remainder(along[i] - along[root], total)
                let w = Darwin.exp(-0.5 * Darwin.pow(abs(s / width), profile))
                let wide = Darwin.exp(-0.5 * Darwin.pow(abs(s / (2.2 * width)), 4))
                mask[i] = max(mask[i], wide)
                guard w > 1e-6 else { continue }
                let dir = (normals[i] * normalShare + way * (1 - normalShare)).normalized
                shift[i] = shift[i] + dir * (reach * radius * amount * w)
            }
        }
        for i in 0 ..< m { outline[i] = outline[i] + shift[i] }
        // Round it: blunt tip, soft dip between it and his head. Only near the
        // fist, so the far side of his dome stays exactly as recorded.
        for _ in 0 ..< rounding {
            var next = outline
            for i in 0 ..< m where mask[i] > 1e-4 {
                let mid = (outline[(i - 1 + m) % m] + outline[(i + 1) % m]) * 0.5
                next[i] = outline[i] + (mid - outline[i]) * (0.5 * mask[i])
            }
            outline = next
        }
        return (0 ..< n).map { outline[$0 * fine] }
    }
}

/// How far a fist is out: a damped spring that overshoots about 20% and
/// wobbles back. A sudden upward jolt of his body (a landing) flings it
/// down a little, so it bobs.
struct FistSpring: Sendable {
    var amount = 0.0
    var speed = 0.0

    static let frequency = 3.6
    static let damping = 0.45
    /// Body acceleration, pt/s², below which a landing does not shake the fist.
    static let joltFloor = 4000.0
    /// How hard a landing shakes it.
    static let joltShare = 0.13

    mutating func step(goal: Double, dt: Double, damping: Double = FistSpring.damping, bodyLift: Double = 0) {
        let w = 2 * Double.pi * Self.frequency
        let parts = 8
        let h = max(dt, 0) / Double(parts)
        for _ in 0 ..< parts {
            var acc = w * w * (goal - amount) - 2 * damping * w * speed
            if goal > 0, amount > 0.1, bodyLift > Self.joltFloor {
                acc -= Self.joltShare * (bodyLift - Self.joltFloor) * amount
            }
            speed += acc * h
            amount += speed * h
        }
    }
}

/// When a fist is wanted, in beats. `side` +1 is his right.
struct FistCue: Equatable, Sendable {
    var beat: Double
    var side: Double
    var amount: Double
    var hold: Double
}

extension MuscleScore {
    /// How far each fist is wanted out at `beats` into the loop (wrapping).
    func fistGoal(atBeat beats: Double) -> (right: Double, left: Double) {
        var right = 0.0
        var left = 0.0
        for cue in fists {
            var local = (beats - cue.beat).truncatingRemainder(dividingBy: loopBeats)
            if local < 0 { local += loopBeats }
            guard local < cue.hold else { continue }
            if cue.side >= 0 { right = max(right, cue.amount) } else { left = max(left, cue.amount) }
        }
        return (right, left)
    }
}
