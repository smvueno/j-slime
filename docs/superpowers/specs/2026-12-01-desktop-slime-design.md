# Desktop Slime — Design

Date: 2026-12-01
Status: approved by the owner on 2026-12-01, with the changes below folded in
Visual and behavior reference: `docs/reference/slime-sketch.html` (open it in a browser). It is the approved look and personality. Where this document and the sketch disagree, this document wins. Where this document is silent on a look or motion detail, copy the sketch. Two exceptions: the sketch's physics is fake and too stiff, and its idle wobble is too repetitive. Don't copy those (see §5.9).

---

## 1. Intent

A tiny black slime pet that lives on top of the macOS Dock. He crawls along in little pull-and-pause bursts, looks around, naps, gets excited, and watches the cursor. He has big glowing eyes that do all of his emotions. You can grab him, drag him anywhere, and throw him at the walls or the ceiling. He splats, falls, pulls himself together, and crawls back. If he lands beside the Dock, he stretches up its side and pours himself back on top.

**Why:** the owner wants a small companion that feels alive and cute on the desktop, like a real little pet, with physics that feel genuinely gooey. Later he will deliver small notifications as speech bubbles. This first version builds the pet and the bubble system so that later step is easy.

**Success:** it feels like a living creature with soft, believable slime physics, never glitchy. It's pleasant to have running all day without getting in the way of work.

## 2. Goals, non-goals, anti-goals

### Goals (first version)
1. He lives on the Dock of whichever screen the Dock is on, and sits on its top edge.
2. Idle life: inchworm crawl with pauses, peeking over the Dock's ends, looking around, wiggles, naps, happy moments, occasional excited hops, watching the cursor, being petted when the cursor rests on him.
3. Real soft-body physics: drag, throw, wall and ceiling hits with friction and brief sticking, splats on hard landings, re-forming, sliding to a stop.
4. Climbing back onto the Dock from the floor beside it: press against the side, stretch an arm up, flop it over, pour the rest of the body up, settle. Sometimes he slips and retries.
5. Following the Dock across screens: when the Dock moves to the other display, he falls, gets confused, crawls to where the screens meet, crosses over, and climbs onto the Dock.
6. Twelve facial expressions (listed in §5.3).
7. Speech bubbles that fade away when the cursor is over them, so clicks go through to whatever is underneath.
8. Right-click menu: size slider, Settings…, Pause/Resume, Quit. Settings opens a window that he gets sucked into, so he is his own live preview.
9. Left-click (a click without a drag) opens a small pop-up showing CPU, memory and battery.

### Non-goals (this version)
- Real notification sources such as calendar, timers or scripts. The bubble system is built now; sources come later.
- Reading other apps' notifications. macOS does not allow this, so it is out of scope entirely.
- Docks on the left or right side of the screen, and an auto-hiding Dock. The owner's Dock is at the bottom and always visible. Handling the other cases gracefully is left to the builder (§9), but they don't need to be supported well.
- Windows, Linux, iOS.

### Anti-goals (failure even if it "works")
- **Stiff or repetitive:** a wobble that loops in a visible rhythm, or squash that looks the same no matter how hard he hits. The owner found the sketch still too stiff, and its idle wobble too repetitive.
- **Glitchy transitions:** pops, jumps or snaps when he switches from one behavior to another. The owner noticed every one of these in the sketch.
- **Hard or sharp edges on his body,** anywhere, at any time. He must always read as liquid.
- **Eyes leaving his body.** They must stay inside his outline even when he is squashed or stretched.
- **Hovering:** looking like he floats above the Dock or its rounded corners instead of sitting on it.
- **Too talkative:** bubbles that follow him around while he's moving, or that cover him.
- **Blocking the desktop:** catching clicks anywhere other than on his body.
- **A noticeable battery or CPU cost.**

## 3. Constraints and environment

