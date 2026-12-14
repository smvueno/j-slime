import Foundation

/// One thing his body can do on a beat. A muscle never places a skin point.
/// It only works through the same three handles the mind uses: the pose his
/// shape memory reaches for, a whole-body push, and a local nudge.
enum Muscle: Equatable, Sendable {
    /// Flattens toward `depth` (pose squash, inside `Pose.squashRange`) for
    /// `hold` beats, then lets go, so pressure and shape memory spring him
    /// back up past round and settle. Same handle as the crouch before a hop.
    case press(depth: Double, hold: Double)
    /// Stretches him taller and narrower (negative squash) for `hold` beats,
    /// with one small upward push of `lift` radii per second. The lift
    /// unloads his belly, so the grip lets his spread base gather back in.
    case puff(amount: Double, hold: Double, lift: Double)
    /// One push off the seat, high enough to rise `height` radii, and
    /// `sideways` radii per second across. The crouch before it is a press
    /// cue of its own. Heights are written per strength by the score,
    /// because the flight time sets where he lands.
    case hop(height: Double, sideways: Double)
    /// Tips his top toward +x (`amount` > 0) for `hold` beats, with one side
    /// push of `sway` radii per second the same way. A lean held for long
    /// rolls him, so a score keeps it under a beat and swings it back.
    case lean(amount: Double, hold: Double, sway: Double)
    /// A quick outward kick of one side of his skin: `side` +1 is his right
    /// (skin point 0), -1 his left (point 24). `speed` is in radii per second.
    case shimmy(side: Double, speed: Double)
    /// His top dips and comes back: an inward kick of the skin at the top
    /// (point 12), `speed` radii per second, with a short shallow press.
    case nod(speed: Double)
}

/// One muscle at one moment of a loop. `beat` 0 is the kick.
struct MuscleCue: Equatable, Sendable {
    var beat: Double
    var muscle: Muscle
    /// 1 is the move as written. Soft and strong takes scale this.
    var strength: Double = 1
}

/// A looping move, written in beats.
struct MuscleScore: Equatable, Sendable {
    var name: String
    /// How many beats before the loop repeats.
    var loopBeats: Double
    var cues: [MuscleCue]
    /// Fists drawn onto the recorded outline (see `FistKnob`), not muscles.
    var fists: [FistCue] = []
    /// How the springs pull a fist back in when none is wanted. Nil keeps
    /// the usual wobble. A clean hand change asks for a firmer pull.
    var fistRetractDamping: Double? = nil

    /// Loops every beat. Presses before the kick and lets go on it, so his
    /// flattest moment is the kick and he springs up after it.
    ///
    /// The press lasts about the same time at every tempo (0.14 s): the pose
    /// pulls his shape slowly, so a press of a fixed share of the beat is
    /// a dent at a fast tempo and a long flat hold at a slow one.
    ///
    /// Right after the kick a short puff stretches him up past round. That is
    /// the spring of the bounce, and it lifts his weight off the grip, so his
    /// spread belly gathers back in and he sits as tall as his idle sit
    /// between kicks. At a slow tempo there is room for a small second
    /// bounce on the "and": a shallow press and puff that the body answers
    /// with its own jiggle, so he never stands still for half a beat.
    static func bounce(period: Double) -> MuscleScore {
        let p = max(period, 0.05)
        let hold = min(0.6, bouncePress / p)
        // The body bottoms out a moment after the press lets go, so the
        // press lets go a hair early and his flattest frame is the kick.
        let lead = bounceLead / p
        var cues = [
            MuscleCue(beat: 1 - hold - lead, muscle: .press(depth: bounceDepth, hold: hold)),
            MuscleCue(beat: 1 - lead, muscle: .puff(amount: bouncePuff, hold: bouncePuffHold / p, lift: 0)),
        ]
        if p >= 0.6 {
            let andHold = bounceAndPress / p
            cues.append(MuscleCue(beat: 0.5 - andHold, muscle: .press(depth: bounceAndDepth, hold: andHold)))
            cues.append(MuscleCue(beat: 0.5, muscle: .puff(amount: bounceAndPuff, hold: bounceAndPress / p, lift: 0)))
        }
        return MuscleScore(name: "bounce", loopBeats: 1, cues: cues)
    }

