import Foundation

/// The few feel numbers that are safe to change.
///
/// Every value is clamped into a range that was tested at both ends (see
/// `scripts/softbody-lab/`), so no setting can fold, crush, or explode him.
public struct SoftBodyParams: Sendable, Equatable {
    /// 0 is firm and round. 1 is soft and spreads out flat.
    public var softness: Double
    /// 0 is thick goo that settles at once. 1 jiggles longest.
    public var wobble: Double
    /// How much he holds onto the floor, walls, ceiling and Dock.
    public var grip: Double
    /// Gravity, in points per second squared.
    public var weight: Double
    /// Cartoon stretch toward where he flies. 0 is real physics.
    public var flightStretch: Double
    /// How much his body trails and stretches while you hold him.
    public var heldStretch: Double

    public static let softnessRange: ClosedRange<Double> = 0 ... 1
    public static let wobbleRange: ClosedRange<Double> = 0 ... 1
    public static let gripRange: ClosedRange<Double> = 0.2 ... 1.2
    public static let weightRange: ClosedRange<Double> = 1200 ... 3500
    public static let flightStretchRange: ClosedRange<Double> = 0 ... 0.6
    public static let heldStretchRange: ClosedRange<Double> = 0 ... 1

    /// Built-in feel, set by the owner on 2026-12-03.
    public init(
        softness: Double = 1,
        wobble: Double = 0.8,
        grip: Double = 0.9,
        weight: Double = 2500,
        flightStretch: Double = 0,
        heldStretch: Double = 1
    ) {
        self.softness = softness
        self.wobble = wobble
        self.grip = grip
        self.weight = weight
        self.flightStretch = flightStretch
        self.heldStretch = heldStretch
    }

    public var gravity: Vec2 { Vec2(0, -weight) }

    /// Every value inside its safe range. Not-a-number falls back to the default.
    public func clamped() -> SoftBodyParams {
        let d = SoftBodyParams()
        return SoftBodyParams(
            softness: Self.fit(softness, Self.softnessRange, d.softness),
            wobble: Self.fit(wobble, Self.wobbleRange, d.wobble),
            grip: Self.fit(grip, Self.gripRange, d.grip),
            weight: Self.fit(weight, Self.weightRange, d.weight),
            flightStretch: Self.fit(flightStretch, Self.flightStretchRange, d.flightStretch),
            heldStretch: Self.fit(heldStretch, Self.heldStretchRange, d.heldStretch)
        )
    }

    static func fit(_ value: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return Swift.min(Swift.max(value, range.lowerBound), range.upperBound)
    }
}

/// The inner numbers the solver uses, worked out from the safe settings.
/// Values marked "per substep" are tuned at a 1/1200 s substep and rescaled
/// for any other substep length, so the feel does not depend on step size.
struct SlimeMaterial {
    var skin: Double            // skin springs, per substep
    var tension: Double         // surface tension, per substep
    var memory: Double          // pull back to his round shape, per substep
    var viscosity: Double       // 1/s, wobble decay relative to his own motion
    var friction: Double        // sliding slowed while pressed
    var stick: Double           // static grip while pressed
    var gravity: Vec2
    var flightStretch: Double
    var grabSpread: Double      // x radius

    static let pressure = 1.0           // 1 keeps the area exactly, like water
    static let smooth = 0.3             // ripple smoothing, per substep
    static let foldLimit = 135.0        // sharpest outline bend, degrees
    static let foldEase = 0.35
    static let airDrag = 0.15           // 1/s, whole-body drag
    static let contactGap = 0.6         // snug to a surface, still clear of going through it
    static let grabDepth = 0.35         // hold point inside the body, x radius
    static let grabStrength = 0.12      // per substep
    static let holdClearance = 0.75     // closest the hold point gets to a surface, x radius
    static let flightPull = 0.004       // per substep
    static let poseStrength = 1.2e-3    // per substep, how hard a pose pulls his shape memory
    static let flightMinSpeed = 250.0
    static let flightFullSpeed = 2750.0
    static let stretchLimit = 1.2       // outline length (x rest) he stretches freely
    static let stretchResist = 1.62     // how hard he pulls back past that
    static let maxThrowSpeed = 4000.0
    static let maxHandSpeed = 4000.0
    /// How fast a surface may shove him off. A Dock that grows into his side
    /// sends him on a short flight, not across the screen.
    static let maxPushOffSpeed = 1200.0
    static let referenceSubstep = 1.0 / 1200.0
    private static let foldLimitsDeg: [(span: Int, limit: Double)] = [
        (1, foldLimit),
        (2, foldLimit - 15),
        (3, foldLimit - 30),
    ]
    /// Precomputed cosines for `solveNoFolds` (acos is decreasing: angle < L ⟺ cos > cos(L)).
    static let foldCosineThresholds: [(span: Int, cosLimit: Double, cosPoke: Double)] = {
        let rad = { (deg: Double) in cos(deg * Double.pi / 180) }
        return foldLimitsDeg.map { span, limit in
            (span, rad(limit), rad(limit + 15))
        }
    }()

