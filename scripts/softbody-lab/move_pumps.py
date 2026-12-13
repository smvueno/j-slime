#!/usr/bin/env python3
"""Fist pumps on the Dock. Feet stay down. Does not touch the app.

Two pumps left, a short rest, two pumps right, a short rest. That phrase twice.
The bulge is up and a little out, then back to the round sit between pumps.
"""
import math
import os

import numpy as np

import dance_preview
from dance_preview import FixedCamera, draw_frame, pin_seat, settle, smooth

lab = dance_preview.lab

# Up, and a little out. Small enough that the ring does not fold over itself.
PUMP_UP = 16.0
PUMP_OUT = 6.0
PUMP_DUR = 0.36
GAP = 0.12
REST = 0.40
SIGMA = 0.32
LEFT = -1.0
RIGHT = 1.0
ARM_LEFT = math.pi / 2 + 0.85
ARM_RIGHT = math.pi / 2 - 0.85
LOOPS = 2

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(ROOT, "build", "studio", "dance")


def _ang_delta(ang, center):
    return (ang - center + np.pi) % (2.0 * np.pi) - np.pi


def _lobe(ang, center, sigma):
    d = _ang_delta(ang, center)
    return np.exp(-0.5 * (d / sigma) ** 2)


def _build_pumps():
    """Two on the left, rest, two on the right, rest."""
    pumps = []
    t = 0.0
    for side in (LEFT, RIGHT):
        pumps.append((t, side))
        t += PUMP_DUR + GAP
        pumps.append((t, side))
        t += PUMP_DUR + REST
    return tuple(pumps), t


PUMPS, PHRASE = _build_pumps()
PAIR = PUMP_DUR + GAP + PUMP_DUR
SIDE = PAIR + REST


def pump_env(t, t0, dur=PUMP_DUR):
    """Starts moving at once, then settles back. No parked-then-rush."""
    u = (t - t0) / dur
    if u <= 0.0 or u >= 1.0:
        return 0.0
    if u < 0.45:
        return math.sin((u / 0.45) * math.pi / 2.0)
    return math.cos(((u - 0.45) / 0.55) * math.pi / 2.0)


def pump_offsets(sit_local, t):
    """Sitting blob, plus a bulge on the upper left or upper right."""
    y0 = float(sit_local[:, 1].min())
    span = max(float(sit_local[:, 1].max() - y0), 1e-6)
    shaped = sit_local.copy()
    ang = np.arctan2(sit_local[:, 1], sit_local[:, 0])
    height = np.clip((sit_local[:, 1] - y0) / span, 0.0, 1.0)
    # Only the upper body, so the belly stays on the Dock.
    upper = np.clip((height - 0.35) / 0.40, 0.0, 1.0)
    t = t % PHRASE
    for t0, side in PUMPS:
        e = pump_env(t, t0)
        if e <= 0.0:
            continue
        center = ARM_LEFT if side < 0.0 else ARM_RIGHT
        lobe = _lobe(ang, center, SIGMA) * upper * e
        shaped[:, 1] += lobe * PUMP_UP
        shaped[:, 0] += lobe * PUMP_OUT * side
    return shaped


def _through(u, x0, x1):
    """One soft curve through the middle. It keeps moving the whole way."""
    p = 0.5 - 0.5 * math.cos(math.pi * max(0.0, min(1.0, u)))
    x = x0 + (x1 - x0) * p
    y = 0.24 + 0.22 * math.sin(math.pi * p)
    return x, y


def eye_target(t):
    """On a side while he pumps. The return to the other side is one curve, not a stop."""
    t = t % PHRASE
    if t < PAIR:
        return 0.82, 0.30
    if t < SIDE:
        return _through((t - PAIR) / REST, 0.82, -0.82)
    if t < SIDE + PAIR:
        return -0.82, 0.30
    return _through((t - SIDE - PAIR) / max(REST, 1e-6), -0.82, 0.82)


