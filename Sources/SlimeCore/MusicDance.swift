import Foundation

/// One dance phrase. Body moves never share a sample: a hop is not also a pump.
public enum DanceMove: Equatable, Sendable {
    case eyes, squish, hops, pumps, bounce, sway, lean, groove
}

/// One instant of a dance. `look` has already been chased, so it does not flick.
public struct DanceSample: Equatable, Sendable {
    public var move: DanceMove
    /// Sideways, in the hop's pixels. 0 when he is not hopping.
    public var hopX: Double
    /// Height off the Dock. 0 when his belly is down.
    public var hopY: Double
    /// Positive is flatter.
    public var squash: Double
    /// 0...1. Presses the belly flat, and only while a squish is up and he is on the ground.
    public var sole: Double
    /// Kept at 0. A bulge on the head read as a horn, so the dance no longer grows one.
    public var pump: Double
    /// -1 left, +1 right, 0 none.
    public var pumpSide: Double
    /// Unused. The hop and the lean carry their own travel.
    public var shuffleX: Double
    public var look: (x: Double, y: Double)

    public static func == (lhs: DanceSample, rhs: DanceSample) -> Bool {
        lhs.move == rhs.move
            && lhs.hopX == rhs.hopX
            && lhs.hopY == rhs.hopY
            && lhs.squash == rhs.squash
            && lhs.sole == rhs.sole
            && lhs.pump == rhs.pump
            && lhs.pumpSide == rhs.pumpSide
            && lhs.shuffleX == rhs.shuffleX
            && lhs.look.x == rhs.look.x
            && lhs.look.y == rhs.look.y
    }

    public init(
        move: DanceMove,
        hopX: Double,
        hopY: Double,
        squash: Double,
        sole: Double,
        pump: Double,
        pumpSide: Double,
        shuffleX: Double = 0,
        look: (x: Double, y: Double)
    ) {
        self.move = move
        self.hopX = hopX
        self.hopY = hopY
        self.squash = squash
        self.sole = sole
        self.pump = pump
        self.pumpSide = pumpSide
        self.shuffleX = shuffleX
        self.look = look
    }
}

/// Plays one move for the tempo he heard.
///
/// Slow songs lean and hold. A walking tempo hops, crouches, and lands on the
/// kick. Fast songs stay down and drop their weight on the kick. The first
/// kick of each bar of four is a little bigger. Nothing grows a spike.
///
/// `beat` is seconds per beat. `hearing` false eases him back onto the seat,
/// then goes quiet. `phase` is 0 on a hit. Pass -1 when there is no hit yet.
public struct MusicDance: Sendable {
    private var move: DanceMove?
    /// Beat count. Whole numbers are the kicks.
    private var beats = 0.0
    /// Beat count when this body phrase began. The big accent is counted from here.
    private var phraseStart = 0.0
    private var smoothedBeat = filmedBeat
    private var look = (x: 0.0, y: 0.22)
    private var drive = 0.0
    private var weight = 1.0
    private var heardPhase = -1.0
    private var bodyGain = 1.0
    private var visible: DanceSample?
    private var band = -1
    /// How long the beat has been asking for a different dance.
    private var awayFor = 0.0
    /// Seconds of music he has heard this time. He listens before he commits.
    private var heardFor = 0.0

    public init() {}

    /// Beat count. Whole numbers are the kicks, locked to the phase heard.
    var beatCount: Double { beats }
    /// Seconds per body beat, after the double-time rule.
    var bodyBeatSeconds: Double { bodyBeat }
    /// True while he only listens with his eyes, before the body joins.
    var isListening: Bool { move == nil || move == .eyes }

