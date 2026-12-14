import Foundation

/// Where the shadow meets a surface under the slime.
public struct ShadowState: Sendable {
    public var groundY: Double
    public var centerX: Double
    public var width: Double
    /// Gap between the outline's lowest point and the ground.
    /// Zero when he is sitting. The centroid is higher, inside the body.
    public var heightAbove: Double
    /// 1 on the open Dock. Fades to 0 at a rounded end so the oval is not cut in half.
    public var fade: Double

    public init(groundY: Double, centerX: Double, width: Double, heightAbove: Double, fade: Double = 1) {
        self.groundY = groundY
        self.centerX = centerX
        self.width = width
        self.heightAbove = heightAbove
        self.fade = fade
    }
}

/// One frame of everything the renderer draws. Coordinates are global, y up.
public struct RenderState: Sendable {
    public var outline: [Vec2]
    public var bounds: Box
    public var centroid: Vec2
    public var radius: Double
    /// Whole-body speed, used to leave more picture room in front of him.
    public var velocity: Vec2 = .zero
    public var face: FaceLayout
    public var blink: Double
    public var sheen: Vec2
    public var sheenNormal: Vec2
    public var shadow: ShadowState?
    /// Which face the eyes draw, filled from the mind every frame.
    public var faceKind: FaceKind
    /// 0 to 1, how far through a swap to a new face every eye shape is right now; squeezes every shape shut.
    public var faceSwap: Double
    /// Seconds of animation time, for faces that move on their own (the star's twinkle, the spiral's spin).
    public var faceTime: Double
    /// The little glyphs and hearts floating around his head, if his current face has any.
    public var props: [Prop] = []

    public init(
        outline: [Vec2],
        bounds: Box,
        centroid: Vec2,
        radius: Double,
        velocity: Vec2 = .zero,
        face: FaceLayout,
        blink: Double,
        sheen: Vec2,
        sheenNormal: Vec2,
        shadow: ShadowState?,
        faceKind: FaceKind = .content,
        faceSwap: Double = 0,
        faceTime: Double = 0,
        props: [Prop] = []
    ) {
        self.outline = outline
        self.bounds = bounds
        self.centroid = centroid
        self.radius = radius
        self.velocity = velocity
        self.face = face
        self.blink = blink
        self.sheen = sheen
        self.sheenNormal = sheenNormal
        self.shadow = shadow
        self.faceKind = faceKind
        self.faceSwap = faceSwap
        self.faceTime = faceTime
        self.props = props
    }
}

/// How fast the overlay should draw while a clip or a blend is on screen.
/// The desktop still draws both at `PresentationRate`. A moving clip just
/// means the body itself is changing, so a still frame cannot be reused.
public enum ClipFramePace: Sendable, Equatable {
    case calm
    case moving
}

/// What the pet asks the display link for while the body is live.
///
/// Recordings are 60 fps, so that is the preferred rate. The ceiling is 60
/// as well: a 120 Hz screen must not be asked to draw him twice as often.
/// The floor stays at 30, and it is never equal to 60: on a 59.94 Hz screen
/// a floor of exactly 60 makes the link go silent and he freezes.
public enum PresentationRate {
    public static let minimum: Float = 30
    public static let preferred: Float = 60
    /// Drifting marks (the sleep z's, tears, sweat) while the body is a still picture.
    public static let propFrames: Float = 15

    public static func range(screenHz: Float) -> (minimum: Float, maximum: Float, preferred: Float) {
        let hz = screenHz > 1 ? screenHz : preferred
        let want = min(preferred, hz)
        return (min(minimum, want), want, want)
    }
}

/// How the overlay should spend the next moment.
/// `animate` keeps the display link at that rate. `sleep` pauses it.
public enum DisplayBudget: Equatable, Sendable {
    case animate(fps: Float)
    case sleep(seconds: Double)
}

/// Fixed-step soft body, plus the snapshot and hit test the overlay uses.
public final class SlimeSimulation {
    public private(set) var lastStepCount = 0
    /// His own personality and reactions. Read-only outside the module; tests
    /// reach into it (`@testable`) to check activity, pose and face directly.
    public private(set) var mind: SlimeMind

    private var world: WorldGeometry
    private var body: SoftBody
    private var pointer: Vec2?
    private var accumulator = 0.0
    /// Inner solver passes per 1/120 s step. The app leaves this at 10.
    /// The CPU study sets it to compare cheaper steps.
    var solverPasses = SoftBody.substeps
    /// Which parts of the body run at full strength. The app uses the defaults.
    var solverRecipe = SolverRecipe()
    /// Test-only: the mind push from the last physics substep in the most
    /// recent `advance`. `hadMindPushDuringLastAdvance` is true if any
    /// substep in that frame applied a non-zero push.
    private(set) var lastMindPush: Vec2 = .zero
    private(set) var hadMindPushDuringLastAdvance = false
    /// How many times `SoftBody.step` has run. A clip does not add to this.
    public private(set) var physicsSteps = 0
    /// Plays one move at a time while the speakers have a beat.
    var dance = MusicDance()
    /// The sample drawn on the last advance, when a dance owned the picture.
    private(set) var lastDance: DanceSample?
    private var hearing = false
    private var beat = 0.5
    private var drive = 0.0
    private var weight = 1.0
    /// 0 on a hit. Negative until the speakers have a hit.
    private var phase = -1.0
    /// Seconds since the speakers last gave a kick on the beat. 0 when unknown.
    private var sinceKick = 0.0
    /// Skin from the moment a dance began, relative to the centroid.
    /// Reused for the whole phrase so a hop cannot recapture mid-air.
    private var danceSeat: DanceSeat?
    /// The snug sit from the last settle, so a dance never freezes a splat or a stretch.
    private var restLocal: [Vec2] = []
    private var restAspect = 0.0
    /// Live skin at the moment the dance begins, blended into the sit.
    private var danceFrom: [Vec2]?
    private var danceBlend = 1.0
    private var clipLibrary: ClipLibrary?
    private var chooser = ClipChooser(seed: 1)
    private var clipMode: ClipMode = .physics
    private var calmSitTime = 0.0
    private var worldMoved = false

    private static let clipReturnDelay = 0.5
    private static let clipBlendDuration = 0.2
    /// How often a playing clip rechecks the Dock. The picture is every frame.
    private static let dockProbeInterval = 0.2
    /// One callback never skips more than this much of a recording. A stalled
    /// display link holds the pose instead of flipping ahead. Steady 60 fps
    /// frames are shorter, so they still play at the recorded speed.
    private static let maxPresentedClipStep = 1.0 / 30.0
    private var clipClock = 0.0
    /// Dock contact and horizontal seat from the moment physics handed him
    /// to a clip. Later takes reuse it, so a wandering centroid cannot lift
    /// him off the bar or walk him along it.
    private var sitAnchor: SitAnchor?
    private var dockProbeUntil = -1.0
    private var dockProbe = (sitting: false, overlapping: false)
    private var outlineGeneration = 0
    private var cachedOutlineGeneration = -1
    private var cachedOutline: [Vec2] = []
    /// Skin the cached outline was built from. A clip frame that is still
    /// this pose does not rebuild the curve.
    private var outlinedPositions: [Vec2] = []
    /// Last picture handed to the overlay. Reused while the skin and the
    /// face would draw the same pixels, so a still frame skips the shadow cast.
    private var cachedPicture: RenderState?
    private var cachedStamp: PictureStamp?
    /// Where the shine sat on the body last frame, relative to the centroid.
    /// A bright spot far from this (the other fist of a pump) does not steal it.
    private var sheenLocal: Vec2?

    private static let stepDuration = 1.0 / 120.0
    private static let maxSteps = 12
    private static let light = Vec2(-0.55, 0.83)
    private static let shadowStep = 2.0
    private static let shadowReach = 2000.0
    private static let outlineSubdivisions = 3
    private static let boundsPad = 0.8

    public init(
        world: WorldGeometry,
        radius: Double = 26,
        seed: UInt64 = .random(in: 0 ... UInt64.max),
        params: SoftBodyParams = .init()
    ) {
        self.world = world
        self.body = SoftBody(center: .zero, radius: radius, params: params)
        self.mind = SlimeMind(seed: seed)
        placeOnDock()
    }

    /// Where the pointer is right now, in world coordinates, or `nil` away
    /// from him entirely. Read by the mind every physics step (petting,
    /// watching, ducking on the Dock).
    public func setPointer(_ p: Vec2?) {
        pointer = p
    }

    /// Latest word from the speakers. `advance` reads it. A non-positive beat is ignored.
    /// `drive` is how hard the kick is, from 0 to 1. `phase` is 0 on a hit, or -1 when unknown.
    /// `weight` is how full the music is. 1 is usual. A chorus sits higher.
    /// `sinceKick` is how long ago the last kick on the beat came, or 0 when
    /// the caller cannot tell. A recorded dance ends soon after a missed kick.
    public func hear(
        hearing: Bool,
        beat: Double,
        drive: Double = 0,
        phase: Double = -1,
        weight: Double = 1,
        sinceKick: Double = 0
    ) {
        self.hearing = hearing
        self.sinceKick = sinceKick.isFinite ? max(0, sinceKick) : 0
        if beat.isFinite, beat > 0 {
            self.beat = beat
        }
        self.drive = drive.isFinite ? min(1, max(0, drive)) : 0
        self.phase = phase.isFinite ? phase : -1
        self.weight = weight.isFinite ? min(1.5, max(0.75, weight)) : 1
    }

