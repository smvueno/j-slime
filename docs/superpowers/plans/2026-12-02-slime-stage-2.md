# Desktop Slime — Stage 2 ("Faces and idle life") Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** He comes alive on the Dock. He has all twelve faces, blinks, watches the cursor, enjoys being petted, breathes irregularly, looks around, wiggles, hops, naps, reacts to being grabbed, shaken, thrown and splatted, and ducks out of the way while the cursor is in the Dock.

**Architecture:**
- **Muscles, not animation.** Behaviors move him only through the real soft body. A `Pose` (squash and lean) changes the goal of the soft body's shape memory, with an extra pose pull. Hops are a velocity push. Idle nudges are a small push on a patch of skin. Collisions and contacts stay physical, so every move blends into the next.
- **A mind.** `SlimeMind` lives in `SlimeCore`. It is pure and seeded, and runs once per 1/120 s physics step. It takes what the body and the cursor are doing, and returns a pose, pushes and the face.
- **Drawing.** The eyes, in all twelve shapes, are drawn in the existing Metal shader, clipped to the body. Props outside the eyes (`?`, `!`, `z`, hearts, stars, sweat drops, tears) are laid out in `SlimeCore` and drawn by a Core Animation layer above the Metal layer. Stage 6 bubbles will reuse that layer.

**Tech Stack:** Swift 6.2, SwiftPM, XCTest, Metal (runtime-compiled shader), QuartzCore/Core Animation, CoreText (glyph paths), AppKit. No third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-12-01-desktop-slime-design.md` (§2 anti-goals, §5.1 eyes, §5.2 ducking, §5.3 faces, §5.4 behaviors, §5.9 muscles and idle motion, §5.10 frame rate). Physics: `docs/superpowers/specs/2026-12-02-softbody-physics.md`. Look and timing reference: `docs/reference/slime-sketch.html` (`drawEyes`, `drawProps`, `SPREAD`, `playStep`, `land`, `wallHit`, `ceilHit`). Copy the sketch's faces, props and reaction thresholds. Do **not** copy its body wobble or `tV`/`tL` spring animation.

## Global Constraints

- Everything in Stage 1's Global Constraints still applies: coordinates are global Cocoa points with y up, physics runs at a fixed 1/120 s step, and click-through rules are unchanged.
- **Physics thresholds encode the owner's feel.** If a test fails, tune `SlimeMaterial.poseStrength` or the numbers in `SlimeMind`. Never change a test threshold. Existing `PhysicsTests` must keep passing unchanged.
- **No new Settings sliders.** The saved tuning file stays version 2.
- **Eyes never leave his body**, in every face, at every squash.
- **No pops:** a face change happens at the closed middle of a 0.16 s close-and-open (the "swap"). Props fade out and in with the swap. Eye spacing eases at 12/s. Poses ease at 10/s.
- **Idle motion never loops:** no fixed-period sine wave on his body. Breaths get a random length and depth each time. Face animations (a star pulsing, a spiral spinning) may use sines, as in the sketch.
- **Out of scope here:** speech bubbles (Stage 6; skip every `say()` in the sketch), crawling and peeking (Stage 3; left out of the idle mix), and climbing (Stage 4).
- **CPU:** under about 2% average while he idles on the Dock. Render at 30 fps while he's calm, at full rate otherwise. Pause the display link while the screens sleep or the session is inactive.
- Face animation time wraps at 3600 s before it reaches the shader, to keep `float` precise.
- Commit after every task with the message given.

## Review Focus

1. **He's grabbed in the middle of a hop, splat or nap.** The pose drops to neutral and no pending push fires afterwards. Test: `testHeldCancelsEverything` (Task 6), `testGrabMidHopCancelsPoseAndHop` (Task 7).
2. **The cursor sits on the Dock for minutes** (normal Dock use). He stays ducked, still, and on the same spot, with no jitter or drift. Test: `testLongDuckStaysPutAndStill` (Task 7).
3. **The Dock moves, or a screen is unplugged, mid-behavior.** The mind resets to idle with a neutral pose, and nothing scheduled fires into the new world. Test: `testWorldChangeMidHopResets` (Task 7).
4. **Sliders at their ends while muscles work** (Weight 1200, Softness 0 or 1). Ducks and hops stay smooth, with no folds, size loss or wall entry. Test: `testPoseIsSafeAtEverySliderEnd` (Task 1).
5. **He's on the floor, not the Dock, and the cursor goes into the Dock.** He doesn't duck: ducking is only for sitting on the Dock. Test: `testNoDuckWhenOffTheDock` (Task 7).

---

## File Structure

```
Sources/SlimeCore/
  Pose.swift            NEW   Pose (squash, lean), area-keeping transform
  SoftBody.swift        MOD   pose pull in shape memory, push, nudge, Impact, velocity, isTouching
  Face.swift            NEW   FaceKind (12), FaceState (override, swap, spread, look, blink)
  FaceLayout.swift      MOD   `spread` parameter; BlinkClock stays here
  Props.swift           NEW   Prop, PropShape, PropColor, PropLayout
  Breather.swift        NEW   irregular breathing
  SlimeMind.swift       NEW   MindInput, MindOutput, Nudge, Activity, SlimeMind
  SlimeSimulation.swift MOD   pointer, mind wiring, RenderState face fields, isCalm, isDucking
Sources/SlimeRender/
  SlimeShader.swift     MOD   twelve eye shapes, swap, face colors
  SlimeRenderer.swift   MOD   new uniforms (stride 128)
