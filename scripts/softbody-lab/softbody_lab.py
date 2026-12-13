#!/usr/bin/env python3
"""
Slime soft-body lab: a stand-alone physics test, separate from the app.

A REAL soft body (not a drawn dome with tricks):
  - a ring of points (the skin)
  - skin springs between neighbours (a soft, stretchy balloon skin)
  - pressure: the area inside stays (almost) constant, like water in a balloon
  - surface tension: pulls every point toward the middle of its two neighbours,
    so the outline is always smooth (no sharp corners), like a water drop
  - shape memory: a soft pull back toward his round shape (best-fit rotation),
    so he stays "one piece" and recovers after a splat
  - every skin point collides with the world on its own (screen edges + rounded
    Dock), with friction split into "into the surface" and "along the surface"
  => corners, angles, sliding, wrapping over the Dock lip and falling off all
     come out of the same rules. No special cases.

Usage:  python3 softbody_lab.py OUT_DIR
Writes one GIF + contact sheet per scene and an index.html.
"""
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

# ---------------------------------------------------------------- world ----
SCREEN = (0.0, 0.0, 1600.0, 900.0)              # minX, minY, maxX, maxY (y up)
DOCK = (300.0, -40.0, 1100.0, 66.0)             # solid Dock block (top y = 66)
DOCK_R = 18.0                                    # Dock corner radius
SCREEN_CORNER = 12.0                             # inside rounding of screen corners (collision only)


def sd_round_box(p, box, r):
    """Signed distance to a rounded box. p: (N,2). Negative inside."""
    cx = (box[0] + box[2]) * 0.5
    cy = (box[1] + box[3]) * 0.5
    hx = (box[2] - box[0]) * 0.5 - r
    hy = (box[3] - box[1]) * 0.5 - r
    q = np.abs(p - np.array([cx, cy])) - np.array([hx, hy])
    outside = np.linalg.norm(np.maximum(q, 0.0), axis=1)
    inside = np.minimum(np.maximum(q[:, 0], q[:, 1]), 0.0)
    return outside + inside - r


def world_sdf(p):
    """Distance to the nearest solid (positive = free space)."""
    # screen corners are rounded a little on the inside: a slime fills a corner
    # with a curve, and a point can never get pinched in a perfect 90 degree corner
    d_screen = -sd_round_box(p, SCREEN, SCREEN_CORNER)
    d_dock = sd_round_box(p, DOCK, DOCK_R)
    return np.minimum(d_screen, d_dock)


def world_normal(p, eps=0.25):
    dx = np.array([eps, 0.0])
    dy = np.array([0.0, eps])
    gx = world_sdf(p + dx) - world_sdf(p - dx)
    gy = world_sdf(p + dy) - world_sdf(p - dy)
    g = np.stack([gx, gy], axis=1)
    n = np.linalg.norm(g, axis=1, keepdims=True)
    return g / np.maximum(n, 1e-9)


# --------------------------------------------------------------- params ----
class Params:
    radius = 26.0
    points = 48
    gravity = -2500.0          # px/s^2, same as the app
    substeps = 20
    skin = 0.00234               # skin spring stiffness per substep (0..1). Lower = stretchier skin
    pressure = 1.0             # 1 = keep area exactly (water). Lower = squishier
    tension = 0.0012             # surface tension per substep. Higher = rounder, smoother
    memory = 0.00006            # shape memory per substep. Higher = firmer, recovers faster
    viscosity = 70.0            # wobble decay (1/s), relative to his own motion
    air_drag = 0.15            # whole-body drag (1/s)
    friction = 0.8            # walls/floor: how much sliding is slowed while pressed
    stick = 0.9                # static grip while pressed (slime is a bit sticky)
    contact_skin = 1.0         # px gap kept between skin points and surfaces
    grab_depth = 0.35          # grab point inside the body (fraction of radius)
    grab_spread = 1.05          # how wide the hand holds (fraction of radius)
    hold_clearance = 0.75      # closest the hand's hold point gets to a surface (x radius)
    grab_strength = 0.12       # per-substep pull toward the hand (soft grip = more stretch)
    flight_stretch = 0.3       # cartoon stretch toward where he flies (0 = off, real physics)
    flight_pull = 0.004        # how fast he eases into the flight stretch
    stretch_limit = 1.2       # outline length (x rest) he stretches freely
    stretch_pullback = 27000.0  # how hard he resists stretching past that
    smooth = 0.3               # ripple smoothing per substep (0..0.4)
    fold_limit = 135.0         # sharpest allowed outline bend, degrees (180 = flat)
    pose_strength = 0.0012     # per substep, how hard a pose pulls his shape memory
                                # (matches Swift's SlimeMaterial.poseStrength)