    /// Settled and quiet: an idle, lookingAround or napping body, resting,
    /// not held. Speech bubbles and similar quiet behavior gate on this.
    public var isCalm: Bool { mind.isCalm }

    /// True while something (a mind rule, a test) is holding him squashed
    /// down, duck-style.
    public var isDucking: Bool { mind.isDucking }

    /// Test-only: forces the idle mix to start a specific action (a hop, a nap, ...)
    /// right now, instead of waiting for the picker.
    func startIdle(_ action: SlimeMind.IdleAction) {
        mind.start(action)
    }

    /// Tests and perf bench: whole-body speed after the latest advance.
    var meanSpeed: Double { body.velocity.length }

    /// The motion numbers. Replacing them does not rebuild his body.
    public var tuning: SoftBodyParams {
        get { body.params }
        set { body.params = newValue }
    }

    /// Seats him on the middle of the Dock's solid top, or on the floor of
    /// screen 0, and lets him settle there unseen so he starts snug and still.
    public func placeOnDock() {
        let seat: Vec2
        if let dock = world.dock {
            seat = Vec2(dock.box.center.x, dock.box.maxY - dock.sink)
        } else if let screen = world.screens.first {
            seat = Vec2(screen.center.x, screen.minY)
        } else {
            return
        }
        seatAndSettle(on: seat)
        mind.reset()
    }

    /// Test-only: seats him on whatever surface is straight below `seat`
    /// (the floor, a screen edge, or the Dock), the same way `placeOnDock`
    /// does, and resets the mind. Controller ruling R3.
    func place(at seat: Vec2) {
        guard let contact = surfaceBelow(seat) else { return }
        seatAndSettle(on: contact.position)
        mind.reset()
    }

    private func seatAndSettle(on seat: Vec2) {
        dropDance()
        let radius = body.radius
        let params = body.params
        let center = Vec2(seat.x, seat.y + radius + SoftBody.contactGap)
        body = SoftBody(center: center, radius: radius, params: params)
        body.recipe = solverRecipe
        body.settle(seconds: 1.5, world: world)
        let box = body.bounds
        restAspect = box.height / max(box.width, 1)
        let seated = body.centroid
        restLocal = body.positions.map { $0 - seated }
        skinChanged()
    }

    /// The first surface straight below `seat`, sampled every 2 pt up to
    /// 2000 pt (the same reach `castShadow` uses).
    private func surfaceBelow(_ seat: Vec2) -> Contact? {
        let count = Int(Self.shadowReach / Self.shadowStep)
        for step in 0 ... count {
            let sample = Vec2(seat.x, seat.y - Double(step) * Self.shadowStep)
            if let contact = world.resolve(sample) { return contact }
        }
        return nil
    }

    /// Swaps the world. If his centroid is already off every new screen, reseat him
    /// on the Dock (or the floor of screen 0). Otherwise keep every particle inside.
    /// A real move wakes physics. A one-point Dock jitter does not, or a clip
    /// could never stay on while the bar reports a slightly new frame.
    public func setWorld(_ w: WorldGeometry) {
        let previous = world
        let centroidInside = w.screens.contains { $0.contains(body.centroid) }
        world = w
        if !centroidInside {
            noteWorldWake()
            placeOnDock()
            return
        }
        for index in body.positions.indices {
            body.positions[index] = w.clampToWorld(body.positions[index])
        }
        let inside = w.screens.contains { $0.contains(body.centroid) }
        if !inside {
            noteWorldWake()
            placeOnDock()
            return
        }
        skinChanged()
        if worldChangeWakes(from: previous, to: w) {
            noteWorldWake()
            mind.reset()
        }
    }

    private func noteWorldWake() {
        worldMoved = true
        calmSitTime = 0
        if isPlayingClip { leaveClip() }
        dropDance()
    }

    /// Screens changed, the bar actually slid, or the new solid is already
    /// inside him. A wider bar from magnified icons at the far end is not a
    /// move: both ends shift apart, he is still over the bar, and it is not
    /// biting him. Waking for that drop would start live physics for the
    /// whole shake.
    private func worldChangeWakes(from old: WorldGeometry, to new: WorldGeometry) -> Bool {
        if old.screens != new.screens { return true }
        switch (old.dock, new.dock) {
        case (nil, nil):
            return false
        case let (before?, after?):
            if abs(before.box.minY - after.box.minY) > 12
                || abs(before.box.maxY - after.box.maxY) > 12
                || abs(before.sink - after.sink) > 2
            {
                return true
            }
            // A pinned sit would float over a lower top. A one-point jitter is not a drop.
            if before.solidBox.maxY - after.solidBox.maxY > 1.5 { return true }
            let dMin = after.box.minX - before.box.minX
            let dMax = after.box.maxX - before.box.maxX
            let slid = abs(dMin - dMax) <= 12 && (abs(dMin) > 12 || abs(dMax) > 12)
            if slid { return true }
            let x = body.centroid.x
            if x <= after.box.minX || x >= after.box.maxX { return true }
            return dockContact(body.positions).overlapping
        default:
            return true
        }
    }

    /// Steps physics at 1/120 s. At most 12 steps; leftover time is dropped.
    ///
    /// The pointer hit test needs his smoothed outline, which is too much to
    /// recompute every physics step (the 2% CPU budget). It is computed at
    /// most once here, per frame, and reused for every step inside it.
    public func advance(frameDt: Double) {
        guard frameDt.isFinite, frameDt > 0 else {
            lastStepCount = 0
            return
        }
        accumulator += frameDt
        body.flushDrag(frameDt: frameDt)
        hadMindPushDuringLastAdvance = false
        lastMindPush = .zero

        if playAnyDanceFrame(frameDt: frameDt) {
            accumulator = 0
            lastStepCount = 0
            worldMoved = false
            return
        }

        let pointerOnBody = pointer.map { hitTest($0) } ?? false
        let pointerInDock = pointer.flatMap { world.dock?.box.contains($0) } ?? false

        if playClipFrame(
            frameDt: frameDt,
            pointerOnBody: pointerOnBody,
            pointerInDock: pointerInDock
        ) {
            accumulator = 0
            lastStepCount = 0
            worldMoved = false
            return
        }

        var steps = 0
        while steps < Self.maxSteps, accumulator >= Self.stepDuration {
            stepMind(pointerOnBody: pointerOnBody, pointerInDock: pointerInDock)
            if body.isGrabbed, hearing, phase >= 0 {
                let lift = 0.5 + 0.5 * Darwin.cos(2 * .pi * phase)
                var pose = body.pose
                pose.squash = min(0.42, pose.squash + 0.10 * lift)
                body.pose = pose.clamped()
            }
            body.recipe = solverRecipe
            body.step(dt: Self.stepDuration, world: world, substeps: solverPasses)
            physicsSteps += 1
            accumulator -= Self.stepDuration
            steps += 1
            noteCalmSit(Self.stepDuration)
        }
        if steps == Self.maxSteps {
            accumulator = 0
        }
        lastStepCount = steps
        if steps > 0 { skinChanged() }
        maybeBeginClip()
        worldMoved = false
    }

    /// One physics step's worth of mind: build its input from the body's
    /// state after the previous step, step it, then hand its output to the
    /// body before `body.step` runs.
    private func stepMind(pointerOnBody: Bool, pointerInDock: Bool) {
        let home = homeReading(centroid: body.centroid, touching: body.isTouching)
        let input = MindInput(
            dt: Self.stepDuration,
            radius: body.radius,
            weight: body.params.weight,
            centroid: body.centroid,
            velocity: body.velocity,
            isHeld: body.isGrabbed,
            isTouching: body.isTouching,
            onDock: body.contactCount(kind: .dock) > 0,
            impact: body.lastImpact,
            pointer: pointer,
            pointerOnBody: pointerOnBody,
            pointerInDock: pointerInDock,
            atHome: home.atHome,
            dockTarget: home.target,
            dockWalkMinX: home.minX,
            dockWalkMaxX: home.maxX
        )
        let out = mind.step(
            input,
            drivesBody: !recordingDance,
            drivesIdle: clipLibrary?.hasSeatedClip != true
        )
        var push = out.push
        var pose = out.pose
        var nudges: [Nudge] = out.nudge.map { [$0] } ?? []
        if var driver = muscles {
            let fired = driver.step(dt: Self.stepDuration, radius: body.radius, gravity: body.params.weight)
            muscles = driver
            pose = fired.pose
            push = push + fired.push
            nudges += fired.nudges
        }
        lastMindPush = push
        if push != .zero {
            hadMindPushDuringLastAdvance = true
            body.push(push)
        }
        body.pose = pose
        for nudge in nudges {
            body.nudge(index: nudge.index, speed: nudge.speed)
        }
    }

    /// The muscles playing into the soft body. Only the studio and tests
    /// set this. The pose it asks for replaces the mind's pose.
    var muscles: MuscleDriver?
    /// True while the studio records a dance take: the mind keeps the face
    /// but does not breathe, hop, nudge or pick idle actions.
    private(set) var recordingDance = false

