#!/usr/bin/env python3
"""A Dock dance, filmed with the soft-body lab. Does not touch the app.

One 5 second phrase, played twice. The body is the lab slime. The eyes are
the lab's ovals, shifted with the phrase. Nothing here is loaded by the pet.
"""
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import softbody_lab as lab

PHRASE = 4.8
LOOPS = 2
DT = lab.DT
# Up, and a little out. Mostly vertical, not a long reach.
POKE_UP = 18.0
POKE_OUT = 7.0
POKE_DUR = 0.32
# A short hop. High enough to leave the Dock, small enough to stay cute.
HOP_H = 18.0
HOP_X = 16.0
BAR = 2.4
LEFT = -1.0
RIGHT = 1.0
# Further around the side, so the raised arm is left or right, not the crown.
ARM_LEFT = math.pi / 2 + 0.85
ARM_RIGHT = math.pi / 2 - 0.85
# Closer than the lab's wide shots, so the sway reads in a chat-sized GIF.
VIEW_W = 210.0

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT_DIR = os.path.join(ROOT, "build", "studio", "dance")


def smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3.0 - 2.0 * t)


def chase_look(current, target, dt, time=0.0):
    """A real glance. Fast across the face, over the crown when he changes side,
    then a tiny living drift once he arrives. Not a slow slide.
    """
    cx, cy = current
    tx, ty = target
    # Only bow over the crown on a real side change. A target already
    # passing through the middle should be followed, not parked on top.
    if (
        cx * tx < -0.12
        and abs(tx) > 0.45
        and abs(tx - cx) > 0.35
        and cy < 0.5
        and abs(cx) > 0.2
    ):
        tx, ty = (0.0, 0.78)
    dx = tx - cx
    dy = ty - cy
    dist = math.hypot(dx, dy)
    # Never a frozen stare. Two soft nods, plus a smaller one, so it is not a metronome.
    bob = 0.16 * math.sin(time * 6.2) + 0.06 * math.sin(time * 10.5 + 0.8)
    sway = 0.045 * math.sin(time * 3.7 + 0.4)
    if dist < 0.08:
        return (tx + sway, ty + bob)
    speed = 8.0 if dist > 0.2 else 8.0 * (dist / 0.2)
    step = min(dist, max(0.4, speed) * dt)
    arrived = max(0.0, 1.0 - dist / 0.35)
    return (
        cx + dx / dist * step + sway * arrived,
        cy + dy / dist * step + bob * arrived,
    )


# One hop left, one hop back. Each bar is jump, land, poke, poke, sit.
HOPS = (
    (0.0, 0.0, -HOP_X),
    (BAR, -HOP_X, 0.0),
)


def _build_pokes():
    """Two pokes after he has landed, before he sits."""
    pokes = []
    for start, x0, x1 in HOPS:
        side = LEFT if x1 < x0 else RIGHT
        pokes.append((start + 1.00, side))
        pokes.append((start + 1.48, side))
    return tuple(pokes)


# (start, side). Three on the left, three on the right.
POKES = _build_pokes()


def poke_env(t, t0, dur=POKE_DUR):
    """Up, a short hold, back into the blob."""
    u = (t - t0) / dur
    if u <= 0.0 or u >= 1.0:
        return 0.0
    if u < 0.36:
        return smooth(u / 0.36)
    if u < 0.52:
        return 1.0
    return 1.0 - smooth((u - 0.52) / 0.48)