# ----------------------------------------------------------------- body ----
class Slime:
    def __init__(self, center, P=Params):
        self.P = P
        n = P.points
        a = np.linspace(0, 2 * math.pi, n, endpoint=False)
        self.rest = np.stack([np.cos(a), np.sin(a)], axis=1) * P.radius   # CCW
        self.x = self.rest + np.array(center, dtype=float)
        self.v = np.zeros_like(self.x)
        self.L = np.linalg.norm(np.roll(self.rest, -1, 0) - self.rest, axis=1)
        self.A0 = self.area(self.rest)
        self.hand = None              # hand target (world)
        self.hand_prev = None
        self.grab_w = None
        self.contact = np.zeros(n, dtype=bool)
        self.contact_normal = np.tile([0.0, 1.0], (n, 1))
        self.air_frames = 0
        self.touched = False
        self.pose_squash = 0.0     # a mood or push away from round, not a hit
        self.pose_lean = 0.0       # positive tips his top toward +x

    # -- helpers
    @staticmethod
    def area(x):
        xn = np.roll(x, -1, 0)
        return 0.5 * np.sum(x[:, 0] * xn[:, 1] - xn[:, 0] * x[:, 1])

    def apply_pose(self, p):
        """`p`: (N,2) points relative to the centroid. Matches Swift's
        `Pose.apply`: squash flattens and widens, lean reads as a diagonal
        stretch that, with his base on the floor, tips his top toward +x.
        The naive squash-then-shear matrix carries a small rotation (any
        shear does), which would spin him via his shape memory's own
        best-fit rotation over a held lean, so this strips the rotation out
        first (the standard 2x2 polar split: A = R(theta)*S, theta =
        atan2(c-b, a+d) for A's entries a,b,c,d) and applies only the
        symmetric stretch S. det S == det A == 1, so the area stays exact
        either way. Lean is for a brief move: a lopsided shape pressed on
        the floor still torques him, so a lean held for seconds rolls him
        rather than holding him tipped."""
        squash = self.pose_squash
        lean = self.pose_lean
        a = 1.0 / (1.0 - squash)
        b = lean * (1.0 - squash)
        d = 1.0 - squash
        # c (the matrix's lower-left entry) is always 0 for this shape.
        theta = math.atan2(-b, a + d)
        cos_t = math.cos(theta)
        sin_t = math.sin(theta)
        # S = R(-theta) * A
        s00 = cos_t * a
        s01 = cos_t * b + sin_t * d
        s10 = -sin_t * a
        s11 = -sin_t * b + cos_t * d
        x2 = s00 * p[:, 0] + s01 * p[:, 1]
        y2 = s10 * p[:, 0] + s11 * p[:, 1]
        return np.stack([x2, y2], axis=1)

    def pose_amount(self):
        return min(1.0, abs(self.pose_squash) / 0.5 + abs(self.pose_lean) / 0.4)

    def push(self, dv):
        """Adds `dv` to every point's velocity: a hop, a shove, a whole-body push."""
        self.v += np.array(dv, dtype=float)

    @property
    def centroid(self):
        return self.x.mean(axis=0)

    def best_rotation(self):
        c = self.centroid
        d = self.x - c
        a00 = np.sum(d[:, 0] * self.rest[:, 0])
        a01 = np.sum(d[:, 0] * self.rest[:, 1])
        a10 = np.sum(d[:, 1] * self.rest[:, 0])
        a11 = np.sum(d[:, 1] * self.rest[:, 1])
        ang = math.atan2(a10 - a01, a00 + a11)
        ca, sa = math.cos(ang), math.sin(ang)
        return np.array([[ca, -sa], [sa, ca]])

    # -- grab
    def grab(self, hand):
        P = self.P
        R = self.best_rotation()
        g_local = np.array([0.0, P.grab_depth * P.radius])        # a bit above centre
        d = np.linalg.norm(self.rest - g_local, axis=1)
        s = P.grab_spread * P.radius
        self.grab_w = np.exp(-(d / s) ** 2)
        self.grab_local = g_local
        self.hand = np.array(hand, dtype=float)
        self.hand_prev = self.hand.copy()

    def move_hand(self, hand):
        self.hand = np.array(hand, dtype=float)

    def release(self):
        self.hand = None
        self.grab_w = None
        if hasattr(self, 'hand_now'):
            del self.hand_now

    # -- step
    def step(self, dt):
        P = self.P
        h = dt / P.substeps
        hand0 = None if self.hand is None else self.hand_prev.copy()
        self.air_frames = 0 if self.touched else self.air_frames + 1
        self.touched = False
        for s in range(P.substeps):
            self.v[:, 1] += P.gravity * h
            # viscosity: damp motion relative to the body's own mean motion
            vm = self.v.mean(axis=0)
            self.v = vm + (self.v - vm) * math.exp(-P.viscosity * h)
            self.v *= math.exp(-P.air_drag * h)
            xp = self.x.copy()
            self.x += self.v * h

            if self.hand is not None:
                t = (s + 1) / P.substeps
                want = hand0 + (self.hand - hand0) * t
                # the hand can't move faster than a real fling, so a jumpy mouse can't slam him
                cur = getattr(self, 'hand_now', hand0)
                step_ = want - cur
                lim = 4000.0 * h
                ln = np.linalg.norm(step_)
                if ln > lim:
                    step_ = step_ * (lim / ln)
                self.hand_now = cur + step_
                self.solve_grab(self.hand_now)

            self.solve_skin()
            self.solve_tension()
            self.solve_smooth()
            self.solve_memory()
            self.solve_flight_stretch()
            self.solve_pressure()
            self.solve_no_folds()
            self.solve_smooth()
            self.solve_no_folds()
            self.solve_collisions(xp)
            self.solve_no_folds()            # a point pinched in a corner can't make a kink
            self.solve_collisions(xp)        # second pass for corners
            # last word on shape: smooth any bend left, but never move skin that
            # is touching a surface, so this can't push him into a wall
            for _ in range(6):
                if not self.solve_no_folds(slide_only=True, ease=0.6):
                    break
            self.v = (self.x - xp) / h
        if self.hand is not None:
            self.hand_prev = self.hand.copy()

    def solve_grab(self, hand):
        """The hand holds a point inside him. Nearby skin is moved along with it
        (no forced shape, so no kinks); far skin lags behind and stretches."""
        P = self.P
        w = self.grab_w
        # the hold point can't be pushed into a wall: keep it a body-width away,
        # so the wall and the hand never fight (no crushing, no jitter)
        hand = np.array(hand, dtype=float)
        clear = P.hold_clearance * P.radius
        for _ in range(3):
            d = world_sdf(hand[None])[0]
            if d >= clear:
                break
            hand = hand + world_normal(hand[None])[0] * (clear - d)
        R = self.best_rotation()
        anchor = self.centroid + R @ self.grab_local
        near = np.sum(self.x * w[:, None], axis=0) / w.sum()
        # move the hold point (inside the body) to the hand
        err = hand - anchor
        self.x += err[None, :] * (w[:, None] * P.grab_strength)

    def solve_skin(self):
        P = self.P
        xn = np.roll(self.x, -1, 0)
        d = xn - self.x
        ln = np.linalg.norm(d, axis=1, keepdims=True)
        C = ln - self.L[:, None]
        corr = d / np.maximum(ln, 1e-9) * C * 0.5 * P.skin
        delta = corr - np.roll(corr, 1, 0)
        self.x += delta

    def solve_tension(self):
        P = self.P
        mid = 0.5 * (np.roll(self.x, 1, 0) + np.roll(self.x, -1, 0))
        # a circle's own curvature is "free": only smooth out extra bending
        c = self.centroid
        R = self.best_rotation()
        rest_mid = 0.5 * (np.roll(self.rest, 1, 0) + np.roll(self.rest, -1, 0)) - self.rest
        self.x += (mid - self.x - rest_mid @ R.T) * P.tension

    def solve_smooth(self):
        """Removes small ripples only (bi-Laplacian): big squash and stretch are free,
        bumps and kinks are not. This is what keeps him one smooth piece."""
        P = self.P
        def lap(f):
            return 0.5 * (np.roll(f, 1, 0) + np.roll(f, -1, 0)) - f
        self.x -= lap(lap(self.x)) * P.smooth

    def solve_memory(self):
        """Pulls toward his round shape, posed by `pose_squash` / `pose_lean`.
        The pose is applied to the rest ring before rotating into his current
        facing, same order as Swift's `goal = c + rotate(pose.apply(rest[i]), r)`."""
        P = self.P
        R = self.best_rotation()
        posed_rest = self.apply_pose(self.rest)
        goal = self.centroid + posed_rest @ R.T
        # the further he is stretched past his limit, the harder he pulls back;
        # the further his pose is from neutral, the harder it pulls too
        perim = np.sum(np.linalg.norm(np.roll(self.x, -1, 0) - self.x, axis=1))
        over = max(0.0, perim / self.L.sum() - P.stretch_limit)
        k = min(P.memory * (1.0 + P.stretch_pullback * over * over)
                + P.pose_strength * self.pose_amount(), 0.2)
        self.x += (goal - self.x) * k

    def solve_flight_stretch(self):
        """Cartoon touch (not real physics): while flying free and fast, ease into a
        longer shape along the flight direction. Area stays the same."""
        P = self.P
        if P.flight_stretch <= 0 or self.hand is not None or self.air_frames < 3:
            return
        v = self.v.mean(axis=0)
        speed = float(np.linalg.norm(v))
        if speed < 250:
            return
        d = v / speed
        n = np.array([-d[1], d[0]])
        amount = min((speed - 250) / 2500, 1.0)
        st = 1.0 + P.flight_stretch * amount
        S = np.outer(d, d) * st + np.outer(n, n) / st
        R = self.best_rotation()
        goal = self.centroid + (self.rest @ R.T) @ S.T
        self.x += (goal - self.x) * P.flight_pull

    def solve_no_folds(self, slide_only=False, ease=0.35):
        """No corners at any size: the outline is checked over 1, 2 and 3 point
        spans. A bend sharper than the limit is eased toward its neighbours."""
        P = self.P
        moved = False
        for span, limit in ((1, P.fold_limit), (2, P.fold_limit - 15), (3, P.fold_limit - 30)):
            prev = np.roll(self.x, span, 0)
            nxt = np.roll(self.x, -span, 0)
            a = prev - self.x
            b = nxt - self.x
            cross = a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0]
            cos = np.sum(a * b, axis=1) / (np.linalg.norm(a, axis=1) * np.linalg.norm(b, axis=1) + 1e-9)
            ang = np.degrees(np.arccos(np.clip(cos, -1, 1)))
            sharp = (ang < limit) | ((cross > 0) & (ang < limit + 15))
            if np.any(sharp):
                moved = True
                mid = 0.5 * (prev + nxt)
                move = (mid - self.x) * ease
                if slide_only:
                    # skin touching a surface may only slide along it
                    n_ = self.contact_normal
                    into = np.sum(move * n_, axis=1, keepdims=True)
                    fix = (into < 0) & self.contact[:, None]
                    move = np.where(fix, move - n_ * into, move)
                self.x[sharp] += move[sharp]
        return moved

    def solve_pressure(self):
        P = self.P
        x = self.x
        xn = np.roll(x, -1, 0)
        xpv = np.roll(x, 1, 0)
        grad = 0.5 * np.stack([xn[:, 1] - xpv[:, 1], xpv[:, 0] - xn[:, 0]], axis=1)
        C = self.area(x) - self.A0
        # walls push back, so the water bulges out where his skin is free
        free = (~self.contact).astype(float)
        if C < 0 and free.sum() >= 4:
            # fade in over a few points, so the edge of the contact can't kink
            for _ in range(3):
                free = 0.25 * np.roll(free, 1) + 0.5 * free + 0.25 * np.roll(free, -1)
            grad = grad * free[:, None]
        denom = np.sum(grad * grad)
        if denom > 1e-9:
            self.x += grad * (-C / denom) * P.pressure

    def solve_collisions(self, xp):
        P = self.P
        d = world_sdf(self.x)
        hit = d < P.contact_skin
        self.contact = hit
        if np.any(hit):
            self.touched = True
        if not np.any(hit):
            return
        idx = np.where(hit)[0]
        p = self.x[idx]
        n = world_normal(p)
        pen = (P.contact_skin - d[idx])[:, None]
        self.contact_normal[idx] = n
        p = p + n * pen
        # friction: split this substep's motion into into-surface and along-surface
        move = p - xp[idx]
        mn = np.sum(move * n, axis=1, keepdims=True)
        mt = move - mn * n
        lt = np.linalg.norm(mt, axis=1, keepdims=True)
        static = lt < P.stick * pen
        cut = np.where(static, 1.0, np.minimum(P.friction * pen / np.maximum(lt, 1e-9), 1.0))
        p = p - mt * cut
        self.x[idx] = p