    /// Clears the mind and starts a muscle score, for the studio's next
    /// dance take. Idle actions and breathing cannot leak into the take.
    func prepareDanceTake(_ score: MuscleScore, period: Double, strength: Double) {
        mind.reset()
        recordingDance = true
        muscles = MuscleDriver(score: score, period: period, strength: strength)
    }

    /// Back to the mind alone.
    func finishDanceTake() {
        recordingDance = false
        muscles = nil
    }

    public var renderState: RenderState {
        let face = mind.face
        let followsTime = face.kind.pictureFollowsTime || face.kind.propsFollowTime
        let stamp = PictureStamp(
            skin: outlineGeneration,
            kind: face.kind,
            blink: face.blink,
            lookX: face.look.x,
            lookY: face.look.y,
            spread: face.spread,
            swap: face.swap,
            time: followsTime ? mind.time : nil
        )
        if stamp == cachedStamp, let cachedPicture { return cachedPicture }
        let built = makePicture()
        cachedPicture = built
        cachedStamp = stamp
        return built
    }

    private struct PictureStamp: Equatable {
        var skin: Int
        var kind: FaceKind
        var blink: Double
        var lookX: Double
        var lookY: Double
        var spread: Double
        var swap: Double
        var time: Double?
    }

    private func makePicture() -> RenderState {
        let outline = smoothedOutline()
        let tight = bounds(of: outline)
        let pad = Self.boundsPad * body.radius
        let expanded = Box(
            tight.minX - pad,
            tight.minY - pad,
            tight.maxX + pad,
            tight.maxY + pad
        )
        let centroid = body.centroid
        let (sheen, sheenNormal) = sheenPoint(on: outline, around: centroid)
        let face = FaceLayout.fit(outline: outline, radius: body.radius, look: mind.face.look, spread: mind.face.spread)
        let fade = 1 - mind.face.swap
        let props = PropLayout.props(kind: mind.face.kind, time: mind.time, outline: tight, face: face, radius: body.radius)
            .map { prop in
                var faded = prop
                faded.alpha *= fade
                return faded
            }
        return RenderState(
            outline: outline,
            bounds: expanded,
            centroid: centroid,
            radius: body.radius,
            velocity: body.velocity,
            face: face,
            blink: mind.face.blink,
            sheen: sheen,
            sheenNormal: sheenNormal,
            shadow: castShadow(from: centroid, outlineBounds: tight),
            faceKind: mind.face.kind,
            faceSwap: mind.face.swap,
            faceTime: mind.time,
            props: props
        )
    }

    /// True only on his body, and never over the Dock's frame.
    public func hitTest(_ p: Vec2) -> Bool {
        if let dock = world.dock, dock.box.contains(p) {
            return false
        }
        let pad = 0.3 * body.radius
        let b = body.bounds
        let shell = Box(b.minX - pad, b.minY - pad, b.maxX + pad, b.maxY + pad)
        guard shell.contains(p) else { return false }
        return contains(p, outline: smoothedOutline())
    }

    public func grab(at p: Vec2) -> Bool {
        let grabbed = body.grab(at: p)
        if grabbed {
            if isPlayingClip {
                // The skin is already the frame on screen, so the hold starts there.
                leaveClip()
            }
            // The hold is on the picture he is showing. Keep that skin for physics.
            dropDance()
        }
        return grabbed
    }

    public func drag(to target: Vec2) {
        body.drag(to: target)
    }

    public func release() {
        body.release()
    }

    public var isPlayingClip: Bool {
        if case .physics = clipMode { return false }
        return true
    }

    var isGrabbed: Bool { body.isGrabbed }

    /// What the display link should do right now.
    /// A still calm clip sleeps until the next blink or the end of the take.
    /// Marks that drift on their own wake often enough to keep moving.
    /// A moving clip draws at 30. Live physics draws at 60.
    public var displayBudget: DisplayBudget {
        guard isPlayingClip else { return .animate(fps: PresentationRate.preferred) }
        if case .blend = clipMode { return .animate(fps: PresentationRate.minimum) }
        switch clipPace {
        case .moving:
            return .animate(fps: PresentationRate.minimum)
        case .calm:
            if pointerIsWatched || mind.face.kind.pictureFollowsTime {
                return .animate(fps: PresentationRate.minimum)
            }
            if mind.face.stillPictureDelay == 0 {
                return .animate(fps: PresentationRate.minimum)
            }
            var gap = timeRemainingInClip
            if mind.face.kind.propsFollowTime {
                gap = min(gap, 1.0 / Double(PresentationRate.propFrames))
            }
            if let delay = mind.face.stillPictureDelay {
                gap = min(gap, delay)
            }
            return sleepBudget(gap)
        case nil:
            return .animate(fps: PresentationRate.preferred)
        }
    }

    /// The display link runs faster when the cursor moves anywhere on the
    /// screen. That is only worth it while he is watching or being held.
    /// A far cursor uses a steady timer instead, so shaking it cannot
    /// spend frames he does not need.
    public var wantsVSync: Bool {
        body.isGrabbed || pointerMatters()
    }

    /// Draw rate while a clip or blend owns the skin. Nil means physics,
    /// and the overlay keeps its own active and calm rates.
    public var clipPace: ClipFramePace? {
        if case .dance = clipMode { return .moving }
        switch clipAction {
        case .stayStill, .lookAround, .nap:
            return .calm
        case .wiggle, .happyBounce, .excitedHop:
            return .moving
        case nil:
            return nil
        }
    }

    private var clipAction: ClipAction? {
        switch clipMode {
        case .physics:
            return nil
        case .clip(let play):
            return play.action
        case .blend(let blend):
            return blend.action
        case .dance:
            return nil
        }
    }

    private var pointerIsWatched: Bool {
        guard let pointer else { return false }
        return (pointer - body.centroid).length <= SlimeMind.watchReach
    }

    /// True when the pointer should change anything: the eyes, a pet, or a Dock hop.
    /// Movement farther away than that is ignored, and it does not start the physics.
    public func pointerMatters() -> Bool {
        guard let pointer else { return false }
        if (pointer - body.centroid).length <= SlimeMind.watchReach { return true }
        guard let dock = world.dock, dock.box.contains(pointer) else { return false }
        return abs(body.centroid.x - pointer.x) < body.radius * 8
    }

    private var timeRemainingInClip: Double {
        switch clipMode {
        case .physics:
            return 0
        case .clip(let play):
            return max(0, play.take.duration - play.time)
        case .blend(let blend):
            return max(0, Self.clipBlendDuration - blend.age)
        case .dance:
            return 0
        }
    }

    /// A gap shorter than one calm frame is not worth parking the link.
    private func sleepBudget(_ seconds: Double) -> DisplayBudget {
        if seconds < 1.0 / Double(PresentationRate.minimum) {
            return .animate(fps: PresentationRate.minimum)
        }
        return .sleep(seconds: seconds)
    }

    /// A calm sit may jump to the next blink or the end of the take.
    /// A blend or a moving clip never skips more than one 30 fps step,
    /// so a late callback cannot fast-forward a wiggle.
    private func presentedStep(_ frameDt: Double, action: ClipAction, blending: Bool) -> Double {
        if blending { return min(frameDt, Self.maxPresentedClipStep) }
        switch action {
        case .stayStill, .lookAround, .nap:
            return frameDt
        case .wiggle, .happyBounce, .excitedHop:
            return min(frameDt, Self.maxPresentedClipStep)
        }
    }

    var skinPositions: [Vec2] { body.positions }
    var skinVelocities: [Vec2] { body.velocities }
    var skinCentroid: Vec2 { body.centroid }
    var touchingDock: Bool { body.contactCount(kind: .dock) > 0 }

    /// Loads the clip library. Empty clip cards are ignored by the chooser,
    /// so physics keeps running until the studio has recorded takes.
    public func useClips(_ library: ClipLibrary, seed: UInt64) {
        clipLibrary = library
        chooser = ClipChooser(seed: seed)
        danceDirector = DanceDirector(cards: library.cards, seed: seed)
        danceExits = [:]
        calmSitTime = 0
        if isPlayingClip { leaveClip() }
    }

    func installSkin(positions: [Vec2], velocities: [Vec2]) {
        adoptClip(positions, velocities)
    }

    func stepBody(times: Int) {
        for _ in 0 ..< times {
            body.step(dt: Self.stepDuration, world: world, substeps: solverPasses)
        }
    }

    func frozenClip(repeats: Int = 180, velocities: [Vec2]? = nil) -> ClipTake {
        let home = body.centroid
        let frame = ClipFrame(
            positions: body.positions.map { $0 - home },
            velocities: velocities ?? body.velocities
        )
        return ClipTake(name: "frozen", frames: Array(repeating: frame, count: repeats))
    }

    /// Clears the mind and starts one idle action, for the studio's next take.
    func prepareIdleTake(_ action: ClipAction) {
        mind.reset()
        mind.start(action.idleAction)
    }

