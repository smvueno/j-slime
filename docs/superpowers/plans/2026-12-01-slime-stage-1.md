# Desktop Slime — Stage 1 ("He's on the real Dock") Implementation Plan

> **Note 2026-12-02:** Tasks 3 to 5 (the XPBD soft body, contacts and grab) were later replaced by the soft-body physics in `docs/superpowers/specs/2026-12-02-softbody-physics.md`. Their parameter names and numbers below are history. The other tasks still describe the app.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A native background Mac app shows the slime sitting on the owner's real Dock. He is a real soft body you can grab, drag and throw against the walls, the ceiling and the other screen. He splats and squishes more the harder he hits, settles back, and lets every click pass through except on his body.

**Architecture:** A Swift package with three targets:
- `SlimeCore`: pure, unit-tested logic. Geometry, soft-body physics, face layout, Dock math, simulation clock and render state. Global Cocoa coordinates in points, with y pointing up.
- `SlimeRender`: draws a `RenderState` with a Metal signed-distance-field shader. It's tested by rendering offscreen and reading pixels back.
- `Slime`: the AppKit executable. One see-through, non-activating overlay panel per screen, each holding a small `CAMetalLayer` that tracks the slime's bounds, plus Accessibility Dock lookup, mouse input and click-through.

A script wraps the executable into a signed `Slime.app` background app.

**Tech Stack:**
- Swift 6.2, SwiftPM, XCTest
- AppKit, Metal (shader compiled at runtime from source), QuartzCore
- ApplicationServices (Accessibility)
- macOS 15 deployment target

**Spec:** `docs/superpowers/specs/2026-12-01-desktop-slime-design.md`. The visual reference is `docs/reference/slime-sketch.html`. Copy its look, but not its physics or idle wobble.

## Global Constraints

**Platform and build**
- macOS 15+ only. Swift 6.2 toolchain from Xcode 26.3 (`/Applications/Xcode.app`).
- Personal build: no sandbox, no App Store. Signed with the first valid code-signing identity on the machine, so the Accessibility grant survives rebuilds. Ad-hoc signing is only a fallback, with a printed warning.
- Background app: `LSUIElement = true`, no Dock icon, no app menu. Stage 1's only control is a temporary right-click menu with **Quit**. The full menu is Stage 5.
- No third-party dependencies.