    public mutating func step(
        dt: Double,
        beat: Double,
        hearing: Bool,
        drive: Double = 0,
        phase: Double = -1,
        weight: Double = 1
    ) -> DanceSample? {
        let dt = (dt.isFinite && dt > 0) ? dt : 0
        let beat = (beat.isFinite && beat > 0) ? beat : filmedBeat
        self.drive = drive.isFinite ? min(1, max(0, drive)) : 0
        self.weight = weight.isFinite ? min(1.5, max(0.75, weight)) : 1
        heardPhase = phase.isFinite ? phase : -1
        smoothedBeat += (beat - smoothedBeat) * min(1, dt / 0.22)

        if !hearing {
            guard move != nil else { return nil }
            return settleHome(dt: dt)
        }

        if move == nil {
            move = .eyes
            beats = heardPhase >= 0 ? unit(heardPhase) : 0
            phraseStart = beats
            bodyGain = 0
            band = tempoBand(smoothedBeat)
            visible = nil
            heardFor = 0
        }
        heardFor += dt

        advanceBeats(dt: dt, beat: bodyBeat)
        let current = move ?? .eyes
        if current == .eyes {
            let onHit = unit(beats) < 0.14
            if (heardFor >= 1.65 && onHit) || heardFor >= 2.45 {
                beginBody()
                awayFor = 0
            }
        } else if heldBand(smoothedBeat) != band {
            awayFor += dt
            if awayFor >= 2.2, unit(beats) < 0.16, (visible?.hopY ?? 0) < 1 {
                beginBody()
                awayFor = 0
            }
        } else {
            awayFor = 0
        }

        advanceGain(dt: dt)
        let posed = pose(move ?? .eyes)
        return ease(soften(posed), dt: dt)
    }

    private mutating func beginBody() {
        move = moveFor(smoothedBeat)
        band = tempoBand(smoothedBeat)
        phraseStart = floor(beats)
        if bodyGain > 0.99 { bodyGain = 1 }
    }

    /// Back onto the seat. Small steps, so a hop is not cut off in one frame.
    private mutating func settleHome(dt: Double) -> DanceSample? {
        let frame = min(1.6, max(dt, 1e-4) * 60)
        var current = visible ?? DanceSample(
            move: move ?? .hops, hopX: 0, hopY: 0, squash: 0, sole: 0,
            pump: 0, pumpSide: 0, look: look
        )
        current.move = move ?? current.move
        current.hopX = approach(current.hopX, 0, 2.2 * frame)
        current.hopY = approach(current.hopY, 0, 2.4 * frame)
        current.squash = approach(current.squash, 0, 0.08 * frame)
        current.sole = current.squash > 0.04 ? min(1, current.squash / 0.30) : 0
        current.pump = approach(current.pump, 0, 0.1 * frame)
        if current.pump < 0.08 { current.pumpSide = 0 }
        current.shuffleX = 0
        current.look.x = approach(current.look.x, 0, 0.06 * frame)
        current.look.y = approach(current.look.y, 0.18, 0.04 * frame)
        look = current.look
        visible = current
        if abs(current.hopX) < 0.15, current.hopY < 0.35, abs(current.squash) < 0.04 {
            move = nil
            visible = nil
            bodyGain = 0
            heardFor = 0
        }
        return current
    }

    private mutating func advanceBeats(dt: Double, beat: Double) {
        beats += dt / beat
        // A hat grid is faster than the kick. Following it makes the jump strobe.
        guard heardPhase >= 0, smoothedBeat >= 0.36 else { return }
        var delta = unit(heardPhase) - unit(beats)
        if delta > 0.5 { delta -= 1 }
        if delta < -0.5 { delta += 1 }
        let response = 1 - Darwin.exp(-min(max(dt, 0), 0.05) / 0.045)
        beats += min(0.05, max(-0.05, delta * response))
    }

    /// Seconds per body beat. Faster than about 167 BPM is treated as double time.
    private var bodyBeat: Double {
        let beat = max(0.30, smoothedBeat)
        if beat < 0.36 { return min(0.72, beat * 2) }
        return beat
    }

    private mutating func advanceGain(dt: Double) {
        guard bodyGain < 1, move != .eyes else { return }
        let step = min(max(dt, 0), 1.0 / 30.0)
        bodyGain = min(1, bodyGain + step / 0.42)
    }

    /// Grows out of the quiet, then follows the chorus.
    private func soften(_ sample: DanceSample) -> DanceSample {
        let chorus = min(1.35, max(0.8, weight))
        let punch = 1 + 0.10 * drive
        let size = bodyGain * chorus * punch
        var out = sample
        out.hopX *= bodyGain * min(1.12, chorus)
        out.hopY *= size
        if out.hopY > 14 { out.hopY = 14 }
        out.squash *= min(1, 0.65 + 0.35 * size)
        if out.squash > 0.30 { out.squash = 0.30 }
        if out.squash < -0.14 { out.squash = -0.14 }
        out.pump = min(1, sample.pump)
        out.sole = out.hopY < 1 && out.squash > 0.05 ? min(1, out.squash / 0.30) : 0
        return out
    }

