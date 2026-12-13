import Foundation

/// What the mind needs to know this physics step, read out of the body and
/// the world. Built fresh by `SlimeSimulation` every `step(dt:)`.
public struct MindInput: Sendable {
    public var dt: Double
    public var radius: Double
    /// `params.weight`, used to size a hop's push.
    public var weight: Double
    public var centroid: Vec2
    public var velocity: Vec2
    public var isHeld: Bool
    public var isTouching: Bool
    public var onDock: Bool
    public var impact: Impact?
    public var pointer: Vec2?
    public var pointerOnBody: Bool
    public var pointerInDock: Bool

    public init(
        dt: Double,
        radius: Double,
        weight: Double,
        centroid: Vec2,
        velocity: Vec2,
        isHeld: Bool,
        isTouching: Bool,
        onDock: Bool,
        impact: Impact?,
        pointer: Vec2?,
        pointerOnBody: Bool,
        pointerInDock: Bool,
        atHome: Bool = false,
        dockTarget: Vec2? = nil,
        dockWalkMinX: Double? = nil,
        dockWalkMaxX: Double? = nil
    ) {
        self.dt = dt
        self.radius = radius
        self.weight = weight
        self.centroid = centroid
        self.velocity = velocity
        self.isHeld = isHeld
        self.isTouching = isTouching
        self.onDock = onDock
        self.impact = impact
        self.pointer = pointer
        self.pointerOnBody = pointerOnBody
        self.pointerInDock = pointerInDock
        self.atHome = atHome
        self.dockTarget = dockTarget
        self.dockWalkMinX = dockWalkMinX
        self.dockWalkMaxX = dockWalkMaxX
    }

    /// Sitting on the flat top of the Dock, not merely touching its side.
    public var atHome: Bool
    /// Nearest point on the Dock top, already inset from the ends. Nil with no Dock.
    public var dockTarget: Vec2?
    /// Inset ends of that top. A stroll picks an x between them.
    public var dockWalkMinX: Double?
    public var dockWalkMaxX: Double?
}

/// A small local flinch for a skin point, straight into `SoftBody.nudge`.
public struct Nudge: Equatable, Sendable {
    public var index: Int
    public var speed: Double

    public init(index: Int, speed: Double) {
        self.index = index
        self.speed = speed
    }
}

/// What the mind wants done to the body this step.
public struct MindOutput: Equatable, Sendable {
    public var pose: Pose
    public var push: Vec2
    public var nudge: Nudge?

    public init(pose: Pose, push: Vec2, nudge: Nudge?) {
        self.pose = pose
        self.push = push
        self.nudge = nudge
    }
}

/// What he's doing right now. Drives `isCalm` and which rules apply.
public enum Activity: Equatable, Sendable {
    case idle, lookingAround, wiggling, hopping, happyBounce, napping
    case held, flying, splat, reforming, ducking
}

/// His personality: a pure, seeded state machine that turns a step's
/// `MindInput` into a face, a pose and the occasional push or nudge. No
/// SoftBody knowledge here, only the read-outs in `MindInput`.
///
/// Rules run in priority order every step (grab, let go, impact, duck,
/// petting, watching, idle mix); see
/// `.superpowers/sdd/2026-12-02-slime-stage-2/task-6-brief.md` for the exact
/// numbers. A step's own one-time effects (a hop's push, a splat's recovery,
/// a wiggle's beats) are kept in `schedule`, a list of (time, event) entries
/// against `time`, this mind's own running clock. `reset()`, a grab and a
/// fresh impact reaction all clear it, so nothing scheduled under an old
/// reaction can fire after the reaction it belonged to is gone.
public struct SlimeMind: Sendable {
    /// Cursor inside this distance is close enough that the eyes should follow.
    public static let watchReach = 320.0

    public private(set) var face: FaceState
    public private(set) var activity: Activity
    public private(set) var time: Double
    /// Idle, lookingAround or napping; touching; not held; slow.
    public var isCalm: Bool
    public var isDucking: Bool

