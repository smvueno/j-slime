#!/usr/bin/env python3
"""Three slow Dock squashes. Filmed with the soft-body lab. Does not touch the app.

One phrase: squash, hold, rise, sit still. Played three times, then the
phrase loops once more. Nothing here is loaded by the pet.
"""
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dance_preview
from dance_preview import (
    FixedCamera,
    apply_squash,
    chase_look,
    draw_frame,
    pin_seat,
    press_sole,
    settle,
)

# One beat, in seconds. A faster song uses a shorter beat. This film is a
# medium happy tempo, about 120 beats a minute.
BEAT = 0.50


def _frames(beats):
    return max(1, int(round(beats * BEAT * 60.0)))


# Three different sits, on the beat. (down, hold, up, rest, peak).
CYCLES = (
    (_frames(0.7), _frames(0.3), _frames(0.7), _frames(0.4), 0.18),
    (_frames(1.0), _frames(0.4), _frames(0.8), _frames(0.4), 0.34),
    (_frames(0.8), _frames(0.3), _frames(1.0), _frames(0.5), 0.24),
)
PHRASE_N = sum(sum(c[:4]) for c in CYCLES)
LOOPS = 2
PEAK = max(c[4] for c in CYCLES)

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(ROOT, "build", "studio", "dance")
GIF_PATH = os.path.join(OUT_DIR, "squish.gif")


def _melt(u):
    """Starts moving at once and settles into the pose. No parked-then-rush."""
    return math.sin(max(0.0, min(1.0, u)) * math.pi / 2.0)


def squash_at(step):
    """Each sit is a different weight. A tiny breath keeps the still parts alive."""
    i = step % PHRASE_N
    breath = 0.028 * math.sin(step / 60.0 * 2.1)
    for down, hold, up, rest, peak in CYCLES:
        if i < down:
            return peak * _melt(i / down) + breath
        i -= down
        if i < hold:
            return peak + breath
        i -= hold
        if i < up:
            return peak * (1.0 - _melt(i / up)) + breath
        i -= up
        if i < rest:
            return breath
        i -= rest
    return breath


def eye_target(step):
    """Eyes dip a little late in feeling, and drift, instead of locking to the squash."""
    amount = max(0.0, min(1.0, squash_at(step) / PEAK))
    drift = 0.10 * math.sin(step / 60.0 * 0.85 + 0.4)
    return drift, -0.42 * amount


def _segments_cross(a, b, c, d):
    ab = b - a
    cd = d - c
    ac = c - a
    ad = d - a
    ca = a - c
    cb = b - c
    o1 = ab[0] * ac[1] - ab[1] * ac[0]
    o2 = ab[0] * ad[1] - ab[1] * ad[0]
    o3 = cd[0] * ca[1] - cd[1] * ca[0]
    o4 = cd[0] * cb[1] - cd[1] * cb[0]
    return (o1 * o2 < 0.0) and (o3 * o4 < 0.0)


def ring_trouble(x):
    """A fold is a crossed edge or two neighbours piled on one spot."""
    n = len(x)
    edges = np.linalg.norm(np.roll(x, -1, axis=0) - x, axis=1)
    short = float(edges.min())
    crosses = 0
    for i in range(n):
        a = x[i]
        b = x[(i + 1) % n]
        for j in range(i + 2, n):
            if (j + 1) % n == i:
                continue
            c = x[j]
            d = x[(j + 1) % n]
            if _segments_cross(a, b, c, d):
                crosses += 1
    return short, crosses


def place(slime, sit_local, squash, seat_x, belly):
    """Flatten the sit, ease the sole down, and keep that belly on the Dock."""
    shaped = apply_squash(sit_local, squash)
    if squash > 0.0:
        shaped = press_sole(shaped, min(1.0, squash / 0.32))
    shaped = np.array(shaped, dtype=float, copy=True)
    shaped[:, 0] += seat_x
    shaped[:, 1] += belly - float(shaped[:, 1].min())
    slime.x[:] = shaped
    slime.pose_lean = 0.0
    slime.pose_squash = 0.0
    pin_seat(slime, seat_x, belly)


def width_of(slime):
    return float(slime.x[:, 0].max() - slime.x[:, 0].min())


def film():
    lab = dance_preview.lab
    dock_top = lab.DOCK[3]
    slime = lab.Slime((700.0, dock_top + lab.Params.radius + 30.0))
    settle(slime, 90)
    seat_x = float(slime.centroid[0])
    belly = float(slime.x[:, 1].min())
    sit_local = slime.x - slime.centroid
    cam = FixedCamera((seat_x, slime.centroid[1] + 6.0))

    frames = []
    rest_width = None
    squash_width = None
    shortest = 1e9
    crosses = 0
    belly_slip = 0.0
    look = (0.0, 0.0)
    steps = PHRASE_N * LOOPS
    for i in range(steps):
        squash = squash_at(i)
        sway = 1.6 * math.sin(i / 60.0 * 0.7)
        place(slime, sit_local, squash, seat_x + sway, belly)
        look = chase_look(look, eye_target(i), 1.0 / 60.0, i / 60.0)
        low = float(slime.x[:, 1].min())
        belly_slip = max(belly_slip, abs(low - belly))
        span = width_of(slime)
        if squash <= 1e-8 and rest_width is None:
            rest_width = span
        if squash >= PEAK - 1e-8 and squash_width is None:
            squash_width = span
        short, crossed = ring_trouble(slime.x)
        shortest = min(shortest, short)
        crosses += crossed
        # The drawn line is the smoothed outline. Check it once per held squash.
        if squash >= PEAK - 1e-3:
            smooth_short, smooth_crossed = ring_trouble(lab.smooth_outline(slime.x))
            shortest = min(shortest, smooth_short)
            crosses += smooth_crossed
        if i % 2 == 0:
            frames.append(draw_frame(slime, cam, look))
    return frames, rest_width, squash_width, shortest, crosses, belly_slip


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    frames, rest_width, squash_width, shortest, crosses, belly_slip = film()
    frames[0].save(
        GIF_PATH,
        save_all=True,
        append_images=frames[1:],
        duration=33,
        loop=0,
        optimize=True,
    )
    seconds = len(frames) / 30.0
    print(f"frames={len(frames)} seconds={seconds:.2f}")
    print(f"rest_width={rest_width:.2f} squash_width={squash_width:.2f}")
    print(f"shortest_edge={shortest:.2f} crossings={crosses} belly_slip={belly_slip:.4f}")
    print(GIF_PATH)


if __name__ == "__main__":
    main()
