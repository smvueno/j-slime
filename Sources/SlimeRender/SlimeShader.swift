enum SlimeShader {
    /// Signed-distance slime. Positions are viewport-local points, y up.
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct SlimeUniforms {
        float2 centroid;
        float2 sheen;
        float2 sheenNormal;
        float2 eyeL;
        float2 eyeR;
        float2 shadowCenter;
        float2 viewportSize;
        float2 viewportPixels;
        float radius;
        float pixelSize;
        float eyeW;
        float eyeH;
        float blink;
        float bodyWidth;
        float bodyHeight;
        float bodyMinY;
        float shadowWidth;
        float shadowHeight;
        float shadowFade;
        float swap;
        float faceTime;
        uint outlineCount;
        uint hasShadow;
        uint faceKind;
    };

    struct VertexOut {
        float4 position [[position]];
    };

    vertex VertexOut slimeVertex(uint vid [[vertex_id]]) {
        float2 corners[4] = {
            float2(-1.0, -1.0),
            float2( 1.0, -1.0),
            float2(-1.0,  1.0),
            float2( 1.0,  1.0)
        };
        VertexOut out;
        out.position = float4(corners[vid], 0.0, 1.0);
        return out;
    }

    // Inigo Quilez sdPolygon. Negative inside a counter-clockwise ring.
    float sdPolygon(float2 p, constant float2* v, uint n) {
        float d = dot(p - v[0], p - v[0]);
        float s = 1.0;
        for (uint i = 0, j = n - 1; i < n; j = i, i++) {
            float2 e = v[j] - v[i];
            float2 w = p - v[i];
            float denom = dot(e, e);
            float t = denom > 1e-12 ? clamp(dot(w, e) / denom, 0.0, 1.0) : 0.0;
            float2 b = w - e * t;
            d = min(d, dot(b, b));
            bool3 cond = bool3(p.y >= v[i].y, p.y < v[j].y, e.x * w.y > e.y * w.x);
            if (all(cond) || all(!cond)) s = -s;
        }
        return s * sqrt(d);
    }

    float3 bodyGradient(float t) {
        float3 c0 = float3(6.0, 5.0, 9.0) / 255.0;
        float3 c1 = float3(13.0, 10.0, 22.0) / 255.0;
        float3 c2 = float3(30.0, 24.0, 53.0) / 255.0;
        float3 c3 = float3(46.0, 37.0, 84.0) / 255.0;
        if (t <= 0.62) return mix(c0, c1, t / 0.62);
        if (t <= 0.90) return mix(c1, c2, (t - 0.62) / 0.28);
        return mix(c2, c3, saturate((t - 0.90) / 0.10));
    }

    float specAlpha(float r, float peak) {
        if (r >= 1.0) return 0.0;
        if (r <= 0.55) return mix(peak, peak * 0.35, r / 0.55);
        return mix(peak * 0.35, 0.0, (r - 0.55) / 0.45);
    }

    float softEllipse(float2 p, float2 c, float rx, float ry, float a, float core) {
        if (a <= 0.003 || rx <= 0.001 || ry <= 0.001) return 0.0;
        float r = length((p - c) / float2(rx, ry));
        if (r >= 1.0) return 0.0;
        float mid = a * 0.55;
        if (r <= core) return mix(a, mid, r / max(core, 1e-4));
        return mix(mid, 0.0, (r - core) / max(1.0 - core, 1e-4));
    }

    float ellipseDist(float2 p, float2 c, float rx, float ry) {
        float2 d = p - c;
        float2 q = d / float2(rx, ry);
        float len = length(q);
        if (len < 1e-4) return -min(rx, ry);
        float2 grad = (q / len) / float2(rx, ry);
        return (len - 1.0) / max(length(grad), 1e-4);
    }

    float4 over(float4 dst, float3 rgb, float a) {
        return float4(rgb * a, a) + dst * (1.0 - a);
    }

    // ---------- the twelve eye shapes ----------
    // Distances are in local space (same units as eyeW/eyeH). Positive is outside.

    float sdSegment(float2 p, float2 a, float2 b) {
        float2 pa = p - a, ba = b - a;
        float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-8), 0.0, 1.0);
        return length(pa - ba * h);
    }

    float sdArc(float2 p, float2 c, float r, float a0, float a1) {
        float2 d = p - c;
        float ang = atan2(d.y, d.x);
        float a = clamp(ang, a0, a1);
        float2 onArc = c + r * float2(cos(a), sin(a));
        return length(p - onArc);
    }

    float2 bezierPoint(float2 p0, float2 p1, float2 p2, float2 p3, float t) {
        float u = 1.0 - t;
        return u * u * u * p0 + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * p3;
    }

    float2 rotate2(float2 p, float a) {
        float cs = cos(a), sn = sin(a);
        return float2(p.x * cs - p.y * sn, p.x * sn + p.y * cs);
    }

    float eyeHeightBlink(float eh, float ew, float blink) {
        return max(eh * (1.0 - 0.92 * blink), 0.2 * ew);
    }

    // Same winding-robust polygon SDF as sdPolygon, but over a fixed-size local array
    // (the star and the heart are built from points computed per pixel, not a buffer).
    float sdPolyN(float2 p, float2 v[32], uint n) {
        float d = dot(p - v[0], p - v[0]);
        float s = 1.0;
        for (uint i = 0u, j = n - 1u; i < n; j = i, i++) {
            float2 e = v[j] - v[i];
            float2 w = p - v[i];
            float denom = dot(e, e);
            float t = denom > 1e-12 ? clamp(dot(w, e) / denom, 0.0, 1.0) : 0.0;
            float2 b = w - e * t;
            d = min(d, dot(b, b));
            bool3 cond = bool3(p.y >= v[i].y, p.y < v[j].y, e.x * w.y > e.y * w.x);
            if (all(cond) || all(!cond)) s = -s;
        }
        return s * sqrt(d);
    }

    // Archimedean spiral, two turns, r(a) = a/(4*pi) * 1.15*ew. Distance is approximated
    // along the ray to the query point, which is accurate enough for a thin stroke.
    float sdSpiral(float2 p, float2 c, float ew, float side, float t) {
        float2 d = p - c;
        float rho = length(d);
        float rot = 7.0 * t * side;
        float twoPi = 2.0 * M_PI_F;
        float theta = d.x == 0.0 && d.y == 0.0 ? 0.0 : atan2(d.y, d.x) - rot;
        theta = theta - twoPi * floor(theta / twoPi);
        float k = 1.15 * ew / (4.0 * M_PI_F);
        float best = 1e9;
        for (int turn = 0; turn < 2; turn++) {
            float a = theta + twoPi * float(turn);
            best = min(best, fabs(rho - k * a));
        }
        return best;
    }

    struct EyeShape {
        float d;
        float thickness;
        float3 fill;
        float3 glow;
    };

    EyeShape eyeShape(float2 sp, float2 c, float side, float ew, float eh, float t, float blink, uint kind) {
        EyeShape r;
        r.fill = float3(238.0, 242.0, 255.0) / 255.0;
        r.glow = float3(160.0, 185.0, 255.0) / 255.0;
        r.d = 0.0;
        r.thickness = 1e-3;

        switch (kind) {
            case 1u: { // happy: upward arc
                float2 ac = c + float2(0.0, -0.16 * eh);
                float width = 0.32 * ew;
                r.d = sdArc(sp, ac, 0.6 * ew, 0.04 * M_PI_F, 0.96 * M_PI_F) - width * 0.5;
                r.thickness = width * 0.5;
                break;
            }
            case 2u: { // excited: 5-point star
                float p = 1.0 + 0.12 * sin(12.0 * t + side);
                float outerR = 1.3 * ew * p;
                float innerR = 0.58 * ew * p;
                float rot = 0.25 * sin(4.0 * t);
                float2 v[32];
                for (uint k = 0u; k < 10u; k++) {
                    float rr = (k % 2u == 0u) ? outerR : innerR;
                    float a = rot + M_PI_F * 0.5 + float(k) * M_PI_F / 5.0;
                    v[k] = c + rr * float2(cos(a), sin(a));
                }
                r.d = sdPolyN(sp, v, 10u);
                r.thickness = innerR;
                r.fill = float3(255.0, 226.0, 122.0) / 255.0;
                r.glow = float3(255.0, 220.0, 120.0) / 255.0;
                break;
            }
            case 3u: { // love: a heart, the sketch's heart() flipped to y up
                float p = 1.0 + 0.12 * sin(9.0 * t);
                float size = 1.55 * ew * p;
                float2 P0 = float2(0.0, -0.38), C1a = float2(-0.95, 0.18), C2a = float2(-0.45, 0.88);
                float2 P1 = float2(0.0, 0.32), C1b = float2(0.45, 0.88), C2b = float2(0.95, 0.18);
                float2 v[32];
                for (uint k = 0u; k < 16u; k++) {
                    float tt = float(k) / 16.0;
                    v[k] = c + bezierPoint(P0, C1a, C2a, P1, tt) * size;
                }
                for (uint k = 0u; k < 16u; k++) {
                    float tt = float(k) / 16.0;
                    v[16u + k] = c + bezierPoint(P1, C1b, C2b, P0, tt) * size;
                }
                r.d = sdPolyN(sp, v, 32u);
                r.thickness = size * 0.3;
                r.fill = float3(255.0, 111.0, 159.0) / 255.0;
                r.glow = float3(255.0, 110.0, 160.0) / 255.0;
                break;
            }
            case 4u: { // wink: left oval, right the happy arc
                if (side < 0.0) {
                    float2 cc = c + float2(0.0, -0.06 * eh);
                    float h = eyeHeightBlink(0.8 * eh, ew, blink);
                    float rx = 0.95 * ew * 0.5, ry = h * 0.5;
                    r.d = ellipseDist(sp, cc, rx, ry);
                    r.thickness = min(rx, ry);
                } else {
                    float2 ac = c + float2(0.0, -0.16 * eh);
                    float width = 0.32 * ew;
                    r.d = sdArc(sp, ac, 0.6 * ew, 0.04 * M_PI_F, 0.96 * M_PI_F) - width * 0.5;
                    r.thickness = width * 0.5;
                }
                break;
            }
            case 5u: { // surprised: a bigger oval, never blinks
                float rx = 1.25 * ew * 0.5, ry = 1.25 * eh * 0.5;
                r.d = ellipseDist(sp, c, rx, ry);
                r.thickness = min(rx, ry);
                break;
            }
            case 6u: { // confused: left a bigger oval, right a small tilted one
                if (side < 0.0) {
                    float h = eyeHeightBlink(1.08 * eh, ew, blink);
                    float rx = 1.08 * ew * 0.5, ry = h * 0.5;
                    r.d = ellipseDist(sp, c, rx, ry);
                    r.thickness = min(rx, ry);
                } else {
                    float2 cc = c + float2(0.0, 0.1 * eh);
                    float2 local = rotate2(sp - cc, 0.35);
                    float rx = 0.85 * ew * 0.5;
                    float ry = max(0.42 * eh, 0.3 * ew) * 0.5;
                    r.d = ellipseDist(local, float2(0.0, 0.0), rx, ry);
                    r.thickness = min(rx, ry);
                }
                break;
            }
            case 7u: { // sleepy: half-closed oval, never blinks
                float rx = ew * 0.5, ry = eh * 0.5;
                float ovalD = ellipseDist(sp, c, rx, ry);
                float lineD = sp.y - (c.y - 0.08 * eh);
                r.d = max(ovalD, lineD);
                r.thickness = min(rx, ry);
                break;
            }
            case 8u: { // sad: a drooping lid, clipped by a line through two points
                float2 cc = c + float2(0.0, -0.08 * eh);
                float h = eyeHeightBlink(0.95 * eh, ew, blink);
                float rx = 0.95 * ew * 0.5, ry = h * 0.5;
                float ovalD = ellipseDist(sp, cc, rx, ry);
                float2 p1 = c + float2(-side * 0.55 * ew, 0.6 * eh);
                float2 p2 = c + float2(side * 0.55 * ew, 0.1 * eh);
                float2 dir = p2 - p1;
                float2 n = normalize(float2(dir.y, -dir.x));
                if (n.y < 0.0) n = -n; // keep the same side of the line for both eyes
                r.d = max(ovalD, dot(sp - p1, n));
                r.thickness = min(rx, ry);
                break;
            }
            case 9u: { // determined: a frowning lid, the mirror of sad's line
                float h = eyeHeightBlink(eh, ew, blink);
                float rx = ew * 0.5, ry = h * 0.5;
                float ovalD = ellipseDist(sp, c, rx, ry);
                float2 p1 = c + float2(-side * 0.55 * ew, 0.1 * eh);
                float2 p2 = c + float2(side * 0.55 * ew, 0.6 * eh);
                float2 dir = p2 - p1;
                float2 n = normalize(float2(dir.y, -dir.x));
                if (n.y < 0.0) n = -n; // keep the same side of the line for both eyes
                r.d = max(ovalD, dot(sp - p1, n));
                r.thickness = min(rx, ry);
                break;
            }
            case 10u: { // ouch: a chevron, pointing away from the hit
                float s = 0.78 * ew;
                float d = -side;
                float2 a0 = c + float2(-d * 0.7 * s, 0.85 * s);
                float2 a1 = c + float2(d * 0.6 * s, 0.0);
                float2 a2 = c + float2(-d * 0.7 * s, -0.85 * s);
                float width = 0.4 * ew;
                r.d = min(sdSegment(sp, a0, a1), sdSegment(sp, a1, a2)) - width * 0.5;
                r.thickness = width * 0.5;
                break;
            }
            case 11u: { // dizzy: a spinning spiral
                float width = 0.3 * ew;
                r.d = sdSpiral(sp, c, ew, side, t) - width * 0.5;
                r.thickness = width * 0.5;
                break;
            }
            case 12u: { // putOut: the sad lid, with no tear
                float2 cc = c + float2(0.0, -0.08 * eh);
                float h = eyeHeightBlink(0.95 * eh, ew, blink);
                float rx = 0.95 * ew * 0.5, ry = h * 0.5;
                float ovalD = ellipseDist(sp, cc, rx, ry);
                float2 p1 = c + float2(-side * 0.55 * ew, 0.6 * eh);
                float2 p2 = c + float2(side * 0.55 * ew, 0.1 * eh);
                float2 dir = p2 - p1;
                float2 n = normalize(float2(dir.y, -dir.x));
                if (n.y < 0.0) n = -n; // keep the same side of the line for both eyes
                r.d = max(ovalD, dot(sp - p1, n));
                r.thickness = min(rx, ry);
                break;
            }
            default: { // content: the plain oval, blinks
                float h = eyeHeightBlink(eh, ew, blink);
                float rx = ew * 0.5, ry = h * 0.5;
                r.d = ellipseDist(sp, c, rx, ry);
                r.thickness = min(rx, ry);
                break;
            }
        }
        return r;
    }

    fragment float4 slimeFragment(
        VertexOut in [[stage_in]],
        constant SlimeUniforms& u [[buffer(0)]],
        constant float2* outline [[buffer(1)]]
    ) {
        float2 pix = in.position.xy;
        float2 pixels = max(u.viewportPixels, float2(1.0));
        float2 local = float2(
            pix.x / pixels.x * u.viewportSize.x,
            (pixels.y - pix.y) / pixels.y * u.viewportSize.y
        );
        float px = max(u.pixelSize, 1e-4);
        float R = max(u.radius, 1e-4);

        float4 color = float4(0.0);

        if (u.hasShadow != 0u) {
            float h = max(u.shadowHeight, 0.0);
            float fade = clamp(u.shadowFade, 0.0, 1.0);
            float ambA = clamp(0.3 * (1.0 - h / 280.0), 0.0, 0.3) * fade;
            float conA = clamp(0.62 * (1.0 - h / 45.0), 0.0, 0.62) * fade;
            float ambRx = u.shadowWidth * 0.66 * (1.0 + h / 300.0);
            float ambRy = R * 0.2 * (1.0 + h / 300.0);
            float conRx = u.shadowWidth * 0.5 * (1.0 - min(h, 60.0) / 200.0);
            float conRy = R * 0.075;
            float2 ambC = u.shadowCenter + float2(u.shadowWidth * 0.03, 0.0);
            float2 conC = u.shadowCenter + float2(0.0, -0.5);
            float shadowA = softEllipse(local, ambC, ambRx, ambRy, ambA, 0.45);
            color = over(color, float3(0.0), shadowA);
            float contactA = softEllipse(local, conC, conRx, conRy, conA, 0.7);
            color = over(color, float3(0.0), contactA);
        }

        if (u.outlineCount >= 3u) {
            float sd = sdPolygon(local, outline, u.outlineCount);
            float coverage = saturate(0.5 - sd / px);

            float gradR = max(max(u.bodyWidth * 0.55, u.bodyHeight * 0.70), 1e-4);
            float t = saturate(length(local - u.centroid) / gradR);
            color = over(color, bodyGradient(t), coverage);

            float rim = saturate(1.0 + sd / (0.1 * R)) * coverage;
            color = over(color, float3(140.0, 120.0, 255.0) / 255.0, rim * 0.32);

            float bandTop = u.bodyMinY + 0.35 * R;
            float dark = saturate((bandTop - local.y) / (0.35 * R)) * 0.45 * coverage;
            color = over(color, float3(0.0), dark);

            float2 n = u.sheenNormal;
            float nLen = length(n);
            n = nLen > 1e-5 ? n / nLen : float2(0.0, 1.0);
            float2 tangent = float2(-n.y, n.x);
            float2 sheenAt = u.sheen - n * (0.16 * R);
            float2 d = local - sheenAt;
            float along = dot(d, tangent);
            float across = dot(d, n);
            float wide = specAlpha(length(float2(along / (0.30 * R), across / (0.075 * R))), 0.5);
            float tight = specAlpha(length(float2(along / (0.13 * R), across / (0.035 * R))), 0.34);
            color = over(color, float3(1.0), wide * coverage);
            color = over(color, float3(1.0), tight * coverage);

            // Canvas shadowBlur is 0.6·R. Sigma is half of that. The source is the
            // small eye, not a half-plane, so the halo stays around the eyes.
            float sigma = max(0.6 * R * 0.5, px);
            float2 eyes[2] = { u.eyeL, u.eyeR };
            float sides[2] = { -1.0, 1.0 };
            for (int i = 0; i < 2; i++) {
                float2 c = eyes[i];
                float side = sides[i];
                // Swap squeezes every shape vertically about its own eye center.
                float2 sp = float2(local.x, c.y + (local.y - c.y) / max(1.0 - 0.92 * u.swap, 0.08));
                EyeShape shape = eyeShape(sp, c, side, u.eyeW, u.eyeH, u.faceTime, u.blink, u.faceKind);
                float mass = 1.0 - exp(-0.5 * pow(max(shape.thickness, 1e-4) / sigma, 2.0));
                float halo = exp(-0.5 * pow(max(shape.d, 0.0) / sigma, 2.0));
                color = over(color, shape.glow, 0.9 * min(mass * halo, 1.0) * coverage);
                float eye = saturate(0.5 - shape.d / px) * coverage;
                color = over(color, shape.fill, eye);
            }
        }

        return color;
    }
    """
}