    init(_ p: SoftBodyParams) {
        let s = p.softness
        skin = Self.logLerp(5e-3, 1.5e-3, s)
        tension = Self.logLerp(4e-3, 6e-4, s)
        memory = Self.logLerp(4e-4, 2e-5, s)
        viscosity = Self.logLerp(140, 40, p.wobble)
        friction = p.grip
        stick = p.grip * 1.125
        gravity = p.gravity
        flightStretch = p.flightStretch
        grabSpread = 1.4 - 0.4 * p.heldStretch
    }

    /// A per-substep factor tuned at 1/1200 s, rescaled to substep `h`.
    static func rate(_ k: Double, _ h: Double) -> Double {
        let clamped = Swift.min(Swift.max(k, 0), 0.999)
        return 1 - pow(1 - clamped, h / referenceSubstep)
    }

    static func logLerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        exp(log(a) + (log(b) - log(a)) * t)
    }
}

/// A surface he just made contact with, read out of the latest `step`. `nil`
/// again next step unless a new point presses into a surface it wasn't
/// touching before. `speed` is how fast he was moving into it at the start
/// of the step, so a mind can judge how hard the hit was.
public struct Impact: Equatable, Sendable {
    public var speed: Double
    public var kind: SurfaceKind
    public var normal: Vec2

    public init(speed: Double, kind: SurfaceKind, normal: Vec2) {
        self.speed = speed
        self.kind = kind
        self.normal = normal
    }
}

/// How hard each part of the body works. The app uses the defaults.
/// The CPU study turns one part down at a time.
struct SolverRecipe: Equatable, Sendable {
    var skin = 1.0
    var memory = 1.0
    var pressure = 1.0
    /// Fold smooths that always run. The app uses 3.
    var coreFolds = 3
    /// Extra fold passes while he is against a surface. The app uses up to 6.
    var slideFolds = 6
}

/// One slime: a ring of skin points with water-balloon pressure, surface
/// tension, ripple smoothing and a soft memory of his round shape. Every skin
/// point meets the world on its own, so corners, angles, slides and the Dock
/// lip all come from the same rules.
public final class SoftBody {
    public static let pointCount = 48
    static let substeps = 10
    public static let contactGap = SlimeMaterial.contactGap

    public let radius: Double
    public let restArea: Double
    public internal(set) var positions: [Vec2]
    public internal(set) var velocities: [Vec2]
    public var params: SoftBodyParams {
        didSet { params = params.clamped() }
    }
    /// A mood or push away from round, pulling his shape memory goal. Set by
    /// a mind, eased in by `SlimeMaterial.poseStrength`.
    public var pose: Pose = .neutral {
        didSet { pose = pose.clamped() }
    }
    var recipe = SolverRecipe()
    /// The surface he just made fresh contact with, if any. Reset to `nil`
    /// at the start of every `step`.
    public private(set) var lastImpact: Impact?

    private let rest: [Vec2]
    private let restEdge: [Double]
    private let restPerimeter: Double
    /// Each rest point's own bend: half its neighbours' sum minus itself.
    private let restBend: [Vec2]
    private var contactKinds: [SurfaceKind?]
    /// Skin points against a surface in the latest collision pass.
    private var pressed: [Bool]
    /// Which way is out of the surface for each pressed skin point.
    private var pressedNormal: [Vec2]
    private var touched = false
    private var airSteps = 0
    /// Substeps left to keep a sudden surface overlap from launching him.
    private var pushOffLeft = 0
    private var hold: Hold?
    private var lastGoodCentroid: Vec2

    private var skinCorrection: [Vec2]
    private var smoothFirst: [Vec2]
    private var foldSnapshot: [Vec2]
    private var tensionSnapshot: [Vec2]
    private var pressureShare: [Double]
    private var pressureShareBlur: [Double]
    private var pressureGradient: [Vec2]