# ------------------------------------------------------------ rendering ----
OUT_W, OUT_H = 800, 450
VIEW_W = 380.0                           # world px visible across
SS = 3                                   # supersampling
BG = (58, 58, 66)
DOCK_COL = (104, 104, 114)
BODY = (14, 14, 20)
EYE = (238, 240, 255)


def smooth_outline(x, sub=6):
    """Closed Catmull-Rom through the skin points."""
    n = len(x)
    out = []
    for i in range(n):
        p0, p1, p2, p3 = x[i - 1], x[i], x[(i + 1) % n], x[(i + 2) % n]
        for k in range(sub):
            t = k / sub
            t2, t3 = t * t, t * t * t
            out.append(0.5 * ((2 * p1) + (-p0 + p2) * t +
                              (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 +
                              (-p0 + 3 * p1 - 3 * p2 + p3) * t3))
    return np.array(out)


def point_in_poly(pt, poly):
    x, y = pt
    inside = False
    j = len(poly) - 1
    for i in range(len(poly)):
        xi, yi = poly[i]
        xj, yj = poly[j]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi + 1e-12) + xi:
            inside = not inside
        j = i
    return inside


class Camera:
    def __init__(self, focus):
        self.c = np.array(focus, dtype=float)

    def follow(self, target, k=0.25):
        self.c += (np.array(target) - self.c) * k
        vw, vh = VIEW_W, VIEW_W * OUT_H / OUT_W
        self.c[0] = min(max(self.c[0], SCREEN[0] + vw / 2 - 20), SCREEN[2] - vw / 2 + 20)
        self.c[1] = min(max(self.c[1], SCREEN[1] + vh / 2 - 20), SCREEN[3] - vh / 2 + 20)

    def to_px(self, p):
        scale = OUT_W * SS / VIEW_W
        vh = VIEW_W * OUT_H / OUT_W
        px = (p[..., 0] - (self.c[0] - VIEW_W / 2)) * scale
        py = ((self.c[1] + vh / 2) - p[..., 1]) * scale
        return np.stack([px, py], axis=-1)