**Coordinates and physics**
- All of `SlimeCore` uses global Cocoa coordinates: points, origin at the primary screen's bottom-left, **y up**. Gravity is `(0, -2000)` pt/s².
- Physics runs at a fixed 120 Hz step (`1/120` s), with at most 12 steps per rendered frame.
- Default radius R = 26 pt. Rest silhouette: width 1.25·R, height 0.8·R, base sag 0.22, top 1.05, with a round top and no tuft or droplets.
- Dock: corner radius 18 pt. Sink (how far he rests inside the Dock's top edge) = clamp(R·0.14, 3, 6) pt. Fallback Dock width when Accessibility is unavailable: 640 pt, centered.
- Throw speed cap: 2800 pt/s.

**Look**
- Body gradient stops: `#060509` → `#0d0a16` (0.62) → `#1e1835` (0.90) → `#2e2554` (1.0).
- Inner rim: `rgba(140,120,255,0.32)`, width 0.1·R.
- Eyes: 0.30·R wide × 0.42·R tall, 0.37·R either side of center. Fill `#eef2ff`, glow `rgba(160,185,255,0.9)`, glow radius 0.6·R. Always clipped to the body.
- Light direction for the sheen (y up): `(-0.55, 0.83)`, normalized.

**Behavior**
- Click-through: the overlay catches the mouse only when the cursor is inside the slime's outline **and not inside the Dock's frame**.

## Review Focus

These five conditions aren't exercised by any task's main tests but are the most likely to bite the owner. Each has a pinned test in the task named.

1. **A display is unplugged, or the Dock moves, while he's on that screen.** He must reappear inside the remaining world, never lost off-screen or stuck. Test: `testWorldChangeReprojectsBody` (Task 8).
2. **A frame hitch** (the app was stalled for 0.5 s). There must be no explosion and no tunneling through the floor. Test: `testFixedStepAccumulatorCapsSteps` (Task 8).
3. **Accessibility denied.** The fallback Dock frame is used and he still sits on the Dock. Tests: `testFallbackFromVisibleFrame` and `testFallbackNilWhenNoBottomGap` (Task 7).
4. **Clicking right next to him or on a Dock icon below him.** The click goes to the app underneath. Test: `testHitTestInsideJustOutsideAndOverDock` (Task 8).
5. **Dragging him past the edge of all screens, into the dead area beside the laptop.** He stays in the world and never ends up outside every screen. Test: `testDragTargetClampedToWorld` (Task 5).

---

## File Structure

```
Package.swift
.gitignore
scripts/make-app.sh                     build + bundle + sign Slime.app
Resources/Info.plist                    LSUIElement, bundle id dev.slime.Slime
Sources/SlimeCore/
  Vec2.swift                            Vec2, Box
  WorldGeometry.swift                   screen-union world, DockShape, Contact, rounded-rect SDF
  SlimeShape.swift                      rest silhouette + Catmull-Rom smoothing
  SoftBody.swift                        particles, XPBD step, shape matching, area, collisions
  SoftBody+Contact.swift                friction + adhesion
  SoftBody+Grab.swift                   grab / drag / release
  FaceLayout.swift                      eye fitting inside outline, BlinkClock, SeededRandom
  DockMath.swift                        AX→Cocoa conversion, fallback frame, dock screen
  SlimeSimulation.swift                 fixed-step clock, RenderState, hit test, world swap
Sources/SlimeRender/
  SlimeShader.swift                     Metal source string
  SlimeRenderer.swift                   draws RenderState into a drawable / texture
Sources/Slime/
  main.swift                            NSApplication bootstrap
  AppDelegate.swift                     wiring, display link, Accessibility prompt
  DockAX.swift                          reads Dock frame via Accessibility
  OverlayController.swift               one OverlayPanel per screen, layer placement
  OverlayPanel.swift                    see-through non-activating panel + input view
Tests/SlimeCoreTests/ (one file per SlimeCore file)
Tests/SlimeRenderTests/SlimeRendererTests.swift
```

---

### Task 1: Project scaffold and signed background app

**Files:**
- Create: `Package.swift`, `.gitignore`, `Resources/Info.plist`, `scripts/make-app.sh`
- Create: `Sources/SlimeCore/Vec2.swift` (placeholder `public enum SlimeCoreVersion { public static let value = 1 }`)
- Create: `Sources/SlimeRender/SlimeRenderer.swift` (empty `public final class SlimeRenderer {}`)
- Create: `Sources/Slime/main.swift`
- Test: `Tests/SlimeCoreTests/SmokeTests.swift`

**Interfaces:**
- Produces:
  - targets `SlimeCore` (library), `SlimeRender` (library, depends on SlimeCore), `Slime` (executable, depends on both);
  - test targets `SlimeCoreTests` and `SlimeRenderTests`;
  - `platforms: [.macOS(.v15)]`, swift-tools-version 6.0.

- [ ] **Step 1: `git init`** in the project root. `.gitignore`: `.build/`, `build/`, `.superpowers/`, `.DS_Store`.
- [ ] **Step 2: Write the failing test** `testPackageBuilds`: `XCTAssertEqual(SlimeCoreVersion.value, 1)`.
- [ ] **Step 3: Run** `swift test`. Expected: FAIL (no package yet).
- [ ] **Step 4: Create `Package.swift`** and the placeholder sources.
  - `main.swift` creates `NSApplication.shared`, sets `.accessory` activation policy and runs.
  - `Info.plist`: `CFBundleIdentifier dev.slime.Slime`, `CFBundleExecutable Slime`, `CFBundleName Slime`, `LSUIElement true`, `LSMinimumSystemVersion 15.0`, `NSAccessibilityUsageDescription "Slime reads where your Dock is so he can sit exactly on top of it."`.
- [ ] **Step 5: Write `scripts/make-app.sh`.**
  - Run `swift build -c release`.
  - Assemble `build/Slime.app/Contents/{MacOS/Slime,Info.plist}`.
  - Sign with `codesign --force --sign "$ID"`. `$ID` is `$SLIME_SIGN_IDENTITY`, else the first hash from `security find-identity -v -p codesigning`, else `-` with the warning "ad-hoc signed: macOS will forget the Accessibility permission on every rebuild".
- [ ] **Step 6: Run** `swift test`. Expected: PASS. Then run `scripts/make-app.sh && open build/Slime.app`. Expected: it launches with no Dock icon and no window. `pgrep -x Slime` prints a pid. `pkill -x Slime` stops it.
- [ ] **Step 7: Commit** `chore: scaffold Slime package and signed app bundle`.

---

### Task 2: Geometry and the world

**Files:**
- Modify: `Sources/SlimeCore/Vec2.swift`
- Create: `Sources/SlimeCore/WorldGeometry.swift`
- Test: `Tests/SlimeCoreTests/GeometryTests.swift`

**Interfaces:**
- Produces:
  - `public struct Vec2: Equatable, Sendable { public var x, y: Double }`
    - `init(_ x: Double, _ y: Double)` (the tests use the unlabeled form)
    - operators `+ - * /`, unary `-`
    - `dot(_:)`, `cross(_:)`, `length`, `normalized`, `perp` (rotated +90°)
    - `static let zero`
  - `public struct Box: Equatable, Sendable { minX, minY, maxX, maxY }`
    - both the labeled memberwise init and `init(_ minX:_ minY:_ maxX:_ maxY:)`
    - `width`, `height`, `center`
    - `contains(_:)`, `clamp(_:) -> Vec2`
  - `public func sdRoundedBox(_ p: Vec2, box: Box, radius: Double) -> Double`: negative inside.
  - `public enum SurfaceKind: Sendable { case floor, wall, ceiling, dock }`
  - `public struct Contact: Sendable { position: Vec2; normal: Vec2; kind: SurfaceKind }`: `normal` points into free space.
  - `public struct DockShape: Equatable, Sendable { box: Box; cornerRadius: Double; sink: Double }`
    - `var solidBox: Box`: `box` with `maxY` lowered by `sink`.
  - `public struct WorldGeometry: Sendable`
    - `init(screens: [Box], dock: DockShape?)`
    - `func resolve(_ p: Vec2) -> Contact?`: nil when `p` is free.
    - `func clampToWorld(_ p: Vec2) -> Vec2`

**Algorithm for `resolve`:**
1. If `p` is inside no screen box, project it to the nearest point among `screens.map { $0.clamp(p) }`. The normal is `(projected − p).normalized`. Because the free space is the union of screens, shared edges are open automatically.
2. Otherwise, if a dock exists and `sdRoundedBox(p, dock.solidBox, cornerRadius) < 0`, push `p` out along the SDF gradient (central differences, h = 0.01) to distance 0, with kind `.dock`.
3. Kind from the normal: `y > 0.7` → `.floor` (or `.dock`), `y < −0.7` → `.ceiling`, else `.wall`.

- [ ] **Step 1: Write the failing tests.** Fixture: `dell = Box(0,0,1920,1080)`, `laptop = Box(-1496,-272,0,695)`, dock `DockShape(box: Box(660,0,1260,62), cornerRadius: 18, sink: 4)`.

```swift
func testVecBasics() { XCTAssertEqual(Vec2(3,4).length, 5); XCTAssertEqual(Vec2(3,4).normalized.length, 1, accuracy: 1e-9) }
func testRoundedBoxDistance() {
  let b = Box(minX:0,minY:0,maxX:100,maxY:50)
  XCTAssertEqual(sdRoundedBox(Vec2(50,60), box:b, radius:10), 10, accuracy:1e-6)
  XCTAssertLessThan(sdRoundedBox(Vec2(50,25), box:b, radius:10), 0)
  XCTAssertEqual(sdRoundedBox(Vec2(-3,53), box:b, radius:10), 18.3848-10, accuracy:1e-3) }
func testFreePointHasNoContact()   { XCTAssertNil(world.resolve(Vec2(100,100))) }
func testFloorContact()            { let c = world.resolve(Vec2(500,-5))!; XCTAssertEqual(c.position, Vec2(500,0)); XCTAssertEqual(c.kind, .floor) }
func testCeilingContact()          { XCTAssertEqual(world.resolve(Vec2(500,1085))!.kind, .ceiling) }
func testSharedEdgeIsOpen()        { XCTAssertNil(world.resolve(Vec2(-10,300))); XCTAssertNil(world.resolve(Vec2(5,300))) }
func testDellLeftAboveLaptopIsWall() { let c = world.resolve(Vec2(-5,900))!; XCTAssertEqual(c.position, Vec2(0,900)); XCTAssertEqual(c.normal, Vec2(1,0)); XCTAssertEqual(c.kind, .wall) }
func testLaptopRightBelowDellIsWall() { let c = world.resolve(Vec2(5,-100))!; XCTAssertEqual(c.position, Vec2(0,-100)); XCTAssertEqual(c.kind, .wall) }
func testDockTopPushesUpToSinkLevel() { let c = world.resolve(Vec2(900,55))!; XCTAssertEqual(c.position.y, 58, accuracy:0.05); XCTAssertEqual(c.kind, .dock) }
func testDockSidePushesOut()       { XCTAssertEqual(world.resolve(Vec2(662,20))!.position.x, 660, accuracy:0.05) }
func testDockCornerIsRound()       { XCTAssertNil(world.resolve(Vec2(663,57))) }   // outside the 18pt corner arc
```

- [ ] **Step 2: Run** `swift test --filter GeometryTests`. Expected: FAIL (types undefined).
- [ ] **Step 3: Implement** `Vec2`, `Box`, `sdRoundedBox` (the standard rounded-box SDF), `DockShape`, `Contact`, `WorldGeometry`.
- [ ] **Step 4: Run** `swift test --filter GeometryTests`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(core): world geometry with screen union and rounded Dock`.

---

### Task 3: Soft body — shape, step, gravity, collisions

**Files:**
- Create: `Sources/SlimeCore/SlimeShape.swift`, `Sources/SlimeCore/SoftBody.swift`
- Test: `Tests/SlimeCoreTests/SoftBodyTests.swift`

**Interfaces:**
- Consumes: `Vec2`, `Box`, `WorldGeometry`, `Contact` (Task 2).
- Produces:
  - `public enum SlimeShape`
    - `static func restOutline(count: Int, radius: Double) -> [Vec2]`: centered on (0,0), counter-clockwise, using the Global Constraints silhouette: for angle θ, `x = cosθ·R·1.25·(1 + 0.22·max(0,−sinθ)^1.6)`, `y = sinθ·R·0.8·(sinθ > 0 ? 1.05 : 1 − 0.22·0.3·(−sinθ))`.
    - `static func smoothClosed(_ pts: [Vec2], subdivisions: Int) -> [Vec2]`: centripetal Catmull-Rom.
  - `public struct SoftBodyParams: Sendable`, with defaults:
    - `gravity = Vec2(0,-2000)`
    - `shapeCompliance = 2e-4`
    - `edgeCompliance = 5e-6`
    - `areaCompliance = 1e-6`
    - `damping = 0.6` (per second)
    - `substeps = 6`
    - `friction = 0.8`
    - `adhesion = 0.35`
    - `stickTime = 0.25`
  - `public final class SoftBody`
    - `init(center: Vec2, radius: Double, count: Int = 40, params: SoftBodyParams = .init())`
    - `positions: [Vec2]`, `velocities: [Vec2]`
    - `radius: Double`, `restArea: Double`
    - `area: Double`, `centroid: Vec2`, `bounds: Box`
    - `contacts: [Contact?]`: per particle, from the last step.
    - `func step(dt: Double, world: WorldGeometry)`
    - `func setVelocity(_ v: Vec2)`
    - `func translate(by d: Vec2)`

**Algorithm (XPBD, per substep):**
1. Integrate: `v += g·h`, damp, `x* = x + v·h`.
2. Solve, in order:
   - edge-length constraints between ring neighbors;
   - "skip-one" constraints between neighbors two apart (bending);
   - the global area constraint toward `restArea`;
   - shape matching: best-fit rotation of the rest outline onto the current points, then each point is pulled toward its goal with `shapeCompliance`.
3. Collide every particle with `world.resolve`. Move it to `contact.position` and record the contact.
4. `v = (x − x_prev)/h`.

Low shape stiffness is what makes him squishy. Shape matching keeps the slime silhouette, so the body doesn't collapse into a circle or a puddle.

- [ ] **Step 1: Write the failing tests.** World: `WorldGeometry(screens:[Box(0,0,1000,800)], dock:nil)`, R = 26.

```swift
func testRestOutlineProportions() {
  let o = SlimeShape.restOutline(count:64, radius:26); let b = boundsOf(o)
  XCTAssert((62...68).contains(b.width)); XCTAssert((39...44).contains(b.height))
  XCTAssertGreaterThan(widthAt(o, y: b.minY + b.height*0.25), widthAt(o, y: b.minY + b.height*0.75)) }
func testGravityFreeFall() { let s = SoftBody(center:Vec2(500,600), radius:26); let y0 = s.centroid.y
  run(s, seconds:0.2); XCTAssertEqual(y0 - s.centroid.y, 40, accuracy:4) }
func testFallsAndSettlesOnFloor() { let s = SoftBody(center:Vec2(500,300), radius:26); run(s, seconds:3)
  XCTAssertEqual(s.positions.map(\.y).min()!, 0, accuracy:1)
  XCTAssertLessThan(s.velocities.map(\.length).max()!, 5)
  XCTAssertEqual(s.area, s.restArea, accuracy: s.restArea*0.08) }
func testSettledShapeKeepsSlimeProportion() { let s = settled(); let r = s.bounds.width/s.bounds.height; XCTAssert((1.4...2.1).contains(r)) }
func testNoNaNUnderExtremeThrow() { let s = SoftBody(center:Vec2(500,300), radius:26); s.setVelocity(Vec2(4000,3000)); run(s, seconds:2)
  XCTAssert(s.positions.allSatisfy { $0.x.isFinite && $0.y.isFinite && (-0.5...1000.5).contains($0.x) && (-0.5...800.5).contains($0.y) }) }
```

`run(_:seconds:)` steps `1/120` repeatedly. `settled()` runs 3 s from (500,300). `widthAt` and `boundsOf` are test helpers in the test file.

Shared test helpers live in `Tests/SlimeCoreTests/TestSupport.swift`, created in this task and reused by Tasks 4, 5 and 8:
- `run`, `runUntil`, `settled`
- `avgVelocity` (mean particle velocity)
- `minAspect`, `minWidth`, `restWidth`, `restAspect`, `secondsWhile`, `sweepRight`
- `grabbedCentroid` (mean of the grabbed particles)
- `pointInPolygon`, `ellipseSamples`, `blinkGaps`, `stddev`
- `settledSim()` (a `SlimeSimulation` on the owner layout, placed on the Dock and advanced 2 s)

Each task adds the helpers its tests need.

- [ ] **Step 2: Run** `swift test --filter SoftBodyTests`. Expected: FAIL.
- [ ] **Step 3: Implement** `SlimeShape` and `SoftBody` as specified.
- [ ] **Step 4: Run** `swift test --filter SoftBodyTests`. Expected: PASS. If a threshold fails, tune `SoftBodyParams` defaults, never the test numbers.
- [ ] **Step 5: Commit** `feat(core): XPBD soft body with slime rest shape`.

---

### Task 4: Squish, friction and sticky contact

**Files:**
- Create: `Sources/SlimeCore/SoftBody+Contact.swift`
- Modify: `Sources/SlimeCore/SoftBody.swift` (call the contact solver in step 3 of the substep)
- Test: `Tests/SlimeCoreTests/ContactTests.swift`

**Interfaces:**
- Consumes: `SoftBody`, `SoftBodyParams.friction/adhesion/stickTime` (Task 3).
- Produces: `SoftBody.contactCount(kind: SurfaceKind) -> Int` (particles currently touching that kind of surface).

**Behavior:**
- **Friction:** for a particle in contact, remove `friction` × (tangential displacement this substep), Coulomb-style, capped by normal penetration × 4.
- **Adhesion:** a particle that hits a surface with normal speed > 600 pt/s is held at its contact point for up to `stickTime`. It releases early when pulled away by more than `adhesion·R`, which makes the brief wall stick and peel.
- **Squish scales with impact:** this falls out of the low shape stiffness. The tests pin it.

- [ ] **Step 1: Write the failing tests** (same world as Task 3, R = 26).

```swift
func testHarderImpactSquashesMore() {
  let soft = minAspect(dropSpeed:400), hard = minAspect(dropSpeed:2000), rest = restAspect()  // aspect = height/width over 0.5 s after impact
  XCTAssertLessThan(soft, rest - 0.03); XCTAssertLessThan(hard, soft - 0.10) }
func testWallImpactSquashes() { let s = SoftBody(center:Vec2(900,300), radius:26); s.setVelocity(Vec2(1800,0))
  XCTAssertLessThan(minWidth(s, seconds:0.3), 0.75 * restWidth()) }
func testWallBriefStickThenFalls() { let s = SoftBody(center:Vec2(900,300), radius:26); s.setVelocity(Vec2(1800,0))
  let stuck = secondsWhile(s, max:2) { $0.contactCount(kind:.wall) >= 3 }
  XCTAssert((0.08...1.0).contains(stuck)); run(s, seconds:3); XCTAssertGreaterThan(s.contactCount(kind:.floor), 0) }
func testCeilingKillsSidewaysSpeed() { let s = SoftBody(center:Vec2(300,760), radius:26); s.setVelocity(Vec2(1500,600))
  runUntil(s) { $0.contactCount(kind:.ceiling) > 0 }; run(s, seconds:0.1)
  XCTAssertLessThan(abs(avgVelocity(s).x), 0.4 * 1500) }
func testFloorSlideStopsShort() { let s = settled(); let x0 = s.centroid.x; s.setVelocity(Vec2(800,0)); run(s, seconds:1.2)
  XCTAssertLessThan(abs(avgVelocity(s).x), 5); XCTAssertLessThan(s.centroid.x - x0, 250) }
```

- [ ] **Step 2: Run** `swift test --filter ContactTests`. Expected: FAIL.
- [ ] **Step 3: Implement** friction, adhesion and `contactCount(kind:)`.
- [ ] **Step 4: Run** `swift test` (all). Expected: PASS. Tune parameters, not thresholds.
- [ ] **Step 5: Commit** `feat(core): friction, sticky contacts, impact-scaled squish`.

---

### Task 5: Grab, drag and throw

**Files:**
- Create: `Sources/SlimeCore/SoftBody+Grab.swift`
- Test: `Tests/SlimeCoreTests/GrabTests.swift`

**Interfaces:**
- Consumes: `SoftBody`, `WorldGeometry.clampToWorld`.
- Produces:
  - `SoftBody.grab(at p: Vec2) -> Bool`: true if `p` is inside the outline or within 0.3·R of it. Grabs the particles within 0.6·R of `p`, weighted.
  - `SoftBody.drag(to target: Vec2)`: target is clamped to the world in the next `step`.
  - `SoftBody.release()`: caps every particle velocity so the centroid speed is ≤ 2800 pt/s.
  - `SoftBody.isGrabbed: Bool`

**Behavior:** grabbed particles are pulled to `target + their grab offset` with a soft XPBD attachment (compliance 1e-5). The rest of the body hangs and lags, so he stretches below the grab point.

- [ ] **Step 1: Write the failing tests.**

```swift
func testGrabOnlyOnBody() { let s = settled(); XCTAssertTrue(s.grab(at:s.centroid)); s.release(); XCTAssertFalse(s.grab(at:s.centroid + Vec2(200,0))) }
func testDragFollowsAndHangs() { let s = settled(); _ = s.grab(at:s.centroid); let t = s.centroid + Vec2(0,300); s.drag(to:t); run(s, seconds:0.5)
  XCTAssertLessThan((grabbedCentroid(s) - t).length, 15); XCTAssertLessThan(s.centroid.y, t.y) }
func testReleaseKeepsVelocity() { let s = settled(); _ = s.grab(at:s.centroid); sweepRight(s, speed:1000, seconds:0.2); s.release(); run(s, seconds:1.0/120)
  XCTAssert((600...1200).contains(avgVelocity(s).x)) }
func testReleaseVelocityCapped() { let s = settled(); _ = s.grab(at:s.centroid); s.drag(to:s.centroid + Vec2(2000,400)); run(s, seconds:1.0/120); s.release()
  XCTAssertLessThanOrEqual(avgVelocity(s).length, 2801) }
func testDragTargetClampedToWorld() { let s = settled(); _ = s.grab(at:s.centroid); s.drag(to:Vec2(-5000,5000)); run(s, seconds:1)
  XCTAssert(s.positions.allSatisfy { world.resolve($0) == nil || (world.resolve($0)!.position - $0).length < 0.5 }) }
```

- [ ] **Step 2: Run** `swift test --filter GrabTests`. Expected: FAIL.
- [ ] **Step 3: Implement** grab, drag and release.
- [ ] **Step 4: Run** `swift test`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(core): grab, drag and capped throw`.

---

### Task 6: Face layout and blinking

**Files:**
- Create: `Sources/SlimeCore/FaceLayout.swift`
- Test: `Tests/SlimeCoreTests/FaceTests.swift`

**Interfaces:**
- Produces:
  - `public struct SeededRandom: RandomNumberGenerator`: SplitMix64, `init(seed: UInt64)`.
  - `public struct FaceLayout: Equatable, Sendable { left: Vec2; right: Vec2; eyeWidth: Double; eyeHeight: Double }`
    - `static func fit(outline: [Vec2], radius: Double, look: Vec2) -> FaceLayout`
    - Eyes sit at 47% down from the outline's top, offset by `look·(0.2R, 0.1R)`, with spacing 0.37·R × (outline width ÷ rest width, clamped 0.7…1.6).
    - Like the sketch's `draw`: if the outline's span at eye height or its vertical room is too small, shrink the eyes (scale ≥ 0.4) and the spacing so that every eye fits with a 0.72·eyeWidth margin.
  - `public struct BlinkClock`
    - `mutating func advance(dt: Double, using rng: inout some RandomNumberGenerator) -> Double`: returns blink amount 0…1.
    - A blink lasts 0.16 s. The next blink comes after 2…5 s (uniform), or after 0.28 s with 20% probability (double blink).

- [ ] **Step 1: Write the failing tests.**

```swift
func testRestEyesUseSpecSizes() { let f = FaceLayout.fit(outline: SlimeShape.restOutline(count:40, radius:26), radius:26, look:.zero)
  XCTAssertEqual(f.eyeWidth, 7.8, accuracy:0.01); XCTAssertEqual(f.eyeHeight, 10.92, accuracy:0.01); XCTAssertEqual(f.right.x - f.left.x, 19.24, accuracy:0.6) }
func testEyesStayInsideSquashedOutline() { let o = SlimeShape.restOutline(count:40, radius:26).map { Vec2($0.x*0.45, $0.y*1.3) }
  let f = FaceLayout.fit(outline:o, radius:26, look:Vec2(1,0)); XCTAssertLessThan(f.eyeWidth, 7.8)
  XCTAssert(ellipseSamples(f).allSatisfy { pointInPolygon($0, o) }) }   // 8 boundary samples per eye
func testBlinkIntervalsAreIrregular() { var rng = SeededRandom(seed:42); var c = BlinkClock(); let gaps = blinkGaps(&c, &rng, seconds:120)
  XCTAssertGreaterThan(stddev(gaps), 0.4); XCTAssert(gaps.allSatisfy { (0.2...5.2).contains($0) })
  let doubles = Double(gaps.filter { $0 < 0.4 }.count) / Double(gaps.count); XCTAssert((0.05...0.40).contains(doubles)) }
```

- [ ] **Step 2: Run** `swift test --filter FaceTests`. Expected: FAIL.
- [ ] **Step 3: Implement** `SeededRandom`, `FaceLayout.fit` and `BlinkClock`.
- [ ] **Step 4: Run** `swift test`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(core): eye layout that always fits, irregular blinking`.

---

### Task 7: Dock math

**Files:**
- Create: `Sources/SlimeCore/DockMath.swift`
- Test: `Tests/SlimeCoreTests/DockMathTests.swift`

**Interfaces:**
- Produces:
  - `public enum DockMath`
    - `static func cocoaFrame(axPosition: Vec2, axSize: Vec2, primaryScreenHeight: Double) -> Box`: Accessibility uses a top-left origin with y down.
    - `static func fallbackFrame(screen: Box, visible: Box, defaultWidth: Double = 640) -> Box?`: nil when there's no bottom gap.
    - `static func screenIndex(of dock: Box, screens: [Box]) -> Int?`: the screen containing the dock's center.
    - `static func sink(radius: Double) -> Double`: clamp(R·0.14, 3, 6).
    - `static func shape(frame: Box, radius: Double) -> DockShape`: corner radius 18.

- [ ] **Step 1: Write the failing tests.**

```swift
func testAXToCocoa() { XCTAssertEqual(DockMath.cocoaFrame(axPosition:Vec2(660,1018), axSize:Vec2(600,62), primaryScreenHeight:1080), Box(minX:660,minY:0,maxX:1260,maxY:62)) }
func testFallbackFromVisibleFrame() { XCTAssertEqual(DockMath.fallbackFrame(screen:Box(minX:0,minY:0,maxX:1920,maxY:1080), visible:Box(minX:0,minY:62,maxX:1920,maxY:1055)), Box(minX:640,minY:0,maxX:1280,maxY:62)) }
func testFallbackNilWhenNoBottomGap() { XCTAssertNil(DockMath.fallbackFrame(screen:Box(minX:0,minY:0,maxX:1920,maxY:1080), visible:Box(minX:0,minY:0,maxX:1920,maxY:1055))) }
func testDockScreenIndex() { XCTAssertEqual(DockMath.screenIndex(of:Box(minX:660,minY:0,maxX:1260,maxY:62), screens:[Box(minX:0,minY:0,maxX:1920,maxY:1080), Box(minX:-1496,minY:-272,maxX:0,maxY:695)]), 0) }
func testSinkClamp() { XCTAssertEqual(DockMath.sink(radius:26), 3.64, accuracy:1e-9); XCTAssertEqual(DockMath.sink(radius:10), 3); XCTAssertEqual(DockMath.sink(radius:60), 6) }
```

- [ ] **Step 2: Run** `swift test --filter DockMathTests`. Expected: FAIL.
- [ ] **Step 3: Implement** `DockMath`.
- [ ] **Step 4: Run** `swift test`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(core): Dock frame conversion and fallback`.

---

### Task 8: Simulation clock, render state and hit test

**Files:**
- Create: `Sources/SlimeCore/SlimeSimulation.swift`
- Test: `Tests/SlimeCoreTests/SimulationTests.swift`

**Interfaces:**
- Consumes: everything in Tasks 2–7.
- Produces:
  - `public struct ShadowState: Sendable { groundY: Double; centerX: Double; width: Double; heightAbove: Double }`
  - `public struct RenderState: Sendable`
    - `outline: [Vec2]`: smoothed, 3 subdivisions per particle.
    - `bounds: Box`: outline bounds expanded by 0.8·R for glow and shadow.
    - `centroid: Vec2`
    - `radius: Double`
    - `face: FaceLayout`
    - `blink: Double`
    - `sheen: Vec2`, `sheenNormal: Vec2`
    - `shadow: ShadowState?`
  - `public final class SlimeSimulation`
    - `init(world: WorldGeometry, radius: Double = 26, seed: UInt64 = .random(in: 0...UInt64.max))`
    - `func placeOnDock()`: centered on the Dock's top, or on the floor of screen 0 if there's no Dock.
    - `func setWorld(_ w: WorldGeometry)`
    - `func advance(frameDt: Double)`
    - `private(set) var lastStepCount: Int`
    - `var renderState: RenderState { get }`
    - `func hitTest(_ p: Vec2) -> Bool`
    - `func grab(at:) -> Bool`, `drag(to:)`, `release()`: forwarded to the body.

**Rules:**
- `advance` accumulates time and steps `1/120`, at most 12 steps, dropping any excess.
- The sheen is the outline point whose outward normal has the largest dot product with the light `(-0.55, 0.83)`.
- `shadow` uses the first surface found straight below the centroid (raycast via `resolve`, sampling down in 2 pt steps up to 2000 pt).
- `hitTest` is true when `p` is inside the outline and outside `world.dock?.box`.
- `setWorld` moves every particle to `clampToWorld`. If the centroid isn't in any screen, it calls `placeOnDock()`.

- [ ] **Step 1: Write the failing tests.** Fixture world: the owner layout plus the Dock from Task 2.

```swift
func testFixedStepAccumulatorCapsSteps() { let sim = SlimeSimulation(world:w, seed:1); sim.placeOnDock()
  sim.advance(frameDt:1.0/60); XCTAssertEqual(sim.lastStepCount, 2)
  sim.advance(frameDt:0.5);    XCTAssertEqual(sim.lastStepCount, 12)
  XCTAssertGreaterThanOrEqual(sim.renderState.outline.map(\.y).min()!, 57) }      // never through the Dock (top 58)
func testStartsSittingOnDock() { let sim = SlimeSimulation(world:w, seed:1); sim.placeOnDock(); for _ in 0..<60 { sim.advance(frameDt:1.0/60) }
  XCTAssertEqual(sim.renderState.outline.map(\.y).min()!, 58, accuracy:1.5); XCTAssert((660...1260).contains(sim.renderState.centroid.x)) }
func testRenderStateOutlineSmoothed() { let sim = SlimeSimulation(world:w, seed:1); sim.placeOnDock(); XCTAssertEqual(sim.renderState.outline.count, 40*3) }
func testSheenFacesUpperLeftLight() { let s = settledSim().renderState; XCTAssertLessThan(s.sheen.x, s.centroid.x); XCTAssertGreaterThan(s.sheen.y, s.centroid.y) }
func testShadowOnDockWhenSitting() { let s = settledSim().renderState; XCTAssertEqual(s.shadow!.groundY, 58, accuracy:1); XCTAssertLessThan(s.shadow!.heightAbove, 1.5) }
func testHitTestInsideJustOutsideAndOverDock() { let sim = settledSim(); let r = sim.renderState
  XCTAssertTrue(sim.hitTest(r.centroid))
  XCTAssertFalse(sim.hitTest(Vec2(r.outline.map(\.x).max()! + 3, r.centroid.y)))
  XCTAssertFalse(sim.hitTest(Vec2(r.centroid.x, 60)))  }   // inside his sunk bottom AND the Dock frame → click-through
func testWorldChangeReprojectsBody() { let sim = settledSim(); sim.setWorld(WorldGeometry(screens:[Box(minX:-1496,minY:-272,maxX:0,maxY:695)], dock:nil))
  sim.advance(frameDt:1.0/60); let c = sim.renderState.centroid; XCTAssert(Box(minX:-1496,minY:-272,maxX:0,maxY:695).contains(c)) }
```

- [ ] **Step 2: Run** `swift test --filter SimulationTests`. Expected: FAIL.
- [ ] **Step 3: Implement** `SlimeSimulation`, `RenderState` and `ShadowState`.
- [ ] **Step 4: Run** `swift test`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(core): fixed-step simulation, render state, click-through hit test`.

---

### Task 9: Metal renderer

**Files:**
- Create: `Sources/SlimeRender/SlimeShader.swift`
- Modify: `Sources/SlimeRender/SlimeRenderer.swift`
- Test: `Tests/SlimeRenderTests/SlimeRendererTests.swift`

**Interfaces:**
- Consumes: `RenderState` (Task 8).
- Produces:
  - `public final class SlimeRenderer`
    - `init?(device: MTLDevice)`: compiles `SlimeShader.source` with `makeLibrary(source:options:)`.
    - `func encode(_ state: RenderState, viewport: Box, scale: Double, into pass: MTLRenderPassDescriptor, commandBuffer: MTLCommandBuffer)`: draws one quad covering `viewport` in global points. The outline goes in as a buffer of `float2` in viewport-local points.
    - `func renderToTexture(_ state: RenderState, viewport: Box, scale: Double) -> MTLTexture`: for tests, `.bgra8Unorm`, premultiplied alpha.

**Fragment shader** (all values from Global Constraints):
- Signed distance to the outline polygon, Inigo Quilez `sdPolygon`.
- Anti-aliased coverage over one device pixel.
- Body: radial gradient around the centroid, radius `max(width·0.55, height·0.7)`, using the four stops.
- Bottom 0.35·R darkened up to alpha 0.45.
- Inner rim within 0.1·R of the edge.
- Sheen: two soft elongated ellipses at `sheen − sheenNormal·0.16R`, aligned to the tangent. One is 0.30R × 0.075R at alpha 0.5, the other 0.13R × 0.035R at alpha 0.34.
- Eyes: ellipses at `face.left/right` with height × (1 − 0.92·blink) (min 0.2·width), plus glow. Both are multiplied by inside-coverage, so they're clipped to the body.
- Shadow, drawn under the body:
  - ambient ellipse `rx = w·0.66·(1+h/300)`, `ry = R·0.2·(1+h/300)`, `alpha = 0.3·(1−h/280)`;
  - contact ellipse `rx = w·0.5·(1−min(h,60)/200)`, `ry = R·0.075`, `alpha = 0.62·(1−h/45)`.

- [ ] **Step 1: Write the failing tests.**

```swift
func testShaderCompiles() { XCTAssertNotNil(SlimeRenderer(device: MTLCreateSystemDefaultDevice()!)) }
func testPixelsInsideOutsideAndEyes() {
  let st = restRenderState()   // SlimeSimulation on a single 400x300 screen, settled, render state
  let tex = renderer.renderToTexture(st, viewport:st.bounds, scale:2)
  XCTAssertGreaterThan(alpha(tex, at: st.centroid - Vec2(0, st.radius*0.4)), 0.95)    // body interior below the eyes
  XCTAssertLessThan(alpha(tex, at: Vec2(st.bounds.minX+1, st.bounds.maxY-1)), 0.01)  // empty corner
  XCTAssertGreaterThan(luminance(tex, at: st.face.left), 0.8) }                        // glowing eye
```

`alpha` and `luminance` read the pixel at a global point mapped into the texture.

- [ ] **Step 2: Run** `swift test --filter SlimeRendererTests`. Expected: FAIL.
- [ ] **Step 3: Implement** the shader and the renderer.
- [ ] **Step 4: Run** `swift test`. Expected: PASS.
- [ ] **Step 5:** Write one rendered rest frame to `build/stage1-render.png` from the test (behind `SLIME_WRITE_PNG=1`) and compare it by eye with the sketch's hero view: shape, rim, sheen and eyes.
- [ ] **Step 6: Commit** `feat(render): Metal SDF slime renderer`.

---

### Task 10: Overlays, input, click-through and wiring

**Files:**
- Create: `Sources/Slime/AppDelegate.swift`, `DockAX.swift`, `OverlayController.swift`, `OverlayPanel.swift`
- Modify: `Sources/Slime/main.swift` (set the delegate)

**Interfaces:**
- Consumes: `SlimeSimulation`, `RenderState`, `DockMath`, `WorldGeometry` (Core); `SlimeRenderer` (Render).
- Produces (inside the app):
  - `DockAX.frame() -> Box?`:
    1. `AXUIElementCreateApplication` for the running `com.apple.dock`.
    2. Find the child with role `AXList`.
    3. Read `AXPosition` and `AXSize`, then convert with `DockMath.cocoaFrame`.
    4. Return nil when untrusted.
  - `OverlayController.sync(screens: [NSScreen])`: one panel per screen.
  - `OverlayController.present(_ state: RenderState)`: positions each panel's `CAMetalLayer` at `state.bounds ∩ screen`. The drawable size is the layer size × `backingScaleFactor`. It draws only on screens the bounds intersect and hides the layer elsewhere.

**Overlay panel:**
- `NSPanel` with style `[.borderless, .nonactivatingPanel]`, `isOpaque = false`, `backgroundColor = .clear`, `hasShadow = false`.
- `level = NSWindow.Level(Int(CGWindowLevelForKey(.dockWindow)) + 1)`.
- `collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]`.
- Frame = the screen frame. `ignoresMouseEvents = true` by default.
- The content view returns `acceptsFirstMouse = true`. It forwards:
  - `mouseDown` → `sim.grab(at:)`;
  - `mouseDragged` → `sim.drag(to:)`;
  - `mouseUp` → `sim.release()`;
  - `rightMouseDown` → the temporary `NSMenu` with Quit.

**Each display-link tick** (`NSScreen.main?.displayLink(target:selector:)`, re-created on screen changes):
1. `sim.advance(frameDt:)`.
2. `present(sim.renderState)`.
3. Click-through: set every panel's `ignoresMouseEvents = !(sim.hitTest(NSEvent.mouseLocation) || dragging)`.

**Startup:**
1. `AXIsProcessTrustedWithOptions([prompt: true])`.
2. Build the world from `NSScreen.screens` frames, plus `DockAX.frame()` or `DockMath.fallbackFrame`, shaped with `DockMath.shape`.
3. `placeOnDock()`.

On `NSApplication.didChangeScreenParametersNotification`, and every 2 s while the Accessibility grant has just changed or the Dock frame differs, rebuild the world → `sim.setWorld` → `sync`.

- [ ] **Step 1: Implement** the four files as specified.
- [ ] **Step 2: Run** `swift test` (nothing regresses) and `scripts/make-app.sh`. Expected: the build succeeds and `build/Slime.app` is signed with the stable identity (`codesign -dv build/Slime.app` shows it).
- [ ] **Step 3: Manual verification** (`open build/Slime.app`, grant Accessibility when asked, relaunch once). Check each item and note the result in the commit body:
  - [ ] He sits on the Dock of the Dell, centered, bottom just inside the Dock's top edge, not hovering and not sunk to the icons.
  - [ ] Clicking a Dock icon right under him launches the app. Clicking 3 pt beside him reaches the window underneath.
  - [ ] Grabbing him anywhere on his body lifts him. He hangs and stretches below the cursor.
  - [ ] A hard throw at the right wall pancakes him much more than a gentle toss. He sticks briefly, then peels and falls.
  - [ ] Throwing him at the ceiling squashes him and kills his sideways speed.
  - [ ] A hard drop splats him flat, then he re-forms. A soft drop just squishes.
  - [ ] Dragging him onto the laptop screen works. He falls to the laptop's floor (272 pt lower) and the edges where no screen continues act as walls.
  - [ ] He's crisp at Retina scale on both screens, the eyes blink irregularly, and they stay inside his body when he's squashed.
  - [ ] Activity Monitor: under about 2% CPU while he sits still.
  - [ ] Right-click → Quit exits.
- [ ] **Step 4: Commit** `feat(app): overlay panels, input, click-through, Dock lookup — stage 1 playable`.

---

## Later stages (separate plans, written when we get there)

2. Faces and idle life, including the duck-in-Dock behavior and irregular idle motion.
3. Crawling.
4. Climbing.
5. Menus and settings (sucked into the window).
6. Bubbles and the stats pop-up.
7. Two screens and following the Dock.