def hop_pose(t):
    """Crouch, leave the Dock, hang, and land. Left hop, then back from the right.

    Returns sideways shift, height off the Dock, and squash (positive is flatter).
    """
    t = t % PHRASE

    def one(u, x0, x1):
        if u < 0.0 or u >= BAR:
            return None
        if u < 0.16:
            return x0, 0.0, 0.18 * smooth(u / 0.16)
        if u < 0.64:
            flight = (u - 0.16) / 0.48
            ease = flight * flight * (3.0 - 2.0 * flight)
            height = math.sin(math.pi * flight) * HOP_H
            traveled = x0 + (x1 - x0) * ease
            return traveled, height, -0.05 * math.sin(math.pi * flight)
        if u < 0.84:
            settle = smooth((u - 0.64) / 0.20)
            return x1, 0.0, 0.16 * (1.0 - settle)
        if u < 1.62:
            return x1, 0.0, 0.0
        if u < 2.15:
            sat = smooth(min(1.0, (u - 1.62) / 0.28))
            return x1, 0.0, 0.32 * sat
        rise = smooth((u - 2.15) / 0.25)
        return x1, 0.0, 0.32 * (1.0 - rise)

    landed = 0.0
    for start, x0, x1 in HOPS:
        pose = one(t - start, x0, x1)
        if pose is not None:
            return pose
        if t >= start:
            landed = x1
    return landed, 0.0, 0.0


def eye_look(t):
    """Left jump looks right. Right jump looks left."""
    t = t % PHRASE
    _x, y, _squash = hop_pose(t)
    side = 0.0
    for start, x0, x1 in HOPS:
        if start <= t < start + BAR:
            side = LEFT if x1 < x0 else RIGHT
    if side == 0.0:
        return 0.0, 0.0
    return -0.9 * side, 0.18 + 0.34 * min(1.0, y / HOP_H)


class FixedCamera:
    """Stays on the seat. A following camera would hide the sway."""

    def __init__(self, focus):
        self.c = np.array(focus, dtype=float)

    def to_px(self, p):
        scale = lab.OUT_W * lab.SS / VIEW_W
        vh = VIEW_W * lab.OUT_H / lab.OUT_W
        px = (p[..., 0] - (self.c[0] - VIEW_W / 2)) * scale
        py = ((self.c[1] + vh / 2) - p[..., 1]) * scale
        return np.stack([px, py], axis=-1)


def draw_frame(slime, cam, look):
    """The lab's body drawing, with the eyes shifted by `look`."""
    W, H = lab.OUT_W * lab.SS, lab.OUT_H * lab.SS
    img = Image.new("RGB", (W, H), (20, 20, 24))
    dr = ImageDraw.Draw(img)
    a = cam.to_px(np.array([lab.SCREEN[0], lab.SCREEN[3]]))
    b = cam.to_px(np.array([lab.SCREEN[2], lab.SCREEN[1]]))
    dr.rectangle([a[0], a[1], b[0], b[1]], fill=lab.BG)
    a = cam.to_px(np.array([lab.DOCK[0], lab.DOCK[3]]))
    b = cam.to_px(np.array([lab.DOCK[2], lab.SCREEN[1]]))
    rr = lab.DOCK_R * lab.OUT_W * lab.SS / VIEW_W
    dr.rounded_rectangle([a[0], a[1], b[0], b[1] + rr * 2], radius=rr, fill=lab.DOCK_COL)

    outline = lab.smooth_outline(slime.x)
    pts = cam.to_px(outline)
    scale = lab.OUT_W * lab.SS / VIEW_W
    cpx = cam.to_px(slime.centroid)

    def inset(px, amount):
        d = px - cpx
        n = np.linalg.norm(d, axis=1, keepdims=True)
        return cpx + d * np.maximum(n - amount, 0) / np.maximum(n, 1e-9)

    body = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    bd = ImageDraw.Draw(body)
    bd.polygon([tuple(p) for p in pts], fill=(78, 66, 150, 255))
    bd.polygon([tuple(p) for p in inset(pts, 1.0 * scale)], fill=(26, 28, 48, 255))
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(glow).polygon([tuple(p) for p in inset(pts, 7 * scale)], fill=(36, 40, 62, 255))
    glow = glow.filter(ImageFilter.GaussianBlur(5 * scale))
    mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(mask).polygon([tuple(p) for p in pts], fill=255)
    body.alpha_composite(glow)
    top_left = outline[np.argmax(outline[:, 1] - 0.6 * outline[:, 0] + 0.6 * slime.centroid[0])]
    sp = cam.to_px(slime.centroid + (top_left - slime.centroid) * 0.82)
    shine = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    r = slime.P.radius * scale
    ImageDraw.Draw(shine).ellipse(
        [sp[0] - r * 0.28, sp[1] - r * 0.09, sp[0] + r * 0.28, sp[1] + r * 0.09],
        fill=(235, 235, 255, 150),
    )
    shine = shine.rotate(25, center=tuple(sp)).filter(ImageFilter.GaussianBlur(1.2 * scale))
    body.alpha_composite(shine)
    img.paste(body, (0, 0), Image.composite(body, Image.new("RGBA", (W, H)), mask).split()[3])

    c = slime.centroid
    top = slime.x[:, 1].max()
    left = slime.x[:, 0].min()
    right = slime.x[:, 0].max()
    hw = (right - left) * 0.5
    radius = slime.P.radius
    lx = max(-1.0, min(1.0, look[0]))
    ly = max(-1.0, min(1.0, look[1]))
    ey = c[1] + (top - c[1]) * 0.12 + ly * radius * 0.55
    ex = min(hw * 0.32, radius * 0.55)
    shift_x = lx * radius * 0.26
    eye_r = radius * 0.19
    for sx in (-1, 1):
        e = np.array([c[0] + sx * ex + shift_x, ey])
        for _ in range(8):
            ok = lab.point_in_poly(e, outline)
            if ok and lab.world_sdf(e[None])[0] > -1:
                break
            e = c + (e - c) * 0.82
        q = cam.to_px(e)
        rr_ = eye_r * scale
        dr.ellipse([q[0] - rr_ * 0.78, q[1] - rr_, q[0] + rr_ * 0.78, q[1] + rr_], fill=lab.EYE)
    return img.resize((lab.OUT_W, lab.OUT_H), Image.LANCZOS)