    /// Plants a take on his current seat. Tests use this so they do not have
    /// to wait out the calm delay.
    func playClip(_ take: ClipTake, action: ClipAction = .stayStill) {
        let seat = body.centroid
        let sample = take.placed(at: seat, time: 0)
        adoptClip(sample.positions, sample.velocities)
        let belly = sample.positions.map(\.y).min() ?? seat.y
        sitAnchor = SitAnchor(x: seat.x, contactY: belly)
        clipMode = .clip(PlayingClip(
            take: take,
            action: action,
            time: 0,
            seat: seat,
            faceAnnounced: true
        ))
        mind.showClip(action.idleAction, seconds: take.duration)
    }

    private struct PlayingClip {
        var take: ClipTake
        var action: ClipAction
        var time: Double
        var seat: Vec2
        var faceAnnounced: Bool
    }

    private struct BlendingClip {
        var fromPositions: [Vec2]
        var fromVelocities: [Vec2]
        var take: ClipTake
        var action: ClipAction
        var seat: Vec2
        var age: Double
        var faceAnnounced: Bool
    }

    private enum ClipMode {
        case physics
        case clip(PlayingClip)
        case blend(BlendingClip)
        /// A recorded dance move, played on the beat.
        case dance(DancingClip)
    }

    /// True when this display frame was drawn from a clip. False means the
    /// caller should run physics from the skin as it stands.
    private func playClipFrame(frameDt: Double, pointerOnBody: Bool, pointerInDock: Bool) -> Bool {
        switch clipMode {
        case .physics:
            return false
        case .dance:
            // Only the dance path plays a dance. Anything else hands him to physics.
            leaveClip()
            return false
        case .blend(var blend):
            clipClock += frameDt
            let step = presentedStep(frameDt, action: blend.action, blending: true)
            if clipShouldWake(body.positions) {
                leaveClip()
                return false
            }
            let announce = !blend.faceAnnounced
            blend.faceAnnounced = true
            blend.age += step
            let amount = min(1, blend.age / Self.clipBlendDuration)
            let clipTime = min(blend.age, max(0, blend.take.duration - 1.0 / Double(max(blend.take.fps, 1))))
            let sample = blend.take.placed(at: blend.seat, time: clipTime)
            adoptClip(
                mix(blend.fromPositions, sample.positions, amount),
                mix(blend.fromVelocities, sample.velocities, amount)
            )
            if amount >= 1 {
                clipMode = .clip(PlayingClip(
                    take: blend.take,
                    action: blend.action,
                    time: clipTime,
                    seat: blend.seat,
                    faceAnnounced: true
                ))
            } else {
                clipMode = .blend(blend)
            }
            stepClipMind(
                frameDt: step,
                action: blend.action,
                seconds: blend.take.duration,
                announce: announce,
                pointerOnBody: pointerOnBody,
                pointerInDock: pointerInDock
            )
            if mind.wantsToWalk {
                leaveClip()
                return false
            }
            return true
        case .clip(var play):
            let step = presentedStep(frameDt, action: play.action, blending: false)
            if clipShouldWake(body.positions) {
                leaveClip()
                return false
            }
            let nextTime = play.time + step
            if play.take.duration <= 0 || nextTime >= play.take.duration {
                let used = min(step, max(0, play.take.duration - play.time))
                clipClock += used
                if let picked = pickSeatedClip() {
                    beginBlend(card: picked.card, take: picked.take)
                    return playClipFrame(
                        frameDt: max(0, frameDt - used),
                        pointerOnBody: pointerOnBody,
                        pointerInDock: pointerInDock
                    )
                }
                leaveClip()
                return false
            }
            clipClock += frameDt
            let sample = play.take.placed(at: play.seat, time: nextTime)
            adoptClip(sample.positions, sample.velocities)
            let announce = !play.faceAnnounced
            play.faceAnnounced = true
            play.time = nextTime
            clipMode = .clip(play)
            stepClipMind(
                frameDt: step,
                action: play.action,
                seconds: play.take.duration,
                announce: announce,
                pointerOnBody: pointerOnBody,
                pointerInDock: pointerInDock
            )
            if mind.wantsToWalk {
                leaveClip()
                return false
            }
            return true
        }
    }

    private func maybeBeginClip() {
        guard case .physics = clipMode else { return }
        guard calmSitTime >= Self.clipReturnDelay, canSitForClip() else { return }
        guard let picked = pickSeatedClip() else { return }
        beginBlend(card: picked.card, take: picked.take)
    }

    private func beginBlend(card: ClipCard, take: ClipTake) {
        guard let action = card.action else { return }
        captureSitAnchor()
        clipMode = .blend(BlendingClip(
            fromPositions: body.positions,
            fromVelocities: body.velocities,
            take: take,
            action: action,
            seat: pinnedSeat(for: take),
            age: 0,
            faceAnnounced: false
        ))
    }

    /// The belly and the horizontal seat, fixed for one continuous sit.
    private struct SitAnchor {
        var x: Double
        var contactY: Double
    }

    private func captureSitAnchor() {
        guard sitAnchor == nil else { return }
        let belly = body.positions.map(\.y).min() ?? body.centroid.y
        sitAnchor = SitAnchor(x: body.centroid.x, contactY: belly)
    }

    /// Places the take's landed belly on the Dock contact from the start of
    /// this sit, and keeps the horizontal seat he had then.
    private func pinnedSeat(for take: ClipTake) -> Vec2 {
        guard let sitAnchor else { return body.centroid }
        return Vec2(sitAnchor.x, sitAnchor.contactY - take.restingBelly)
    }

    private func pickSeatedClip() -> (card: ClipCard, take: ClipTake)? {
        guard let library = clipLibrary else { return nil }
        guard let card = chooser.pick(
            from: library,
            situation: .leftAlone,
            napAllowed: mind.allowsNap
        ),
              card.kind == .clip,
              card.action != nil,
              let take = chooser.pickTake(from: card)
        else { return nil }
        chooser.noteClip(card.name)
        return (card, take)
    }

    private func leaveClip() {
        guard isPlayingClip else { return }
        if case .dance = clipMode {
            dance = MusicDance()
        }
        clipMode = .physics
        calmSitTime = 0
        dockProbeUntil = -1
        sitAnchor = nil
        mind.finishClip()
    }

    private func adoptClip(_ positions: [Vec2], _ velocities: [Vec2]) {
        body.adopt(positions: positions, velocities: velocities)
        guard positions.count == outlinedPositions.count else {
            skinChanged(keeping: positions)
            return
        }
        for (before, after) in zip(outlinedPositions, positions) {
            let dx = before.x - after.x
            let dy = before.y - after.y
            if dx * dx + dy * dy > 0.04 * 0.04 {
                skinChanged(keeping: positions)
                return
            }
        }
    }

    /// `keeping` is the pose the new outline belongs to. Physics and reseats
    /// pass nothing, so the next clip frame rebuilds instead of reusing a
    /// curve from before the body was live.
    private func skinChanged(keeping positions: [Vec2] = []) {
        outlineGeneration += 1
        outlinedPositions = positions
    }

    private func noteCalmSit(_ dt: Double) {
        if canSitForClip() {
            calmSitTime += dt
        } else {
            calmSitTime = 0
        }
    }

    private func canSitForClip() -> Bool {
        guard clipLibrary?.hasSeatedClip == true else { return false }
        if body.isGrabbed || worldMoved || mind.wantsToWalk { return false }
        if !stillSeated(body.positions) { return false }
        if pointerPushesDock(body.positions) { return false }
        return mind.isCalm
    }

    private func clipShouldWake(_ points: [Vec2]) -> Bool {
        if body.isGrabbed || worldMoved { return true }
        let contact = playbackDock(points)
        if contact.overlapping { return true }
        if pointerPushes(contact) { return true }
        return false
    }

    /// The Dock probe is the costly part of a clip frame. The picture does not
    /// need it 30 times a second. A grab is still checked every frame.
    private func playbackDock(_ points: [Vec2]) -> (sitting: Bool, overlapping: Bool) {
        if clipClock < dockProbeUntil { return dockProbe }
        dockProbe = dockContact(points)
        dockProbeUntil = clipClock + Self.dockProbeInterval
        return dockProbe
    }

    private func pointerPushes(_ contact: (sitting: Bool, overlapping: Bool)) -> Bool {
        guard let pointer, !body.isGrabbed else { return false }
        guard let dock = world.dock, dock.box.contains(pointer) else { return false }
        guard contact.sitting, !contact.overlapping else { return false }
        return abs(body.centroid.x - pointer.x) < body.radius * 8
    }

    private func stillSeated(_ points: [Vec2]) -> Bool {
        let contact = dockContact(points)
        return contact.sitting && !contact.overlapping
    }

    private func pointerPushesDock(_ points: [Vec2]) -> Bool {
        guard let pointer, !body.isGrabbed else { return false }
        guard let dock = world.dock, dock.box.contains(pointer) else { return false }
        let contact = dockContact(points)
        guard contact.sitting, !contact.overlapping else { return false }
        return abs(body.centroid.x - pointer.x) < body.radius * 8
    }