    private struct Hold {
        var local: Vec2
        var weights: [Double]
        var cursorOffset: Vec2
        var target: Vec2
        var hand: Vec2
        var from: Vec2
        var to: Vec2
        var elapsed: Double
        var duration: Double
        var pending: Bool
    }

    public init(center: Vec2, radius: Double, count: Int = SoftBody.pointCount, params: SoftBodyParams = .init()) {
        let n = max(count, 16)
        self.radius = radius
        self.params = params.clamped()
        var ring: [Vec2] = []
        ring.reserveCapacity(n)
        for i in 0 ..< n {
            let a = 2 * Double.pi * Double(i) / Double(n)
            ring.append(Vec2(cos(a) * radius, sin(a) * radius))
        }
        rest = ring
        var edges: [Double] = []
        var bends: [Vec2] = []
        for i in 0 ..< n {
            let prev = ring[(i - 1 + n) % n]
            let next = ring[(i + 1) % n]
            edges.append((next - ring[i]).length)
            bends.append((prev + next) * 0.5 - ring[i])
        }
        restEdge = edges
        restPerimeter = edges.reduce(0, +)
        restBend = bends
        restArea = Self.polygonArea(ring)
        positions = ring.map { $0 + center }
        velocities = Array(repeating: .zero, count: n)
        contactKinds = Array(repeating: nil, count: n)
        pressed = Array(repeating: false, count: n)
        pressedNormal = Array(repeating: Vec2(0, 1), count: n)
        lastGoodCentroid = center
        skinCorrection = Array(repeating: .zero, count: n)
        smoothFirst = Array(repeating: .zero, count: n)
        foldSnapshot = Array(repeating: .zero, count: n)
        tensionSnapshot = Array(repeating: .zero, count: n)
        pressureShare = Array(repeating: 1, count: n)
        pressureShareBlur = Array(repeating: 1, count: n)
        pressureGradient = Array(repeating: .zero, count: n)
    }

    // MARK: - Read-outs

    public var centroid: Vec2 {
        guard !positions.isEmpty else { return .zero }
        var sum = Vec2.zero
        for p in positions { sum = sum + p }
        return sum / Double(positions.count)
    }

    public var bounds: Box {
        guard let first = positions.first else { return Box(0, 0, 0, 0) }
        var box = Box(first.x, first.y, first.x, first.y)
        for p in positions {
            box.minX = min(box.minX, p.x)
            box.minY = min(box.minY, p.y)
            box.maxX = max(box.maxX, p.x)
            box.maxY = max(box.maxY, p.y)
        }
        return box
    }

    public var area: Double { Self.polygonArea(positions) }

    /// His mean velocity: how fast and which way he is moving as a whole,
    /// ignoring how his skin wobbles relative to that.
    public var velocity: Vec2 { meanVelocity() }

    /// True when any skin point pressed against a surface during the last step.
    public var isTouching: Bool { touched }

    public var isGrabbed: Bool { hold != nil }

    var grabbedParticleIndices: [Int] {
        guard let hold else { return [] }
        return hold.weights.indices.filter { hold.weights[$0] >= 0.6 }
    }

    /// Skin points that touched this kind of surface during the last step.
    public func contactCount(kind: SurfaceKind) -> Int {
        contactKinds.reduce(0) { $0 + ($1 == kind ? 1 : 0) }
    }

    // MARK: - Moving him from outside

    public func setVelocity(_ v: Vec2) {
        for i in velocities.indices { velocities[i] = v }
    }

    /// Replaces the skin with a clip frame. Contact from the last real step
    /// is left as it was, so the first physics step still knows what he was
    /// already touching.
    func adopt(positions replacement: [Vec2], velocities replacementVelocities: [Vec2]) {
        guard replacement.count == positions.count,
              replacementVelocities.count == velocities.count
        else { return }
        positions = replacement
        velocities = replacementVelocities
        lastGoodCentroid = centroid
    }

    public func translate(by d: Vec2) {
        for i in positions.indices { positions[i] = positions[i] + d }
    }

    /// Adds `dv` to every point's velocity: a hop, a shove, a whole-body push.
    public func push(_ dv: Vec2) {
        for i in velocities.indices { velocities[i] = velocities[i] + dv }
    }

