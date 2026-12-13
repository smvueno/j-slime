import Foundation

/// One thing his body can do on a beat. A muscle never places a skin point.
/// It only works through the same three handles the mind uses: the pose his
/// shape memory reaches for, a whole-body push, and a local nudge.
enum Muscle: Equatable, Sendable {
    /// Flattens toward `depth` (pose squash, inside `Pose.squashRange`) for
    /// `hold` beats, then lets go, so pressure and shape memory spring him
    /// back up past round and settle. Same handle as the crouch before a hop.
    case press(depth: Double, hold: Double)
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

    /// Loops every beat. Presses before the kick and lets go on it, so his
    /// flattest moment is the kick and he springs up after it.
    ///
    /// The press lasts about the same time at every tempo (0.14 s): the pose
    /// pulls his shape slowly, so a press of a fixed share of the beat is
    /// a dent at a fast tempo and a long flat hold at a slow one.
    static func bounce(period: Double) -> MuscleScore {
        let hold = min(0.6, bouncePress / max(period, 0.05))
        return MuscleScore(
            name: "bounce",
            loopBeats: 1,
            cues: [MuscleCue(beat: 1 - hold, muscle: .press(depth: bounceDepth, hold: hold))]
        )
    }

    static let bounceDepth = 0.45
    static let bouncePress = 0.14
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
    private var presses: [ActivePress] = []
    private let cues: [MuscleCue]
    private var nextCue = 0
    private var loop = 0

    static let attack = 0.04
    /// While a press holds, his weight sinks into the seat: a downward pull
    /// of this many radii per second squared at squash 1. The pose alone
    /// pulls him into an ellipse that lifts off at the edges. The weight
    /// spreads his belly flat on the Dock and bulges his sides.
    static let heave = 3000.0

    private struct ActivePress {
        var depth: Double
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

    mutating func step(dt: Double, radius: Double) -> MuscleOutput {
        // Fire every cue whose moment has come.
        while !cues.isEmpty {
            let cue = cues[nextCue]
            let due = (Double(loop) * score.loopBeats + cue.beat) * period
            guard time + 1e-9 >= due else { break }
            switch cue.muscle {
            case let .press(depth, hold):
                let d = Self.pressDepth(depth, strength: cue.strength * strength)
                presses.append(ActivePress(depth: d, start: due, end: due + hold * period))
            }
            nextCue += 1
            if nextCue >= cues.count {
                nextCue = 0
                loop += 1
            }
        }
        presses.removeAll { time + 1e-9 >= $0.end }
        let goal = presses.map(\.depth).max() ?? 0
        let rate = 1 - Darwin.exp(-max(dt, 0) / Self.attack)
        squash += (goal - squash) * rate
        time += max(dt, 0)
        // The weight follows the pose, so it eases off with the same 40 ms.
        let push = Vec2(0, -Self.heave * radius * squash * max(dt, 0))
        return MuscleOutput(pose: Pose(squash: squash).clamped(), push: push, nudges: [])
    }
}