    /// Home is the flat top, from `onDockShelf`, with his center above that top.
    /// The target and the stroll span are inset by about 2.5 radii so a hop
    /// stops short of either end.
    private func homeReading(centroid: Vec2, touching: Bool) -> (
        atHome: Bool, target: Vec2?, minX: Double?, maxX: Double?
    ) {
        guard let dock = world.dock else { return (false, nil, nil, nil) }
        let solid = dock.solidBox
        let inset = min(max(body.radius * 2.5, 0), max(0, solid.width * 0.5 - 0.5))
        let minX = solid.minX + inset
        let maxX = solid.maxX - inset
        let lo = min(minX, maxX)
        let hi = max(minX, maxX)
        let x = min(max(centroid.x, lo), hi)
        let onTop = world.onDockShelf(centroid) && centroid.y >= solid.maxY - 1 && touching
        return (onTop, Vec2(x, solid.maxY), lo, hi)
    }

    private func dockContact(_ points: [Vec2]) -> (sitting: Bool, overlapping: Bool) {
        guard let dock = world.dock, !points.isEmpty else { return (false, false) }
        let span = dock.box
        var sum = Vec2.zero
        for point in points { sum = sum + point }
        let center = sum / Double(points.count)
        // He often rests on the screen floor just above the reported Dock
        // solid. That is still his seat: his center is over the bar.
        let overBar = center.x > span.minX && center.x < span.maxX
        var sitting = 0
        var overlapping = false
        let sittingGap = SoftBody.contactGap + 1.5
        for point in points {
            let probe = world.slimeDistance(point)
            if probe.kind == .dock, probe.distance < -1.5 { overlapping = true }
            let supported = probe.kind == .dock || probe.kind == .floor
            if supported, probe.distance < sittingGap, probe.distance > -1.5 {
                sitting += 1
            }
        }
        return (overBar && sitting >= 2, overlapping)
    }

    private func stepClipMind(
        frameDt: Double,
        action: ClipAction,
        seconds: Double,
        announce: Bool,
        pointerOnBody: Bool,
        pointerInDock: Bool
    ) {
        if announce {
            mind.showClip(action.idleAction, seconds: seconds)
        }
        let sitting = playbackDock(body.positions).sitting
        let home = homeReading(centroid: body.centroid, touching: sitting)
        let input = MindInput(
            dt: frameDt,
            radius: body.radius,
            weight: body.params.weight,
            centroid: body.centroid,
            velocity: body.velocity,
            isHeld: body.isGrabbed,
            isTouching: sitting,
            onDock: sitting,
            impact: nil,
            pointer: pointer,
            pointerOnBody: pointerOnBody,
            pointerInDock: pointerInDock,
            atHome: home.atHome,
            dockTarget: home.target,
            dockWalkMinX: home.minX,
            dockWalkMaxX: home.maxX
        )
        _ = mind.step(input, drivesBody: false)
    }

    private func mix(_ from: [Vec2], _ to: [Vec2], _ amount: Double) -> [Vec2] {
        guard from.count == to.count, !from.isEmpty else { return amount >= 1 ? to : from }
        return zip(from, to).map { $0 + ($1 - $0) * amount }
    }

    private func smoothedOutline() -> [Vec2] {
        if cachedOutlineGeneration == outlineGeneration { return cachedOutline }
        cachedOutline = SlimeShape.smoothClosed(body.positions, subdivisions: Self.outlineSubdivisions)
        cachedOutlineGeneration = outlineGeneration
        return cachedOutline
    }

    /// The soft streak on the patch that faces the upper-left light.
    /// The patch he already has keeps the streak. A pump on the far side can
    /// face the lamp for a moment, and that peak is ignored, so the shine
    /// does not leap across him and back.
    private func sheenPoint(on outline: [Vec2], around centroid: Vec2) -> (Vec2, Vec2) {
        guard !outline.isEmpty else { return (centroid, Vec2(0, 1)) }
        let anchor = sheenLocal
        let reach = max(body.radius * 0.9, 1)
        let reach2 = reach * reach
        var nearWeight = 0.0
        var nearOffset = Vec2.zero
        var nearNormal = Vec2.zero
        var farWeight = 0.0
        var farOffset = Vec2.zero
        var farNormal = Vec2.zero
        for index in outline.indices {
            let normal = outwardNormal(at: index, outline: outline, centroid: centroid)
            let facing = normal.dot(Self.light)
            if facing <= 0 { continue }
            let squared = facing * facing
            let weight = squared * squared * squared * squared
            let offset = outline[index] - centroid
            farWeight += weight
            farOffset = farOffset + offset * weight
            farNormal = farNormal + normal * weight
            guard let anchor else { continue }
            let delta = offset - anchor
            if delta.x * delta.x + delta.y * delta.y > reach2 { continue }
            nearWeight += weight
            nearOffset = nearOffset + offset * weight
            nearNormal = nearNormal + normal * weight
        }
        let stay = anchor != nil && nearWeight > 1e-6
        let chosenWeight = stay ? nearWeight : farWeight
        let chosenOffset = stay ? nearOffset : farOffset
        var chosenNormal = stay ? nearNormal : farNormal
        guard chosenWeight > 1e-8 else { return (centroid, Vec2(0, 1)) }
        let offset = chosenOffset / chosenWeight
        chosenNormal = chosenNormal / chosenWeight
        if chosenNormal.length > 1e-8 {
            chosenNormal = chosenNormal.normalized
        } else {
            chosenNormal = Vec2(0, 1)
        }
        sheenLocal = offset
        return (centroid + offset, chosenNormal)
    }

    /// Clockwise perpendicular of the tangent. The rest outline is counter-clockwise,
    /// so this points out of the body.
    private func outwardNormal(at index: Int, outline: [Vec2], centroid: Vec2) -> Vec2 {
        let count = outline.count
        let previous = outline[(index - 1 + count) % count]
        let next = outline[(index + 1) % count]
        let tangent = next - previous
        var normal = Vec2(tangent.y, -tangent.x)
        if normal.length < 1e-8 {
            normal = outline[index] - centroid
        }
        let length = normal.length
        guard length > 1e-8 else { return Vec2(0, 1) }
        return normal / length
    }

    /// First surface straight below the centroid, sampled every 2 pt up to 2000 pt.
    private func castShadow(from centroid: Vec2, outlineBounds: Box) -> ShadowState? {
        let count = Int(Self.shadowReach / Self.shadowStep)
        for step in 1 ... count {
            let sample = Vec2(centroid.x, centroid.y - Double(step) * Self.shadowStep)
            guard let contact = world.resolve(sample) else { continue }
            let groundY = contact.position.y
            let clearance = outlineBounds.minY - groundY
            let fade = contact.kind == .dock
                ? world.dockShadowFade(at: contact.position.x, halfWidth: outlineBounds.width * 0.5)
                : 1
            return ShadowState(
                groundY: groundY,
                centerX: contact.position.x,
                width: outlineBounds.width,
                heightAbove: max(0, clearance),
                fade: fade
            )
        }
        return nil
    }

    private func contains(_ p: Vec2, outline: [Vec2]) -> Bool {
        guard outline.count >= 3 else { return false }
        var inside = false
        var previous = outline.count - 1
        for index in outline.indices {
            let a = outline[index]
            let b = outline[previous]
            if (a.y > p.y) != (b.y > p.y) {
                let x = a.x + (b.x - a.x) * (p.y - a.y) / (b.y - a.y)
                if p.x < x { inside.toggle() }
            }
            previous = index
        }
        return inside
    }

    // MARK: - Recorded dance

    /// Internal switch: the dance plays recorded moves (`dancing` cards)
    /// instead of reshaping a frozen sit by formula. On by default; the
    /// formula path stays behind it until a later task deletes it.
    public var usesRecordedDance = true

    /// One recorded move to play throughout, for the films and tests.
    /// Nil lets the dance director choose moves from the song.
    public var recordedDanceMove: String?

    /// One switch between two recorded takes, for the film and the tests.
    public struct DanceSwitch: Sendable {
        /// Beat count where the new take took over.
        public var beat: Double
        public var from: String
        public var to: String
        /// Largest distance of a skin point between the two takes at the join, pt.
        public var gap: Double
        /// Seconds of cross-fade.
        public var fade: Double
        /// Largest per-frame step a skin point made on top of the new
        /// take's own motion while the fade ran, pt.
        public var step: Double
    }

    /// The latest switches, oldest first. Capped, so a long song cannot grow it.
    public private(set) var danceSwitches: [DanceSwitch] = []
    private var danceDirector: DanceDirector?
    private var danceExits: [String: [Bool]] = [:]

    /// The move playing now, or nil when no recorded dance is.
    public var danceMoveName: String? {
        guard case .dance(let move) = clipMode else { return nil }
        return move.current.move
    }

    /// The song's energy as the director hears it, 0 to 1.
    public var danceEnergy: Double { danceDirector?.level ?? 0 }

    /// One recorded move at one tempo band. Soft and strong takes have the
    /// same timing, so their frames are mixed point by point.
    private struct DanceLayer {
        var move: String
        var director: Int
        var soft: ClipTake
        var strong: ClipTake
        /// Seconds per beat the takes were recorded at.
        var recordedBeat: Double
        var takeBeats: Double
        var hit: Double
        /// Beat count frame 0 (after `hit`) was on when this move began.
        var startBeat: Double
        var seat: Vec2
        /// Frames of the strong take he may leave the dance from.
        var exits: [Bool]