    /// A small, local flinch: nudges the skin points near `index` (wrapping,
    /// `index − 3 … index + 3`) outward from the centroid, strongest at
    /// `index` and fading over its six neighbours.
    public func nudge(index: Int, speed: Double) {
        let n = positions.count
        guard n > 0 else { return }
        let c = centroid
        for k in -3 ... 3 {
            let i = ((index + k) % n + n) % n
            let outward = (positions[i] - c).normalized
            let amount = speed * exp(-pow(Double(k) / 2, 2))
            velocities[i] = velocities[i] + outward * amount
        }
    }

    /// Lets him sit still for a while without being shown, so he starts settled.
    public func settle(seconds: Double, world: WorldGeometry) {
        let dt = 1.0 / 120.0
        for _ in 0 ..< Int((seconds / dt).rounded()) {
            step(dt: dt, world: world)
        }
    }

    // MARK: - Hand

    /// True when `p` is on his body or within 0.3 x radius of his outline.
    /// The hand holds a point inside him, so the click itself never jumps.
    public func grab(at p: Vec2) -> Bool {
        guard hitsBody(p) else { return false }
        let material = SlimeMaterial(params)
        let local = Vec2(0, SlimeMaterial.grabDepth * radius)
        let spread = material.grabSpread * radius
        let weights = rest.map { point -> Double in
            let ratio = (point - local).length / spread
            return exp(-ratio * ratio)
        }
        let anchor = centroid + rotate(local, bestRotation())
        hold = Hold(
            local: local,
            weights: weights,
            cursorOffset: anchor - p,
            target: anchor,
            hand: anchor,
            from: anchor,
            to: anchor,
            elapsed: 0,
            duration: 0,
            pending: false
        )
        return true
    }

    public func drag(to target: Vec2) {
        guard var state = hold else { return }
        state.target = target + state.cursorOffset
        state.pending = true
        hold = state
    }

    /// Spreads this frame's hand move over the frame, so a fast drag is smooth
    /// and a throw keeps the speed you actually moved.
    func flushDrag(frameDt: Double) {
        guard var state = hold, frameDt > 0, frameDt.isFinite else { return }
        state.from = state.hand
        state.to = state.target
        state.elapsed = 0
        state.duration = frameDt
        state.pending = false
        hold = state
    }

    public func release() {
        hold = nil
        // Keep the throw, but never faster than he can safely fly.
        let mean = meanVelocity()
        let speed = mean.length
        if speed > SlimeMaterial.maxThrowSpeed {
            let excess = mean - mean * (SlimeMaterial.maxThrowSpeed / speed)
            for i in velocities.indices { velocities[i] = velocities[i] - excess }
        }
    }

    // MARK: - Step