    /// Loops every two beats. He tips toward his right on the kick and
    /// toward his left on the next beat, with a side push each way and a
    /// small dip as each beat lands, so his weight rolls across his seat.
    static func sway(period: Double) -> MuscleScore {
        let p = max(period, 0.05)
        let dip = swayDipPress / p
        return MuscleScore(name: "sway", loopBeats: 2, cues: [
            MuscleCue(beat: 0, muscle: .lean(amount: swayLean, hold: swayHold, sway: swayPush)),
            MuscleCue(beat: 1, muscle: .lean(amount: -swayLean, hold: swayHold, sway: -swayPush)),
            MuscleCue(beat: 2 - dip, muscle: .press(depth: swayDip, hold: dip)),
            MuscleCue(beat: 1 - dip, muscle: .press(depth: swayDip, hold: dip)),
        ])
    }

    static let swayLean = 0.35
    static let swayHold = 0.8
    static let swayPush = 0.8
    static let swayDip = 0.2
    static let swayDipPress = 0.08

    /// Loops every two beats: a big hop that lands on the kick and a little
    /// one that lands on the next beat. Each starts from a quick crouch.
    /// Flight is real gravity, so the take-off is placed back from the
    /// landing by the flight time of that height.
    static func hop(period: Double, strength: Double) -> MuscleScore {
        let p = max(period, 0.05)
        let size = min(1.2, max(0, strength))
        let big = hopBig * (0.7 + 0.3 * size)
        let small = hopSmall * (0.7 + 0.3 * size)
        var cues: [MuscleCue] = []
        for (land, height) in [(2.0, big), (1.0, small)] {
            let flight = MuscleDriver.flight(height: height, radius: 1, gravity: 1) * flightScale
            let takeoff = land - flight / p
            let crouch = hopCrouchTime / p
            cues.append(MuscleCue(beat: takeoff - crouch, muscle: .press(depth: hopCrouch, hold: crouch)))
            cues.append(MuscleCue(beat: takeoff, muscle: .hop(height: height, sideways: 0)))
            // Round again in the air, not a flying pancake.
            cues.append(MuscleCue(beat: takeoff + 0.02 / p, muscle: .puff(amount: hopAirPuff, hold: 0.5 * flight / p, lift: 0)))
            // He lands into a squash and springs back up out of it.
            cues.append(MuscleCue(beat: land.truncatingRemainder(dividingBy: 2) + hopLandDelay / p,
                                  muscle: .puff(amount: hopLandPuff, hold: hopLandHold / p, lift: 0)))
        }
        return MuscleScore(name: "hop", loopBeats: 2, cues: cues)
    }

    /// Flight time of a hop `height` radii high, for a radius 26 slime at
    /// the built-in weight, in seconds per unit of `flight(radius: 1, gravity: 1)`.
    static let flightScale = (26.0 / 2500.0).squareRoot()
    static let hopBig = 1.2
    static let hopSmall = 0.55
    static let hopAirPuff = 0.2
    static let hopLandDelay = 0.04
    static let hopLandPuff = 0.25
    static let hopLandHold = 0.07
    static let hopCrouch = 0.28
    static let hopCrouchTime = 0.1

    /// Loops every beat. A quick shake: four times a beat his top tips to
    /// one side and back, each tip with a side push and his waist kicked
    /// the same way (that side's skin out, the other side's in), and a small
    /// dip on the kick. Four small fast tips against the sway's one slow big
    /// one, so it reads as a jiggle, not a lean.
    static func shimmy(period: Double) -> MuscleScore {
        let p = max(period, 0.05)
        let dip = shimmyDipPress / p
        let shakes = 4
        var cues = [MuscleCue(beat: 1 - dip, muscle: .press(depth: shimmyDip, hold: dip))]
        for k in 0 ..< shakes {
            let side: Double = k.isMultiple(of: 2) ? 1 : -1
            let at = Double(k) / Double(shakes)
            cues.append(MuscleCue(beat: at, muscle: .lean(amount: side * shimmyLean, hold: 1 / Double(shakes), sway: side * shimmyPush)))
            cues.append(MuscleCue(beat: at, muscle: .shimmy(side: side, speed: shimmySpeed)))
            cues.append(MuscleCue(beat: at, muscle: .shimmy(side: -side, speed: -shimmySpeed)))
        }
        return MuscleScore(name: "shimmy", loopBeats: 1, cues: cues)
    }