def _ang_delta(ang, center):
    return (ang - center + np.pi) % (2.0 * np.pi) - np.pi


def _lobe(ang, center, sigma):
    d = _ang_delta(ang, center)
    return np.exp(-0.5 * (d / sigma) ** 2)


def dance_offsets(sit_local, t):
    """Sitting blob, plus a bump that pushes straight up and sinks back."""
    local = sit_local
    y0 = float(local[:, 1].min())
    span = max(float(local[:, 1].max() - y0), 1e-6)
    shaped = local.copy()
    ang = np.arctan2(local[:, 1], local[:, 0])
    height = np.clip((local[:, 1] - y0) / span, 0.0, 1.0)
    t = t % PHRASE
    # Only the upper body, so the belly stays on the Dock.
    upper = np.clip((height - 0.35) / 0.40, 0.0, 1.0)
    for t0, side in POKES:
        e = poke_env(t, t0)
        if e <= 0.0:
            continue
        center = ARM_LEFT if side < 0.0 else ARM_RIGHT
        lobe = _lobe(ang, center, 0.32) * upper * e
        shaped[:, 1] += lobe * POKE_UP
        shaped[:, 0] += lobe * POKE_OUT * side
    return shaped


def apply_squash(shaped, squash):
    """Flatten or lengthen the sitting blob without turning him into an oval."""
    if abs(squash) < 1e-4:
        return shaped
    y0 = float(shaped[:, 1].min())
    if squash >= 0.0:
        sy = max(0.74, 1.0 - 0.9 * squash)
    else:
        sy = min(1.16, 1.0 - squash)
    out = shaped.copy()
    out[:, 1] = y0 + (shaped[:, 1] - y0) * sy
    cx = float(shaped[:, 0].mean())
    out[:, 0] = cx + (shaped[:, 0] - cx) / sy
    return out


def press_sole(shaped, amount):
    """Ease the underside down onto the Dock. X stays put, so the skin cannot fold."""
    if amount < 0.04:
        return shaped
    out = shaped.copy()
    floor = float(out[:, 1].min())
    height = max(float(out[:, 1].max() - floor), 1e-6)
    reach = height * (0.18 + 0.10 * amount)
    near = np.clip((floor + reach - out[:, 1]) / reach, 0.0, 1.0)
    out[:, 1] += (floor - out[:, 1]) * (near ** 1.5) * (0.8 * amount)
    return out


