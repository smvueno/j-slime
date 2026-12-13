import Foundation

/// How his shape memory goal is pushed away from round: a mood or a lean, not
/// a hit. `squash` flattens and widens him; `lean` reads as a diagonal
/// stretch that, with his base on the floor, tips his top toward +x. Neither
/// one ever rotates him (see `apply`), and both keep his area exactly, so a
/// pose never makes him bigger or smaller. Lean is for a brief move: a
/// lopsided shape pressed on the floor torques him, so a lean held for
/// seconds rolls him rather than holding him tipped.
public struct Pose: Equatable, Sendable {
    /// Positive is flatter and wider.
    public var squash: Double
    /// Positive tips his top toward +x.
    public var lean: Double

    public static let squashRange: ClosedRange<Double> = -0.3 ... 0.5
    public static let leanRange: ClosedRange<Double> = -0.4 ... 0.4

    public static let neutral = Pose()

    public init(squash: Double = 0, lean: Double = 0) {
        self.squash = squash
        self.lean = lean
    }

    /// Both values pulled inside their safe range. Not-a-number becomes 0.
    public func clamped() -> Pose {
        Pose(
            squash: Self.fit(squash, Self.squashRange),
            lean: Self.fit(lean, Self.leanRange)
        )
    }

    /// Applied to a rest-shape point (relative to the centroid), before
    /// rotating into his current facing. The naive matrix for squash-then-shear,
    /// A = [[1/(1−squash), lean·(1−squash)], [0, 1−squash]], carries a small
    /// rotation (any shear does), and feeding that into his shape memory's own
    /// best-fit rotation would spin him over time. So this strips the rotation
    /// out first (the standard 2x2 polar split: A = R(θ)·S, θ = atan2(c−b,
    /// a+d) for A's entries a,b,c,d), and applies only the symmetric stretch
    /// `S`. `det S == det A == 1`, so the area stays exact either way. With no
    /// rotation left in it, `squash` reads as flatter-and-wider and `lean`
    /// reads as a diagonal stretch that, with his base on the floor, tips his
    /// top toward +x without ever turning him.
    func apply(_ p: Vec2) -> Vec2 {
        let s = stretch()
        return Vec2(s.s00 * p.x + s.s01 * p.y, s.s10 * p.x + s.s11 * p.y)
    }

    /// The symmetric stretch `S` that `apply` uses, computed once so a caller
    /// posing many points does not redo the trigonometry for each one.
    func stretch() -> (s00: Double, s01: Double, s10: Double, s11: Double) {
        let a = 1 / (1 - squash)
        let b = lean * (1 - squash)
        let d = 1 - squash
        // c (the matrix's lower-left entry) is always 0 for this shape.
        let theta = atan2(-b, a + d)
        let cosT = cos(theta)
        let sinT = sin(theta)
        // S = R(-theta) * A
        let s00 = cosT * a
        let s01 = cosT * b + sinT * d
        let s10 = -sinT * a
        let s11 = -sinT * b + cosT * d
        return (s00, s01, s10, s11)
    }

    /// 0 at neutral, 1 at (or past) the edge of either range.
    var amount: Double {
        min(1, abs(squash) / Self.squashRange.upperBound + abs(lean) / Self.leanRange.upperBound)
    }

    private static func fit(_ value: Double, _ range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return 0 }
        return Swift.min(Swift.max(value, range.lowerBound), range.upperBound)
    }
}