    private var rng: SeededRandom
    /// The instantaneous target a rule asks for (duck, splat, a hop's
    /// squash, a wiggle's lean). `easedPose` chases it at 10/s; the
    /// breather's squash is added on top only after that easing.
    private var poseGoal: Pose
    private var easedPose: Pose
    private var breather: Breather
    private var schedule: [ScheduledEntry]
    private var idleTimer: Double
    private var nudgeTimer: Double
    private var petTimer: Double
    /// Set by a hard wall hit or any ceiling hit; cleared by the next
    /// landing that isn't a splat (which then says ouch instead of its
    /// usual reaction), by a splat itself (which has its own full
    /// reaction), or by `reset()`.
    private var hurt: Bool
    private var wasHeld: Bool
    /// True on every step we're the one holding him squashed on the Dock.
    /// Lets duck-leaving schedule its pop exactly once instead of every
    /// step the pointer stays off the Dock.
    private var duckActive: Bool
    /// Earliest time he may hop aside again. Stops a pointer on the Dock
    /// from shoving him every step, which only stretches him.
    private var sidestepReadyAt: Double
    /// Earliest time he may hop toward home again. One hop, then a short pause.
    private var homeHopReadyAt: Double
    /// Seconds since a grab, a release, a pet, or a Dock sidestep.
    private var quietTime: Double
    /// `quietTime` must pass this before a stroll is even considered.
    private var nextStrollQuiet: Double
    /// He has been off the Dock top since the last greeting.
    private var wasAwayFromHome: Bool
    private var greetedThisReturn: Bool
    private var strollX: Double?
    private var strollHopsLeft: Int
    private var strollReadyAt: Double
    /// Failed climbs. Each one doubles the next jump at the step. A jump
    /// that clears the side puts this back to zero. Capped so a huge gap
    /// still ends.
    private var climbDoubles: Int
    /// Hops still to take away from the wall before the taller jump.
    private var retreatHopsLeft: Int
    /// +1 or -1, the way off the wall he just hit.
    private var retreatSign: Double
    /// How far those backup hops go, so the next jump can land past the lip.
    private var retreatCovered: Double
    /// The forward jump after a bonk has not cleared yet.
    private var attemptBumped: Bool
    private var lastSideBumpAt: Double
    /// A climb hop's own landing. Faster than a splat, but he meant to jump.
    private var climbLandingUntil: Double
    private var climbLandingSpeed: Double
    private var homeNow: Bool
    /// The radius and weight from the latest `MindInput`, kept so `start(_:)`
    /// can size a hop even when called directly (by the idle picker, or by a
    /// test, before any `step` this session).
    private var radius: Double
    private var weight: Double
    private var touching: Bool

    /// The last idle-mix pick and how many picks have happened. Not part of
    /// the public behavior; a test hook for `testIdleMixUsesEveryActionAndNeverRepeats`,
    /// which needs to see every pick (including a repeated look-around,
    /// which never changes `activity`).
    private(set) var lastIdleAction: IdleAction?
    private(set) var idlePickCount: Int

    /// The current behavior-pose target, before easing or breathing. A test
    /// hook: a scheduled squash or lean change is otherwise only visible
    /// once eased into the output pose, which takes a moment to show
    /// clearly.
    var behaviorPoseGoal: Pose { poseGoal }

    /// Nap is a left-alone pick only after a quiet minute.
    var allowsNap: Bool { quietTime >= Self.napQuiet }

    /// A stroll is underway. A seated clip should hand the body back.
    var wantsToWalk: Bool { strollHopsLeft > 0 }

    private static let napQuiet = 60.0

    /// How many duck pop-backs are currently scheduled. A test hook for
    /// `testDuckExitSchedulesThePopOnce`: should never read above 1.
    var pendingDuckPopCount: Int {
        schedule.reduce(0) { count, entry in
            if case .endDuckPop = entry.event { return count + 1 }
            return count
        }
    }

    public init(seed: UInt64) {
        rng = SeededRandom(seed: seed)
        face = FaceState(base: .content)
        activity = .idle
        time = 0
        isCalm = false
        isDucking = false
        poseGoal = .neutral
        easedPose = .neutral
        breather = Breather()
        schedule = []
        idleTimer = 1.0
        petTimer = 0
        hurt = false
        wasHeld = false
        duckActive = false
        sidestepReadyAt = 0
        homeHopReadyAt = 0
        quietTime = 0
        nextStrollQuiet = 8
        wasAwayFromHome = false
        greetedThisReturn = false
        strollX = nil
        strollHopsLeft = 0
        strollReadyAt = 0
        climbDoubles = 0
        retreatHopsLeft = 0
        retreatSign = 1
        retreatCovered = 0
        attemptBumped = false
        lastSideBumpAt = -1
        climbLandingUntil = 0
        climbLandingSpeed = 0
        homeNow = false
        radius = 26
        weight = 2500
        touching = false
        lastIdleAction = nil
        idlePickCount = 0
        nudgeTimer = Double.random(in: 3 ... 9, using: &rng)
    }

    public mutating func reset() {
        schedule.removeAll()
        activity = .idle
        poseGoal = .neutral
        easedPose = .neutral
        face.base = .content
        face.clearOverride()
        hurt = false
        petTimer = 0
        wasHeld = false
        duckActive = false
        lastIdleAction = nil
        quietTime = 0
        nextStrollQuiet = 8
        wasAwayFromHome = false
        greetedThisReturn = false
        strollX = nil
        strollHopsLeft = 0
        homeHopReadyAt = 0
        climbDoubles = 0
        retreatHopsLeft = 0
        retreatSign = 1
        retreatCovered = 0
        attemptBumped = false
        lastSideBumpAt = -1
        climbLandingUntil = 0
        climbLandingSpeed = 0
        homeNow = false
        isCalm = false
        isDucking = false
        idleTimer = Double.random(in: 0.7 ... 1.3, using: &rng)
        nudgeTimer = Double.random(in: 3 ... 9, using: &rng)
    }