def render(slime, cam, title, frame_no, hand=None):
    W, H = OUT_W * SS, OUT_H * SS
    img = Image.new("RGB", (W, H), (20, 20, 24))
    dr = ImageDraw.Draw(img)
    # screen interior
    a = cam.to_px(np.array([SCREEN[0], SCREEN[3]]))
    b = cam.to_px(np.array([SCREEN[2], SCREEN[1]]))
    dr.rectangle([a[0], a[1], b[0], b[1]], fill=BG)
    # dock
    a = cam.to_px(np.array([DOCK[0], DOCK[3]]))
    b = cam.to_px(np.array([DOCK[2], SCREEN[1]]))
    rr = DOCK_R * OUT_W * SS / VIEW_W
    dr.rounded_rectangle([a[0], a[1], b[0], b[1] + rr * 2], radius=rr, fill=DOCK_COL)
    # body: purple rim, navy inside, soft shine (like the reference picture)
    outline = smooth_outline(slime.x)
    pts = cam.to_px(outline)
    scale = OUT_W * SS / VIEW_W
    cpx = cam.to_px(slime.centroid)
    def inset(px, amount):
        d = px - cpx
        n = np.linalg.norm(d, axis=1, keepdims=True)
        return cpx + d * np.maximum(n - amount, 0) / np.maximum(n, 1e-9)
    body = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    bd = ImageDraw.Draw(body)
    bd.polygon([tuple(p) for p in pts], fill=(78, 66, 150, 255))                  # rim
    bd.polygon([tuple(p) for p in inset(pts, 1.0 * scale)], fill=(26, 28, 48, 255))
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(glow).polygon([tuple(p) for p in inset(pts, 7 * scale)], fill=(36, 40, 62, 255))
    glow = glow.filter(ImageFilter.GaussianBlur(5 * scale))
    mask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(mask).polygon([tuple(p) for p in pts], fill=255)
    body.alpha_composite(glow)
    # shine near the top-left edge
    top_left = outline[np.argmax(outline[:, 1] - 0.6 * outline[:, 0] + 0.6 * slime.centroid[0])]
    sp = cam.to_px(slime.centroid + (top_left - slime.centroid) * 0.82)
    shine = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    r = slime.P.radius * scale
    ImageDraw.Draw(shine).ellipse([sp[0] - r * 0.28, sp[1] - r * 0.09, sp[0] + r * 0.28, sp[1] + r * 0.09],
                                  fill=(235, 235, 255, 150))
    shine = shine.rotate(25, center=tuple(sp)).filter(ImageFilter.GaussianBlur(1.2 * scale))
    body.alpha_composite(shine)
    img.paste(body, (0, 0), Image.composite(body, Image.new("RGBA", (W, H)), mask).split()[3])
    # eyes: upright, on the upper part of the body, always inside
    c = slime.centroid
    top = slime.x[:, 1].max()
    left = slime.x[:, 0].min()
    right = slime.x[:, 0].max()
    hw = (right - left) * 0.5
    ey = c[1] + (top - c[1]) * 0.12
    ex = min(hw * 0.32, slime.P.radius * 0.55)
    eye_r = slime.P.radius * 0.19
    for sx in (-1, 1):
        e = np.array([c[0] + sx * ex, ey])
        for _ in range(8):
            ok = point_in_poly(e, outline)
            if ok and world_sdf(e[None])[0] > -1:
                break
            e = c + (e - c) * 0.8
        q = cam.to_px(e)
        rr_ = eye_r * scale
        dr.ellipse([q[0] - rr_ * 0.78, q[1] - rr_, q[0] + rr_ * 0.78, q[1] + rr_], fill=EYE)
    if hand is not None:
        q = cam.to_px(np.array(hand))
        r = 5 * SS
        dr.ellipse([q[0] - r, q[1] - r, q[0] + r, q[1] + r], outline=(255, 200, 90), width=2 * SS)
    img = img.resize((OUT_W, OUT_H), Image.LANCZOS)
    d2 = ImageDraw.Draw(img)
    d2.text((10, 8), f"{title}   frame {frame_no}", fill=(200, 200, 210))
    return img