    static let shimmyLean = 0.3
    static let shimmyPush = 0.5
    static let shimmySpeed = 3.0
    static let shimmyDip = 0.12
    static let shimmyDipPress = 0.06

    /// An accent over two beats: a long deep crouch, one big hop that lands
    /// on the kick, and a stretch up tall while he is in the air.
    static func pop(period: Double, strength: Double) -> MuscleScore {
        let p = max(period, 0.05)
        let size = min(1.2, max(0, strength))
        let height = popHeight * (0.6 + 0.4 * size)
        let flight = MuscleDriver.flight(height: height, radius: 1, gravity: 1) * flightScale
        let takeoff = 2 - flight / p
        return MuscleScore(name: "pop", loopBeats: 2, cues: [
            MuscleCue(beat: takeoff - popCrouch, muscle: .press(depth: popDepth, hold: popCrouch)),
            MuscleCue(beat: takeoff, muscle: .hop(height: height, sideways: 0)),
            MuscleCue(beat: takeoff + 0.02 / p, muscle: .puff(amount: popPuff, hold: 0.5 * flight / p, lift: 0)),
            // He lands into a deep squash and springs back up out of it.
            MuscleCue(beat: hopLandDelay / p, muscle: .puff(amount: hopLandPuff, hold: hopLandHold / p, lift: 0)),
        ])
    }

    static let popHeight = 1.7
    static let popDepth = 0.35
    static let popCrouch = 0.4
    static let popPuff = 0.25

    /// Loops every beat. His top dips in just before the kick, with a
    /// shallow press, so it is lowest on the kick, then a small puff bobs
    /// it back up past round: a calm nod for quiet music, smaller and
    /// softer than the bounce.
    static func nod(period: Double) -> MuscleScore {
        let p = max(period, 0.05)
        let dip = nodPress / p
        return MuscleScore(name: "nod", loopBeats: 1, cues: [
            MuscleCue(beat: 1 - dip, muscle: .press(depth: nodDepth, hold: dip)),
            MuscleCue(beat: 1 - nodLead / p, muscle: .nod(speed: nodSpeed)),
            MuscleCue(beat: nodRise / p, muscle: .puff(amount: nodPuff, hold: nodPuffHold / p, lift: 0)),
        ])
    }

    static let nodSpeed = 3.0
    static let nodLead = 0.07
    static let nodDepth = 0.15
    static let nodPress = 0.1
    static let nodRise = 0.02
    static let nodPuff = 0.08
    static let nodPuffHold = 0.07

    /// The groove fist pump, over two bars (eight beats), feet down. On
    /// every kick a light dip just before it, and he springs back up with
    /// it. On the second, third and fourth kick of the bar a fist punches
    /// up from his right shoulder and his body stretches up with it, a
    /// little taller each punch. On the first kick he changes hands, and
    /// the next bar is his left. The fists are drawn onto the recorded
    /// body (`FistKnob`); the dip and the stretch are real muscles.
    static func pump(period: Double, strength: Double) -> MuscleScore {
        let p = max(period, 0.05)
        let dip = pumpDipPress / p
        var cues: [MuscleCue] = []
        var fists: [FistCue] = []
        for beat in 0 ..< 8 {
            let kick = Double(beat)
            let pressAt = wrap(kick - pumpDipLead / p, 8)
            let inBar = beat % 4
            if inBar == 0 {
                // Changing hands: a small bounce.
                cues.append(MuscleCue(beat: pressAt, muscle: .press(depth: pumpHandDip, hold: dip)))
                cues.append(MuscleCue(beat: wrap(kick - pumpStretchLead / p, 8), muscle: .puff(amount: pumpHandPuff, hold: pumpStretchHold / p, lift: 0)))
                continue
            }
            let side: Double = beat < 4 ? 1 : -1
            cues.append(MuscleCue(beat: pressAt, muscle: .press(depth: pumpDip, hold: dip)))
            let tall = pumpStretch * (0.7 + 0.2 * Double(inBar))
            cues.append(MuscleCue(beat: kick - pumpStretchLead / p, muscle: .puff(amount: tall, hold: pumpStretchHold / p, lift: 0)))
            fists.append(FistCue(beat: wrap(kick - pumpPunchLead / p, 8), side: side, amount: 1, hold: pumpPunchHold / p))
        }
        return MuscleScore(name: "pump", loopBeats: 8, cues: cues, fists: fists)
    }