    /// `drivesBody` is false while a recorded clip owns the skin. Blink, watch,
    /// and pet still run. Hops, leans, nudges, and the idle picker do not,
    /// so a clip is not pushed twice and a Dock hop is not used up before
    /// physics wakes.
    /// `drivesIdle` is false while a seated clip library owns left-alone
    /// motion. The idle mix and nudges stay quiet. A Dock hop still runs
    /// when `drivesBody` is true.
    public mutating func step(_ input: MindInput, drivesBody: Bool = true, drivesIdle: Bool = true) -> MindOutput {
        let dt = input.dt
        time += dt
        radius = input.radius
        weight = input.weight
        touching = input.isTouching
        homeNow = input.atHome
        let heldNow = input.isHeld

        // Rules 1 & 2: a grab or a release, on the step it happens.
        if heldNow, !wasHeld {
            schedule.removeAll()
            climbLandingUntil = 0
            poseGoal = .neutral
            easedPose = .neutral
            face.show(.surprised, for: 0.35)
            face.base = .happy
            activity = .held
        } else if !heldNow, wasHeld {
            if input.velocity.length > 900 {
                face.show(.excited, for: 0.8)
            } else {
                face.clearOverride()
            }
            face.base = .content
            activity = .flying
        }

        let scheduledPush = drivesBody ? fireDueSchedule() : .zero
        let aside = drivesBody ? sidestep(input, heldNow: heldNow) : .zero

        // Rules 1 & 2 continued: what he does every step while held or flying.
        if heldNow {
            if input.velocity.length > 1400 {
                face.show(.excited, for: 0.5)
            }
            face.lookTarget = velocityLook(input.velocity)
        } else if activity == .flying {
            face.lookTarget = velocityLook(input.velocity)
            if input.isTouching, input.velocity.length < 60 {
                activity = .idle
                idleTimer = Double.random(in: 0.7 ... 1.3, using: &rng)
            }
        }

        // Rule 3: a fresh impact, only while free. `reactToImpact` ignores
        // anything under 150 pt/s (controller ruling R14: in the real
        // simulation an impact is non-nil on almost every touching step,
        // down to the tiny contacts of sitting still or breathing) and only
        // clears the schedule when it actually reacts, so a constant stream
        // of near-zero impacts can never interrupt a hop, a wiggle or a
        // splat already in progress.
        if !heldNow, let impact = input.impact {
            reactToImpact(impact, aimX: input.dockTarget?.x, bodyX: input.centroid.x)
        }

        // The pointer on the Dock used to hold him squashed flat, which read
        // as a stretch. He hops aside instead, once, away from the pointer.

        let calm = computeCalm(input)
        // A clip still watches and accepts a pet. Those only change the face.
        let faceAwake = (calm || !drivesBody) && !heldNow

        // Rule 5: petting.
        if faceAwake, input.pointerOnBody {
            petTimer += dt
        } else {
            petTimer = 0
        }
        if petTimer >= 0.3 {
            face.show(.happy, for: 0.35)
        }

        // Rule 6: watching the cursor.
        if faceAwake, let pointer = input.pointer {
            let d = pointer - input.centroid
            if d.length <= Self.watchReach {
                face.lookTarget = Vec2(
                    clampValue(d.x / 140, -1, 1),
                    clampValue(d.y / 140, -1, 1)
                )
            }
        }

        let bothered = heldNow != wasHeld || input.pointerOnBody || aside != .zero
        if bothered {
            quietTime = 0
            nextStrollQuiet = 8
            cancelStroll()
        } else {
            quietTime += dt
        }

        let awayFromHome = input.dockTarget != nil && !input.atHome
        // Rule 7: the idle mix. A playing clip, or a loaded seated library, is the idle mix.
        // Off the Dock he is heading home. A stroll uses live hops instead of a clip.
        if drivesBody, drivesIdle, isIdleGoverned(activity), input.isTouching,
           !awayFromHome, strollHopsLeft == 0 {
            idleTimer -= dt
            if idleTimer <= 0 {
                pickIdleAction()
            }
        }

        // Nudges: a small flinch every few seconds while calm and touching.
        var nudge: Nudge?
        if drivesBody, drivesIdle, calm, input.isTouching {
            nudgeTimer -= dt
            if nudgeTimer <= 0 {
                nudge = Nudge(
                    index: Int.random(in: 0 ..< SoftBody.pointCount, using: &rng),
                    speed: Double.random(in: 8 ... 20, using: &rng)
                )
                nudgeTimer = Double.random(in: 3 ... 9, using: &rng)
            }
        }

        followHome(input, heldNow: heldNow, aside: aside, drivesBody: drivesBody, calm: calm)

        // Ease the behavior pose, then lay the breather's squash on top.
        let rate = min(1, 10 * dt)
        easedPose.squash += (poseGoal.squash - easedPose.squash) * rate
        easedPose.lean += (poseGoal.lean - easedPose.lean) * rate
        let breathValue = breather.advance(dt: dt, sleepy: face.wanted == .sleepy, using: &rng)
        let breath = (input.isTouching && !heldNow) ? breathValue : 0
        let outPose = Pose(squash: easedPose.squash + breath, lean: easedPose.lean).clamped()

        face.advance(dt: dt, using: &rng)

        isCalm = calm
        isDucking = activity == .ducking
        wasHeld = heldNow

        if !drivesBody {
            return MindOutput(pose: .neutral, push: .zero, nudge: nil)
        }
        return MindOutput(pose: outPose, push: scheduledPush + aside, nudge: nudge)
    }