# --------------------------------------------------------------- scenes ----
DT = 1.0 / 60.0


class Take:
    def __init__(self, title, start):
        self.title = title
        self.s = Slime(start)
        self.cam = Camera(start)
        self.frames = []
        self.n = 0
        self.min_turn = []      # sharpest outline turn per frame (for the report)
        self.areas = []
        self.inside = []
        self.jitter = []

    def snap(self, hand=None):
        self.cam.follow(self.s.centroid)
        if self.n % 2 == 0:     # 30 fps films
            self.frames.append(render(self.s, self.cam, self.title, self.n, hand))
        self.min_turn.append(sharpest_turn(self.s.x))
        self.areas.append(self.s.area(self.s.x) / self.s.A0)
        self.inside.append(float(world_sdf(self.s.x).min()))
        if hand is not None:
            rel = self.s.v - self.s.v.mean(axis=0)
            self.jitter.append(float(np.linalg.norm(rel, axis=1).mean()))
        self.n += 1

    def rest(self, frames):
        for _ in range(frames):
            self.s.step(DT)
            self.snap()

    def settle(self, frames=40):
        """Let him sit before the film starts (not filmed)."""
        for _ in range(frames):
            self.s.step(DT)
        self.cam = Camera(self.s.centroid)

    def throw(self, velocity):
        self.s.v[:] = np.array(velocity, dtype=float)

    def hold(self, path, frames):
        """Hand follows `path(t)` for t in 0..1."""
        if self.s.hand is None:
            self.s.grab(path(0.0))
            R = self.s.best_rotation()
            self.s.hand = self.s.centroid + R @ self.s.grab_local
            self.s.hand_prev = self.s.hand.copy()
        for i in range(frames):
            t = (i + 1) / frames
            hpos = path(t)
            self.s.move_hand(hpos)
            self.s.step(DT)
            self.snap(hand=hpos)

    def let_go(self):
        self.s.release()