    public func step(dt: Double, world: WorldGeometry, substeps: Int = 10) {
        guard dt > 0, dt.isFinite, !positions.isEmpty else { return }
        let passes = max(1, substeps)
        let n = positions.count
        let h = dt / Double(passes)
        let m = SlimeMaterial(params)
        let skin = SlimeMaterial.rate(m.skin, h)
        let tension = SlimeMaterial.rate(m.tension, h)
        let smooth = SlimeMaterial.rate(SlimeMaterial.smooth, h)
        let memory = SlimeMaterial.rate(m.memory, h)
        let poseK = SlimeMaterial.rate(SlimeMaterial.poseStrength, h)
        let grabK = SlimeMaterial.rate(SlimeMaterial.grabStrength, h)
        let flightK = SlimeMaterial.rate(SlimeMaterial.flightPull, h)
        let settleRate = exp(-m.viscosity * h)
        let dragRate = exp(-SlimeMaterial.airDrag * h)

        lastImpact = nil
        let meanAtStart = meanVelocity()
        let pressedAtStart = pressed

        airSteps = touched ? 0 : airSteps + 1
        touched = false
        for i in 0 ..< n { contactKinds[i] = nil }

        if var state = hold, state.pending {
            state.from = state.hand
            state.to = state.target
            state.elapsed = 0
            state.duration = dt
            state.pending = false
            hold = state
        }

        var previous = positions
        for _ in 0 ..< passes {
            // Forces: gravity, then wobble decay relative to his own motion.
            let mean = meanVelocity() + m.gravity * h
            velocities.withUnsafeMutableBufferPointer { vel in
                for i in 0 ..< n {
                    let v = vel[i] + m.gravity * h
                    vel[i] = (mean + (v - mean) * settleRate) * dragRate
                }
            }
            previous = positions
            positions.withUnsafeMutableBufferPointer { pos in
                velocities.withUnsafeBufferPointer { vel in
                    for i in 0 ..< n { pos[i] = pos[i] + vel[i] * h }
                }
            }

            if var state = hold {
                state.elapsed += h
                let t = state.duration > 0 ? min(state.elapsed / state.duration, 1) : 1
                let wanted = state.from + (state.to - state.from) * t
                // The hand can't move faster than a real fling, so a jumpy
                // mouse can't slam him into a wall.
                var move = wanted - state.hand
                let limit = SlimeMaterial.maxHandSpeed * h
                let length = move.length
                if length > limit { move = move * (limit / length) }
                state.hand = state.hand + move
                hold = state
                solveHold(state, strength: grabK, world: world)
            }

            solveSkin(skin * recipe.skin)
            solveTension(tension)
            solveSmooth(smooth)
            solveMemory(memory * recipe.memory, poseStrength: poseK)
            solveFlightStretch(m.flightStretch, pull: flightK)
            solvePressure(scale: recipe.pressure)
            if recipe.coreFolds >= 1 { solveNoFolds() }
            if recipe.coreFolds >= 2 {
                solveSmooth(smooth)
                solveNoFolds()
            }
            var deepOverlap = collide(world, previous: &previous, material: m, meanAtStart: meanAtStart, pressedAtStart: pressedAtStart, h: h)
            if recipe.coreFolds >= 3 {
                solveNoFolds()   // a point pinched against a surface can't make a kink
            }
            deepOverlap = collide(world, previous: &previous, material: m, meanAtStart: meanAtStart, pressedAtStart: pressedAtStart, h: h) || deepOverlap
            // Last word on shape: smooth any bend that is left. Skin touching a
            // surface may only slide along it, so this can't push him into a wall.
            let slideTries = max(0, recipe.slideFolds)
            for _ in 0 ..< slideTries {
                if !solveNoFolds(slideOnly: true, ease: 0.6) { break }
            }

            velocities.withUnsafeMutableBufferPointer { vel in
                positions.withUnsafeBufferPointer { pos in
                    previous.withUnsafeBufferPointer { prev in
                        for i in 0 ..< n { vel[i] = (pos[i] - prev[i]) / h }
                    }
                }
            }
            // Points popped out of a surface that appeared inside him (the Dock
            // widening into his side) yank the rest of the body along. Keep
            // that whole-body shove small for a short moment afterwards.
            if deepOverlap { pushOffLeft = 30 }
            if pushOffLeft > 0 {
                pushOffLeft -= 1
                let mean = meanVelocity()
                let speed = mean.length
                if speed > SlimeMaterial.maxPushOffSpeed {
                    let excess = mean - mean * (SlimeMaterial.maxPushOffSpeed / speed)
                    velocities.withUnsafeMutableBufferPointer { vel in
                        for i in 0 ..< n { vel[i] = vel[i] - excess }
                    }
                }
            }
        }
        guardAgainstBadNumbers()
    }

    // MARK: - Solver pieces

    /// The hand moves a point inside him. Nearby skin goes along with it and far
    /// skin lags, so he stretches as one piece. The hold point never goes into a
    /// wall, so the hand and the wall can't fight.
    private func solveHold(_ state: Hold, strength: Double, world: WorldGeometry) {
        var hand = state.hand
        let clear = SlimeMaterial.holdClearance * radius
        for _ in 0 ..< 3 {
            let probe = world.slimeDistance(hand)
            if probe.distance >= clear { break }
            hand = hand + probe.normal * (clear - probe.distance)
        }
        let anchor = centroid + rotate(state.local, bestRotation())
        let error = hand - anchor
        positions.withUnsafeMutableBufferPointer { pos in
            state.weights.withUnsafeBufferPointer { weights in
                for i in pos.indices {
                    pos[i] = pos[i] + error * (weights[i] * strength)
                }
            }
        }
    }

    /// Skin springs between neighbours: a soft, stretchy balloon skin.
    private func solveSkin(_ k: Double) {
        guard k > 0 else { return }
        let n = positions.count
        positions.withUnsafeMutableBufferPointer { pos in
            skinCorrection.withUnsafeMutableBufferPointer { correction in
                restEdge.withUnsafeBufferPointer { restEdge in
                    for i in 0 ..< n {
                        let d = pos[(i + 1) % n] - pos[i]
                        let length = d.length
                        let stretch = length - restEdge[i]
                        correction[i] = d / max(length, 1e-9) * (stretch * 0.5 * k)
                    }
                }
                for i in 0 ..< n {
                    pos[i] = pos[i] + correction[i] - correction[(i - 1 + n) % n]
                }
            }
        }
    }