    /// Face and activity for a clip. The recording owns the body, so this
    /// does not schedule a hop, a lean, or a nudge.
    mutating func showClip(_ action: IdleAction, seconds: Double) {
        schedule.removeAll()
        poseGoal = .neutral
        easedPose = .neutral
        let span = max(seconds, 0.2)
        switch action {
        case .lookAround:
            activity = .lookingAround
            face.lookTarget = Vec2(
                Double.random(in: -1 ... 1, using: &rng),
                Double.random(in: -0.7 ... 0.3, using: &rng)
            )
        case .excitedHop:
            activity = .hopping
            face.show(.excited, for: span)
        case .wiggle:
            activity = .wiggling
        case .nap:
            activity = .napping
            face.show(.sleepy, for: span)
        case .happyBounce:
            activity = .happyBounce
            face.show(.happy, for: span)
        case .stayStill:
            activity = .idle
            face.lookTarget = .zero
            face.clearOverride()
        }
    }

    /// Eyes for the dance. A sad look, a Dock hit, a nap, or any other emotion
    /// does not stay on the song. The sample is already chased, so the cursor
    /// must not ease them away.
    mutating func wearDanceLook(_ look: Vec2) {
        if face.base != .content || face.wanted != .content || face.kind != .content {
            face.clearOverride()
            face.base = .content
            if activity == .napping { activity = .idle }
        }
        face.wear(look: look)
    }

    /// Keeps a face change moving while the dance owns the body.
    mutating func advanceFace(dt: Double) {
        let dt = (dt.isFinite && dt > 0) ? dt : 0
        time += dt
        face.advance(dt: dt, using: &rng)
    }

    /// The clip is over and physics has him again. Back to idle so a calm
    /// sit can return to the library, without firing a live hop on the way.
    mutating func finishClip() {
        schedule.removeAll()
        poseGoal = .neutral
        easedPose = .neutral
        switch activity {
        case .lookingAround, .wiggling, .hopping, .happyBounce, .napping:
            activity = .idle
        default:
            break
        }
        if face.kind == .sleepy || face.wanted == .sleepy {
            face.clearOverride()
            face.base = .content
        }
        idleTimer = max(idleTimer, 2)
    }

    // MARK: - Idle mix

    enum IdleAction: CaseIterable, Equatable, Sendable {
        case lookAround, excitedHop, wiggle, nap, happyBounce, stayStill
    }

    /// Excited hop and happy bounce are for a real poke, not for sitting alone.
    /// Nap is added only after `napQuiet` seconds with nobody bothering him.
    private static let idleWeights: [(IdleAction, Double)] = [
        (.lookAround, 0.34),
        (.wiggle, 0.22),
        (.stayStill, 0.44),
    ]
    private static let napWeight = 0.18

    private mutating func weightedPick() -> IdleAction {
        var weights = Self.idleWeights
        if quietTime >= Self.napQuiet {
            weights.append((.nap, Self.napWeight))
        }
        let total = weights.reduce(0.0) { $0 + $1.1 }
        var r = Double.random(in: 0 ..< total, using: &rng)
        for (action, weight) in weights {
            if r < weight { return action }
            r -= weight
        }
        return weights.last!.0
    }

    /// Picks the next idle action by weight, never repeating one except a
    /// look-around (controller ruling R15). The loop makes a repeat
    /// vanishingly unlikely; the fallback after it makes "never" exact: a
    /// look-around is always allowed to repeat, so falling back to it can
    /// never itself be the repeat the rule forbids.
    private mutating func pickIdleAction() {
        var choice = weightedPick()
        var attempts = 0
        while choice == lastIdleAction, choice != .lookAround, attempts < 50 {
            choice = weightedPick()
            attempts += 1
        }
        if choice == lastIdleAction, choice != .lookAround {
            choice = .lookAround
        }
        lastIdleAction = choice
        idlePickCount += 1
        start(choice)
    }

