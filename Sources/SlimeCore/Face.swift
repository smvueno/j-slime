import Foundation

public enum FaceKind: UInt32, CaseIterable, Sendable {
    case content, happy, excited, love, wink, surprised, confused, sleepy, sad, determined, ouch, dizzy, putOut
}

extension FaceKind {
    public var spread: Double {
        switch self {
        case .happy: 1.18
        case .excited, .love: 1.34
        case .wink: 1.15
        case .ouch: 1.30
        case .dizzy: 1.25
        case .surprised: 1.10
        default: 1.0
        }
    }

    public var blinks: Bool {
        switch self {
        case .content, .wink, .sad, .determined, .confused, .putOut: true
        default: false
        }
    }

    /// The shader keeps moving this face from `faceTime` alone. Excited stars
    /// pulse, hearts beat, and the dizzy spiral turns. Those frames cannot be
    /// skipped, or the face looks like a flipbook.
    public var tracksTime: Bool {
        pictureFollowsTime
    }

    /// Stars, hearts, and the dizzy spiral. A still sit must keep drawing these.
    public var pictureFollowsTime: Bool {
        switch self {
        case .excited, .love, .dizzy: true
        default: false
        }
    }

    /// Little marks that drift on their own: z's, tears, sweat, question marks.
    var propsFollowTime: Bool {
        switch self {
        case .content, .happy, .wink, .surprised, .putOut: false
        default: true
        }
    }
}

public struct FaceState: Sendable {
    private static let swapDuration = 0.16
    private static let swapMidpoint = 0.08
    private static let spreadRate = 12.0
    private static let lookRate = 9.0

    public private(set) var kind: FaceKind
    public private(set) var spread: Double
    public private(set) var look: Vec2
    public private(set) var blink: Double
    public private(set) var swap: Double

    public var base: FaceKind
    public var lookTarget: Vec2

    private var overrideKind: FaceKind?
    private var overrideRemaining: Double
    private var swapElapsed: Double?
    private var swappedAtMidpoint: Bool
    private var blinkClock: BlinkClock

    /// Seconds until the eyes need a new picture.
    /// `0` means they are moving now. `nil` means this face will not blink
    /// or ease, so only the body decides when to wake.
    public var stillPictureDelay: Double? {
        if kind.pictureFollowsTime || swapElapsed != nil || swap > 0.004 || blink > 0.004 {
            return 0
        }
        if abs(look.x - lookTarget.x) > 0.02 || abs(look.y - lookTarget.y) > 0.02 {
            return 0
        }
        if abs(spread - kind.spread) > 0.02 { return 0 }
        if kind.blinks { return blinkClock.idleDelay }
        return nil
    }

    public var wanted: FaceKind {
        if let overrideKind, overrideRemaining > 0 {
            return overrideKind
        }
        return base
    }

    public init(base: FaceKind = .content) {
        self.base = base
        kind = base
        spread = base.spread
        look = .zero
        lookTarget = .zero
        blink = 0
        swap = 0
        overrideKind = nil
        overrideRemaining = 0
        swapElapsed = nil
        swappedAtMidpoint = false
        blinkClock = BlinkClock()
    }

    public mutating func show(_ kind: FaceKind, for seconds: Double) {
        overrideKind = kind
        overrideRemaining = seconds
    }

    public mutating func clearOverride() {
        overrideKind = nil
        overrideRemaining = 0
    }

    public mutating func advance(dt: Double, using rng: inout some RandomNumberGenerator) {
        if overrideRemaining > 0 {
            overrideRemaining -= dt
            if overrideRemaining <= 0 {
                overrideRemaining = 0
            }
        }

        let target = wanted
        if let elapsed = swapElapsed {
            let t = elapsed + dt
            swapElapsed = t
            swap = sin(Double.pi * t / Self.swapDuration)
            if t >= Self.swapMidpoint, !swappedAtMidpoint {
                kind = wanted
                swappedAtMidpoint = true
            }
            if t >= Self.swapDuration {
                swapElapsed = nil
                swap = 0
                swappedAtMidpoint = false
            }
        } else if target != kind {
            swapElapsed = dt
            swappedAtMidpoint = false
            swap = sin(Double.pi * dt / Self.swapDuration)
            if dt >= Self.swapMidpoint {
                kind = wanted
                swappedAtMidpoint = true
            }
        } else {
            swap = 0
        }

        let spreadTarget = kind.spread
        spread += (spreadTarget - spread) * min(1, Self.spreadRate * dt)

        look.x += (lookTarget.x - look.x) * min(1, Self.lookRate * dt)
        look.y += (lookTarget.y - look.y) * min(1, Self.lookRate * dt)

        let swapping = swapElapsed != nil
        if kind.blinks, !swapping {
            blink = blinkClock.advance(dt: dt, using: &rng)
        } else {
            blink = 0
        }
    }

    /// Lands on a glance that was already chased, such as a dance sample.
    mutating func wear(look: Vec2) {
        self.look = look
        lookTarget = look
    }
}
