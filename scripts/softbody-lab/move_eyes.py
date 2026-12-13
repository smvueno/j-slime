#!/usr/bin/env python3
"""Eyes only. The body stays in the settled sit. The look rides the crown.

One out-and-back along the top of the dome, played twice. Nothing here is
loaded by the pet.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dance_preview as dance

lab = dance.lab
draw_frame = dance.draw_frame
FixedCamera = dance.FixedCamera
settle = dance.settle
pin_seat = dance.pin_seat

# Each visit to a side gets a little nod, then he travels on.
# The trips are not copies of each other. The phrase ends where it started.
FPS = 30
LOOPS = 2

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(ROOT, "build", "studio", "dance")


def _bump(u, amp):
    """Two soft nods. Up, down, up, down. Not a freeze."""
    return amp * math.sin(u * 2.0 * math.pi * 2.0)


def _sweep(u, x0, y0, x1, y1, arch):
    p = 0.5 - 0.5 * math.cos(math.pi * max(0.0, min(1.0, u)))
    x = x0 + (x1 - x0) * p
    y = y0 + (y1 - y0) * p + arch * math.sin(math.pi * p)
    return x, y


# (kind, seconds, args). The last sweep lands on the same look as t = 0.
_PIECES = (
    ("hold", 0.46, (-0.70, 0.26, 0.055)),
    ("sweep", 0.48, (-0.70, 0.26, 0.68, 0.24, 0.50)),
    ("hold", 0.42, (0.68, 0.24, 0.045)),
    ("sweep", 0.55, (0.68, 0.24, -0.74, 0.30, 0.62)),
    ("hold", 0.40, (-0.74, 0.30, 0.06)),
    ("sweep", 0.44, (-0.74, 0.30, 0.66, 0.22, 0.42)),
    ("hold", 0.36, (0.66, 0.22, 0.04)),
    ("sweep", 0.50, (0.66, 0.22, -0.70, 0.26, 0.48)),
)
PHRASE = sum(piece[1] for piece in _PIECES)


def eye_look(t):
    """Side, a little nod, over the crown, nod again. Each trip is a bit different."""
    t = t % PHRASE
    for kind, dur, args in _PIECES:
        if t <= dur:
            u = 0.0 if dur <= 0.0 else t / dur
            if kind == "hold":
                x, y, amp = args
                return x + 0.03 * math.sin(u * math.pi * 2.0), y + _bump(u, amp)
            x0, y0, x1, y1, arch = args
            return _sweep(u, x0, y0, x1, y1, arch)
        t -= dur
    return -0.70, 0.26


def film():
    dock_top = lab.DOCK[3]
    slime = lab.Slime((700.0, dock_top + lab.Params.radius + 30.0))
    settle(slime)
    seat_x = float(slime.centroid[0])
    belly = float(slime.x[:, 1].min())
    sit_local = slime.x - slime.centroid
    cam = FixedCamera((seat_x, float(slime.centroid[1]) + 6.0))

    frames = []
    count = int(round(PHRASE * LOOPS * FPS))
    for i in range(count):
        t = i / FPS
        slime.x[:] = sit_local
        slime.x[:, 0] += seat_x
        pin_seat(slime, seat_x, belly)
        frames.append(draw_frame(slime, cam, eye_look(t)))
        if i % 30 == 0:
            print(f"frame {i}/{count}", flush=True)
    return frames, belly, seat_x


def main():
    start = eye_look(0.0)
    end = eye_look(PHRASE * LOOPS)
    if abs(start[0] - end[0]) > 1e-9 or abs(start[1] - end[1]) > 1e-9:
        raise SystemExit("eyes do not meet at the seam")

    os.makedirs(OUT_DIR, exist_ok=True)
    frames, belly, seat_x = film()
    gif_path = os.path.join(OUT_DIR, "eyes.gif")
    frames[0].save(
        gif_path,
        save_all=True,
        append_images=frames[1:],
        duration=33,
        loop=0,
        optimize=True,
    )
    sheet_path = os.path.join(OUT_DIR, "eyes-sheet.png")
    lab.contact_sheet(frames, every=8).save(sheet_path)
    print(f"frames={len(frames)} belly={belly:.2f} seat_x={seat_x:.1f}")
    print(gif_path)
    print(sheet_path)
    for mark in (0.0, 1.0, 2.0, 3.0, 4.0, 8.0):
        look = eye_look(mark)
        print(f"t={mark:.2f} look=({look[0]:+.3f},{look[1]:+.3f})")


if __name__ == "__main__":
    main()