    /// Performs one idle-mix action. Internal: the picker calls it, and
    /// tests use it to force a specific action.
    mutating func start(_ action: IdleAction) {
        switch action {
        case .lookAround:
            activity = .lookingAround
            face.lookTarget = Vec2(
                Double.random(in: -1 ... 1, using: &rng),
                Double.random(in: -0.7 ... 0.3, using: &rng)
            )
            idleTimer = Double.random(in: 0.9 ... 1.8, using: &rng)
        case .excitedHop:
            activity = .hopping
            face.show(.excited, for: 1.8)
            beginHop(height: 1.6 * radius)
            schedule.append(ScheduledEntry(time: time + 0.85, event: .maybeSecondHop(height: 1.2 * radius)))
            idleTimer = 1.9
        case .wiggle:
            activity = .wiggling
            scheduleWiggleLean(from: time)
            idleTimer = 1.2
        case .nap:
            activity = .napping
            let d = Double.random(in: 4 ... 10, using: &rng)
            face.show(.sleepy, for: d)
            idleTimer = d
        case .happyBounce:
            activity = .happyBounce
            face.show(.happy, for: 1.2)
            beginHop(height: 0.35 * radius)
            idleTimer = 1.3
        case .stayStill:
            activity = .idle
            face.lookTarget = .zero
            idleTimer = Double.random(in: 2 ... 5, using: &rng)
        }
    }

    /// A few calm hops toward `x` on the Dock top. The next steps do the pushing.
    mutating func startStroll(toward x: Double) {
        schedule.removeAll()
        poseGoal.lean = 0
        strollX = x
        strollHopsLeft = Int.random(in: 2 ... 4, using: &rng)
        strollReadyAt = time
        if face.base == .putOut { face.base = .content }
    }

    private func isIdleGoverned(_ a: Activity) -> Bool {
        switch a {
        case .idle, .lookingAround, .wiggling, .hopping, .napping, .happyBounce: true
        default: false
        }
    }

    // MARK: - Hops

    /// A small surprised pop off the Dock, mostly up and a little away from
    /// the pointer. He does another when he lands, until he is clear.
    /// A push every step would only drag him along the Dock and stretch him.
    private mutating func sidestep(_ input: MindInput, heldNow: Bool) -> Vec2 {
        guard input.onDock, input.pointerInDock, !heldNow, input.isTouching,
              activity != .splat, activity != .reforming, activity != .held,
              time >= sidestepReadyAt,
              let pointer = input.pointer
        else { return .zero }
        let dx = input.centroid.x - pointer.x
        // Small pops start far along the Dock, well before the icons reach him.
        // High jumps stay just outside his body.
        let reach = input.radius * 8
        let closeReach = input.radius * 1.5
        guard abs(dx) < reach else { return .zero }

        schedule.removeAll()
        poseGoal.lean = 0
        poseGoal.squash = 0
        activity = .hopping
        idleTimer = 0.45
        let closeUnder = abs(dx) < closeReach && pointer.y < input.centroid.y
        // Small pops vary a lot. High ones start at today's height and go much higher.
        let hopHeight = closeUnder
            ? input.radius * Double.random(in: 3.4 ... 8.2, using: &rng)
            : input.radius * Double.random(in: 0.14 ... 1.2, using: &rng)
        let sideways = closeUnder ? 220.0 : 110.0
        face.show(.surprised, for: closeUnder ? 0.7 : 0.28)
        if closeUnder {
            face.lookTarget = Vec2(dx > 0 ? -0.25 : 0.25, -0.9)
        }
        let dir: Double = abs(dx) < 6 ? 1 : (dx > 0 ? 1 : -1)
        let up = (2 * weight * hopHeight).squareRoot()
        let flight = weight > 1 ? 2 * up / weight : 0.4
        sidestepReadyAt = time + flight + 0.12
        return Vec2(dir * sideways, up)
    }

    private enum HopJob: Sendable {
        case excited, home, stroll
    }

    /// Pose squash 0.25 for 0.12 s, then neutral and one push, if he's still
    /// touching when it lands. `sideways` is the horizontal speed of that push.
    private mutating func beginHop(height: Double, sideways: Double = 0, job: HopJob = .excited) {
        poseGoal.squash = 0.25
        schedule.append(ScheduledEntry(
            time: time + 0.12,
            event: .hopLand(height: height, sideways: sideways, job: job)
        ))
    }