        func unit(_ beats: Double) -> Double {
            let value = (beats - startBeat - hit) / takeBeats
            let wrapped = value - floor(value)
            return wrapped < 0 ? wrapped + 1 : wrapped
        }
    }

    private struct PendingSwitch {
        var layer: DanceLayer
        var atBeat: Double
        var gap: Double
    }

    private struct DancingClip {
        var current: DanceLayer
        /// The take fading out after a switch.
        var outgoing: DanceLayer?
        var fadeAge = 0.0
        var fadeLength = 0.0
        var lastOffset: [Vec2] = []
        var fadeStep = 0.0
        var pending: PendingSwitch?
        var pendingAfter: PendingSwitch?
        /// Next bar line, in beats. Moves change three beats ahead of it.
        var nextBar: Double
        /// 0 is the soft take, 1 the strong one.
        var size: Double
        /// Beat count drawn last frame.
        var beats: Double
        /// Seconds per beat used last frame.
        var period: Double
        /// Live skin to blend from at the start.
        var fromPositions: [Vec2]?
        var fromVelocities: [Vec2]?
        var blendAge = 0.0
        /// The music stopped: play on to the next frame that is close to his
        /// idle sit, then settle into it.
        var ending = false
    }

    /// Where the dance is inside its take, in frames, or nil when no
    /// recorded dance is playing. Tests read this to check the kick.
    var danceFrame: Double? {
        guard case .dance(let move) = clipMode else { return nil }
        return move.current.unit(move.beats) * Double(move.current.strong.frames.count)
    }

    public var isDancingFromClips: Bool {
        if case .dance = clipMode { return true }
        return false
    }

    private func playAnyDanceFrame(frameDt: Double) -> Bool {
        if usesRecordedDance, canDanceFromClips {
            return playRecordedDance(frameDt: frameDt)
        }
        return playDanceFrame(frameDt: frameDt)
    }

    private var canDanceFromClips: Bool {
        if let recordedDanceMove { return danceCard(recordedDanceMove) != nil }
        return danceDirector.map { !$0.moves.isEmpty } ?? false
    }

    private func danceCard(_ move: String) -> ClipCard? {
        clipLibrary?.cards.first { card in
            card.kind == .clip && card.situation == .dancing && card.move == move && card.takes.count >= 2
        }
    }

    /// A kick that should have come by now did not: the music stopped, well
    /// before the speakers' 1.5 s of silence clears `hearing`.
    private var kickMissed: Bool {
        sinceKick > beat + max(Self.missedKickGrace, 0.25 * beat)
    }

    private static let missedKickGrace = 0.12
    private static let danceSwitchLog = 64

    private func makeLayer(_ move: String, director: Int, band: Double, startBeat: Double) -> DanceLayer? {
        guard let card = danceCard(move), let takes = danceTakes(card, band: band) else { return nil }
        let exits: [Bool]
        let key = "\(move)/\(takes.strong.name)"
        if let cached = danceExits[key] {
            exits = cached
        } else {
            exits = exitFrames(takes.strong)
            danceExits[key] = exits
        }
        return DanceLayer(
            move: move, director: director, soft: takes.soft, strong: takes.strong,
            recordedBeat: band, takeBeats: card.beats ?? 1, hit: card.hit ?? 0,
            startBeat: startBeat, seat: pinnedSeat(for: takes.strong), exits: exits
        )
    }

    private func playRecordedDance(frameDt: Double) -> Bool {
        if hearing {
            danceDirector?.listen(dt: frameDt, drive: drive, weight: weight)
        }
        if case .dance(var move) = clipMode {
            if body.isGrabbed || worldMoved || danceInterruptedWhilePlaying() {
                leaveClip()
                return false
            }
            let playing = hearing && !kickMissed
            if hearing {
                // The clock keeps following the beat, so a kick that comes
                // back before he has settled picks the dance up in step.
                _ = dance.step(dt: frameDt, beat: beat, hearing: true, drive: drive, phase: phase, weight: weight)
            }
            if move.ending, playing, sinceKick < 0.5 * beat {
                move.ending = false
            }
            if playing, !move.ending {
                move.period = dance.bodyBeatSeconds
                move.beats = dance.beatCount
                if move.pending == nil, move.pendingAfter == nil, move.beats >= move.nextBar - 3 {
                    planBar(&move)
                }
            } else {
                move.ending = true
                move.pending = nil
                move.pendingAfter = nil
                move.beats += frameDt / max(move.period, 0.05)
                let count = move.current.exits.count
                let index = min(max(count - 1, 0), Int(move.current.unit(move.beats) * Double(count)))
                if move.outgoing == nil, count == 0 || move.current.exits[index] {
                    showDance(&move, dt: frameDt)
                    leaveClip()
                    return true
                }
            }
            takePendingSwitch(&move)
            showDance(&move, dt: frameDt)
            clipMode = .dance(move)
            return true
        }

        if !hearing || kickMissed {
            dance = MusicDance()
            if !hearing { danceDirector?.reset() }
            return false
        }
        if body.isGrabbed { return false }
        // The beat is followed every frame he hears it, so the clock is
        // already locked when his body joins.
        _ = dance.step(dt: frameDt, beat: beat, hearing: true, drive: drive, phase: phase, weight: weight)
        if dance.isListening { return false }
        if danceInterrupted() { return false }
        guard stillSeated(body.positions), bodyReadyToDance() || isPlayingClip else { return false }
        let period = dance.bodyBeatSeconds
        let band = nearestBand(for: period)
        let start = floor(dance.beatCount)
        if isPlayingClip { leaveClip() }
        sitAnchor = nil
        captureSitAnchor()
        let name: String
        var index = -1
        if let recordedDanceMove {
            name = recordedDanceMove
        } else if var director = danceDirector {
            index = director.opener(beat: start)
            name = director.moves[index].name
            danceDirector = director
        } else {
            return false
        }
        guard let layer = makeLayer(name, director: index, band: band, startBeat: start) else { return false }
        var move = DancingClip(
            current: layer,
            nextBar: start + 4,
            size: danceSizeGoal(),
            beats: dance.beatCount,
            period: period,
            fromPositions: body.positions,
            fromVelocities: body.velocities
        )
        showDance(&move, dt: frameDt)
        clipMode = .dance(move)
        return true
    }

    /// Three beats before a bar line: what plays from it. A new tempo band
    /// joins on the same bar line, the same way.
    private func planBar(_ move: inout DancingClip) {
        let bar = move.nextBar
        move.nextBar += 4
        let current = move.current
        let band = betterBand(for: move.period, current: current.recordedBeat) ?? current.recordedBeat
        var plan = DancePlan.keep
        if recordedDanceMove == nil, var director = danceDirector {
            let names = director.moves.map(\.name)
            let size = move.size
            plan = director.plan(bar: bar) { index in
                guard let probe = makeLayer(names[index], director: index, band: band, startBeat: bar) else { return 0 }
                return bestJoin(from: current, to: probe, near: bar, size: size).gap
            }
            danceDirector = director
        }
        let moves = danceDirector?.moves ?? []
        switch plan {
        case .keep:
            guard band != current.recordedBeat,
                  let layer = makeLayer(current.move, director: current.director, band: band, startBeat: current.startBeat)
            else { return }
            move.pending = scheduled(from: current, to: layer, near: bar, size: move.size)
        case .change(let to):
            guard let layer = makeLayer(moves[to].name, director: to, band: band, startBeat: bar) else { return }
            move.pending = scheduled(from: current, to: layer, near: bar, size: move.size)
        case .accent(let pop, let then):
            guard let accent = makeLayer(moves[pop].name, director: pop, band: band, startBeat: bar - 2),
                  let next = makeLayer(moves[then].name, director: then, band: band, startBeat: bar)
            else { return }
            move.pending = scheduled(from: current, to: accent, near: bar - 2, size: move.size)
            move.pendingAfter = scheduled(from: accent, to: next, near: bar, size: move.size)
        }
    }

    private func scheduled(from: DanceLayer, to: DanceLayer, near bar: Double, size: Double) -> PendingSwitch {
        let join = bestJoin(from: from, to: to, near: bar, size: size)
        return PendingSwitch(layer: to, atBeat: bar + join.offset, gap: join.gap)
    }

    /// Where within half a beat of the bar line the two takes are closest.
    /// Both stay on the beat; only the moment of the cross-fade moves.
    private func bestJoin(from a: DanceLayer, to b: DanceLayer, near bar: Double, size: Double) -> (offset: Double, gap: Double) {
        var best = (offset: 0.0, gap: Double.infinity)
        for step in -16 ... 14 {
            let offset = Double(step) / 32
            let beats = bar + offset
            let ua = a.unit(beats)
            let ub = b.unit(beats)
            var gap = 0.0
            for index in 0 ..< SoftBody.pointCount {
                let pa = layerPoint(a, u: ua, size: size, index: index)
                let pb = layerPoint(b, u: ub, size: size, index: index)
                gap = max(gap, (pa - pb).length)
                if gap >= best.gap { break }
            }
            if gap < best.gap { best = (offset, gap) }
        }
        return best
    }