Sources/Slime/
  PropsLayer.swift      NEW   draws [Prop] with CAShapeLayers
  OverlayPanel.swift    MOD   props layer above the Metal layer
  OverlayController.swift MOD present props, setBehindDock
  AppDelegate.swift     MOD   pointer feed, duck level, 30 fps when calm, sleep pause
scripts/softbody-lab/softbody_lab.py  MOD  pose pull mirror for feel tuning
Tests/SlimeCoreTests/  PoseTests, FaceTests (MOD), PropsTests, BreatherTests, MindTests, SimulationTests (MOD)
Tests/SlimeRenderTests/ SlimeRendererTests (MOD), FaceSheet.swift (NEW, env-gated)
```

---

### Task 1: Muscles — pose, push, nudge and impacts on the soft body

**Files:**
- Create: `Sources/SlimeCore/Pose.swift`, `Tests/SlimeCoreTests/PoseTests.swift`
- Modify: `Sources/SlimeCore/SoftBody.swift` (`SlimeMaterial`, `solveMemory`, `collide`, `step`, new public API), `scripts/softbody-lab/softbody_lab.py`

**Interfaces:**
- Produces:
  - `public struct Pose: Equatable, Sendable { public var squash: Double; public var lean: Double; public static let neutral; public init(squash: Double = 0, lean: Double = 0); public func clamped() -> Pose; func apply(_ p: Vec2) -> Vec2; var amount: Double }`
    - Ranges: `squash` −0.3…0.5 (positive is flatter and wider), `lean` −0.4…0.4 (positive tips his top toward +x). NaN becomes 0.
    - `apply`: `y' = (1 − squash)·y`, `x' = x / (1 − squash) + lean·y'`. This keeps the area exactly.
    - `amount = min(1, |squash|/0.5 + |lean|/0.4)`.
  - On `SoftBody`:
    - `public var pose: Pose`, clamped on set.
    - `public var velocity: Vec2` (mean velocity).
    - `public var isTouching: Bool`.
    - `public func push(_ dv: Vec2)` adds `dv` to every point's velocity.
    - `public func nudge(index: Int, speed: Double)` pushes points `index−3…index+3` (wrapping) outward from the centroid at `speed · exp(−(k/2)²)`, where k is the distance from `index`.
    - `public private(set) var lastImpact: Impact?`
  - `public struct Impact: Equatable, Sendable { public var speed: Double; public var kind: SurfaceKind; public var normal: Vec2 }`
  - `SlimeMaterial.poseStrength` (static, per substep). Start at `3e-3` and tune.

- [ ] **Step 1: Prototype in the lab.** In `softbody_lab.py`, give `solve_memory` the same posed goal and pose pull as Step 4. Add two scenes: a duck (squash 0.4 for 1 s, then neutral for 1.5 s) and a hop (push up `sqrt(2·weight·1.6·R)`). Run `python3 scripts/softbody-lab/softbody_lab.py build/sim-stage2`. Pick the `poseStrength` where the duck reads clearly and comes back with one soft jiggle. Write it down for Step 4.