    private mutating func ease(_ target: DanceSample, dt: Double) -> DanceSample {
        let frame = min(1.7, max(dt, 1e-4) * 60)
        guard var current = visible else {
            var start = target
            start.hopX = 0
            start.hopY = 0
            start.squash = 0
            start.look = (0, 0.22)
            visible = start
            look = start.look
            return start
        }
        current.move = target.move
        current.hopX = approach(current.hopX, target.hopX, 3.4 * frame)
        current.hopY = approach(current.hopY, target.hopY, 4.3 * frame)
        current.squash = approach(current.squash, target.squash, 0.16 * frame)
        current.sole = current.hopY < 1 && current.squash > 0.05 ? min(1, current.squash / 0.30) : 0
        let goalPump = min(1, target.pump)
        current.pump = approach(current.pump, goalPump, 0.16 * frame)
        if goalPump > 0.12 {
            current.pumpSide = approach(current.pumpSide, target.pumpSide, 0.22 * frame)
        } else if current.pump < 0.08 {
            current.pumpSide = 0
        }
        current.shuffleX = 0
        current.look.x = approach(current.look.x, target.look.x, 0.045 * frame)
        current.look.y = approach(current.look.y, target.look.y, 0.03 * frame)
        look = current.look
        visible = current
        return current
    }

    private func pose(_ move: DanceMove) -> DanceSample {
        let index = Int(floor(beats - phraseStart))
        let u = unit(beats)
        let accent = barAccent(index)
        switch move {
        case .eyes:
            return DanceSample(
                move: .eyes, hopX: 0, hopY: 0, squash: 0, sole: 0, pump: 0, pumpSide: 0,
                look: (x: 0.28 * Darwin.sin(.pi * u), y: 0.24 + 0.05 * Darwin.sin(2 * .pi * u))
            )
        case .hops:
            return hopPose(index: max(0, index), unit: u, accent: accent)
        case .lean, .sway, .groove:
            return leanPose(unitBeats: beats - phraseStart, accent: accent)
        case .squish, .pumps, .bounce:
            return squishPose(index: max(0, index), unit: u, accent: accent)
        }
    }

    /// One bar is one idea. He hops to a side on the 1, holds, pokes once,
    /// then a smaller hop in place on the 3. He does not swap sides every beat.
    private func hopPose(index: Int, unit u: Double, accent: Double) -> DanceSample {
        _ = accent
        let beatIn = ((index % 4) + 4) % 4
        let bar = index / 4
        let beat = max(bodyBeat, 0.36)
        let travel = beatIn == 3
        let hopping = beatIn == 2 || travel
        let height: Double = travel ? 13 : (beatIn == 2 ? 9 : 0)
        let air = min(0.82, 0.40 / beat)
        let takeoff = 1 - air
        let grounded = !hopping || u < takeoff
        let flight = grounded ? 0 : min(1, (u - takeoff) / max(air, 0.05))
        let y = grounded ? 0 : Darwin.sin(.pi * flight) * height
        let here = side(bar)
        let next = side(bar + 1)
        let x: Double
        if travel, !grounded {
            x = here + (next - here) * smooth(flight)
        } else if beatIn == 0 {
            x = here
        } else {
            x = here
        }
        let land = travel ? 0.22 : 0.14
        let squash: Double
        if !hopping {
            squash = land * kickDrop(u)
        } else if u < 0.16 {
            squash = land * (1 - smooth(u / 0.16))
        } else if u < takeoff {
            let crouch = smooth(min(1, (u - max(0.16, takeoff - 0.12)) / 0.12))
            squash = 0.08 * crouch
        } else if flight < 0.82 {
            squash = -0.03 * Darwin.sin(.pi * min(1, flight / 0.82))
        } else {
            squash = land * smooth((flight - 0.82) / 0.18)
        }
        let poke = fistPoke(beatIn: beatIn, unit: u, beat: beat, side: here)
        let lookX = poke.amount > 0.35 ? poke.side * 0.16 : (here < 0 ? -0.10 : 0.10)
        let lookY = y > 4 ? 0.18 : 0.14 - 0.08 * max(0, squash)
        return DanceSample(
            move: .hops, hopX: x, hopY: max(0, y), squash: squash, sole: 0,
            pump: poke.amount, pumpSide: poke.side, look: (lookX, lookY)
        )
    }