    /// Off the Dock he looks put out and hops toward the top. On the top, a
    /// short happy beat the first time he lands, then the occasional stroll.
    private mutating func followHome(
        _ input: MindInput,
        heldNow: Bool,
        aside: Vec2,
        drivesBody: Bool,
        calm: Bool
    ) {
        guard input.dockTarget != nil else { return }
        if !input.atHome {
            wasAwayFromHome = true
            greetedThisReturn = false
            if !heldNow, activity != .splat {
                face.base = .putOut
            }
            if drivesBody, aside == .zero, strollHopsLeft == 0 {
                hopTowardHome(input, heldNow: heldNow)
            }
            return
        }
        climbDoubles = 0
        retreatHopsLeft = 0
        retreatCovered = 0
        attemptBumped = false
        if wasAwayFromHome, !greetedThisReturn, !heldNow,
           input.isTouching, input.velocity.length < 80,
           activity != .splat, activity != .flying,
           face.wanted != .dizzy, face.wanted != .ouch {
            face.base = .content
            face.show(.happy, for: 1.2)
            greetedThisReturn = true
            wasAwayFromHome = false
            cancelHop(.home)
            if activity == .hopping { activity = .idle }
        } else if face.base == .putOut, activity != .splat,
                  face.wanted != .dizzy, face.wanted != .ouch {
            face.base = .content
        }
        if drivesBody {
            maybeStartStroll(input, heldNow: heldNow, calm: calm)
            stepStroll(input, heldNow: heldNow)
        } else {
            maybeStartStroll(input, heldNow: heldNow, calm: calm)
        }
    }

    private mutating func hopTowardHome(_ input: MindInput, heldNow: Bool) {
        guard !heldNow, input.isTouching, input.velocity.length < 80 else { return }
        guard activity != .splat, activity != .reforming, activity != .held, activity != .flying else { return }
        guard time >= homeHopReadyAt, !hasPendingHop else { return }
        if input.pointerInDock, time < sidestepReadyAt { return }
        guard let target = input.dockTarget else { return }

        let dx = target.x - input.centroid.x
        let dy = target.y - input.centroid.y
        if retreatHopsLeft > 0 {
            let step = input.radius * 2.8
            retreatHopsLeft -= 1
            retreatCovered += step
            let height = input.radius * 1.6
            let flight = hopFlight(height: height)
            activity = .hopping
            idleTimer = flight + 0.6
            beginHop(height: height, sideways: retreatSign * step / flight, job: .home)
            homeHopReadyAt = time + 0.12 + flight + 0.32
            return
        }
        if !attemptBumped, climbDoubles > 0 {
            climbDoubles = 0
            retreatCovered = 0
        }
        attemptBumped = false
        let beside = abs(dx) <= input.radius * 5.5 && dy > input.radius * 0.25
        let height: Double
        let travel: Double
        if climbDoubles > 0 {
            // Each miss doubles the small hop. Eight doubles is many screens
            // tall, which is as high as a gap needs to be.
            var raised = input.radius * 1.6
            for _ in 0 ..< climbDoubles { raised *= 2 }
            height = raised
            let reach = retreatCovered + input.radius * 3
            travel = -retreatSign * reach
        } else if beside {
            height = max(input.radius * 2.4, dy + input.radius * 1.15)
            travel = dx
        } else {
            height = input.radius * 1.6
            let cap = input.radius * 6
            let sign = dx < 0 ? -1.0 : 1.0
            travel = min(abs(dx), cap) * sign
        }
        let flight = hopFlight(height: height)
        activity = .hopping
        idleTimer = flight + 0.6
        beginHop(height: height, sideways: travel / flight, job: .home)
        homeHopReadyAt = time + 0.12 + flight + 0.32
    }

    private mutating func maybeStartStroll(_ input: MindInput, heldNow: Bool, calm: Bool) {
        guard !heldNow, calm, input.atHome, strollHopsLeft == 0 else { return }
        guard quietTime >= nextStrollQuiet else { return }
        guard face.wanted != .happy, face.wanted != .dizzy, face.wanted != .ouch else { return }
        guard let lo = input.dockWalkMinX, let hi = input.dockWalkMaxX, hi - lo > input.radius else { return }
        nextStrollQuiet = quietTime + Double.random(in: 7 ... 14, using: &rng)
        guard Double.random(in: 0 ..< 1, using: &rng) < 0.55 else { return }
        var dest = Double.random(in: lo ... hi, using: &rng)
        if abs(dest - input.centroid.x) < input.radius * 2 {
            if input.centroid.x < (lo + hi) * 0.5 {
                dest = min(hi, input.centroid.x + input.radius * 4)
            } else {
                dest = max(lo, input.centroid.x - input.radius * 4)
            }
        }
        startStroll(toward: min(max(dest, lo), hi))
    }