    /// Surface tension: each point eases toward the middle of its neighbours.
    /// A circle's own bend is free, so only extra bending is smoothed out.
    private func solveTension(_ k: Double) {
        let n = positions.count
        let r = bestRotation()
        positions.withUnsafeMutableBufferPointer { pos in
            tensionSnapshot.withUnsafeMutableBufferPointer { snap in
                restBend.withUnsafeBufferPointer { restBend in
                    for i in 0 ..< n { snap[i] = pos[i] }
                    for i in 0 ..< n {
                        let mid = (snap[(i - 1 + n) % n] + snap[(i + 1) % n]) * 0.5
                        let free = rotate(restBend[i], r)
                        pos[i] = pos[i] + (mid - snap[i] - free) * k
                    }
                }
            }
        }
    }

    /// Removes small ripples only. Big squash and stretch are free, bumps and
    /// kinks are not. This keeps him one smooth piece.
    private func solveSmooth(_ k: Double) {
        let n = positions.count
        positions.withUnsafeMutableBufferPointer { pos in
            smoothFirst.withUnsafeMutableBufferPointer { first in
                for i in 0 ..< n {
                    first[i] = (pos[(i - 1 + n) % n] + pos[(i + 1) % n]) * 0.5 - pos[i]
                }
                for i in 0 ..< n {
                    let second = (first[(i - 1 + n) % n] + first[(i + 1) % n]) * 0.5 - first[i]
                    pos[i] = pos[i] - second * k
                }
            }
        }
    }

    /// A soft pull back to his round shape, posed by `pose`. The further he
    /// is stretched past his limit, the harder he pulls back; the further
    /// his pose is from neutral, the harder it pulls too.
    private func solveMemory(_ k: Double, poseStrength: Double) {
        let n = positions.count
        let c = centroid
        let r = bestRotation()
        var perimeter = 0.0
        for i in 0 ..< n { perimeter += (positions[(i + 1) % n] - positions[i]).length }
        let over = max(0, perimeter / restPerimeter - SlimeMaterial.stretchLimit)
        let pull = min(k + SlimeMaterial.stretchResist * over * over + poseStrength * pose.amount, 0.2)
        // The pose is fixed for this call, so its stretch is worked out once.
        let s = pose.stretch()
        positions.withUnsafeMutableBufferPointer { pos in
            rest.withUnsafeBufferPointer { rest in
                for i in 0 ..< n {
                    let p = rest[i]
                    let posed = Vec2(s.s00 * p.x + s.s01 * p.y, s.s10 * p.x + s.s11 * p.y)
                    let goal = c + rotate(posed, r)
                    pos[i] = pos[i] + (goal - pos[i]) * pull
                }
            }
        }
    }

    /// Cartoon touch, not real physics: flying free and fast, he eases into a
    /// longer shape along his flight. His area stays the same.
    private func solveFlightStretch(_ amount: Double, pull: Double) {
        guard amount > 0, hold == nil, airSteps >= 6 else { return }
        let v = meanVelocity()
        let speed = v.length
        guard speed > SlimeMaterial.flightMinSpeed else { return }
        let along = v / speed
        let across = along.perp
        let t = min((speed - SlimeMaterial.flightMinSpeed)
            / (SlimeMaterial.flightFullSpeed - SlimeMaterial.flightMinSpeed), 1)
        let stretch = 1 + amount * t
        let c = centroid
        let r = bestRotation()
        positions.withUnsafeMutableBufferPointer { pos in
            rest.withUnsafeBufferPointer { rest in
                for i in pos.indices {
                    let offset = rotate(rest[i], r)
                    let shaped = along * (offset.dot(along) * stretch) + across * (offset.dot(across) / stretch)
                    let goal = c + shaped
                    pos[i] = pos[i] + (goal - pos[i]) * pull
                }
            }
        }
    }

