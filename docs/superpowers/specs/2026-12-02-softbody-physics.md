# Soft-body physics (2026-12-02)

Approved by the owner after reviewing the films in `build/sim-softbody/` from `scripts/softbody-lab/`.

## What he is
A ring of 48 skin points (`SoftBody.pointCount`). Each 1/120 s step runs 10 substeps of 1/1200 s. Every substep:

1. Gravity, then wobble decay relative to his own motion (`viscosity`), then a little air drag.
2. Move the points.
3. The hand (when held) pulls a point inside him, 0.35 x radius above centre. Nearby skin follows, far skin lags, so he stretches as one piece. The hold point is kept 0.75 x radius away from every surface, and the hand moves at most 4000 pt/s, so dragging him into a wall never crushes or jitters him.
4. Skin springs, surface tension, ripple smoothing (bi-Laplacian), shape memory (pulls harder past 1.2 x his rest outline length), optional flight stretch (cartoon only, while flying free and fast), pressure (area stays the same; when squeezed, it bulges where the skin is free, faded over a few points).
5. No-fold rule over 1, 2 and 3 point spans (sharpest bend 135 degrees).
6. Per-point collisions against `WorldGeometry.slimeDistance`: push out along the surface normal, then split the motion into "into the surface" (stopped) and "along it" (slowed by grip, with static grip when slow).
7. Final no-fold passes. Skin touching a surface may only slide along it.

## Safe settings
| Slider | Range | Default | What it changes |
|---|---|---|---|
| Softness | 0 to 1 | 1 | skin, surface tension and shape memory together |
| Wobble | 0 to 1 | 0.8 | wobble decay, 140 to 40 per second |
| Grip | 0.2 to 1.2 | 0.9 | sliding friction and static grip |
| Weight | 1200 to 3500 | 2500 | gravity |
| Flight stretch | 0 to 0.6 | 0 | cartoon stretch toward his flight; 0 is real physics |
| Stretch when held | 0 to 1 | 1 | how small an area the hand holds |

`PhysicsTests.testEverySettingIsSafeAtBothEnds` runs a wall hit, a hard shake and a corner shove at every slider end.

## Owner's feel, encoded in `PhysicsTests`
Rests snug and wide (about 1.65 x wider than tall). Harder hits squash more. Barely bounces. Recovers his shape. Hangs over the Dock end when a little is over, slides off when most is over. Flight stretch defaults to real physics. No sharp corners, keeps his size, never inside a wall, no jitter when dragged into the floor, ceiling or a corner.