    static func wrap(_ beat: Double, _ loop: Double) -> Double {
        let r = beat.truncatingRemainder(dividingBy: loop)
        return r < 0 ? r + loop : r
    }

    static let pumpDip = 0.14
    static let pumpDipPress = 0.07
    static let pumpDipLead = 0.11
    static let pumpHandDip = 0.06
    static let pumpHandPuff = 0.05
    static let pumpStretch = 0.1
    static let pumpStretchLead = 0.04
    static let pumpStretchHold = 0.1
    /// The fist is wanted out this long before the kick, for this long: the
    /// spring is slow, so it is fullest on the kick.
    static let pumpPunchLead = 0.155
    static let pumpPunchHold = 0.17

    /// One real hop a beat that lands on every kick, from a crouch, on the
    /// same seat. Shared by the jump pumps. The height is the same soft
    /// and strong, so both takes leave and land together.
    private static func jumps(period p: Double, loop: Double) -> (cues: [MuscleCue], flight: Double) {
        // His belly leaves the seat a moment after the push and is back on
        // it a moment before a ball of that height would land.
        let flight = MuscleDriver.flight(height: jumpHeight, radius: 1, gravity: 1) * flightScale * jumpAirShare
        var cues: [MuscleCue] = []
        for beat in 0 ..< Int(loop) {
            let land = Double(beat)
            let takeoff = wrap(land - flight / p, loop)
            let crouch = jumpCrouchTime / p
            cues.append(MuscleCue(beat: wrap(takeoff - crouch, loop), muscle: .press(depth: jumpCrouch, hold: crouch)))
            cues.append(MuscleCue(beat: takeoff, muscle: .hop(height: jumpHeight, sideways: 0)))
            cues.append(MuscleCue(beat: takeoff, muscle: .puff(amount: jumpAirPuff, hold: jumpAirHold * flight / p, lift: 0)))
            cues.append(MuscleCue(beat: wrap(land + hopLandDelay / p, loop), muscle: .puff(amount: jumpLandPuff, hold: hopLandHold / p, lift: 0)))
        }
        return (cues, flight)
    }

    static let jumpHeight = 1.1
    static let jumpCrouch = 0.12
    static let jumpAirShare = 0.9
    static let jumpCrouchTime = 0.08
    static let jumpAirPuff = 0.0
    /// Share of the flight he stretches up for, from the push: tall rising, round at the top.
    static let jumpAirHold = 0.35
    static let jumpLandPuff = 0.1

    /// The jump pump, over two bars: a hop on every beat, landing on the
    /// kick. The fist shoots up as he takes off, is highest at the top and
    /// pulls most of the way in as he lands, a little of it still showing.
    /// One hand a bar, then the other.
    static func pumpJump(period: Double, strength: Double) -> MuscleScore {
        let p = max(period, 0.05)
        let (cues, flight) = jumps(period: p, loop: 8)
        var fists: [FistCue] = []
        for beat in 0 ..< 8 {
            let land = Double(beat)
            let side: Double = beat < 4 ? 1 : -1
            let takeoff = land - flight / p
            let up = takeoff - jumpFistLead / p
            let down = land - jumpFistDrop / p
            fists.append(FistCue(beat: wrap(up, 8), side: side, amount: 1, hold: down - up))
            // A little still shows through the landing, except before he changes hands.
            let rest = beat % 4 == 3 ? jumpLastRest / p : jumpRest / p
            fists.append(FistCue(beat: wrap(down, 8), side: side, amount: jumpRestAmount, hold: jumpFistDrop / p + rest))
        }
        return MuscleScore(name: "pump-jump", loopBeats: 8, cues: cues, fists: fists)
    }