def apply_dance(slime, sit_local, t, seat_x, belly):
    """Sitting shape, then the hop lifts him off the Dock."""
    hop_x, hop_y, squash = hop_pose(t)
    shaped = apply_squash(dance_offsets(sit_local, t), squash)
    if hop_y < 1.0 and squash > 0.0:
        shaped = press_sole(shaped, min(1.0, squash / 0.32))
    goal = shaped.copy()
    goal[:, 0] += seat_x + hop_x
    goal[:, 1] += (belly + hop_y) - float(goal[:, 1].min())
    slime.x += (goal - slime.x) * 0.92
    slime.pose_lean = 0.0
    slime.pose_squash = 0.0


def pin_seat(slime, seat_x, belly):
    """Keep the sit he started in. The sway stays in the skin, not a slide."""
    slime.x[:, 0] += seat_x - slime.centroid[0]
    low = float(slime.x[:, 1].min())
    slime.x[:, 1] -= low - belly
    # Drop the shove from this step so the next one does not carry him past the beat.
    slime.v[:] = 0.0


def settle(slime, frames=90):
    for _ in range(frames):
        slime.step(DT)


def film():
    dock_top = lab.DOCK[3]
    slime = lab.Slime((700.0, dock_top + lab.Params.radius + 30.0))
    settle(slime)
    seat_x = float(slime.centroid[0])
    belly = float(slime.x[:, 1].min())
    # The real sit, not the round rest ring. The dance is drawn on this.
    sit_local = slime.x - slime.centroid
    cam = FixedCamera((seat_x, slime.centroid[1] + 6.0))

    frames = []
    belly_hi = belly
    steps = int(round(PHRASE * LOOPS / DT))
    for i in range(steps):
        t = i * DT
        local = t % PHRASE
        apply_dance(slime, sit_local, local, seat_x, belly)
        hop_x, hop_y, _squash = hop_pose(local)
        pin_seat(slime, seat_x + hop_x, belly + hop_y)
        low = float(slime.x[:, 1].min())
        belly_hi = max(belly_hi, low)
        if i % 2 == 0:
            frames.append(draw_frame(slime, cam, eye_look(t)))
    return frames, belly, belly_hi, seat_x


def main():
    for mark in (0.0, 0.55, 1.20, 2.05, 2.70, 3.40, 4.40, 5.0):
        look = eye_look(mark)
        hop_x, hop_y, _squash = hop_pose(mark)
        print(f"t={mark:.2f} x={hop_x:+.1f} y={hop_y:.1f} look=({look[0]:+.2f},{look[1]:+.2f})")
    x0, y0, _s0 = hop_pose(0.0)
    x1, y1, _s1 = hop_pose(PHRASE)
    if abs(x0) > 1e-6 or abs(y0) > 1e-6 or abs(x1) > 1e-6 or abs(y1) > 1e-6:
        raise SystemExit("phrase does not start on the Dock")
    start = eye_look(0.0)
    end = eye_look(PHRASE)
    if abs(start[0] - end[0]) > 1e-6 or abs(start[1] - end[1]) > 1e-6:
        raise SystemExit("eyes do not meet at the seam")

    os.makedirs(OUT_DIR, exist_ok=True)
    frames, belly, belly_hi, seat_x = film()
    gif_path = os.path.join(OUT_DIR, "dance.gif")
    frames[0].save(
        gif_path,
        save_all=True,
        append_images=frames[1:],
        duration=33,
        loop=0,
        optimize=True,
    )
    sheet = lab.contact_sheet(frames, every=8)
    sheet_path = os.path.join(OUT_DIR, "dance-sheet.png")
    sheet.save(sheet_path)
    print(f"frames={len(frames)} belly={belly:.2f} highest_belly={belly_hi:.2f} seat_x={seat_x:.1f}")
    print(gif_path)
    print(sheet_path)


if __name__ == "__main__":
    main()