- **Owner's machine:** macOS 15.7 (Sequoia), Xcode 26.3, Swift 6.2.
- **Two displays:** a Dell 4K (main, 1920×1080 pt) and the built-in MacBook display (1496×967 pt). The laptop is to the left of the Dell, and its bottom edge is 272 pt lower than the Dell's bottom edge.
- **Dock:** at the bottom, always visible, magnification on, tile size 45. The Dock's visible height is about 62 pt. The Dock is centered and much narrower than the screen.
- **Dock position:** an exact Dock frame (left and right ends) needs the Accessibility permission, read through the Dock's accessibility elements. Without that permission only the Dock's height is knowable, from the gap between the screen's frame and its visible frame.
- **Background app:** he runs as a background app with no Dock icon and no app menu. All of his controls are on his right-click menu, including Quit.
- **Personal build** *(owner's decision)*: this is for the owner's own Mac only, with no App Store and no public distribution. It's signed with the owner's free Apple Development certificate, so the Accessibility permission stays granted across rebuilds while stages are tried. No sandbox, so reading the Dock's exact frame is allowed.

## 4. Approaches considered

| | Approach | Trade-off |
|---|---|---|
| **A (picked)** | Native Mac app in Swift. See-through overlay windows, body drawn on the GPU, custom soft-body physics. | Best battery and CPU use, pixel-precise click-through, crisp at any size, native menus and settings, direct access to the Dock frame and system stats. Costs a rewrite of the sketch logic, which is mostly translation. |
| B | Web app wrapped as a Mac app (Electron or Tauri) reusing the sketch code. | Fastest start. But it uses noticeably more memory and battery for an animation that runs all day, and see-through click-through windows, Dock detection and multi-screen support are fiddly and need native add-ons anyway. Likely to be rebuilt later. |
| C | Native shell hosting a web view that runs the sketch. | Two systems talking to each other, with the same all-day battery cost as B. More moving parts for little gain. |

The owner picked **A**. A pet that is always on screen has to be light and pixel-perfect, and native is the only option that delivers both from day one.

## 5. The design as decided

### 5.1 Look: "Slime"
Copy the values in the sketch's `SL`, `slimeBody`, `sheen` and `drawEyes`.

- **Shape at rest:** a low, wide slime dome with a round top. Gravity pulls his base wider where it touches the surface. The sketch's shape is: width 1.25×R, height 0.8×R, base sag 0.22, top 1.05. There is no tuft or point on top, no droplets beside him, and no puddle.
- **Body:** very dark, almost black, slightly indigo. It's a radial gradient that is darkest in the middle (`#060509` to `#0d0a16` to `#1e1835` to `#2e2554` at the edge), with a faint purple inner rim light (`rgba(140,120,255,.32)`). The bottom edge is a little darker, so he looks heavy.
- **Shine:** a soft, low-key streak, the reflection of a light up and to the left. It sits on whatever part of his surface faces that light, so it glides over his body as he deforms or moves. It must never look like an eye or stay stuck in one spot. There is no hard white dot.
- **Shadow:** two layers. A tight, dark contact patch where he touches, plus a softer, wider shadow around it. In the air the contact patch fades quickly, and the soft shadow spreads out and gets lighter.
- **Eyes:** large, glowing, soft-white ovals with a blue-white glow. Each is 0.30×R wide and 0.42×R tall, set 0.37×R either side of center, with an occasional blink and a double blink now and then. They look toward where he's going, at the cursor, or around. They are always clipped to his body and shrink or squeeze together to fit when he is squashed.
- **Size:** user-adjustable, with a slider from small to large. R ≈ 26 pt is the default. He must stay sharp at every size.

### 5.2 Where he lives
- He lives on the screen that has the Dock and sits on its top edge. His bottom rests just inside the Dock's top edge, above the icons (sketch: 3–6 pt), so he reads as sitting on it.
- He stays clear of the Dock's rounded ends. He turns around about 1.6×R before an end, often peeking over the edge first with a startled look.
- The screen edges and the top of the screen are walls and a ceiling. The bottom of the screen is the floor. The Dock is a solid rounded rectangle, top and sides, using the same corner radius the user sees.
- **One big world** *(owner's decision)*: physics runs in global desktop coordinates across both screens. Where the two screens share an edge, it's open, so he can be dragged or thrown onto the other screen. Edges with no screen beyond them are walls. With the current layout, that includes the Dell's left edge above the laptop's top, and the laptop's right edge below the Dell's bottom. While crossing, his body may span both overlay windows mid-flight. If he ends up on the screen without the Dock, he does the same "huh? / there! / cross over" routine as when the Dock moves (§5.4).
- **Magnified Dock icons** *(owner's decision)*: while the cursor is inside the Dock's area, he squishes down (ducks) and is completely click-through, so every click reaches the Dock's icons. Magnified icons are drawn in front of him (or he is hidden behind them). When the cursor is above the Dock, he can be grabbed as normal. When the cursor leaves the Dock, he pops back up.

### 5.3 Faces
Content, happy, excited (star eyes plus sparkles), love (pink hearts plus floating hearts), wink, surprised (bigger eyes plus "!"), confused (one squinted eye plus a bobbing "?"), sleepy (half-closed eyes plus floating "z"), sad (droopy eyes plus a rolling tear), determined (angled lids plus a sweat drop), ouch (> < plus a sliding sweat drop), and dizzy (spinning spirals plus orbiting stars).
- Faces that need room, such as happy, excited, love, wink, ouch and dizzy, spread the eyes slightly wider. The change in spacing is animated, never instant.
- Happy and wink use closed arcs about the width of an open eye, with a thin stroke. In wink, the open eye squints a little.
- The sweat drop and tear are proper teardrops: a light-blue gradient, a thin outline and a small highlight.

### 5.4 Behaviors
- **Crawl:** inchworm style. His front reaches forward, then his back pulls up and bunches with a little jiggle. He pauses briefly between pulls and sometimes longer, then continues or turns around.
- **Idle mix:** looking around, wiggles, happy bounces, excited double-hops, naps with slow breathing, and watching the cursor when it's near.
- **Petting:** when the cursor rests on him, he looks happy.
- **Being picked up:** grabbing him anywhere on his body picks him up. He hangs and stretches slightly below the grab point, lags behind fast motion, stretches along his direction of travel, and looks surprised, then happy. Shaking him fast gives excited eyes.
- **Throwing:** releasing him keeps the drag velocity, within a cap.
- **Hitting walls and the ceiling:** a hard wall hit squashes him flat against the wall. He sticks briefly and oozes down a little, then peels off and falls. The ceiling squashes him and kills most of his sideways speed. Soft hits bounce a little. Contacts have real friction, so no skating along surfaces. The face changes to ouch on impact. **The "ouch" bubble only appears after he has landed and settled.**
- **Landing:** a hard landing is a big splat. He goes very flat, his eyes turn dizzy, then he pops back up with a wobble and says ouch. A soft landing is a squash and jiggle. He slides a short way and stops, since he's sticky.
- **Beside the Dock:** if he lands on the floor next to the Dock, he crawls to it and climbs.
- **The climb** (see the sketch's `climbStep`, `gooField` and `drawGoo`):
  1. He presses flat against the Dock's side.
  2. An arm of goo stretches up the side, pressed against it and following the rounded top corner. The rest of him stays on the floor and the neck stays thick. About 40% of the time he slips partway down and tries again.
  3. The arm flops over onto the top.
  4. He pours the rest of his body up. The bottom part shrinks, gets pulled up the side and over the corner, and the last bit of tail melts into him.
  5. He settles with a happy jiggle.
  - His eyes stay on the bottom part while he looks up with a determined face, then move to the top part with a quick blink.
  - His body is always one continuous liquid surface: no seams, creases or sharp edges, and rounded edges wherever he presses against the Dock or the floor.
- **The Dock moves to the other screen:** he looks startled, falls to the floor, and splats if it's a hard fall. Then he looks confused, says "huh?" in a bubble, and looks around. Then "there!": he crawls toward the edge where the two screens meet. Going to the laptop, he drops down the 272 pt step. Going to the Dell, he has to climb the 272 pt step (about 10×R at default size), which is far too tall for one stretched arm. *(My call)* He climbs the wall (the laptop's right edge below the Dell) in repeated sticky reach-and-pull cycles: an inchworm crawl turned vertical, gripping the wall, with a rest and the occasional small slip on the way. At the top he flops over the corner onto the Dell's bottom edge, exactly like the end of the Dock climb. This means wall-climbing must run on the real soft body with wall grip (§5.9), and the scripted-climb fallback only covers the short Dock climb. Then he crawls to the Dock and climbs on. If the screens don't touch, he does a little hop across the gap.

### 5.5 Speech bubbles
- A small white rounded bubble with a tail, in a rounded bold font, above his head. Near the top of the screen it appears below him instead.
- **It only appears when he's grounded and settled. It never appears while he's flying, being dragged or stuck to a wall.** Any bubble already showing fades out when he leaves the ground.
- He talks sparingly. Examples: "ouch…" after landing, "huh?" or "there!" when the Dock moves, and occasionally "made it!" after a climb.
- **Hover-to-fade:** when the cursor is over a bubble, it fades almost fully out, and clicks pass through to whatever is underneath. This applies to every bubble, now and later.
- This bubble system is what future notifications will use.

### 5.6 Right-click menu *(owner's decision)*
- **Size** (an inline slider)
- **Settings…**
- **Pause / Resume** (he sleeps in place)
- **Quit**

That's all. Nothing else goes in this menu.

### 5.7 Left-click pop-up *(owner's decision)*
A simple click without a drag opens a small rounded pop-up near him showing **CPU, memory and battery** as live values with small gauges. There is no setting for what it shows. It closes on a click elsewhere or after a timeout. It must look like part of the same family as the bubbles. The exact look is the builder's call.

### 5.8 Settings window
- **He gets sucked into it** *(owner's idea)*. Choosing Settings… opens a normal window, and the slime himself is pulled into it. He stretches toward the window, gets slurped up like through a straw (the same liquid-surface stretching as the climb), and plops into a preview area inside the window. There he keeps living, with real behaviors and real physics, and you can still grab and poke him. He reacts immediately as settings change, because he *is* the preview.
- **Closing the window:** he gets spat back out, flies out in an arc, lands on the Dock or the floor, and goes back to his normal life (climbing if needed). While the window is open, he isn't on the Dock.
- **Settings (my proposal):**
  - Size
  - Activity level (how often he crawls or hops versus rests)
  - Talkativeness (off, rare, normal)
  - Eye glow strength
  - Launch at login

### 5.9 Physics (my call)

> **Built as of 2026-12-02:** see `2026-12-02-softbody-physics.md`. Brief wall sticking is replaced by grip (he slows and slides instead of sticking), and the rest shape now comes from the physics (about 1.65 x wider than tall) instead of the fixed dome numbers in §5.1.
- **Body:** a soft body, built as a closed ring of point masses with springs along the edge and across it, plus internal pressure (area preservation) so he stays puffed up like a water balloon and sags under gravity. Each point collides with the screen edges, the floor and the Dock's rounded rectangle.
- **Contact:** per-point friction and a little adhesion, so he grips surfaces, can stick to a wall briefly, and peels off.
- **Stepping:** a fixed physics step at about 120 Hz with several substeps (a position-based solver is a good fit), decoupled from the drawing rate, so it stays stable at all sizes and speeds.
- **Movement through "muscles":** behaviors move him by driving his own points, never by teleporting his outline. Crawling is a front-to-back squeeze. Climbing is reaching points up the wall while adhering, then pulling. Behaviors may set target poses that the body is pulled toward softly, as long as contacts and collisions stay physical. This is how transitions between behaviors stay seamless: there is one body doing everything.
- **Face frame:** the eyes sit on a frame taken from the body's center and orientation, then are fitted inside the current outline (as in the sketch's `draw`).
- **Softness target** *(owner's feedback on the sketch)*: he must feel softer and squishier than the sketch.
  - Deformation scales with impact. A light tap barely dents him, and a hard throw into a wall pancakes him much further and makes him wobble longer. Speed and direction of impact visibly change the result.
  - He stays squishy on wall and ceiling hits too, not just on the floor.
  - Idle motion (breathing and wobble) must never loop in a visible rhythm. It comes from the physics plus small irregular nudges, not from fixed sine waves like the sketch's.
- **Fallback:** if pure muscle-driven climbing is hard to get looking right, it's acceptable to drive the climb with the sketch's scripted two-part motion and blended liquid surface, as long as it joins the soft body seamlessly at the start and the end.

### 5.10 Rendering (my call)
- Draw his body on the GPU (Metal) as a smooth liquid surface. Use a smoothed outline of the soft body, and when parts stretch apart (the climb), blend them as one surface the way the sketch's `gooField` does. Edges must be smooth at every size.
- Faces, bubbles and panels can be vector-drawn (Core Animation or SwiftUI) on top.
- **Frame rate:** the display's refresh rate while he's active, throttled when he's resting or napping, and paused when the display sleeps or the screen is locked.

### 5.11 Windows and clicks (my call)
- One see-through, borderless, non-activating overlay per screen. It floats above normal windows, appears on all Spaces, and never steals focus.
- **Click-through:** the overlay ignores the mouse everywhere except over his body and over the left-click panel. Bubbles are click-through when the cursor is over them, because that's when they fade. A global mouse monitor decides moment to moment whether the overlay should catch clicks.

### 5.12 Dock and screen tracking (my call)
- Read the Dock's exact frame through Accessibility, after asking for permission once with a friendly explanation. Without permission, fall back to the screen's visible-frame gap and assume a centered Dock of default width.
- Watch for changes to screens, Dock moves and resolution changes, and react with the behavior in §5.4.
- **Magnification:** the Dock's top edge stays fixed when icons magnify, so he ignores magnification.

### 5.13 Performance
Target: under about 2% CPU on average while he's idle on the Dock, with no constant work while he's paused or asleep, and a small memory footprint.

## 6. Build order (stages the owner can try one at a time)
1. **He's on the real Dock.** See-through overlay, Dock detection, soft body with drag, throw, walls, ceiling, splat, and click-through everywhere else. This is the "feel the physics" stage.
2. **Faces and idle life.** All twelve faces, blinking, cursor watching, petting, the idle mix.
3. **Crawling.** Inchworm movement, Dock ends, peeking.
4. **Climbing.** Climbing back onto the Dock from the floor, including the slip.
5. **Menus and settings.** Right-click menu, size slider, Settings window that he gets sucked into and spat out of, launch at login.
6. **Bubbles and the stats pop-up.** Bubble rules, hover-to-fade, left-click CPU, memory and battery pop-up.
7. **Two screens.** Following the Dock across screens.

## 7. Testing expectations
- Physics stays stable at every size, high throw speeds and frame-rate hiccups. A frame-by-frame capture for checking transitions (like the sketch's `__film`) is strongly recommended. The owner judged quality frame by frame.
- Click-through must be verified: clicks next to him reach the app underneath, and clicks on a faded bubble pass through.
- Check against the anti-goals in §2 at each stage.

## 8. Decided by the owner (for reference)
- Native Mac app (approach A).
- The Slime look, including big eyes, the softer light-following shine and the two-layer shadow.
- Sits on top of the Dock without hovering or sinking into it.
- The eye, face, bubble, climb and physics behaviors described above, built step by step.
- Following the Dock to the other screen is in the first version.
- He ducks and lets clicks through while the cursor is in the Dock.
- One big world: he can be dragged or thrown onto the other screen and walks home.
- A personal build for the owner's Mac only.
- Left-click shows CPU, memory and battery. The right-click menu is only Size, Settings…, Pause/Resume and Quit.
- Settings: he gets sucked into the window and spat back out when it closes.
- Softer, squishier physics than the sketch, with impact-dependent squash and no repetitive wobble.

## 9. Left to the builder
- Project structure, module boundaries and the choice of physics solver details.
- How exactly the soft body is tuned: point count, stiffness and damping. Match the feel of the sketch.
- Exact window levels, and whether he shows over full-screen apps.
- Graceful behavior for a left or right Dock, an auto-hidden Dock, or Accessibility being denied (he must at least not break).
- Exact visual design of the stats panel and Settings window, within the bubbles' visual family.
- Persistence format for settings.
- Whether the left-click panel is a bubble or a small panel.