    /// Water-balloon pressure: the area inside stays the same. When he is
    /// squeezed, walls push back, so the water bulges out where his skin is free.
    private func solvePressure(scale pressureScale: Double = 1) {
        guard pressureScale > 0 else { return }
        let n = positions.count
        let error = Self.polygonArea(positions) - restArea
        let freeCount = pressed.reduce(0) { $0 + ($1 ? 0 : 1) }
        if error < 0 && freeCount >= 4 {
            // Fade in over a few points, so the edge of a contact can't kink.
            for i in 0 ..< n { pressureShare[i] = pressed[i] ? 0 : 1 }
            for _ in 0 ..< 3 {
                for i in 0 ..< n {
                    pressureShareBlur[i] = 0.25 * pressureShare[(i - 1 + n) % n]
                        + 0.5 * pressureShare[i]
                        + 0.25 * pressureShare[(i + 1 + n) % n]
                }
                for i in 0 ..< n { pressureShare[i] = pressureShareBlur[i] }
            }
        } else {
            for i in 0 ..< n { pressureShare[i] = 1 }
        }
        var denominator = 0.0
        positions.withUnsafeBufferPointer { pos in
            pressureShare.withUnsafeBufferPointer { share in
                pressureGradient.withUnsafeMutableBufferPointer { gradient in
                    for i in 0 ..< n {
                        let next = pos[(i + 1) % n]
                        let prev = pos[(i - 1 + n) % n]
                        let g = Vec2(next.y - prev.y, prev.x - next.x) * (0.5 * share[i])
                        gradient[i] = g
                        denominator += g.dot(g)
                    }
                }
            }
        }
        guard denominator > 1e-9 else { return }
        let scale = -error / denominator * SlimeMaterial.pressure * pressureScale
        positions.withUnsafeMutableBufferPointer { pos in
            pressureGradient.withUnsafeBufferPointer { gradient in
                for i in 0 ..< n { pos[i] = pos[i] + gradient[i] * scale }
            }
        }
    }

    /// No corners at any size. The outline is checked over 1, 2 and 3 point
    /// spans, and a bend sharper than the limit eases toward its neighbours.
    @discardableResult
    private func solveNoFolds(slideOnly: Bool = false, ease: Double = SlimeMaterial.foldEase) -> Bool {
        let n = positions.count
        var moved = false
        positions.withUnsafeMutableBufferPointer { pos in
            foldSnapshot.withUnsafeMutableBufferPointer { snap in
                pressed.withUnsafeBufferPointer { pressed in
                    pressedNormal.withUnsafeBufferPointer { pressedNormal in
                        for check in SlimeMaterial.foldCosineThresholds {
                            let span = check.span
                            for i in 0 ..< n { snap[i] = pos[i] }
                            for i in 0 ..< n {
                                let prev = snap[(i - span + n) % n]
                                let next = snap[(i + span) % n]
                                let a = prev - snap[i]
                                let b = next - snap[i]
                                let la = a.length
                                let lb = b.length
                                guard la > 1e-9, lb > 1e-9 else { continue }
                                let cosine = min(max(a.dot(b) / (la * lb), -1), 1)
                                let pokesIn = a.cross(b) > 0
                                if cosine > check.cosLimit || (pokesIn && cosine > check.cosPoke) {
                                    let mid = (prev + next) * 0.5
                                    var move = (mid - pos[i]) * ease
                                    moved = true
                                    if slideOnly && pressed[i] {
                                        // Stay on the surface. Sliding along it is fine. Lifting
                                        // off would leave a gap under him and in the corners.
                                        let along = move.dot(pressedNormal[i])
                                        move = move - pressedNormal[i] * along
                                    }
                                    pos[i] = pos[i] + move
                                }
                            }
                        }
                    }
                }
            }
        }
        return moved
    }