def sharpest_turn(x):
    a = np.roll(x, 1, 0) - x
    b = np.roll(x, -1, 0) - x
    cos = np.sum(a * b, axis=1) / (np.linalg.norm(a, axis=1) * np.linalg.norm(b, axis=1) + 1e-9)
    # interior angle between neighbours; 180 deg = flat
    return float(np.degrees(np.arccos(np.clip(cos, -1, 1))).min())


def lerp_path(a, b, ease=True):
    a = np.array(a, float)
    b = np.array(b, float)

    def f(t):
        if ease:
            t = t * t * (3 - 2 * t)
        return a + (b - a) * t
    return f


def scenes():
    out = []

    # 1. straight into the right wall
    t = Take("Hit the edge straight", (1300, 450))
    t.settle(1) ; t.throw((2200, 0))
    t.rest(110)
    out.append(("01-hit-edge-straight", "Thrown flat into the right edge. Splats, spreads on the wall, slides down a little, pops back round.", t))

    # 2. angled hit
    t = Take("Hit the edge at an angle", (1250, 300))
    t.settle(1) ; t.throw((1700, 1300))
    t.rest(130)
    out.append(("02-hit-edge-angle", "Thrown up and right into the edge. Keeps sliding along the wall while it splats.", t))

    # 3. slide into the bottom corner
    t = Take("Slide into the screen corner", (1250, 60))
    t.settle(40) ; t.throw((1500, -100))
    t.rest(130)
    out.append(("03-slide-into-corner", "Shoved along the floor into the bottom-right corner. Front piles into the corner, back catches up.", t))

    # 4. slide down the screen edge
    t = Take("Slide down the screen edge", (1450, 700))
    t.settle(1) ; t.throw((1400, 250))
    t.rest(170)
    out.append(("04-slide-down-wall", "Thrown high onto the right edge. Sticks, then slowly slides down the wall to the floor.", t))

    # 5. drop onto the dock corner
    t = Take("Drop on the Dock corner", (1100, 330))
    t.settle(1)
    t.rest(170)
    out.append(("05-drop-on-dock-corner", "Dropped right on top of the Dock's rounded corner. More than half hangs over, so he wraps around the corner and slides off to the floor.", t))

    # 6a. hanging but staying (less than half over)
    t = Take("On the Dock corner - stays", (1082, 100))
    t.settle(5)
    t.rest(150)
    out.append(("06a-dock-corner-hang", "Placed with about a third over the edge. That part droops over the lip, but the rest holds him on the Dock.", t))

    # 6b. slowly pushed off the corner
    t = Take("Off the Dock corner - slides down", (1000, 100))
    t.settle(40)
    t.hold(lerp_path(t.s.centroid + np.array([0, 9.1]), (1112, 98)), 70)
    t.let_go()
    t.rest(160)
    out.append(("06b-dock-corner-slide-off", "Nudged slowly along the Dock past the end. Wraps around the corner, slides down the side, lands on the floor.", t))

    # 7. tossed up in the air
    t = Take("Thrown up in the air", (800, 100))
    t.settle(40)
    t.hold(lerp_path(t.s.centroid + np.array([0, 9.1]), (790, 180)), 14)
    t.hold(lerp_path((790, 180), (760, 330), ease=False), 6)
    t.let_go()
    t.rest(130)
    out.append(("07-toss-up", "Lifted and tossed up. Stretches on the throw, goes round in the air, squashes on the Dock and settles.", t))

    # 8. thrown around
    t = Take("Thrown around", (600, 100))
    t.settle(40)
    t.hold(lerp_path(t.s.centroid + np.array([0, 9.1]), (650, 350)), 18)
    t.hold(lerp_path((650, 350), (900, 420)), 10)
    t.hold(lerp_path((900, 420), (700, 300)), 10)
    t.hold(lerp_path((700, 300), (1000, 380), ease=False), 6)
    t.let_go()
    t.rest(120)
    out.append(("08-throw-around", "Swung around by hand, then flung. Stretches along the swing without sharp corners.", t))

    # 9. shake
    t = Take("Shaken", (800, 100))
    t.settle(40)
    t.hold(lerp_path(t.s.centroid + np.array([0, 9.1]), (800, 400)), 18)
    t.hold(lerp_path((800, 400), (890, 400)), 4)
    for i in range(6):
        t.hold(lerp_path((800 - 90 if i % 2 else 800 + 90, 400), (800 + 90 if i % 2 else 800 - 90, 400)), 7)
    t.hold(lerp_path((710, 400), (800, 400)), 6)
    t.hold(lambda _t: np.array([800.0, 400.0]), 50)
    t.let_go()
    t.rest(90)
    out.append(("09-shake", "Held and shaken hard. Wobbles and stretches but stays one smooth piece, then drops.", t))

    # 10. fast flight across the screen (watch the stretch along the flight)
    t = Take("Flying fast", (300, 100))
    t.settle(40)
    t.hold(lerp_path(t.s.centroid + np.array([0, 9.1]), (330, 300)), 16)
    t.hold(lerp_path((330, 300), (620, 420), ease=False), 5)
    t.let_go()
    t.rest(60)
    out.append(("10-flying-fast", "Flung fast with nothing in the way. He leans into a longer shape toward where he is flying, then rounds up as he slows.", t))

    # 11. thrown into the top corner
    t = Take("Thrown into the top corner", (1250, 500))
    t.settle(1); t.throw((1900, 1700))
    t.rest(140)
    out.append(("11-throw-into-top-corner", "Thrown up into the top-right corner. Squishes into both edges at once, then drops and slides down the wall.", t))

    # 12. ceiling
    t = Take("Thrown at the ceiling", (800, 500))
    t.settle(1); t.throw((150, 2600))
    t.rest(130)
    out.append(("12-throw-at-ceiling", "Thrown straight up into the ceiling. Flattens against it, peels off and falls back down.", t))

    # 13. dragged into the floor
    t = Take("Dragged into the floor", (1300, 40))
    t.settle(40)
    t.hold(lerp_path(t.s.centroid + np.array([0, 9.1]), (1300, 120)), 12)
    t.hold(lerp_path((1300, 120), (1300, -60)), 14)
    t.hold(lambda _t: np.array([1300.0, -60.0]), 30)
    t.hold(lerp_path((1300, -60), (1450, -60)), 30)
    t.hold(lerp_path((1450, -60), (1450, 150)), 14)
    t.let_go()
    t.rest(60)
    out.append(("13-drag-into-floor", "The hand pushes him down past the floor, holds, and drags him along it. He squashes flat and stays steady.", t))

    # 14. dragged into the ceiling
    t = Take("Dragged into the ceiling", (800, 100))
    t.settle(40)
    t.hold(lerp_path(t.s.centroid + np.array([0, 9.1]), (800, 760)), 24)
    t.hold(lerp_path((800, 760), (800, 960)), 12)
    t.hold(lambda _t: np.array([800.0, 960.0]), 30)
    t.hold(lerp_path((800, 960), (950, 960)), 30)
    t.let_go()
    t.rest(120)
    out.append(("14-drag-into-ceiling", "The hand pushes him up past the ceiling, holds, and drags him along it, then lets go.", t))

    # 15. dragged into the corner
    t = Take("Dragged into the corner", (1350, 40))
    t.settle(40)
    t.hold(lerp_path(t.s.centroid + np.array([0, 9.1]), (1450, 200)), 16)
    t.hold(lerp_path((1450, 200), (1660, -60)), 18)
    t.hold(lambda _t: np.array([1660.0, -60.0]), 40)
    t.hold(lerp_path((1660, -60), (1500, 150)), 16)
    t.let_go()
    t.rest(60)
    out.append(("15-drag-into-corner", "The hand shoves him deep into the bottom-right corner and holds. He fills the corner without jitter, then comes out round.", t))

    # 16. duck: a squash pose for a second, then back to neutral
    t = Take("Duck", (800, 100))
    t.settle(40)
    t.s.pose_squash = 0.4
    t.rest(60)      # 1 s
    t.s.pose_squash = 0.0
    t.rest(90)      # 1.5 s
    out.append(("16-duck", "Told to duck: squashes down flat and wide for a second, then stands back up with one soft jiggle.", t))

    # 17. hop: pushed straight up by the same formula the physics test uses
    t = Take("Hop", (800, 100))
    t.settle(40)
    dv = math.sqrt(2 * abs(Params.gravity) * 1.6 * Params.radius)
    t.s.push((0.0, dv))
    t.rest(90)
    out.append(("17-hop", "Pushed straight up by sqrt(2 x weight x 1.6 x radius): a clean hop to about 1.6 body radii, then back down.", t))

    return out


