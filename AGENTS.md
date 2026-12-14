# Slime — handoff for coding agents

A tiny black slime pet that lives on top of the macOS Dock. It's a native Swift app with real soft-body physics and a Metal renderer.

## Read these first
1. `docs/superpowers/specs/2026-12-01-desktop-slime-design.md`: the **approved design**. It's the source of truth.
2. `docs/superpowers/plans/2026-12-01-slime-stage-1.md`: the **implementation plan for Stage 1**, in 10 tasks.
3. `docs/reference/slime-sketch.html`: open it in a browser. It's the approved **look and personality**: shape, colors, eyes, faces, the climb. Do **not** copy its physics (fake and too stiff) or its idle wobble (too repetitive).
4. `docs/superpowers/specs/2026-12-03-simulation-studio.md`: idle body clips. Recorded takes live in `Sources/SlimeCore/Clips`. `swift run -c release SlimeStudio` records them again and writes GIFs to `build/studio/`.

## Status
- Stages 1 and 2 are done. All work happens on `main`. `swift test` runs 265 tests (about 18 minutes); on 2026-12-14 all passed except `PoseTests.testDuckSquashesAndRecovers` (his duck is a little too shallow and springs back a little too high). `build/Slime.app` is signed.
- **Stage 2:** faces, idle life, props, ducking and calm throttling are wired in the app. The feel to keep: snug sit, icon hops, short Dock-side flight, rounder gaze, and the owner's slider defaults. The Stage 2 checklist in Task 8 of `docs/superpowers/plans/2026-12-02-slime-stage-2.md` is still worth doing (and the Stage 1 checklist in Task 10 of `docs/superpowers/plans/2026-12-01-slime-stage-1.md`). If he falls or is thrown off the Dock he looks put out (no tear) and hops back up. If he keeps hitting the side that stands between him and the Dock, he hops back a few steps and the next jump is twice as high, doubling until he clears even a very tall gap. The far end of the other screen does not turn him around. That landing is not a splat. A hard splat settles flat then round with no pop upward. Left alone he skips the excited hop and the happy bounce, naps only after a quiet minute, and sometimes strolls with a few small calm hops along the top.
- **Simulation studio:** while he sits over the Dock and nobody is bothering him, the pet plays a recorded body and does not step the soft body. Each clip in that sit is pinned to the Dock contact and the horizontal seat from when the sit began, so a drifting centroid cannot lift him off the bar. Clips were recorded at 60 fps. Live physics asks for 60, capped at 60. A moving clip (wiggle, bounce, hop) is drawn at 30. A still calm picture pauses the display link until the next blink, eye move, or the end of the take. A mouse moving elsewhere on the screen does not wake him and does not start the physics. Eyes follow only inside the watch distance. Physics starts for a grab, the Dock hop zone, the Dock biting into him, or a real world change. The floor is never 60: on a 59.94 Hz screen a floor of exactly 60 silences the link and he freezes. A stalled frame holds a moving clip instead of flipping ahead. A still sit whose face is not pulsing is not sent to the GPU again. A one-point Dock-frame jitter does not. Six left-alone actions, three takes each, are in `Sources/SlimeCore/Clips`. The owner still needs to watch the belly on the Dock and try the checklist at the end of the studio spec.
- **Physics (owner, 2026-12-02):** `SoftBody.swift` is a real point soft body: 48 skin points, skin springs, water-balloon pressure, surface tension, ripple smoothing, a soft shape memory, and per-point collisions with friction against `WorldGeometry.slimeDistance` (screens with slightly rounded inside corners, shared edges open, the Dock as a solid rounded block). No special cases for corners, walls or the Dock lip. The owner approved the feel. Spec: `docs/superpowers/specs/2026-12-02-softbody-physics.md`.
- The prototype and its films live in `scripts/softbody-lab/` (`python3 softbody_lab.py OUT_DIR`). It runs the same rules at the same substep (1/1200 s). Try feel changes there first, then port to Swift.
- Settings: only six safe sliders (Softness, Wobble, Grip, Weight, Flight stretch, Stretch when held). Every range was tested at both ends; `SoftBodyParams` clamps every value. The inner numbers live in `SlimeMaterial` and are not exposed. Saved files are version 2; older ones fall back to the built-in feel.
- **Dance:** he dances to the Mac's own audio output (a Core Audio process tap, `SpeakerBeat.swift`; nothing is recorded or sent). The recorded dance is on by default: a director picks recorded moves bar by bar from the song. The older formula dance stays behind the `usesRecordedDance` switch in `SlimeSimulation` until a later task deletes it. `SLIME_SHOWREEL=1 SLIME_SHOWREEL_ONLY=dance-mix swift test --filter Showreel` films it to `build/showreel/`.
- Older docs marked "Superseded" or "Closed" describe the old physics. Trust the soft-body spec over them.
- The repo is public: github.com/smvueno/j-slime, under MIT with the Commons Clause (see `LICENSE`). Its history was started fresh, so older docs may name branches, tags or commit ids that no longer exist.

## How to work
- Follow each task's steps exactly. Write the failing test, run it, implement, run `swift test`, then commit.
- If a physics test threshold fails, **tune `SoftBodyParams` or `SlimeMaterial`, never the test numbers**. The thresholds encode the owner's feedback, for example that harder hits must squash him more.
- Commit after every task, with the message given in the plan.
- After a stage's last task, stop and let the owner try the app with that stage's manual checklist before planning the next stage.

## Environment
- macOS 15.7, Xcode 26.3 (`/Applications/Xcode.app`), Swift 6.2.
- Build and test: `swift build`, `swift test`, or double-click `scripts/check.command` (writes `build/check.log`, and rebuilds `build/Slime.app` when every test passes).
- App bundle: `scripts/make-app.sh`, then `open build/Slime.app`.
- Signing: the script uses the first valid code-signing identity on this Mac, so macOS keeps the Accessibility permission between rebuilds.
- A copy for someone else: `scripts/share.sh` writes `build/share/Slime.zip`, signed with a local certificate named "Slime Local" so Accessibility can stick without an Apple developer key. On macOS 15 and later, a downloaded copy is reported as damaged and there is no Allow button. The friend clears the download mark with `xattr -dr com.apple.quarantine` on `Slime.app`, then opens it. He stays hidden until Accessibility is allowed, then appears, and does not ask again. Their Mac must be Apple silicon and macOS 15 or newer. Notarizing it so it opens with a double-click needs a paid Apple Developer account.
- Personal build only: no sandbox, no App Store.

## Owner's preferences
- Everything must feel soft, gooey and alive. No sharp edges, no pops or jumps between moves, eyes never outside the body.
- He must never block clicks except on his own body. Over the Dock, clicks always go to the Dock.
- His window is only the picture around him, plus room for floating marks, and the window backing stays wide-color (`RGBA16Float`, the screen color space extended). A clear full-screen 8-bit window makes macOS blend the display in 8-bit, which bands high-frame-rate video.
- He should be quiet: speech bubbles only when he's settled, never while flying.
