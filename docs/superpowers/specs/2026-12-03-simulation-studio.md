# Simulation studio (2026-12-03)

Approved by the owner on 2026-12-03. Not started. This is the issue for the next session.

Start from branch `stage-2` at `9315a85` or later. Do not build this on `master`. The soft-body feel in `2026-12-02-softbody-physics.md` stays as it is. This work does not retune it.

## Why

While he sits still, the live physics is most of the CPU, and trimming the goo cannot get him cheap without making him look dead. The owner wants him just as alive. So the idle body is recorded once, and the pet plays that recording when nobody is bothering him. The heavy body only runs when something actually triggers him.

## What this is

One studio, using the same physics and the same mind as the pet. It has three jobs:

1. **Make the idle clips.** Act him out and save each motion as the shape of his body, 60 times a second, including how each bit of him is moving.
2. **Play those clips in the pet** when he is left alone, with the physics stopped.
3. **Try a new move before it ships.** The same studio acts it out. It also writes a GIF so the owner can see it before it is added to the pet.

The studio is a separate tool. It does not run a second simulation inside the live pet. A background simulation in the app would spend the CPU this work is trying to save.

## What the pet plays

A clip is the body, not a movie.

- 48 positions and 48 velocities per frame, at 60 fps. Same point count as `SoftBody.pointCount`.
- Points are stored relative to his centroid, so the same clip can play anywhere he is sitting along the Dock. Velocities stay as they were.
- Eyes, blinks, the face, and the little stars are not in the clip. Each frame they are drawn live on the played outline, with the same `FaceLayout` and `PropLayout` as now. Watching the cursor and being petted only change the face, so those keep working during a clip.
- The picture card follows the played centroid the same way it follows the live one.

A GIF has no points to hand back to the physics, so the pet never plays one. GIFs are only for showing the owner.

## How animations are added

Two piles, and nothing in between.

**Each animation has a tiny card** in its own folder, next to its takes. The card only talks about that animation:

- its name
- `clip` or `physics`
- which situation it offers itself for
- a weight, if several can play in that situation
- whether it may play twice in a row

```
Clips/wiggle/card
Clips/wiggle/take-1
Clips/wiggle/take-2
Clips/nap/card
Clips/nap/take-1
```

Adding an animation is a new folder. No shared list has to be edited. A card with no takes yet is skipped, so the folder can exist before the studio has recorded it.

**One chooser** knows the situations and what beats what. It does not list the animations. It asks every card "do you fit what is happening?" and picks among the ones that say yes, using their weights. The same "do not repeat" rule lives here, because only the chooser can see the last one that played.

The situations, in the order that wins:

1. `grabbed`
2. `pointerPushingDock` (the hop away from the icons)
3. `dockHitsHim` (the short side flight)
4. `worldMoved`
5. `leftTheSeat` (he is no longer sitting where a clip can play)
6. `leftAlone` (seated, calm, on the Dock)

The first five are physics. `leftAlone` is clips. The mind still owns faces, blinks, and how a live hop actually pushes. A physics card only names that behavior. It does not copy it.

Do not put the winning order inside every card. Grab-beats-wiggle would be repeated in every folder and would drift. Do not keep a second master list of every animation. Do not build a plugin loader or a scripting language.

## First library

Record these with the current mind and the built-in feel, seated on a Dock, landing back where he started:

- staying still, including the soft living settle of his body
- looking around (the body, if it leans; the eyes stay live)
- wiggle
- nap
- happy bounce
- the small excited hop that is already part of idle

Several takes of each, so playback does not loop one recording. Pick the next clip the way the mind already picks idle actions: the same weights, and do not repeat one except look-around.

Do not record throws, climbs, splats, screen crossings, or the reactive hop away from the Dock icons. Those stay live physics.

## When a clip plays

Play a clip only when all of these are true:

- he is not held
- he is sitting on the Dock, touching it, and calm
- the Dock is not overlapping the played body, and it did not move into him this frame
- the pointer is not in the Dock in the zone that makes him hop
- a clip library is loaded

Otherwise use physics. If he is on the floor, a wall, the ceiling, or climbing, stay on physics. Do not play a Dock-sitting clip there.

While a clip plays, do not call `SoftBody.step`. Drawing, the face, and the props still update every frame.

## When physics comes back

On the trigger frame, before drawing: copy that clip frame's positions and velocities into `SoftBody`, then do the trigger. The first picture is the picture already on screen. He must not pop.

Physics comes back for these. The owner named the Dock and the mouse on the Dock, and left the rest of the list to be decided:

1. **Grab.** Any press on his body. A throw is just letting go, so he is already on physics from the grab.
2. **Mouse pushing the Dock.** The existing hop-aside condition: on the Dock, pointer inside the Dock, touching, not held, pointer close enough that he would hop. Wake first, then the hop is real physics. Stay on physics until he has landed and been calm again.
3. **The Dock hits him.** The Dock solid grows, moves, or changes shape and overlaps him, including magnification spreading into his side. A clip cannot know where the Dock went. The existing side-hit limit still applies: a short flight, not across the screen.
4. **The world changes** in a way that moves his seat: screens, or the Dock moving to another display.
5. **He leaves the seated idle the library covers.** A clip that would walk him off the Dock, or a frame where he is no longer touching the Dock, drops the clip and uses physics. The first clips stay in place, so this should be rare.

These do not wake the physics:

- the cursor nearby, just being watched
- petting (the happy face only)
- blinks, face changes, and the stars

## Coming back to a clip

After physics, when he is calm and seated on the Dock and none of the triggers are true, for about half a second: blend from the live points into the first frames of the next clip over about 0.2 s. Same points, so there is no pop. If he settled somewhere the library cannot sit, stay on physics.

## The studio tool

A separate command, not the pet. It runs `SoftBody` and `SlimeMind` at the same step as the app (1/120 s, 10 substeps of 1/1200 s). It writes:

- the clip library the app loads
- a GIF of that same performance under `build/studio/`, for the owner

A new move is made here, shown as a GIF, and only then added to the library or to the live triggers. Do not put an unapproved move on the Dock.

## Tests

- A grab during a clip copies that frame's positions and velocities, and the body does not jump.
- The pointer in the Dock hop zone leaves the clip, and the hop is a physics push.
- A Dock that grows into the played body leaves the clip, and the flight stays inside the existing side-hit test.
- Watching and petting do not leave the clip.
- Eyes stay inside the played outline.
- A clip replayed at another place on the Dock keeps its shape.
- While a clip plays, `SoftBody.step` is not called.

## Out of scope for the first build

- Recording throws, climbs, splats, or screen crossings.
- Generating clips while the pet is running on the Dock.
- Replacing the reactive Dock hop with a clip.
- Making the idle quieter or less alive.

## Already decided

- 2026-12-03: the studio waits until he sits snug. That is done.
- Playback is the body points, not a GIF, so a grab mid-clip can be invisible.
- The studio is its own tool. The first library is left-alone motion only.
- Each animation folder has a tiny card that only describes itself. One chooser knows which situation wins, and does not keep a list of the animations. Adding one is a new folder.
- Physics returns when he is triggered. The trigger list above is the one to build.
- GIFs are how a new move is shown before it ships.

## How to check with the owner

Show GIFs of the first clips before playback is turned on in the app. Then the owner tries: sitting, watching the cursor, petting, grabbing him mid-wiggle, throwing, the mouse on the icons, and the Dock hitting his side. There should be no pop. CPU while he sits should be lower than the live physics. Do not claim a CPU number until it is measured.