def contact_sheet(frames, cols=6, every=3):
    pick = frames[::every][:36]
    w, h = OUT_W // 2, OUT_H // 2
    rows = (len(pick) + cols - 1) // cols
    sheet = Image.new("RGB", (cols * w, rows * h), (10, 10, 12))
    for i, f in enumerate(pick):
        sheet.paste(f.resize((w, h)), ((i % cols) * w, (i // cols) * h))
    return sheet


def main():
    out_dir = sys.argv[1] if len(sys.argv) > 1 else "sim-softbody"
    only = sys.argv[2:] if len(sys.argv) > 2 else None
    os.makedirs(out_dir, exist_ok=True)
    items = []
    for name, about, take in scenes():
        if only and not any(name.startswith(o) for o in only):
            continue
        gif = os.path.join(out_dir, name + ".gif")
        take.frames[0].save(gif, save_all=True, append_images=take.frames[1:],
                            duration=33, loop=0, optimize=True)
        contact_sheet(take.frames).save(os.path.join(out_dir, name + "-sheet.png"))
        sharp = min(take.min_turn)
        items.append((name, about, take.title, sharp))
        jit = max(take.jitter) if take.jitter else 0.0
        print(f"{name}: sharpest {sharp:.0f} deg | size {min(take.areas):.2f}-{max(take.areas):.2f}x | "
              f"deepest into wall {-min(take.inside):.1f}px | wobble while held max {jit:.0f}px/s")
    html = ["<!DOCTYPE html><html><head><meta charset='utf-8'><title>Slime soft-body lab</title>",
            "<style>body{background:#111;color:#eee;font:16px -apple-system,sans-serif;margin:0}"
            "section{padding:24px 32px;border-top:1px solid #333}h1{padding:24px 32px 0}"
            "p{color:#bbb}img{max-width:min(800px,100%)}</style></head><body>",
            "<h1>Slime soft-body lab</h1><p style='padding:0 32px'>Real point-based soft body: "
            "skin springs, water-balloon pressure, surface tension, shape memory, per-point collisions.</p>"]
    for name, about, title, sharp in items:
        html.append(f"<section><h2>{title}</h2><p>{about}</p><img src='{name}.gif'></section>")
    html.append("</body></html>")
    with open(os.path.join(out_dir, "index.html"), "w") as f:
        f.write("\n".join(html))


if __name__ == "__main__":
    main()