    private func layerPoint(_ layer: DanceLayer, u: Double, size: Double, index: Int) -> Vec2 {
        let count = layer.strong.frames.count
        let at = u * Double(count)
        let i = min(count - 1, Int(at))
        let j = (i + 1) % count
        let t = at - Double(i)
        let soft = layer.soft.frames[i].positions[index] + (layer.soft.frames[j].positions[index] - layer.soft.frames[i].positions[index]) * t
        let strong = layer.strong.frames[i].positions[index] + (layer.strong.frames[j].positions[index] - layer.strong.frames[i].positions[index]) * t
        return layer.seat + soft + (strong - soft) * size
    }

    private func takePendingSwitch(_ move: inout DancingClip) {
        guard let pending = move.pending, move.beats >= pending.atBeat else { return }
        finishFade(&move)
        let size = min(1, max(0, move.size))
        let old = move.current
        var offset = [Vec2](repeating: .zero, count: SoftBody.pointCount)
        let uOld = old.unit(move.beats)
        let uNew = pending.layer.unit(move.beats)
        var gap = 0.0
        for index in offset.indices {
            offset[index] = layerPoint(old, u: uOld, size: size, index: index)
                - layerPoint(pending.layer, u: uNew, size: size, index: index)
            gap = max(gap, offset[index].length)
        }
        move.outgoing = move.current
        move.current = pending.layer
        move.pending = move.pendingAfter
        move.pendingAfter = nil
        move.fadeAge = 0
        move.fadeStep = 0
        move.lastOffset = offset
        // About one pt of extra motion a frame, 60 to 160 ms.
        move.fadeLength = gap <= 0.5 ? 0 : min(0.16, max(0.06, (gap / 1.2).rounded(.up) / 60))
        if move.fadeLength == 0 { move.outgoing = nil }
        let record = DanceSwitch(
            beat: move.beats, from: move.outgoing?.move ?? "", to: pending.layer.move,
            gap: gap, fade: move.fadeLength, step: 0
        )
        if danceSwitches.count >= Self.danceSwitchLog { danceSwitches.removeFirst() }
        danceSwitches.append(record)
    }

    private func finishFade(_ move: inout DancingClip) {
        guard move.outgoing != nil, !danceSwitches.isEmpty else { return }
        danceSwitches[danceSwitches.count - 1].step = move.fadeStep
        move.outgoing = nil
    }

    /// Grab and world moves are checked by the caller. The Dock biting into
    /// the played skin, or the pointer in the hop zone, hands him to physics.
    private func danceInterruptedWhilePlaying() -> Bool {
        let contact = playbackDock(body.positions)
        if contact.overlapping { return true }
        return pointerPushes(contact)
    }

    private func layerFrame(_ layer: DanceLayer, beats: Double, size: Double, speed: Double) -> (positions: [Vec2], velocities: [Vec2]) {
        let u = layer.unit(beats)
        let soft = loopSample(layer.soft, at: u)
        let strong = loopSample(layer.strong, at: u)
        let positions = zip(soft.positions, strong.positions).map { layer.seat + $0 + ($1 - $0) * size }
        let velocities = zip(soft.velocities, strong.velocities).map { ($0 + ($1 - $0) * size) * speed }
        return (positions, velocities)
    }

    private func showDance(_ move: inout DancingClip, dt: Double) {
        let goal = danceSizeGoal()
        move.size += (goal - move.size) * min(1, max(dt, 0) / 0.5)
        let size = min(1, max(0, move.size))
        // Velocities were recorded at the band's own tempo.
        let speed = move.current.recordedBeat / max(move.period, 0.05)
        var (positions, velocities) = layerFrame(move.current, beats: move.beats, size: size, speed: speed)
        if move.outgoing != nil, move.lastOffset.count == positions.count {
            // The gap at the join shrinks to nothing over the fade, on top
            // of the new take's own motion.
            let before = min(1, move.fadeAge / max(move.fadeLength, 1e-6))
            move.fadeAge += min(max(dt, 0), Self.maxPresentedClipStep)
            let amount = min(1, move.fadeAge / max(move.fadeLength, 1e-6))
            var largest = 0.0
            for index in positions.indices {
                positions[index] = positions[index] + move.lastOffset[index] * (1 - amount)
                largest = max(largest, move.lastOffset[index].length * (amount - before))
            }
            move.fadeStep = max(move.fadeStep, largest)
            if amount >= 1 { finishFade(&move) }
        }
        if let from = move.fromPositions, let fromV = move.fromVelocities, from.count == positions.count {
            move.blendAge += min(max(dt, 0), Self.maxPresentedClipStep)
            let t = min(1, move.blendAge / Self.clipBlendDuration)
            let amount = t * t * (3 - 2 * t)
            positions = mix(from, positions, amount)
            velocities = mix(fromV, velocities, amount)
            if t >= 1 {
                move.fromPositions = nil
                move.fromVelocities = nil
            }
        }
        adoptClip(positions, velocities)
        danceLookAt(positions, seat: move.current.seat, dt: dt)
    }

    private var danceGlance = 0.0

    /// The eyes dip as he flattens, lift as he springs up, and glance the
    /// way his top is tipping (a sway, a shimmy, a fist).
    private func danceLookAt(_ positions: [Vec2], seat: Vec2, dt: Double) {
        var sum = Vec2.zero
        var lo = Double.infinity
        var hi = -Double.infinity
        for p in positions {
            sum = sum + p
            lo = min(lo, p.y)
            hi = max(hi, p.y)
        }
        let centroid = sum / Double(max(positions.count, 1))
        let cut = lo + (hi - lo) * 0.6
        var topX = 0.0
        var topCount = 0.0
        for p in positions where p.y > cut {
            topX += p.x
            topCount += 1
        }
        let tip = topCount > 0 ? (topX / topCount - centroid.x) / max(body.radius, 1) : 0
        let goal = min(0.3, max(-0.3, 0.9 * tip))
        danceGlance += (goal - danceGlance) * min(1, max(dt, 0) * 8)
        let rise = (centroid.y - seat.y) / max(body.radius, 1)
        let look = Vec2(danceGlance, min(0.3, max(0, 0.2 + 0.5 * rise)))
        mind.wearDanceLook(look)
        mind.advanceFace(dt: dt)
    }

    /// The idle take whose first frame is the sit a dance ends close to.
    private func idleAfterDance() -> ClipTake? {
        clipLibrary?.cards.first { card in
            card.kind == .clip && card.situation == .leftAlone && card.action == .stayStill && !card.takes.isEmpty
        }?.takes.first
    }

    /// The music stopped and the dance reached a frame close to his idle
    /// sit. Physics takes over with that frame's own motion, so he settles
    /// from a shape that is already nearly his sit: no step, no spring.
    private func settleAfterDance() {
        leaveClip()
    }

    /// Frames of a take whose shape on the seat is close to his idle sit.
    /// The dance may end on any of them. A frame in the air never counts,
    /// because the comparison keeps his height above the seat.
    private func exitFrames(_ take: ClipTake) -> [Bool] {
        guard let idle = idleAfterDance()?.frames.first, !take.frames.isEmpty else {
            return take.frames.indices.map { $0 == 0 }
        }
        func seated(_ points: [Vec2], belly: Double) -> [Vec2] {
            let x = points.reduce(0.0) { $0 + $1.x } / Double(max(points.count, 1))
            return points.map { Vec2($0.x - x, $0.y - belly) }
        }
        let rest = seated(idle.positions, belly: idle.positions.map(\.y).min() ?? 0)
        let belly = take.restingBelly
        let gaps = take.frames.map { frame -> Double in
            let shape = seated(frame.positions, belly: belly)
            guard shape.count == rest.count else { return .infinity }
            return zip(shape, rest).reduce(0.0) { $0 + ($1.0 - $1.1).length } / Double(max(shape.count, 1))
        }
        let sorted = gaps.sorted()
        let best = sorted.first ?? 0
        let middle = sorted[sorted.count / 2]
        let limit = best + Self.danceExitShare * (middle - best)
        return gaps.map { $0 <= limit }
    }

    /// How close to his idle sit a frame must be to end on, as a share of
    /// the way from the take's closest frame to its middle one.
    private static let danceExitShare = 0.5

    /// A frame between two recorded frames. The last frame runs on into frame 0.
    private func loopSample(_ take: ClipTake, at u: Double) -> ClipFrame {
        let count = take.frames.count
        guard count > 0 else { return ClipFrame(positions: [], velocities: []) }
        let at = unitValue(u) * Double(count)
        let index = min(count - 1, Int(at))
        let next = (index + 1) % count
        let t = at - Double(index)
        let a = take.frames[index]
        let b = take.frames[next]
        return ClipFrame(
            positions: zip(a.positions, b.positions).map { $0 + ($1 - $0) * t },
            velocities: zip(a.velocities, b.velocities).map { $0 + ($1 - $0) * t }
        )
    }

    /// Soft for a thin hit, strong for a hard kick. A fuller chorus leans strong.
    private func danceSizeGoal() -> Double {
        let push = drive * min(1.2, max(0.8, weight))
        return min(1, max(0, (push - 0.2) / 0.6))
    }

    private static let danceBandBeats = ClipStudio.danceBands.map(\.period)