    /// One cute poke per bar, on the 2, on the side he is already standing.
    /// The next bar uses the other fist. It is not a poke on every beat.
    private func fistPoke(beatIn: Int, unit u: Double, beat: Double, side: Double) -> (amount: Double, side: Double) {
        guard beatIn == 1 else { return (0, 0) }
        let hand: Double = side < 0 ? -1 : 1
        let dur = min(0.50, max(0.36, beat * 0.85))
        let sec = u * beat
        if sec <= 0 || sec >= dur { return (0, 0) }
        let n = sec / dur
        let env: Double
        if n < 0.28 {
            env = smooth(n / 0.28)
        } else if n < 0.55 {
            env = 1
        } else {
            env = 1 - smooth((n - 0.55) / 0.45)
        }
        guard env > 0.04 else { return (0, 0) }
        return (env, hand)
    }

    /// Where he stands for a whole bar. The next bar is the other side.
    private func side(_ bar: Int) -> Double {
        let wrapped = ((bar % 2) + 2) % 2
        return wrapped == 0 ? -8 : 8
    }

    /// One side, held, then a roll to the other. A small drop of weight on each kick.
    private func leanPose(unitBeats: Double, accent: Double) -> DanceSample {
        let lean = Darwin.cos(.pi * unitBeats / 4)
        let x = lean * 10
        let u = unit(unitBeats)
        let drop = (0.10 + 0.08 * accent) * kickDrop(u)
        return DanceSample(
            move: .lean, hopX: x, hopY: 0, squash: drop, sole: 0,
            pump: 0, pumpSide: 0,
            look: (x: 0.55 * lean, y: 0.20 - 0.18 * drop)
        )
    }

    /// Feet stay down. The body gets heavier exactly on the kick.
    private func squishPose(index: Int, unit u: Double, accent: Double) -> DanceSample {
        let drop = (index % 4 == 0 ? 0.26 : 0.17) * (0.85 + 0.15 * accent)
        let depth = kickDrop(u)
        return DanceSample(
            move: .squish,
            hopX: 0,
            hopY: 0,
            squash: drop * depth,
            sole: 0,
            pump: 0,
            pumpSide: 0,
            look: (x: 0, y: 0.20 - 0.16 * depth)
        )
    }

    /// 1 on the kick, back to 0 through the middle, then up again so the next kick is already heavy.
    private func kickDrop(_ u: Double) -> Double {
        if u < 0.22 { return 1 - smooth(u / 0.22) }
        if u < 0.72 { return 0 }
        return smooth((u - 0.72) / 0.28)
    }

    private func barAccent(_ index: Int) -> Double {
        index % 4 == 0 ? 1 : 0.72
    }

    private func tempoBand(_ beat: Double) -> Int {
        beat > slowBeat ? 2 : 1
    }

    /// Once a dance has started, a small wobble in the tempo does not change it.
    private func heldBand(_ beat: Double) -> Int {
        switch band {
        case 1:
            return beat > 0.88 ? 2 : 1
        case 2:
            return beat < 0.68 ? 1 : 2
        default:
            return tempoBand(beat)
        }
    }

    private func moveFor(_ beat: Double) -> DanceMove {
        tempoBand(beat) == 2 ? .lean : .hops
    }

    private func unit(_ value: Double) -> Double {
        var wrapped = value - floor(value)
        if wrapped < 0 { wrapped += 1 }
        return wrapped
    }
}

private func approach(_ value: Double, _ goal: Double, _ limit: Double) -> Double {
    let delta = goal - value
    if abs(delta) <= limit { return goal }
    return value + (delta > 0 ? limit : -limit)
}

private func smooth(_ t: Double) -> Double {
    let u = min(1, max(0, t))
    return u * u * (3 - 2 * u)
}

/// Above this he leans. Dance music, including a 131 BPM track, still grooves.
private let slowBeat = 0.78
private let filmedBeat = 0.50