    private mutating func stepStroll(_ input: MindInput, heldNow: Bool) {
        guard strollHopsLeft > 0, time >= strollReadyAt else { return }
        guard !heldNow, input.atHome, input.isTouching, input.velocity.length < 80 else { return }
        guard activity != .splat, activity != .held, activity != .flying else { return }
        guard !hasPendingHop else { return }
        guard let dest = strollX else {
            strollHopsLeft = 0
            return
        }
        let dx = dest - input.centroid.x
        if abs(dx) < input.radius * 0.75 {
            strollHopsLeft = 0
            strollX = nil
            if activity == .hopping { activity = .idle }
            idleTimer = Double.random(in: 2 ... 4, using: &rng)
            return
        }
        let height = input.radius * 1.6
        let flight = hopFlight(height: height)
        let cap = input.radius * 3.2
        let travel = min(abs(dx), cap) * (dx < 0 ? -1.0 : 1.0)
        if face.base == .putOut { face.base = .content }
        activity = .hopping
        idleTimer = flight + 0.55
        beginHop(height: height, sideways: travel / flight, job: .stroll)
        strollHopsLeft -= 1
        strollReadyAt = time + 0.12 + flight + 0.22
        if strollHopsLeft == 0 { strollX = nil }
    }

    private func hopFlight(height: Double) -> Double {
        let up = (2 * weight * max(height, 0)).squareRoot()
        if weight > 1 { return max(2 * up / weight, 0.08) }
        return 0.4
    }

    private var hasPendingHop: Bool {
        schedule.contains { entry in
            if case .hopLand = entry.event { return true }
            return false
        }
    }

    private mutating func cancelStroll() {
        strollHopsLeft = 0
        strollX = nil
        let before = schedule.count
        cancelHop(.stroll)
        if schedule.count != before, activity == .hopping {
            activity = .idle
        }
    }

    private mutating func cancelHop(_ job: HopJob) {
        schedule.removeAll { entry in
            if case .hopLand(_, _, let kind) = entry.event { return kind == job }
            return false
        }
    }

    private mutating func scheduleWiggleLean(from baseline: Double) {
        poseGoal.lean = 0.22
        schedule.append(ScheduledEntry(time: baseline + 0.18, event: .setLean(-0.20)))
        schedule.append(ScheduledEntry(time: baseline + 0.36, event: .setLean(0.14)))
        schedule.append(ScheduledEntry(time: baseline + 0.54, event: .setLean(0)))
    }

    // MARK: - Impacts

    /// Controller ruling R14: a body in the real simulation reports an
    /// impact on almost every touching step, down to the near-zero speed of
    /// sitting still or breathing. Anything under 150 pt/s is ignored
    /// outright: no face, no `hurt`, and — critically — no schedule clear,
    /// so a constant stream of these can never interrupt a hop, a wiggle or
    /// a splat already under way. Only an impact that actually produces a
    /// reaction (splat, surprised, an ouch, or the hurt-ouch) clears the
    /// schedule, and only right before it schedules its own replacement.
    /// A real bonk into a wall or the Dock's side that stands between him
    /// and home. The far end of the other screen faces the Dock, so that
    /// hit does not count. Resting contact is slower than this and must
    /// not keep raising the hop. He backs up, then the next jump at the
    /// step is twice as high.
    private mutating func noteSideBump(_ impact: Impact, aimX: Double?, bodyX: Double) {
        guard !homeNow, impact.speed >= 150, abs(impact.normal.x) > 0.7 else { return }
        guard let aimX else { return }
        if (aimX - bodyX) * impact.normal.x > 0 { return }
        guard time - lastSideBumpAt > 0.18 else { return }
        lastSideBumpAt = time
        let away = impact.normal.x > 0 ? 1.0 : -1.0
        if retreatHopsLeft > 0 {
            // The far side of his run-up. Stop backing up and jump from here.
            if away * retreatSign < 0 { retreatHopsLeft = 0 }
            return
        }
        attemptBumped = true
        retreatSign = away
        retreatCovered = 0
        climbDoubles = min(climbDoubles + 1, 8)
        retreatHopsLeft = 3
    }

    @discardableResult
    private mutating func reactToImpact(_ impact: Impact, aimX: Double?, bodyX: Double) -> Bool {
        noteSideBump(impact, aimX: aimX, bodyX: bodyX)
        guard impact.speed >= 150 else { return false }
        // Controller ruling R16: while a splat is still running (flat, then
        // reforming), nothing short of a fresh splat-level landing gets a
        // reaction. Without this, a settling micro-bounce right after a
        // hard landing (still above the 150 pt/s floor) could wipe the
        // splat's own scheduled recovery before it finishes.
        if activity == .splat || activity == .reforming {
            guard impact.normal.y > 0.7, impact.speed > 1050 else { return false }
            return reactToLanding(speed: impact.speed)
        }
        if impact.normal.y > 0.7 {
            return reactToLanding(speed: impact.speed)
        } else if impact.normal.y < -0.7 {
            return reactToCeiling(speed: impact.speed)
        } else {
            return reactToWall(speed: impact.speed)
        }
    }

    @discardableResult
    private mutating func reactToLanding(speed: Double) -> Bool {
        if speed > 1050 {
            if time <= climbLandingUntil, speed <= climbLandingSpeed + 40 {
                return false
            }
            schedule.removeAll()
            reactToSplat()
            return true
        }
        if hurt {
            schedule.removeAll()
            face.show(.ouch, for: 0.9)
            hurt = false
            return true
        }
        if speed > 520 {
            schedule.removeAll()
            face.show(.surprised, for: 0.45)
            return true
        }
        return false
    }