    static let jumpFistLead = 0.1
    static let jumpFistDrop = 0.07
    static let jumpRestAmount = 0.3
    static let jumpRest = 0.2
    static let jumpLastRest = 0.0

    /// The drop: a hop on every beat with one fist held high the whole bar.
    /// It reaches a little further at each jump's top and bobs on each
    /// landing. On the last landing of the bar the fist comes all the way
    /// in, and only after it is in does the other one come out: never two
    /// at once.
    static func pumpHold(period: Double, strength: Double) -> MuscleScore {
        let p = max(period, 0.05)
        let (cues, flight) = jumps(period: p, loop: 8)
        var fists: [FistCue] = []
        for bar in 0 ..< 2 {
            let side: Double = bar == 0 ? 1 : -1
            let start = Double(bar * 4) + max(holdGap, holdGapBeats * p) / p
            let end = Double(bar * 4 + 4) - holdRelease / p
            fists.append(FistCue(beat: start, side: side, amount: 1, hold: end - start))
            // Further at each jump's top, but not on the jump he changes hands on.
            for beat in 1 ..< 4 {
                let land = Double(bar * 4 + beat)
                let takeoff = land - flight / p
                fists.append(FistCue(beat: takeoff, side: side, amount: holdTop, hold: 0.5 * flight / p))
            }
        }
        return MuscleScore(name: "pump-hold", loopBeats: 8, cues: cues, fists: fists, fistRetractDamping: holdRetract)
    }

    static let holdTop = 1.15
    /// The old fist is let go this long before the landing he changes hands on.
    static let holdRelease = 0.13
    /// And the new one comes out this long after it (seconds, or a share of the beat, whichever is longer).
    static let holdGap = 0.09
    static let holdGapBeats = 0.22
    static let holdRetract = 0.75

    static let bounceDepth = 0.45
    static let bouncePress = 0.14
    static let bounceLead = 0.01
    static let bouncePuff = 0.3
    static let bouncePuffHold = 0.05
    static let bounceAndDepth = 0.22
    static let bounceAndPress = 0.08
    static let bounceAndPuff = 0.15
}

/// What the muscles ask of the body for one physics step.
struct MuscleOutput: Equatable, Sendable {
    /// Replaces the mind's pose while a score is playing.
    var pose: Pose
    var push: Vec2
    var nudges: [Nudge]
}

/// Plays a score into the soft body, one physics step at a time.
///
/// Time is in seconds and `period` is seconds per beat, so the same score
/// plays at any tempo. The pose has its own fast attack (about 40 ms). The
/// mind's own pose eases at 10 per second, which is too slow for a beat.
struct MuscleDriver: Sendable {
    let score: MuscleScore
    let period: Double
    /// 1 is strong. 0.7 is soft.
    let strength: Double
    private(set) var time = 0.0
    private var squash = 0.0
    private var lean = 0.0
    private var holds: [Hold] = []
    private let cues: [MuscleCue]
    private var nextCue = 0
    private var loop = 0

    static let attack = 0.04
    /// A lean answers a little slower than a press, so it reads as a sway.
    static let leanAttack = 0.06
    /// While a press holds, his weight sinks into the seat: a downward pull
    /// of this many radii per second squared at squash 1. The pose alone
    /// pulls him into an ellipse that lifts off at the edges. The weight
    /// spreads his belly flat on the Dock and bulges his sides.
    static let heave = 3000.0
    /// Skin points the side kicks and the nod use (`SoftBody` point 0 is
    /// his right, 12 his top, 24 his left).
    static let rightPoint = 0
    static let topPoint = 12
    static let leftPoint = 24
    private enum HoldKind: Sendable { case press, puff, lean }