- [ ] **Step 2: Write the failing tests** in `PoseTests.swift`. Use `settled()`, `run(_:seconds:)`, `softBodyTestWorld` and `slider.write` from `TestSupport`/`PhysicsTests`.
```swift
func testPoseKeepsArea()            // apply() to a unit square: polygon area unchanged within 1e-9, for squash -0.3, 0.5 and lean ±0.4
func testPoseIsClamped()            // Pose(squash: 2, lean: -3).clamped() == Pose(squash: 0.5, lean: -0.4); NaN -> 0
func testDuckSquashesAndRecovers() {
    let b = settled(); let h0 = b.bounds.height
    b.pose = Pose(squash: 0.4); run(b, seconds: 0.4)
    XCTAssertLessThanOrEqual(b.bounds.height, 0.72 * h0)
    b.pose = .neutral; run(b, seconds: 1.0)
    XCTAssertGreaterThanOrEqual(b.bounds.height, 0.95 * h0)
}
func testLeanTipsTheTop()           // lean 0.3 for 0.3 s: mean x of the top third of points minus mean x of the bottom third >= 0.15 * radius
func testPushHopsToPhysicsHeight()  // push (0, sqrt(2*2500*1.6*26)): highest bounds.minY rise above the start is within 1.6*26 ± 30%
func testImpactReportsLandingSpeed() // body 400 pt above the floor, dropped: the first non-nil lastImpact has kind .floor,
                                     // normal.y > 0.9, speed within 10% of sqrt(2*2500*400)
func testImpactReportsWallHit()     // body in the air moving +x at 1500: lastImpact.kind == .wall, normal.x < -0.9, speed > 1200
func testNudgeIsSmallAndLocal()     // nudge(index: 0, speed: 20): only points within 3 of index 0 change velocity; centroid stays within 0.5 pt after 1 s
func testPoseIsSafeAtEverySliderEnd() // for every TuningSlider end: duck 0.5 for 0.5 s, then a lean of ±0.4 alternated every 0.18 s for 1 s:
                                      // sharpest bend > 95°, area within 0.93…1.03 of rest, slimeClearance > -0.5 for every point
```
- [ ] **Step 3: Run** `swift test --filter PoseTests`. Expected: they fail to compile (`Pose` and the new API don't exist yet).
- [ ] **Step 4: Implement.**
  - `solveMemory`: `goal = c + rotate(pose.apply(rest[i]), r)`. Change the pull to `min(k + stretchResist·over² + poseStrength·pose.amount, 0.2)`. A neutral pose is today's rule exactly, so existing `PhysicsTests` stay green.
  - `lastImpact`: reset to nil at the start of `step`. Record the mean velocity at step start and which points were pressed at step start. In `collide`, a point that wasn't pressed at step start and becomes pressed gives `speed = max(0, −meanAtStart · normal)`. Keep the largest, with that point's `kind` and `normal`.
- [ ] **Step 5: Run** `swift test`. Expected: all tests pass, old and new. If a pose test fails, tune `poseStrength` only.
- [ ] **Step 6: Commit** `feat(physics): muscles — pose pull, push, nudge and impact read-out`

---

### Task 2: Faces — kinds, timed overrides, swap-in-a-blink, spread and look

**Files:**
- Create: `Sources/SlimeCore/Face.swift`
- Modify: `Sources/SlimeCore/FaceLayout.swift` (`fit` gains `spread`), `Tests/SlimeCoreTests/FaceTests.swift`

**Interfaces:**
- Consumes: `BlinkClock`, `SeededRandom`, `FaceLayout` (existing).
- Produces:
  - `public enum FaceKind: UInt32, CaseIterable, Sendable { case content, happy, excited, love, wink, surprised, confused, sleepy, sad, determined, ouch, dizzy }`. The raw values (0…11, in this order) are what the shader reads.
  - `FaceKind.spread: Double`: happy 1.18, excited 1.34, love 1.34, wink 1.15, ouch 1.30, dizzy 1.25, surprised 1.10, and 1.0 for the rest.
  - `FaceKind.blinks: Bool`: true for content, wink, sad, determined and confused.
  - `public struct FaceState: Sendable`:
    - Read-only: `kind` (drawn now), `spread`, `look: Vec2`, `blink: Double`, `swap: Double`.
    - Settable: `base: FaceKind`, `lookTarget: Vec2`.
    - `init(base: FaceKind = .content)`
    - `var wanted: FaceKind`: the override if one is running, otherwise `base`.
    - `mutating func show(_ kind: FaceKind, for seconds: Double)`: a new call replaces the running override.
    - `mutating func clearOverride()`
    - `mutating func advance(dt: Double, using rng: inout some RandomNumberGenerator)`
  - `FaceLayout.fit(outline:radius:look:spread: Double = 1)`: eye spacing becomes `0.37·R·wq·spread`, before the existing fit-inside shrinking.

**Rules:**
- **Swap.** When `wanted != kind` and no swap is running, start a 0.16 s swap with `swap = sin(π·t/0.16)`. At the midpoint, set `kind = wanted`, using the latest `wanted` at that moment.
- **Easing.** `spread` eases toward `kind.spread` at rate 12/s (`x += (target − x)·min(1, 12·dt)`). `look` eases toward `lookTarget` at 9/s.
- **Blink.** Comes from `BlinkClock`, but is forced to 0 while `kind.blinks` is false or a swap is running.

- [ ] **Step 1: Write the failing tests** in `FaceTests.swift`:
```swift
func testOverrideExpiresBackToBase()        // base .content, show(.ouch, for: 1.0); after 0.5 s wanted == .ouch, after 1.3 s kind == .content
func testFaceChangesInsideAClosedSwap()     // step at 1/120 s; on the step where kind changes, swap >= 0.9
func testSpreadEasesAndNeverJumps()         // .content -> .excited: per-step |Δspread| <= 12*dt*|1.34-1| + 1e-9; within 2% of 1.34 after 0.6 s
func testNoRandomBlinkOnFacesThatDontBlink() // base .happy for 30 s: blink == 0 on every step
func testLookEasesTowardTarget()            // lookTarget (1,0): look.x in 0.5…0.8 after 0.1 s, > 0.98 after 0.5 s
func testSpreadWidensEyesButKeepsThemInside() // rest outline: spread 1.34 eye distance >= 1.25x the spread-1 distance; ellipseSamples all inside
```
- [ ] **Step 2: Run** `swift test --filter FaceTests`. Expected: compile failure (`FaceKind` doesn't exist yet).
- [ ] **Step 3: Implement** `Face.swift` and the `spread` parameter.
- [ ] **Step 4: Run** `swift test`. Expected: all pass, including the three existing face tests.
- [ ] **Step 5: Commit** `feat(core): twelve face kinds with blink-hidden swaps and eased spacing`

---

### Task 3: Draw the twelve eye shapes in Metal

**Files:**
- Modify: `Sources/SlimeRender/SlimeShader.swift`, `Sources/SlimeRender/SlimeRenderer.swift`, `Sources/SlimeCore/SlimeSimulation.swift` (`RenderState` fields only), `Tests/SlimeRenderTests/SlimeRendererTests.swift`
- Create: `Tests/SlimeRenderTests/FaceSheet.swift`

**Interfaces:**
- Consumes: `FaceKind` (Task 2).
- Produces, on `RenderState` (init parameters with these defaults, so existing call sites compile):
  - `public var faceKind: FaceKind = .content`
  - `public var faceSwap: Double = 0`
  - `public var faceTime: Double = 0`
  - `blink` keeps its meaning: the random blink, applied to oval eyes only.
- Shader uniforms: add `float swap; float faceTime;` after `shadowFade`, and `uint faceKind;` after `hasShadow`. The stride becomes **128**. Update `checkUniformLayout` with the new offsets and stride. The renderer passes `faceTime` wrapped with `fmod(time, 3600)`.

**Eye geometry.** Per eye, at center `(x, y)` (y up), with fitted `ew`/`eh` from `FaceLayout`, `side` = −1 for the left eye and +1 for the right, and `t = faceTime`. Sizes are relative to these.

| Kind | Shape (white `#eef2ff`, glow `rgba(160,185,255,.9)` unless noted) |
|---|---|
| content | oval `ew × eh` (today's eye), blinks |
| happy | arc stroke, width `0.32·ew`, circle center `(x, y − 0.16·eh)`, radius `0.6·ew`, angles 0.04π…0.96π (an upward ∩) |
| wink | right eye: the happy arc. Left eye: oval `0.95·ew × 0.8·eh` at `(x, y − 0.06·eh)`, blinks |
| ouch | chevron stroke, width `0.4·ew`. With `s = 0.78·ew` and `d = −side`: `(x − d·0.7s, y + 0.85s) → (x + d·0.6s, y) → (x − d·0.7s, y − 0.85s)`. Left eye is `>`, right eye is `<` |
| surprised | oval `1.25·ew × 1.25·eh`, no blink |
| excited | 5-point star, fill `#ffe27a`, glow `rgba(255,220,120,.9)`. Outer `1.3·ew·p`, inner `0.58·ew·p`, `p = 1 + 0.12·sin(12t + side)`, rotated `0.25·sin(4t)`, one point up |
| love | heart, fill `#ff6f9f`, glow `rgba(255,110,160,.85)`, size `1.55·ew·p`, `p = 1 + 0.12·sin(9t)`. Shape is the sketch's `heart()`, flipped to y up |
| dizzy | spiral stroke, width `0.3·ew`, two turns, `r(a) = a/(4π)·1.15·ew`, rotating at `7·t·side` rad/s |
| sleepy | oval `ew × eh`, keeping only the part below `y − 0.08·eh` (half-closed), no blink |
| sad | oval `0.95·ew × 0.95·eh` at `(x, y − 0.08·eh)`, keeping only the part below the line through `(x − side·0.55ew, y + 0.6·eh)` and `(x + side·0.55ew, y + 0.1·eh)`. Blinks |
| determined | oval `ew × eh`, keeping only the part below the line through `(x − side·0.55ew, y + 0.1·eh)` and `(x + side·0.55ew, y + 0.6·eh)`. Blinks |
| confused | left: oval `1.08·ew × 1.08·eh`, blinks. Right: oval `0.85·ew × max(0.42·eh, 0.3·ew)` at `(x, y + 0.1·eh)`, rotated −0.35 rad |

**Shading rules for every shape:**
- Use a signed distance `d`. For strokes, `d = distance to the curve − width/2`. Coverage is `saturate(0.5 − d/px)`.
- Glow is today's Gaussian halo on `max(d, 0)`, with `mass` taken from the shape's half-thickness instead of `min(rx, ry)`.
- Everything is multiplied by body `coverage`, so it's clipped to the body.
- **Swap** squeezes every shape vertically about its eye center: evaluate the shape at `(p.x, y + (p.y − y) / max(1 − 0.92·swap, 0.08))`.

- [ ] **Step 1: Write the failing tests** in `SlimeRendererTests.swift`. Use `restRenderState()`, `luminance`, `alpha` and the `sample` helper; add a local point-in-polygon helper.
```swift
func testEveryFaceStaysInsideTheBody()  // for each FaceKind at faceTime 0.4: no pixel with luminance > 0.55 lies outside the outline polygon
func testFaceColors()                   // eye center: excited r>0.8,g>0.7,b<0.6; love r>0.8,g<0.6; content r,g,b all >0.8
func testHappyEyeIsAnArc()              // luminance at the eye center < 0.35; at (x, y - 0.16*eh + 0.6*ew) > 0.6
func testSwapClosesEveryShape()         // faceSwap 1 for each kind: luminance at (x, y ± 0.35*eh) < 0.4 for both eyes
func testUniformStrideIs128()           // MemoryLayout<SlimeUniforms>.stride == 128
```
- [ ] **Step 2: Run** `swift test --filter SlimeRendererTests`. Expected: FAIL (no `faceKind` on `RenderState`).
- [ ] **Step 3: Implement** the uniforms, the `RenderState` fields and the shader shapes.
- [ ] **Step 4: Add** `FaceSheet.swift`: `SLIME_FACE_SHEET=1 swift test --filter FaceSheet` writes `build/faces/<kind>.png` at 4× scale, one per kind, plus `swap-half.png` (content at swap 0.5). Without the variable it returns at once, like `FeelFilm`.
- [ ] **Step 5: Run** `swift test`. Expected: all pass. Then run `SLIME_FACE_SHEET=1 swift test --filter FaceSheet` and compare the twelve PNGs side by side with the sketch's face sheet. Shapes, colors and proportions should match.
- [ ] **Step 6: Commit** `feat(render): twelve eye shapes with glow, clipped to the body`

---

### Task 4: Props layout (?, !, z, hearts, stars, sweat drops, tears)

**Files:**
- Create: `Sources/SlimeCore/Props.swift`, `Tests/SlimeCoreTests/PropsTests.swift`

**Interfaces:**
- Consumes: `FaceKind`, `FaceLayout`, `Box`, `Vec2`.
- Produces:
  - `public enum PropShape: Equatable, Sendable { case glyph(Character); case heart; case star(points: Int, innerRatio: Double); case drop }`
  - `public enum PropColor: Sendable { case white, gold, pink, water }`. Gold is `#ffe27a`, pink is `#ff6f9f`, water is the drop gradient.
  - `public struct Prop: Equatable, Sendable { shape, center: Vec2, size: Double, rotation: Double /* rad, counter-clockwise */, alpha: Double, color: PropColor }`
  - `public enum PropLayout { public static func props(kind: FaceKind, time t: Double, outline B: Box, face: FaceLayout, radius R: Double) -> [Prop] }`

**Layout.** `top = B.maxY`, `cx = B.center.x`, `w = B.width`, `hx = B.maxX − 0.05R`, `hy = top + 0.15R`, and `frac(x) = x − floor(x)`. Content, happy and wink return `[]`.

| Kind | Props |
|---|---|
| confused | `glyph("?")` at `(hx + 0.15R, hy + 0.10R + 0.06R·sin 3t)`, size `0.62R`, rotation `−0.25·sin 2t`, white |
| surprised | `glyph("!")` at `(hx + 0.10R, hy + 0.05R)`, size `0.62R`, rotation −0.15, white |
| sleepy | 3× `glyph("z")`: `p = frac(0.45t + i/3)`, at `(hx + 0.6R·p, hy + 0.9R·p)`, size `R·(0.24 + 0.24p)`, rotation 0.2, alpha `sin πp`, white |
| love | 3× heart: `p = frac(0.6t + i/3)`, at `(cx + (i−1)·0.6R + 0.1R·sin(3t + i), top + 1.1R·p)`, size `0.24R`, alpha `sin πp`, pink |
| excited | 4× star(4, 0.3): `a = i·π/2 + 0.9t`, at `(cx + 0.6w·cos a, top − 0.2R − 0.5R·sin a)`, size `0.13R·(0.55 + 0.45·sin(9t + 1.7i))`, gold |
| ouch | drop: `p = frac(0.7t)`, at `(B.maxX − 0.14w, top − 0.05R − 0.22R·p)`, size `0.17R`, rotation −0.18, alpha `min(1, 3(1−p), 8p)` (the `8p` fade-in fixes the sketch's pop), water |
| determined | drop at `(B.maxX − 0.14w, top − 0.05R − 0.02R·sin 3t)`, size `0.17R`, rotation −0.18, alpha 1, water |
| sad | tear: `p = frac(0.55t)`, shown only while `p < 0.85`, at `(face.right.x + 0.25·face.eyeWidth, face.right.y − 0.4·face.eyeHeight − 0.32R·p)`, size `0.34·face.eyeWidth`, alpha `sin(π·p/0.85)`, water |
| dizzy | 3× star(5, 0.45): `a = 4t + i·2π/3`, at `(cx + 0.36w·cos a, top + 0.12R − 0.16R·sin a)`, size `0.1R`, rotation `−a`, gold |

- [ ] **Step 1: Write the failing tests:**
```swift
func testQuietFacesHaveNoProps()       // content, happy, wink -> []
func testPropsStayNearHisHead()        // every kind, t in 0..<10 step 0.05: each center has x within B.minX-1.4R…B.maxX+1.4R and y within B.minY…top+1.6R
func testPropsNeverPop()               // every kind, t from 0 to 10 at 1/120 s: |Δalpha| <= 0.12 per step for the prop at the same index;
                                       // when both alphas > 0.05, |Δcenter| <= 0.1R
func testTearStartsAtTheRightEye()     // sad at t = 0.01: one drop within 0.3*eyeWidth of (right.x + 0.25*eyeWidth, right.y - 0.4*eyeHeight)
func testPropCounts()                  // sleepy 3, love 3, excited 4, dizzy 3, ouch 1, determined 1, confused 1, surprised 1
```
- [ ] **Step 2: Run** `swift test --filter PropsTests`. Expected: compile failure.
- [ ] **Step 3: Implement** `Props.swift` from the table.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): face props laid out around his head`

---

### Task 5: Irregular breathing

**Files:**
- Create: `Sources/SlimeCore/Breather.swift`, `Tests/SlimeCoreTests/BreatherTests.swift`

**Interfaces:**
- Produces: `public struct Breather: Sendable { public init(); public mutating func advance(dt: Double, sleepy: Bool, using rng: inout some RandomNumberGenerator) -> Double }`. It returns a squash amount (≥ 0) to add to the pose. For tests, it exposes `private(set) var durations: [Double]` with the last 64 breath lengths.

**Rules:**
- Each breath picks its own length and depth when it starts:
  - awake: length `rand(2.6, 4.4)` s, depth `rand(0.015, 0.035)`
  - sleepy: length `rand(3.6, 5.6)` s, depth `rand(0.04, 0.07)`
- Shape: `depth·(1 − cos 2πφ)/2`, where φ runs from 0 to 1 over the breath.
- When awake, 15% of breaths are followed by a pause of `rand(0.4, 1.2)` s at 0.
- Switching between awake and sleepy takes effect at the next breath, so the value never jumps.

- [ ] **Step 1: Write the failing tests:**
```swift
func testBreathsAreIrregular()          // 60 breaths: stddev(durations) > 0.3; no two consecutive durations within 0.05 of each other
func testBreathIsSmooth()               // 120 s at 1/120: |Δ| per step <= 0.002, including across a sleepy/awake switch at 37.3 s
func testSleepyBreathsAreSlowerAndDeeper() // 60 s each: sleepy mean duration > awake + 0.8; sleepy max > awake max + 0.02
```
- [ ] **Step 2: Run** `swift test --filter BreatherTests`. Expected: compile failure.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): breathing that never settles into a rhythm`

---

### Task 6: The mind — idle mix, reactions, cursor, petting and ducking

**Files:**
- Create: `Sources/SlimeCore/SlimeMind.swift`, `Tests/SlimeCoreTests/MindTests.swift`

**Interfaces:**
- Consumes: `Pose`, `Impact` (Task 1); `FaceState`, `FaceKind` (Task 2); `Breather` (Task 5); `SeededRandom`.
- Produces:
```swift
public struct MindInput: Sendable {
    public var dt: Double; public var radius: Double; public var weight: Double   // weight = params.weight, for hop speed
    public var centroid: Vec2; public var velocity: Vec2
    public var isHeld: Bool; public var isTouching: Bool; public var onDock: Bool
    public var impact: Impact?
    public var pointer: Vec2?; public var pointerOnBody: Bool; public var pointerInDock: Bool
}
public struct Nudge: Equatable, Sendable { public var index: Int; public var speed: Double }
public struct MindOutput: Equatable, Sendable { public var pose: Pose; public var push: Vec2; public var nudge: Nudge? }
public enum Activity: Equatable, Sendable { case idle, lookingAround, wiggling, hopping, happyBounce, napping, held, flying, splat, reforming, ducking }
public struct SlimeMind: Sendable {
    public private(set) var face: FaceState
    public private(set) var activity: Activity
    public private(set) var time: Double
    public var isCalm: Bool        // idle, lookingAround or napping; touching; not held; |velocity| < 8
    public var isDucking: Bool     // activity == .ducking
    public init(seed: UInt64)
    public mutating func step(_ input: MindInput) -> MindOutput
    public mutating func reset()   // idle, neutral pose, base .content, override cleared, schedule cleared
    enum IdleAction: CaseIterable { case lookAround, excitedHop, wiggle, nap, happyBounce, stayStill }
    mutating func start(_ action: IdleAction)   // internal: the idle picker calls it, and tests use it to force an action
}
```
Scheduled steps (hop take-off, the second hop, wiggle beats, splat stages) are kept in an internal list keyed by `time`. They are cleared by `reset()`, by being grabbed and by a new impact reaction.

**Rules, in priority order each step.** Speeds are in pt/s and times in seconds. Thresholds come from the sketch's `land`, `wallHit`, `ceilHit` and pointer handlers.
1. **Grabbed** (`isHeld` turns true): clear the schedule and the pose, `show(.surprised, 0.35)`, `base = .happy`, activity `.held`. While held:
   - `|velocity| > 1400` → `show(.excited, 0.5)`.
   - `lookTarget = (clamp(v.x/500, −1, 1), clamp(v.y/500, −1, 1))`.
2. **Let go** (`isHeld` turns false):
   - Speed `> 900` → `show(.excited, 0.8)`; otherwise `clearOverride()`.
   - `base = .content`, activity `.flying`, until `isTouching` and `|velocity| < 60`; then `.idle` with a timer of `rand(0.7, 1.3)`.
   - While flying, he looks where he's going: the same `lookTarget` rule as while held.
3. **Impact**, not held. Classify by normal: `n.y > 0.7` is a landing, `n.y < −0.7` is the ceiling, anything else is a wall.
   - Landing over 1050 → **splat**:
     - `show(.dizzy, 0.6)`, pose squash 0.45 for 0.6 s.
     - Then pose neutral, `show(.ouch, 1.1)`, and the wiggle.
     - Activity `.reforming` for 1.15 s, then look `(−1, 0)`, then `(1, 0)` 0.35 s later, then `(0, 0)` 0.35 s after that.
     - Then idle with a 1 s timer.
   - Landing over 520 → `show(.surprised, 0.45)`.
   - Wall over 420 → `show(.ouch, 1.0)`. Ceiling over 650 → `show(.ouch, 0.9)`.
   - A wall hit over 850, or any ceiling ouch, sets `hurt`. The next landing that isn't a splat shows `show(.ouch, 0.9)` and clears `hurt`.
4. **Duck:** `onDock && pointerInDock && !isHeld`, and activity isn't `.splat`, `.reforming` or mid-air. Activity becomes `.ducking` with pose squash 0.4. When the pointer leaves, pose neutral and idle with a timer of `rand(0.6, 1.2)`.
5. **Petting:** `pointerOnBody` continuously for ≥ 0.3 s while calm → `show(.happy, 0.35)`, renewed every step while it holds.
6. **Watching:** calm, and the pointer within 240 pt of the centroid → `lookTarget = (clamp(dx/140, −1, 1), clamp(dy/140, −1, 0.6))`.
7. **Idle mix:** when idle, touching and the timer runs out, pick by weight. Never pick the same action twice in a row, except look around (re-roll once).

| Action | Weight | What it does | Timer |
|---|---|---|---|
| look around | 0.24 | `lookTarget = (rand(−1, 1), rand(−0.7, 0.3))` | `rand(0.9, 1.8)` |
| excited double-hop | 0.14 | `show(.excited, 1.8)`; hop 1.6R; 0.85 s later, if touching and still `.hopping`, hop 1.2R | 1.9 |
| wiggle | 0.16 | lean +0.22, −0.20 0.18 s later, +0.14 at 0.36 s, 0 at 0.54 s | 1.2 |
| nap | 0.12 | `d = rand(4, 10)`, `show(.sleepy, d)`, breather sleepy | `d` |
| happy bounce | 0.10 | `show(.happy, 1.2)`; hop 0.35R | 1.3 |
| stay still | 0.24 | `lookTarget = (0, 0)` | `rand(2, 5)` |

**Hops, poses, breathing and nudges:**
- **Hop of height h:** pose squash 0.25 for 0.12 s, then pose neutral and `push = (0, sqrt(2·weight·h))` once. Skip it if not touching.
- **Output pose:** the eased behavior pose (rate 10/s), plus the breather's squash on top when touching and not held, clamped. The breather runs sleepy while `face.wanted == .sleepy`.
- **Nudge:** while calm and touching, every `rand(3, 9)` s, `Nudge(index: rand(0..<48), speed: rand(8, 20))`.
- `face.advance` runs every step.

- [ ] **Step 1: Write the failing tests.** Use a `calmInput()` helper: touching, on the Dock, still, no pointer, radius 26, weight 2500, dt 1/120. Run steps through a `run(mind, input, seconds:)` helper.
```swift
func testGrabShowsSurprisedThenHappy()       // isHeld on: wanted .surprised at 0.1 s, .happy at 0.5 s
func testFastShakeShowsExcited()             // held, velocity (1600, 0): wanted .excited
func testHardLandingSplatsThenOuchThenIdle() // impact 1200 floor: wanted .dizzy and pose.squash >= 0.4 at 0.3 s; .ouch at 0.8 s; activity .idle by 3.5 s
func testSoftLandings()                      // 600 -> .surprised; 300 -> no override
func testWallAndCeilingHits()                // wall 500 normal (-1,0) -> .ouch; ceiling 700 normal (0,-1) -> .ouch; wall 300 -> none
func testHurtMakesTheNextLandingSayOuch()    // wall 900, then a landing at 400 -> .ouch
func testDuckOnlyWhilePointerInDock()        // pointerInDock: pose.squash >= 0.36 by 0.5 s; pointer out: <= 0.05 + breath by 0.5 s
func testPettingNeedsTheCursorToRest()       // pointerOnBody 0.2 s -> not .happy; 0.4 s -> .happy
func testWatchesCursorNearbyOnly()           // pointer 100 pt right -> lookTarget.x > 0.6; 400 pt right -> lookTarget.x not tracking it (stays from the idle mix)
func testHopPushMatchesHeight()              // start(.excitedHop); the first non-zero push: y == sqrt(2*2500*1.6*26) ± 1%, arriving 0.12 s after the pick
func testIdleMixUsesEveryActionAndNeverRepeats() // 30 min calm, seed 7: all six actions start at least once; no non-look action twice in a row;
                                                 // mean gap between action starts in 1.5…6 s
func testHeldCancelsEverything()             // grab 0.05 s into a hop's squash: pose neutral that step, push zero for the next 2 s
func testResetGoesIdle()                     // mid-splat reset(): activity .idle, wanted .content, pose neutral
```
- [ ] **Step 2: Run** `swift test --filter MindTests`. Expected: compile failure.
- [ ] **Step 3: Implement** `SlimeMind.swift`.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): the mind — idle mix, reactions, petting, watching, ducking`

---

### Task 7: Wire the mind into the simulation

**Files:**
- Modify: `Sources/SlimeCore/SlimeSimulation.swift`, `Tests/SlimeCoreTests/SimulationTests.swift`

**Interfaces:**
- Consumes: everything from Tasks 1–6.
- Produces:
  - On `SlimeSimulation`:
    - `public func setPointer(_ p: Vec2?)`
    - `public var isCalm: Bool` (the mind's `isCalm`)
    - `public var isDucking: Bool`
    - `public private(set) var mind: SlimeMind` (read-only outside, for tests)
    - `func startIdle(_ action: SlimeMind.IdleAction)` (internal, for tests: forces a hop or a nap)
  - On `RenderState`: add `public var props: [Prop] = []`. `faceKind`, `faceSwap` and `faceTime` are now filled from the mind.

**Wiring:**
- Each physics step in `advance`:
  1. Build a `MindInput`:
     - `impact = body.lastImpact`, `onDock = body.contactCount(kind: .dock) > 0`.
     - `pointerOnBody = hitTest(pointer)`, `pointerInDock = world.dock?.box.contains(pointer) ?? false`.
  2. Step the mind.
  3. `body.pose = out.pose`, `body.push(out.push)` if non-zero, `body.nudge(...)` if set.
  4. Then `body.step`.
- Delete `blinkClock` and `blink` from the simulation: `FaceState` owns blinking now.
- `renderState`:
  - `face = FaceLayout.fit(outline:radius:look: mind.face.look, spread: mind.face.spread)`
  - `blink = mind.face.blink`, `faceKind = mind.face.kind`, `faceSwap = mind.face.swap`, `faceTime = mind.time`
  - `props = PropLayout.props(...)`, each prop's alpha × `(1 − faceSwap)`
- `setWorld` and `placeOnDock` call `mind.reset()`.

- [ ] **Step 1: Write the failing tests.** Use `settledSim()` and the owner world `w` from `TestSupport`, at 1/60 s frames.
```swift
func testPointerInDockDucksHim()           // setPointer(dock center) 0.6 s: renderState.bounds height <= 0.75x before; pointer nil 1.0 s: >= 0.95x
func testNoDuckWhenOffTheDock()            // body seated on the floor at x = 300 (off the Dock), pointer in the Dock frame 0.6 s: isDucking false, height >= 0.95x
func testLongDuckStaysPutAndStill()        // pointer in the Dock 60 s: centroid drift < 2 pt; |velocity| < 3 at the end
func testHardDropShowsDizzyThenOuch()      // grab, drag 520 pt up over 0.3 s, release: faceKind sequence contains .dizzy then .ouch, ends .content;
                                           // eyes inside the outline on every frame (ellipseSamples + pointInPolygon)
func testGrabMidHopCancelsPoseAndHop()     // startIdle(.excitedHop), grab during the squash: the body never rises > 2 pt above
                                           // the hand-driven path; mind pose neutral
func testWorldChangeMidHopResets()         // during .hopping, setWorld(w with the Dock moved 300 pt): activity .idle, pose neutral, no push in the next 2 s
func testLongIdleStaysOnTheDockAndNeverLoops() // seed 11, 10 min: centroid x inside the Dock box, all finite, eyes inside every 0.25 s;
                                               // gaps between local maxima of bounds height have stddev/mean > 0.15
func testRenderStateCarriesFaceAndFadedProps() // startIdle(.nap): faceKind .sleepy; props non-empty; every alpha <= 1 - faceSwap
func testCalmOnlyWhenRestingFree()         // settled: isCalm true within 3 s (some step); held: false
```
- [ ] **Step 2: Run** `swift test --filter SimulationTests`. Expected: FAIL or compile failure.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test`. Expected: all pass. This includes `testHitTestInsideJustOutsideAndOverDock` and `testFixedStepAccumulatorCapsSteps`, unchanged.
- [ ] **Step 5: Commit** `feat(core): the simulation runs his mind every physics step`

---

### Task 8: App — props on screen, pointer feed, ducking behind the Dock, frame rate

**Files:**
- Create: `Sources/Slime/PropsLayer.swift`
- Modify: `Sources/Slime/OverlayPanel.swift`, `Sources/Slime/OverlayController.swift`, `Sources/Slime/AppDelegate.swift`, `Tests/SlimeRenderTests/FeelFilm.swift`, `AGENTS.md`

**Interfaces:**
- Consumes: `RenderState.props`, `SlimeSimulation.setPointer`, `isCalm`, `isDucking`.
- Produces (inside the app):
  - `final class PropsLayer: CALayer { func update(_ props: [Prop], origin: Vec2) }`. `origin` is the panel's screen origin; it converts global positions to layer-local ones. It keeps a pool of `CAShapeLayer`s and sets them inside `CATransaction.setDisableActions(true)`.
  - `OverlayController.setBehindDock(_ behind: Bool)`: every panel's level becomes `dockWindow − 1` when true and `dockWindow + 1` when false. It only acts when the value changes.

**Drawing props (`PropsLayer`):**
- **glyph:** path from `CTFontCreatePathForGlyph` on the bold system font with the `.rounded` design at `size`, centered. Fill white, stroke `rgba(12,12,18,.65)` with line width `0.2·size`. Cache the path per character.
- **heart, star:** the sketch's `heart()` and `star()` paths, flipped to y up.
- **drop:** the sketch's `teardrop()`, filled with a `CAGradientLayer` (`#f0faff` at the top to `#6fb8ff` at the bottom) masked by the drop path. Outline `rgba(25,55,105,.5)`, width `max(0.8, 0.08·size)`. Highlight: a white ellipse at alpha 0.95, at `(−0.24s, −0.2s)`, radii `(0.11s, 0.2s)`, rotated 0.35.
- `rotation` and `alpha` go to the layer's transform and opacity.

**Wiring:**
- `OverlayPanel` adds one `PropsLayer` covering the whole panel, above the Metal layer. `OverlayController.present` passes `state.props` to every panel.
- **`AppDelegate.step`**, before `advance`: `sim.setPointer(Vec2(NSEvent.mouseLocation))`. After `present`: `overlays.setBehindDock(sim.isDucking)`.
- **Frame rate:** once `sim.isCalm` has been true for 1 s, `displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)`. Restore `.default` on the first non-calm frame. Only change it on a flip.
- **Sleep:** on `NSWorkspace.screensDidSleepNotification` and `sessionDidResignActiveNotification`, set `displayLink.isPaused = true`. On `screensDidWakeNotification` and `sessionDidBecomeActiveNotification`, unpause it and reset `lastTimestamp`.

- [ ] **Step 1: Implement** `PropsLayer` and the wiring.
- [ ] **Step 2: Add two films** to `FeelFilm` (body and eyes only; props are Core Animation): `06-idle-life` (30 s idle, seed 11) and `07-hard-drop-faces` (lift 520 pt, release, rest 4 s).
- [ ] **Step 3: Run** `swift test` and `scripts/make-app.sh`. Expected: all pass, and `codesign -dv build/Slime.app` shows the stable identity.
- [ ] **Step 4: Manual verification** (`open build/Slime.app`). Note each result in the commit body.
  - [ ] Left alone for 2 minutes, he breathes, looks around, wiggles, hops, naps and bounces. Nothing feels like a loop, and there are no pops between moves.
  - [ ] The cursor within about 240 pt makes him watch it. Resting it on him makes him happy.
  - [ ] The cursor in the Dock makes him duck. Magnified icons draw in front of him, and a click on the icon under him launches it. Leaving the Dock lets him rise softly. If the icons don't draw in front at `dockWindow − 1`, note it; the fallback is a 0.35 opacity while ducked.
  - [ ] Grabbing him: surprised, then happy. Shaking hard: star eyes. A fast throw: star eyes.
  - [ ] A wall hit gives ouch eyes plus a sweat drop. A hard drop gives a splat with dizzy spirals and stars, then ouch, a wiggle, and a look left and right.
  - [ ] Every face change happens inside a blink. Props fade in and out. Eyes never leave his body.
  - [ ] Activity Monitor: under about 2% CPU while he idles with the cursor away.
- [ ] **Step 5: Update** the status in `AGENTS.md`: Stage 2 is implemented, and the next step is the owner's Stage 2 checklist (Task 8 above).
- [ ] **Step 6: Commit** `feat(app): faces, props, ducking and idle life on the real Dock — stage 2 playable`

---

## Later stages (separate plans, written when we get there)

3. Crawling (inchworm with real muscles), Dock ends, peeking. Crawl rejoins the idle mix at the sketch's weight of 0.5.
4. Climbing.
5. Menus and settings (sucked into the window).
6. Bubbles and the stats pop-up. The sketch's `say()` lines and the deferred "ouch" bubble arrive here.
7. Two screens and following the Dock.
