# Physics tuning

> **Superseded 2026-12-02** by `2026-12-02-softbody-physics.md`. The settings window, Reset and the saved file still work as described here, but the sliders are now the six safe ones listed there. The slider list and groups below (Feel / Sensitive / Can break him) belong to the old physics.

Owner decision, 2026-12-02. This overrides the Stage 5 settings sketch in `2026-12-01-desktop-slime-design.md` for the window itself: he is not sucked into the window. It also adds Settings… to the right-click menu, which that document had limited to Quit.

## Goal

Every number that changes how he moves lives in one value, `SoftBodyParams`. A settings window edits that value live. The file is saved across restarts. Reset puts the built-in defaults back.

The Dock must ease him aside when it grows into him. While he is being dragged, a corner or the Dock must let him slide instead of catching.

## One value

`SoftBodyParams` is the only input to the solver, the grab, and contact. The app does not keep a second copy. Sliders write fields. The next physics step reads those fields. Nothing else in the app hardcodes a motion number that the window can change.

Grab follow, throw cap, squish limits, and impact-stick speed move into this value. They used to be fixed constants.

## Window

Right-click him, then Settings…. The window stays above the Dock so it can be used. He stays on the desktop.

Three groups, in this order:

1. **Feel.** Safe. Dock nudge, slide when pushed, slip while dragging, and how slow he must be for a growing Dock to count as a nudge.
2. **Sensitive.** Can make him feel wrong. Softness, bend, thickness, air drag, weight, grip, stick, drag follow, throw, squish.
3. **Can break him.** Skin stretch, volume, and solver steps. The header says a bad value can make him explode or freeze.

Feel sliders are not secret aliases of the solver numbers. They control the new slide behavior. The raw numbers are the later groups, so the two cannot fight.

Ranges live next to the sliders in `TuningSlider`. Adding a knob means adding one entry there. Logarithmic sliders are used for the tiny spring numbers.

Reset is at the top. It restores `SoftBodyParams()` and saves that.

Changes apply on the next frame and are written to `~/Library/Application Support/Slime/tuning.json`. A missing file, a broken file, or a bad field uses the built-in default for that field. Substeps below 1 are treated as the default so a bad file cannot freeze him. Non-finite numbers are replaced with defaults.

## Dock nudge

When a Dock contact is deeper than the per-step nudge budget and his speed into the surface is below `dockNudgeSpeed`, the contact is a shove from a moving Dock, not a throw.

Any Dock contact slower than `dockNudgeSpeed`, and any particle the Dock has swallowed (the overlap is deeper than he moved this substep), is a placement, capped at `dockNudge / substeps` per substep. `pushSlide` is the fraction of that move that does not become speed, so a growing Dock cannot launch him. A deep overlap (more than 8 points inside) slides toward the nearer end instead of popping up. A faster hit keeps the old impact path, including squash and brief sticking.

A faster hit keeps the old impact path, including squash and brief sticking.

## Slip while dragging

Sticks are not applied while he is held.

Friction stays as it is when he is just being held or pressed. It drops by `dragSlip` only when the pull is along the surface, or when the contact is a screen corner.

A screen corner, while he is held, constrains only the deeper axis. The other axis stays free, so he can slide along the wall or the floor instead of pinning to the corner point. Free motion, when he is not held, still resolves a corner to the nearest point.

## Tests

- JSON round trip, missing fields, a broken file, and substeps of 0.
- Every slider writes a value it can read back. Feel sliders come before the danger group.
- A growing Dock still moves him aside, but his speed stays modest and he does not cross the screen.
- Dragging him up out of a screen corner raises him instead of leaving him pinned.