    private struct Hold: Sendable {
        var kind: HoldKind
        var amount: Double
        var start: Double
        var end: Double
    }

    init(score: MuscleScore, period: Double, strength: Double = 1) {
        self.score = score
        self.period = max(0.05, period)
        self.strength = strength
        cues = score.cues.sorted { $0.beat < $1.beat }
    }

    /// Beats played so far.
    var beats: Double { time / period }

    /// How deep a press of `depth` goes at `strength`. His squash answers
    /// steeply: a press 0.7 as deep barely shows. So a soft take keeps most
    /// of the depth and the strong one adds the last part.
    static func pressDepth(_ depth: Double, strength: Double) -> Double {
        depth * (0.6 + 0.4 * min(1.2, max(0, strength)))
    }

    /// The upward speed that rises `height` radii against `gravity`.
    static func hopSpeed(height: Double, radius: Double, gravity: Double) -> Double {
        (2 * max(gravity, 1) * max(height, 0) * radius).squareRoot()
    }

    /// Seconds from push-off to landing back on the seat.
    static func flight(height: Double, radius: Double, gravity: Double) -> Double {
        2 * hopSpeed(height: height, radius: radius, gravity: gravity) / max(gravity, 1)
    }

    mutating func step(dt: Double, radius: Double, gravity: Double = 2500) -> MuscleOutput {
        var push = Vec2.zero
        var nudges: [Nudge] = []
        // Fire every cue whose moment has come.
        while !cues.isEmpty {
            let cue = cues[nextCue]
            let due = (Double(loop) * score.loopBeats + cue.beat) * period
            guard time + 1e-9 >= due else { break }
            let size = cue.strength * strength
            switch cue.muscle {
            case let .press(depth, hold):
                let d = Self.pressDepth(depth, strength: size)
                holds.append(Hold(kind: .press, amount: d, start: due, end: due + hold * period))
            case let .puff(amount, hold, lift):
                let a = Self.pressDepth(amount, strength: size)
                holds.append(Hold(kind: .puff, amount: a, start: due, end: due + hold * period))
                push = push + Vec2(0, lift * size * radius)
            case let .hop(height, sideways):
                let up = Self.hopSpeed(height: height, radius: radius, gravity: gravity)
                push = push + Vec2(sideways * radius, up)
                // He springs out of the crouch: its weight lets go at once,
                // or the easing press would pull the push back down.
                holds.removeAll { $0.kind == .press }
                squash = min(squash, 0)
            case let .lean(amount, hold, sway):
                holds.append(Hold(kind: .lean, amount: amount * size, start: due, end: due + hold * period))
                push = push + Vec2(sway * size * radius, 0)
            case let .shimmy(side, speed):
                let index = side >= 0 ? Self.rightPoint : Self.leftPoint
                nudges.append(Nudge(index: index, speed: speed * size * radius))
            case let .nod(speed):
                // Inward at the top: a negative outward kick.
                nudges.append(Nudge(index: Self.topPoint, speed: -speed * size * radius))
            }
            nextCue += 1
            if nextCue >= cues.count {
                nextCue = 0
                loop += 1
            }
        }
        holds.removeAll { time + 1e-9 >= $0.end }
        let pressing = holds.filter { $0.kind == .press }.map(\.amount).max() ?? 0
        let puffing = holds.filter { $0.kind == .puff }.map(\.amount).max() ?? 0
        let leaning = holds.last { $0.kind == .lean }?.amount ?? 0
        let goal = pressing - puffing
        let rate = 1 - Darwin.exp(-max(dt, 0) / Self.attack)
        squash += (goal - squash) * rate
        let leanRate = 1 - Darwin.exp(-max(dt, 0) / Self.leanAttack)
        lean += (leaning - lean) * leanRate
        time += max(dt, 0)
        // The weight follows the pose, so it eases off with the same 40 ms.
        push = push + Vec2(0, -Self.heave * radius * max(0, squash) * max(dt, 0))
        return MuscleOutput(pose: Pose(squash: squash, lean: lean).clamped(), push: push, nudges: nudges)
    }
}
