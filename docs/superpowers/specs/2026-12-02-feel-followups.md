# Feel follow-ups

> **Closed 2026-12-02.** These requests were for the old physics. The soft-body physics in `2026-12-02-softbody-physics.md` replaced it: grip, holding inside the skin, no sharp folds, rounder slow tosses and stretched fast throws are now part of how he works and are checked by `PhysicsTests`.

Owner requests, 2026-12-02. This is the issue for the four feel changes. There is no git remote, so this file is the issue.

The sliders and stored numbers already exist on `SoftBodyParams`. Do not add a second copy. Do not change the owner's other saved numbers.

## 1. Two grips

`friction` is the floor, the walls, and the ceiling. `dockFriction` is the Dock only, including the top.

The floor currently barely slides. Surface grip should be lower than the old shared grip. Dock grip should be a little higher than that old shared grip, so the funny Dock slide stays but he does not skate forever.

Contact uses `dockFriction` when the contact kind is `.dock`, and `friction` otherwise. Drag slip still reduces whichever grip is in use.

## 2. Inside grab

A click currently pins outline points at a fixed offset from the cursor, so that patch of skin freezes when he is spun.

`grabSkin` is how far inside the body the hold sits, as a fraction of his radius. The click still pulls him from that spot. The outline points are not nailed to the cursor, so the skin can slide, stretch, and turn around the hold. Zero keeps today's pin. The default is a modest inset.

## 3. Sharp folds spread out

A violent shake can pinch one outline point into a corner.

`bendLimit` is the sharpest turning angle allowed at one outline point, in radians. A tighter fold than that must be shared with the neighboring skin so the crease is rounder and wider. The resting blob is already gentle, so the limit should not reshape him while he is sitting. It should show up when a shake would otherwise make a spike.

## 4. Ball when slow, longer when thrown fast

Off a surface, a hold or a small toss should gather him toward a ball. He may sag a little. He should not hang as a long drip.

`airRoundness` is how far a slow airborne body moves from the wide resting dome toward a circle.

A fast throw should stretch him a little along the direction he is flying, toward where he was thrown. `throwStretch` is the amount of that stretch. A gentle toss stays round. A fast throw gets longer on that path. The stretch follows the mean velocity, and it fades out as he slows down.

## Sliders

All six numbers are already in the settings window, in Feel:

- Dock grip
- Surface grip
- Skin depth
- Sharpest fold
- Air roundness
- Throw stretch

## Tests

Write a failing test for the behavior, then make it pass. Run `swift test` for the tests you touch. Do not commit.
