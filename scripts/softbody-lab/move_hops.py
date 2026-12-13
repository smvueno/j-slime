#!/usr/bin/env python3
"""Two short hops, filmed twice. Does not touch the app.

Crouch, hop left, land and hold, hop back to the start, land and hold.
No arms and no long sitting squash. The body is the lab slime. The eyes
are the lab's white ovals.
"""
import math
import os

import dance_preview as dance

lab = dance.lab
smooth = dance.smooth
apply_squash = dance.apply_squash
pin_seat = dance.pin_seat
settle = dance.settle
draw_frame = dance.draw_frame
FixedCamera = dance.FixedCamera

# One beat, in seconds. A faster song uses a shorter beat and the hop follows.
BEAT = 0.50
HOP_H = 17.0
HOP_X = 15.0
CROUCH = 0.32 * BEAT
FLIGHT = 0.95 * BEAT
LAND = 0.40 * BEAT
HOLD = 0.70 * BEAT
BAR = CROUCH + FLIGHT + LAND + HOLD
PHRASE = BAR * 2.0
LOOPS = 2
DT = lab.DT
FOLLOW = 0.9

# Left, then back to the seat he started on.
HOPS = (
    (0.0, 0.0, -HOP_X),
    (BAR, -HOP_X, 0.0),
)

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(ROOT, "build", "studio", "dance")


def hop_pose(t):
    """Crouch, leave the Dock, hang, land, and hold.

    Returns sideways shift, height off the Dock, and squash (positive is flatter).
    Sideways travel happens only while he is in the air.
    """
    t = t % PHRASE

    def one(u, x0, x1):
        if u < 0.0 or u >= BAR:
            return None
        if u < CROUCH:
            return x0, 0.0, 0.18 * smooth(u / CROUCH)
        flight_end = CROUCH + FLIGHT
        if u < flight_end:
            flight = (u - CROUCH) / FLIGHT
            height = math.sin(math.pi * flight) * HOP_H
            traveled = x0 + (x1 - x0) * smooth(flight)
            return traveled, height, -0.05 * math.sin(math.pi * flight)
        land_end = flight_end + LAND
        if u < land_end:
            release = smooth((u - flight_end) / LAND)
            return x1, 0.0, 0.16 * (1.0 - release)
        return x1, 0.0, 0.0

    for start, x0, x1 in HOPS:
        pose = one(t - start, x0, x1)
        if pose is not None:
            return pose
    return 0.0, 0.0, 0.0


def eye_look(t):
    """The left hop looks right. The right hop looks left, through the landing."""
    t = t % PHRASE
    _x, y, _squash = hop_pose(t)
    look_x = 0.0
    for start, x0, x1 in HOPS:
        if start <= t < start + BAR:
            look_x = 0.9 if x1 < x0 else -0.9
            break
    if look_x == 0.0:
        return 0.0, 0.0
    lift = min(1.0, max(0.0, y / HOP_H))
    return look_x, 0.18 + 0.34 * lift


def apply_hop(slime, sit_local, t, seat_x, belly):
    """Sit shape, then a crisp follow toward this beat's hop."""
    hop_x, hop_y, squash = hop_pose(t)
    shaped = apply_squash(sit_local, squash)
    goal = shaped.copy()
    goal[:, 0] += seat_x + hop_x
    goal[:, 1] += (belly + hop_y) - float(goal[:, 1].min())
    slime.x += (goal - slime.x) * FOLLOW
    slime.pose_lean = 0.0
    slime.pose_squash = 0.0


def film():
    dock_top = lab.DOCK[3]
    slime = lab.Slime((700.0, dock_top + lab.Params.radius + 30.0))
    settle(slime)
    seat_x = float(slime.centroid[0])
    belly = float(slime.x[:, 1].min())
    sit_local = slime.x - slime.centroid
    cam = FixedCamera((seat_x, slime.centroid[1] + 6.0))

    frames = []
    peak = 0.0
    samples = []
    look = (0.0, 0.0)
    marks = (
        0.00,
        CROUCH - DT,
        CROUCH + FLIGHT * 0.5,
        CROUCH + FLIGHT,
        CROUCH + FLIGHT + LAND + HOLD * 0.5,
        BAR + CROUCH + FLIGHT * 0.5,
        BAR + CROUCH + FLIGHT,
        PHRASE - DT,
    )
    steps = int(round(PHRASE * LOOPS / DT))
    for i in range(steps):
        t = i * DT
        local = t % PHRASE
        apply_hop(slime, sit_local, local, seat_x, belly)
        hop_x, hop_y, squash = hop_pose(local)
        pin_seat(slime, seat_x + hop_x, belly + hop_y)
        rise = float(slime.x[:, 1].min()) - belly
        peak = max(peak, rise)
        look = dance.chase_look(look, eye_look(local), DT, local)
        if t < PHRASE and any(abs(local - mark) <= DT * 0.51 for mark in marks):
            samples.append((local, hop_x, hop_y, rise, squash, look))
        if i % 2 == 0:
            frames.append(draw_frame(slime, cam, look))
    return frames, peak, samples, belly, seat_x


def main():
    frames, peak, samples, belly, seat_x = film()
    for local, hop_x, hop_y, rise, squash, look in samples:
        print(
            f"t={local:.3f} hop_x={hop_x:+.2f} hop_y={hop_y:.2f} "
            f"rise={rise:.2f} squash={squash:+.3f} "
            f"look=({look[0]:+.2f},{look[1]:+.2f})"
        )
    x0, y0, _s0 = hop_pose(0.0)
    x1, y1, _s1 = hop_pose(PHRASE - DT)
    if abs(x0) > 1e-6 or abs(y0) > 1e-6 or abs(x1) > 0.05 or abs(y1) > 1e-6:
        raise SystemExit(f"phrase does not start and finish on the seat ({x0}, {y0}) -> ({x1}, {y1})")
    if peak < 16.0 or peak > 18.0:
        raise SystemExit(f"peak height {peak:.2f} is outside 16-18")

    os.makedirs(OUT_DIR, exist_ok=True)
    gif_path = os.path.join(OUT_DIR, "hops.gif")
    frames[0].save(
        gif_path,
        save_all=True,
        append_images=frames[1:],
        duration=33,
        loop=0,
        optimize=True,
    )
    print(
        f"frames={len(frames)} peak={peak:.2f} belly={belly:.2f} "
        f"seat_x={seat_x:.1f} phrase={PHRASE:.2f}s"
    )
    print(gif_path)


if __name__ == "__main__":
    main()