def apply_pumps(slime, sit_local, t, seat_x, belly):
    """Sit, then the bulge. No hop and no whole-body squash."""
    shaped = pump_offsets(sit_local, t)
    goal = shaped.copy()
    goal[:, 0] += seat_x
    goal[:, 1] += belly - float(goal[:, 1].min())
    slime.x += (goal - slime.x) * 0.92
    slime.pose_lean = 0.0
    slime.pose_squash = 0.0


def _proper_cross(a, b, c, d):
    def orient(p, q, r):
        return (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])

    o1 = orient(a, b, c)
    o2 = orient(a, b, d)
    o3 = orient(c, d, a)
    o4 = orient(c, d, b)
    return o1 * o2 < 0.0 and o3 * o4 < 0.0


def segment_crossings(poly):
    """How many non-adjacent edges of a closed outline actually cross."""
    n = len(poly)
    count = 0
    for i in range(n):
        a = poly[i]
        b = poly[(i + 1) % n]
        for j in range(i + 2, n):
            if i == 0 and j == n - 1:
                continue
            c = poly[j]
            d = poly[(j + 1) % n]
            if _proper_cross(a, b, c, d):
                count += 1
    return count


def film():
    dock_top = lab.DOCK[3]
    slime = lab.Slime((700.0, dock_top + lab.Params.radius + 30.0))
    settle(slime)
    seat_x = float(slime.centroid[0])
    belly = float(slime.x[:, 1].min())
    sit_local = slime.x - slime.centroid
    rest = slime.x.copy()
    cam = FixedCamera((seat_x, slime.centroid[1] + 6.0))

    frames = []
    peaks = {}
    peak_cross = {}
    look = (0.0, 0.0)
    steps = int(round(PHRASE * LOOPS / lab.DT))
    for i in range(steps):
        t = i * lab.DT
        local = t % PHRASE
        apply_pumps(slime, sit_local, local, seat_x, belly)
        pin_seat(slime, seat_x, belly)
        if abs(float(slime.x[:, 1].min()) - belly) > 1e-6:
            raise SystemExit("belly left the Dock")
        # The hold is the peak. Measure the point that rose the most.
        active = None
        for t0, side in PUMPS:
            if pump_env(local, t0) >= 0.97:
                active = side
                break
        if active is not None and active not in peaks:
            delta = slime.x - rest
            k = int(np.argmax(delta[:, 1]))
            peaks[active] = (float(delta[k, 0]), float(delta[k, 1]))
            outline = lab.smooth_outline(slime.x)
            peak_cross[active] = segment_crossings(outline)
        look = dance_preview.chase_look(look, eye_target(local), lab.DT, local)
        if i % 2 == 0:
            frames.append(draw_frame(slime, cam, look))
    return frames, peaks, peak_cross, belly, seat_x


def main():
    if abs(PHRASE - (SIDE * 2)) > 1e-9:
        raise SystemExit("phrase length drifted")
    start = eye_target(0.0)
    end = eye_target(PHRASE)
    if abs(start[0] - end[0]) > 1e-6 or abs(start[1] - end[1]) > 1e-6:
        raise SystemExit("eyes do not meet at the seam")

    os.makedirs(OUT_DIR, exist_ok=True)
    print("filming", flush=True)
    frames, peaks, peak_cross, belly, seat_x = film()
    gif_path = os.path.join(OUT_DIR, "pumps.gif")
    frames[0].save(
        gif_path,
        save_all=True,
        append_images=frames[1:],
        duration=33,
        loop=0,
        optimize=True,
    )
    seconds = len(frames) * 33 / 1000.0
    left = peaks.get(LEFT, (float("nan"), float("nan")))
    right = peaks.get(RIGHT, (float("nan"), float("nan")))
    crossings = sum(peak_cross.values())
    print(f"frames={len(frames)} seconds={seconds:.3f} belly={belly:.2f} seat_x={seat_x:.1f}")
    print(f"left_peak dx={left[0]:+.2f} dy={left[1]:+.2f} crossings={peak_cross.get(LEFT, -1)}")
    print(f"right_peak dx={right[0]:+.2f} dy={right[1]:+.2f} crossings={peak_cross.get(RIGHT, -1)}")
    print(f"outline_crossed={crossings != 0}")
    print(gif_path)


if __name__ == "__main__":
    main()