    /// The band closest to this beat, by ratio.
    private func nearestBand(for period: Double) -> Double {
        Self.danceBandBeats.min { abs(Darwin.log(period / $0)) < abs(Darwin.log(period / $1)) } ?? 0.56
    }

    /// A different band only when the current one would have to stretch
    /// past 0.8 to 1.25 times and another band is closer.
    private func betterBand(for period: Double, current: Double) -> Double? {
        let stretch = period / current
        guard stretch < 0.8 || stretch > 1.25 else { return nil }
        let nearest = nearestBand(for: period)
        return nearest == current ? nil : nearest
    }

    private func danceTakes(_ card: ClipCard, band: Double) -> (soft: ClipTake, strong: ClipTake)? {
        guard let label = ClipStudio.danceBands.first(where: { $0.period == band })?.label else { return nil }
        let soft = card.takes.first { $0.name == "take-\(label)-soft" }
        let strong = card.takes.first { $0.name == "take-\(label)-strong" }
        guard let soft, let strong, soft.frames.count == strong.frames.count, !soft.frames.isEmpty else { return nil }
        return (soft, strong)
    }

    private func unitValue(_ value: Double) -> Double {
        let wrapped = value - floor(value)
        return wrapped < 0 ? wrapped + 1 : wrapped
    }

    /// The seated skin a dance rebuilds from. `local` is relative to the centroid.
    private struct DanceSeat {
        var local: [Vec2]
        var seatX: Double
        var belly: Double
    }

    /// True when this frame is a dance pose instead of physics or an idle clip.
    /// A hop (`hopY > 0`) keeps the phrase: leaving the Dock is the move, not a cancel.
    private func playDanceFrame(frameDt: Double) -> Bool {
        // A quiet sit must not pay for a Dock probe. The phrase already playing
        // still finishes after the music stops.
        if !hearing, danceSeat == nil { return false }
        if danceInterrupted() {
            dropDance()
            return false
        }
        let seated = danceSeat != nil || stillSeated(body.positions)
        guard seated else { return false }
        // A fall or a splat keeps its own shape until he is sitting still.
        // Stepping the dance before that would freeze the stretch he is in.
        if danceSeat == nil, !bodyReadyToDance() { return false }
        guard let sample = dance.step(
            dt: frameDt, beat: beat, hearing: hearing, drive: drive, phase: phase, weight: weight
        ) else {
            danceSeat = nil
            lastDance = nil
            return false
        }
        if danceSeat == nil {
            captureDanceSeat()
        }
        guard danceSeat != nil else {
            lastDance = nil
            return false
        }
        if isPlayingClip { leaveClip() }
        applyDance(sample, dt: frameDt)
        mind.wearDanceLook(Vec2(sample.look.x, sample.look.y))
        mind.advanceFace(dt: frameDt)
        lastDance = sample
        return true
    }

    /// Grab, the pointer in the Dock hop zone, or the Dock biting him.
    /// A hop in the air is none of these: he is not overlapping, and he is not sitting.
    private func danceInterrupted() -> Bool {
        if body.isGrabbed { return true }
        let contact = dockContact(body.positions)
        if contact.overlapping { return true }
        return pointerPushes(contact)
    }

    /// Sitting, slow, and close to the snug sit. A stretch in the air or a splat keeps physics.
    private func bodyReadyToDance() -> Bool {
        guard stillSeated(body.positions) else { return false }
        guard restAspect > 0 else { return true }
        let box = body.bounds
        let aspect = box.height / max(box.width, 1)
        let nearSit = abs(aspect - restAspect) / restAspect < 0.12
        return nearSit && body.velocity.length < 14
    }

    private func captureDanceSeat() {
        let live = body.positions
        guard !live.isEmpty else { return }
        let centroid = body.centroid
        let belly = live.map(\.y).min() ?? centroid.y
        let local = restLocal.count == live.count ? restLocal : live.map { $0 - centroid }
        danceSeat = DanceSeat(local: local, seatX: centroid.x, belly: belly)
        danceFrom = live
        danceBlend = 0
    }

    private func applyDance(_ sample: DanceSample, dt: Double) {
        guard let seat = danceSeat else { return }
        var shaped = squashSit(seat.local, sample.squash)
        shaped = pressSole(shaped, sample.sole)
        shaped = bulgePump(shaped, rest: seat.local, pump: sample.pump, side: sample.pumpSide)
        let placed = placeDance(
            shaped,
            seatX: seat.seatX,
            belly: seat.belly,
            hopX: sample.hopX + sample.shuffleX,
            hopY: sample.hopY
        )
        let shown: [Vec2]
        if danceBlend < 1, let from = danceFrom, from.count == placed.count {
            let step = min(max(dt, 0), 1.0 / 30.0)
            danceBlend = min(1, danceBlend + step / 0.24)
            let gain = danceBlend
            shown = zip(from, placed).map { from, to in
                Vec2(from.x + (to.x - from.x) * gain, from.y + (to.y - from.y) * gain)
            }
            if danceBlend >= 1 { danceFrom = nil }
        } else {
            shown = placed
        }
        adoptClip(shown, Array(repeating: .zero, count: shown.count))
    }

    /// Hands the picture he is already showing to the soft body, then forgets the phrase.
    private func dropDance() {
        guard danceSeat != nil || lastDance != nil else { return }
        adoptClip(body.positions, Array(repeating: .zero, count: body.positions.count))
        danceSeat = nil
        danceFrom = nil
        danceBlend = 1
        lastDance = nil
        dance = MusicDance()
    }

    /// Positive squash flattens and widens. The scales are reciprocals, so the area stays about the same.
    private func squashSit(_ points: [Vec2], _ squash: Double) -> [Vec2] {
        guard abs(squash) >= 1e-4, !points.isEmpty else { return points }
        let y0 = points.map(\.y).min()!
        let sy: Double
        if squash >= 0 {
            sy = max(0.74, 1 - 0.9 * squash)
        } else {
            sy = min(1.16, 1 - squash)
        }
        let cx = points.reduce(0.0) { $0 + $1.x } / Double(points.count)
        return points.map { point in
            Vec2(cx + (point.x - cx) / sy, y0 + (point.y - y0) * sy)
        }
    }

    /// Presses the underside down onto its own bottom. X is left alone, so neighbors cannot pass sideways.
    private func pressSole(_ points: [Vec2], _ amount: Double) -> [Vec2] {
        guard amount >= 0.04, !points.isEmpty else { return points }
        let floor = points.map(\.y).min()!
        let top = points.map(\.y).max()!
        let reach = max(top - floor, 1e-6) * (0.18 + 0.10 * amount)
        guard reach > 1e-8 else { return points }
        return points.map { point in
            let near = min(1, max(0, (floor + reach - point.y) / reach))
            let y = point.y + (floor - point.y) * pow(near, 1.5) * (0.8 * amount)
            return Vec2(point.x, y)
        }
    }

    /// The cute poke. Peak is about 15 up and 6 out. Pump never goes past 1,
    /// which is what turned this into a horn.
    private func bulgePump(_ points: [Vec2], rest: [Vec2], pump: Double, side: Double) -> [Vec2] {
        guard pump > 1e-8, abs(side) > 1e-8, points.count == rest.count, !points.isEmpty else {
            return points
        }
        let amount = min(1, pump)
        let y0 = rest.map(\.y).min()!
        let span = max((rest.map(\.y).max() ?? y0) - y0, 1e-6)
        let center = Double.pi / 2 - 0.85 * side
        var shaped = points
        for index in shaped.indices {
            let point = rest[index]
            let height = min(1, max(0, (point.y - y0) / span))
            let upper = min(1, max(0, (height - 0.35) / 0.40))
            let delta = signedAngleDelta(atan2(point.y, point.x), center)
            let lobe = exp(-0.5 * (delta / 0.34) * (delta / 0.34)) * upper * amount
            shaped[index].x += lobe * 6 * side
            shaped[index].y += lobe * 15
        }
        return shaped
    }

    private func signedAngleDelta(_ angle: Double, _ center: Double) -> Double {
        let turn = Double.pi * 2
        var wrapped = (angle - center + Double.pi).truncatingRemainder(dividingBy: turn)
        if wrapped < 0 { wrapped += turn }
        return wrapped - Double.pi
    }

    /// Lowest point on `belly + hopY`, centroid x on `seatX + hopX`.
    private func placeDance(
        _ points: [Vec2],
        seatX: Double,
        belly: Double,
        hopX: Double,
        hopY: Double
    ) -> [Vec2] {
        guard !points.isEmpty else { return points }
        let cx = points.reduce(0.0) { $0 + $1.x } / Double(points.count)
        let minY = points.map(\.y).min()!
        let dx = seatX + hopX - cx
        let dy = belly + hopY - minY
        return points.map { Vec2($0.x + dx, $0.y + dy) }
    }

    private func bounds(of points: [Vec2]) -> Box {
        guard let first = points.first else { return Box(0, 0, 0, 0) }
        var box = Box(first.x, first.y, first.x, first.y)
        for point in points.dropFirst() {
            box.minX = min(box.minX, point.x)
            box.minY = min(box.minY, point.y)
            box.maxX = max(box.maxX, point.x)
            box.maxY = max(box.maxY, point.y)
        }
        return box
    }
}