    /// Every skin point meets the world on its own. This substep's motion is
    /// split into "into the surface" (stopped) and "along it" (slowed by grip).
    /// A point that wasn't pressed at the start of the whole step but presses
    /// now is a fresh impact; the hardest one this step becomes `lastImpact`.
    @discardableResult
    private func collide(
        _ world: WorldGeometry, previous: inout [Vec2], material m: SlimeMaterial,
        meanAtStart: Vec2, pressedAtStart: [Bool], h: Double
    ) -> Bool {
        let gap = SlimeMaterial.contactGap
        var deep = false
        positions.withUnsafeMutableBufferPointer { positions in
            previous.withUnsafeMutableBufferPointer { previous in
                for i in positions.indices {
                    let wasPressed = pressedAtStart[i]
                    pressed[i] = false
                    guard world.slimeClearance(positions[i]) < gap else { continue }
                    let probe = world.slimeDistance(positions[i])
                    guard probe.distance < gap else { continue }
                    pressed[i] = true
                    pressedNormal[i] = probe.normal
                    touched = true
                    contactKinds[i] = probe.kind
                    if !wasPressed {
                        let speed = max(0, -meanAtStart.dot(probe.normal))
                        if speed > (lastImpact?.speed ?? -1) {
                            lastImpact = Impact(speed: speed, kind: probe.kind, normal: probe.normal)
                        }
                    }
                    let depth = gap - probe.distance
                    var p = positions[i] + probe.normal * depth
                    let move = p - previous[i]
                    let into = probe.normal * move.dot(probe.normal)
                    let along = move - into
                    let slide = along.length
                    if slide < m.stick * depth {
                        p = p - along
                    } else {
                        p = p - along * min(m.friction * depth / max(slide, 1e-9), 1)
                    }
                    let before = positions[i]
                    positions[i] = p
                    // A surface he was already touching only cancels the speed into it.
                    // A surface that appears inside him (the Dock widening into his
                    // side) would otherwise turn that whole jump into flight speed.
                    let maxOut = SlimeMaterial.maxPushOffSpeed * h
                    let popped = (p - before).length
                    if popped > 4 {
                        deep = true
                        previous[i] = p - probe.normal * maxOut
                    } else {
                        let outward = (p - previous[i]).dot(probe.normal)
                        if outward > maxOut {
                            previous[i] = previous[i] + probe.normal * (outward - maxOut)
                        }
                    }
                }
            }
        }
        return deep
    }

    // MARK: - Helpers

    private func hitsBody(_ p: Vec2) -> Bool {
        if Self.polygonContains(p, positions) { return true }
        let reach = 0.3 * radius
        let n = positions.count
        for i in 0 ..< n {
            let a = positions[i]
            let b = positions[(i + 1) % n]
            let ab = b - a
            let t = min(max((p - a).dot(ab) / max(ab.dot(ab), 1e-12), 0), 1)
            if (a + ab * t - p).length <= reach { return true }
        }
        return false
    }

    private func meanVelocity() -> Vec2 {
        guard !velocities.isEmpty else { return .zero }
        var sum = Vec2.zero
        for v in velocities { sum = sum + v }
        return sum / Double(velocities.count)
    }

    /// Best-fit rotation of his rest ring onto the current skin, as (cos, sin).
    private func bestRotation() -> (Double, Double) {
        let c = centroid
        var a00 = 0.0, a01 = 0.0, a10 = 0.0, a11 = 0.0
        for i in positions.indices {
            let d = positions[i] - c
            a00 += d.x * rest[i].x
            a01 += d.x * rest[i].y
            a10 += d.y * rest[i].x
            a11 += d.y * rest[i].y
        }
        let angle = atan2(a10 - a01, a00 + a11)
        return (cos(angle), sin(angle))
    }

    private func rotate(_ v: Vec2, _ r: (Double, Double)) -> Vec2 {
        Vec2(v.x * r.0 - v.y * r.1, v.x * r.1 + v.y * r.0)
    }

    /// A broken number would freeze or blank him. Rebuild him round instead.
    private func guardAgainstBadNumbers() {
        let fine = positions.allSatisfy { $0.x.isFinite && $0.y.isFinite }
            && velocities.allSatisfy { $0.x.isFinite && $0.y.isFinite }
        if fine {
            lastGoodCentroid = centroid
            return
        }
        for i in positions.indices {
            positions[i] = rest[i] + lastGoodCentroid
            velocities[i] = .zero
        }
        hold = nil
    }

    static func polygonArea(_ pts: [Vec2]) -> Double {
        let n = pts.count
        guard n >= 3 else { return 0 }
        var sum = 0.0
        for i in 0 ..< n {
            let a = pts[i]
            let b = pts[(i + 1) % n]
            sum += a.x * b.y - b.x * a.y
        }
        return 0.5 * sum
    }

    static func polygonContains(_ p: Vec2, _ poly: [Vec2]) -> Bool {
        guard poly.count >= 3 else { return false }
        var inside = false
        var j = poly.count - 1
        for i in 0 ..< poly.count {
            let a = poly[i]
            let b = poly[j]
            if (a.y > p.y) != (b.y > p.y),
               p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x {
                inside.toggle()
            }
            j = i
        }
        return inside
    }
}
