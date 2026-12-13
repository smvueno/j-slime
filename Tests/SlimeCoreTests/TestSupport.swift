import Darwin
import XCTest
@testable import SlimeCore

let softBodyTestWorld = WorldGeometry(screens: [Box(0, 0, 1000, 800)], dock: nil)
private let testDt = 1.0 / 120.0

func run(_ body: SoftBody, seconds: Double) {
    let steps = Int((seconds * 120).rounded())
    let dt = 1.0 / 120.0
    for _ in 0 ..< steps {
        body.step(dt: dt, world: softBodyTestWorld)
    }
}

/// Steps until `condition` holds, giving up after `max` seconds.
func runUntil(_ body: SoftBody, max: Double = 3, _ condition: (SoftBody) -> Bool) {
    var t = 0.0
    while !condition(body), t < max {
        body.step(dt: testDt, world: softBodyTestWorld)
        t += testDt
    }
}

func settled() -> SoftBody {
    let body = SoftBody(center: Vec2(500, 300), radius: 26)
    run(body, seconds: 3)
    return body
}

func grabbedCentroid(_ body: SoftBody) -> Vec2 {
    let indices = body.grabbedParticleIndices
    guard !indices.isEmpty else { return .zero }
    var sum = Vec2.zero
    for index in indices {
        sum = sum + body.positions[index]
    }
    return sum / Double(indices.count)
}

/// Moves the drag target right at a constant speed, stepping physics each frame.
func sweepRight(_ body: SoftBody, speed: Double, seconds: Double) {
    let steps = Int((seconds * 120).rounded())
    let dt = 1.0 / 120.0
    var target = body.centroid
    for _ in 0 ..< steps {
        target = target + Vec2(speed * dt, 0)
        body.drag(to: target)
        body.step(dt: dt, world: softBodyTestWorld)
    }
}

func avgVelocity(_ body: SoftBody) -> Vec2 {
    guard !body.velocities.isEmpty else { return .zero }
    var sum = Vec2.zero
    for v in body.velocities {
        sum = sum + v
    }
    return sum / Double(body.velocities.count)
}

func aspect(_ body: SoftBody) -> Double {
    body.bounds.height / body.bounds.width
}

func restAspect() -> Double {
    aspect(settled())
}

func restWidth() -> Double {
    settled().bounds.width
}

/// Lowest height/width over 0.5 s after a body resting just above the floor is thrown down at `dropSpeed`.
func minAspect(dropSpeed: Double) -> Double {
    let body = SoftBody(center: Vec2(500, 300), radius: 26)
    body.translate(by: Vec2(0, 1 - body.bounds.minY))
    body.setVelocity(Vec2(0, -dropSpeed))
    runUntil(body) { $0.contactCount(kind: .floor) > 0 }
    var lowest = aspect(body)
    for _ in 0 ..< 60 {
        body.step(dt: testDt, world: softBodyTestWorld)
        lowest = min(lowest, aspect(body))
    }
    return lowest
}

func minWidth(_ body: SoftBody, seconds: Double) -> Double {
    var lowest = body.bounds.width
    for _ in 0 ..< Int((seconds * 120).rounded()) {
        body.step(dt: testDt, world: softBodyTestWorld)
        lowest = min(lowest, body.bounds.width)
    }
    return lowest
}

/// Total seconds, within `max`, during which `condition` holds after each step.
func secondsWhile(_ body: SoftBody, max: Double, _ condition: (SoftBody) -> Bool) -> Double {
    var total = 0.0
    for _ in 0 ..< Int((max * 120).rounded()) {
        body.step(dt: testDt, world: softBodyTestWorld)
        if condition(body) { total += testDt }
    }
    return total
}

func pointInPolygon(_ p: Vec2, _ poly: [Vec2]) -> Bool {
    guard poly.count >= 3 else { return false }
    var inside = false
    var j = poly.count - 1
    for i in 0 ..< poly.count {
        let a = poly[i]
        let b = poly[j]
        if (a.y > p.y) != (b.y > p.y),
           p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x
        {
            inside.toggle()
        }
        j = i
    }
    return inside
}

/// Eight boundary samples around each eye ellipse.
func ellipseSamples(_ f: FaceLayout) -> [Vec2] {
    func ring(center: Vec2) -> [Vec2] {
        (0 ..< 8).map { i in
            let a = Double(i) / 8.0 * 2 * Double.pi
            return Vec2(
                center.x + cos(a) * f.eyeWidth / 2,
                center.y + sin(a) * f.eyeHeight / 2
            )
        }
    }
    return ring(center: f.left) + ring(center: f.right)
}

func blinkGaps(_ clock: inout BlinkClock, _ rng: inout SeededRandom, seconds: Double) -> [Double] {
    let dt = 1.0 / 120.0
    var gaps: [Double] = []
    var sinceLastStart = 0.0
    var sawBlink = false
    var wasBlinking = false
    var elapsed = 0.0
    while elapsed < seconds {
        let amount = clock.advance(dt: dt, using: &rng)
        let blinking = amount > 0.001
        if blinking, !wasBlinking {
            if sawBlink {
                gaps.append(sinceLastStart)
            }
            sawBlink = true
            sinceLastStart = 0
        }
        sinceLastStart += dt
        wasBlinking = blinking
        elapsed += dt
    }
    return gaps
}

/// Owner's two screens and Dock. Simulation tests and `settledSim()` share this layout.
let w = WorldGeometry(
    screens: [Box(0, 0, 1920, 1080), Box(-1496, -272, 0, 695)],
    dock: DockShape(box: Box(660, 0, 1260, 62), cornerRadius: 18, sink: 4)
)

/// A slime on the owner layout, seated on the Dock and advanced two seconds.
func settledSim() -> SlimeSimulation {
    let sim = SlimeSimulation(world: w, seed: 1)
    sim.placeOnDock()
    // 1/60 s frames so the 12-step cap does not drop simulated time.
    for _ in 0 ..< 120 {
        sim.advance(frameDt: 1.0 / 60.0)
    }
    return sim
}

func stddev(_ xs: [Double]) -> Double {
    guard xs.count > 1 else { return 0 }
    let mean = xs.reduce(0, +) / Double(xs.count)
    let v = xs.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(xs.count - 1)
    return v.squareRoot()
}

// XCTestCase.run() shadows a global `run` of any signature. This overload keeps
// the task's call sites (`run(body, seconds:)`) working inside test methods.
extension XCTestCase {
    func run(_ body: SoftBody, seconds: Double) {
        SlimeCoreTests.run(body, seconds: seconds)
    }
}