    @discardableResult
    private mutating func reactToWall(speed: Double) -> Bool {
        var reacted = false
        if speed > 420 {
            schedule.removeAll()
            face.show(.ouch, for: 1.0)
            reacted = true
        }
        if speed > 850 {
            hurt = true
        }
        return reacted
    }

    @discardableResult
    private mutating func reactToCeiling(speed: Double) -> Bool {
        guard speed > 650 else { return false }
        schedule.removeAll()
        face.show(.ouch, for: 0.9)
        hurt = true
        return true
    }

    /// Flat for a short beat, then back to round. No upward stretch and no
    /// wiggle on the way up: he should be free to hop home once the splat ends.
    private mutating func reactToSplat() {
        activity = .splat
        hurt = false
        face.show(.dizzy, for: 0.55)
        poseGoal.squash = 0.45
        let t0 = time
        schedule.append(ScheduledEntry(time: t0 + 0.55, event: .setSquash(0)))
        schedule.append(ScheduledEntry(time: t0 + 0.55, event: .showFace(.ouch, 0.5)))
        schedule.append(ScheduledEntry(time: t0 + 0.55, event: .setActivity(.idle)))
        schedule.append(ScheduledEntry(time: t0 + 0.55, event: .setIdleTimer(0.8)))
    }

    // MARK: - Helpers

    private func computeCalm(_ input: MindInput) -> Bool {
        let activityCalm: Bool
        switch activity {
        case .idle, .lookingAround, .napping: activityCalm = true
        default: activityCalm = false
        }
        return activityCalm && input.isTouching && !input.isHeld && input.velocity.length < 8
    }

    private func velocityLook(_ v: Vec2) -> Vec2 {
        Vec2(clampValue(v.x / 500, -1, 1), clampValue(v.y / 500, -1, 1))
    }

    private func clampValue(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        min(max(v, lo), hi)
    }

    // MARK: - Schedule

    private struct ScheduledEntry: Sendable {
        var time: Double
        var event: ScheduledEvent
    }

    private enum ScheduledEvent: Sendable {
        case setSquash(Double)
        case setLean(Double)
        case setLook(Vec2)
        case showFace(FaceKind, Double)
        case setActivity(Activity)
        case setIdleTimer(Double)
        case beginWiggle
        case hopLand(height: Double, sideways: Double, job: HopJob)
        case maybeSecondHop(height: Double)
        /// The one-shot end of a duck's pop-back: squash to neutral, then idle.
        case endDuckPop(nextIdleTimer: Double)
    }

    /// Drops any pop-back still scheduled from a duck that just ended, so a
    /// pointer that returns to the Dock mid-pop can't be un-ducked later by
    /// a pop that was meant for the duck before it.
    private mutating func cancelPendingDuckPop() {
        schedule.removeAll { entry in
            if case .endDuckPop = entry.event { return true }
            return false
        }
    }

    private mutating func fireDueSchedule() -> Vec2 {
        guard !schedule.isEmpty else { return .zero }
        var due: [ScheduledEntry] = []
        var remaining: [ScheduledEntry] = []
        for entry in schedule {
            if entry.time <= time {
                due.append(entry)
            } else {
                remaining.append(entry)
            }
        }
        guard !due.isEmpty else { return .zero }
        due.sort { $0.time < $1.time }
        schedule = remaining
        var push = Vec2.zero
        for entry in due {
            push = push + fire(entry.event)
        }
        return push
    }

    private mutating func fire(_ event: ScheduledEvent) -> Vec2 {
        switch event {
        case .setSquash(let v):
            poseGoal.squash = v
        case .setLean(let v):
            poseGoal.lean = v
        case .setLook(let v):
            face.lookTarget = v
        case .showFace(let kind, let duration):
            face.show(kind, for: duration)
        case .setActivity(let a):
            activity = a
        case .setIdleTimer(let t):
            idleTimer = t
        case .endDuckPop(let nextIdleTimer):
            poseGoal.squash = 0
            activity = .idle
            idleTimer = nextIdleTimer
        case .beginWiggle:
            scheduleWiggleLean(from: time)
        case .hopLand(let height, let sideways, let job):
            poseGoal.squash = 0
            guard touching else { return .zero }
            let up = (2 * weight * max(height, 0)).squareRoot()
            if job == .home {
                climbLandingUntil = time + hopFlight(height: height) + 0.45
                climbLandingSpeed = up + 150
            }
            return Vec2(sideways, up)
        case .maybeSecondHop(let height):
            guard touching, activity == .hopping else { return .zero }
            beginHop(height: height)
        }
        return .zero
    }
}
