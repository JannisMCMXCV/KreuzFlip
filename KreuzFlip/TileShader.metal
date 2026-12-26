#include <metal_stdlib>
using namespace metal;

// ---- CORE BEGIN ----
// A tile is a real solid: a two-colored core, cast in clear glass all around.
// All measures in tile widths. x to the right, y down, z towards the viewer.
#define THICK   0.066   // half thickness
#define CORNER  0.22    // corner radius
#define FILLET  0.046   // rounding of the glass edge
#define INSET   0.056   // glass at the sides of the core
#define COVER   0.036   // glass above and below the core
#define LEAN    0.6     // view slightly from below

struct TileInfo {
    float size;     // tile width in points
    float angle;    // rotation in radians
    float axis;     // 0 = x, 1 = y, 2 = diagonal
    float color;    // color of the front, 1 = black
    float glow;     // flash after a half turn
    float theme;    // 0 light, 1 dark, 2 Deep Night
    float tiltX;    // device tilt, -1...1 (right/down = positive)
    float tiltY;    // (top edge away = positive)
};

static float sq(float x) { return x * x; }

static float roundRect(float x, float y, float hx, float hy, float r) {
    float qx = abs(x) - hx + r, qy = abs(y) - hy + r;
    float ox = max(qx, 0.0), oy = max(qy, 0.0);
    return min(max(qx, qy), 0.0) + sqrt(ox * ox + oy * oy) - r;
}

static float slab(float3 p, float half_, float thick, float corner, float fillet) {
    float a = roundRect(p.x, p.y, half_, half_, corner) + fillet;
    float b = abs(p.z) - thick + fillet;
    float oa = max(a, 0.0), ob = max(b, 0.0);
    return min(max(a, b), 0.0) + sqrt(oa * oa + ob * ob) - fillet;
}

static float glassBody(float3 p) { return slab(p, 0.5, THICK, CORNER, FILLET); }
static float coreBody(float3 p)  { return slab(p, 0.5 - INSET, THICK - COVER, CORNER - INSET, 0.008); }

static float3 glassNormal(float3 p) {
    float e = 0.0015;
    float3 a = float3(1.0, -1.0, -1.0), b = float3(-1.0, -1.0, 1.0);
    float3 c = float3(-1.0, 1.0, -1.0), d = float3(1.0, 1.0, 1.0);
    return normalize(a * glassBody(p + a * e) + b * glassBody(p + b * e)
                   + c * glassBody(p + c * e) + d * glassBody(p + d * e));
}

static float3 turnAxis(float axis) {
    if (axis < 0.5) return float3(1.0, 0.0, 0.0);
    if (axis < 1.5) return float3(0.0, 1.0, 0.0);
    return float3(0.70710678, 0.70710678, 0.0);
}

static float3 turn(float3 v, float3 k, float angle) {
    float c = cos(angle), s = sin(angle);
    return v * c + cross(k, v) * s + k * (dot(k, v) * (1.0 - c));
}


#define SWAY    0.01745     // how far a tile tilts with the device: 1 degree

/// Tile -> world: first the rotation from swiping, then the slight tilt.
static float3 world(float3 v, float3 k, TileInfo t) {
    v = turn(v, k, t.angle);
    v = turn(v, float3(0.0, 1.0, 0.0), t.tiltX * SWAY);
    return turn(v, float3(1.0, 0.0, 0.0), t.tiltY * SWAY);
}

static float3 local(float3 v, float3 k, TileInfo t) {
    v = turn(v, float3(1.0, 0.0, 0.0), -t.tiltY * SWAY);
    v = turn(v, float3(0.0, 1.0, 0.0), -t.tiltX * SWAY);
    return turn(v, k, -t.angle);
}

/// Color of one pixel (premultiplied). sx/sy: offset from the tile center in tile widths.
static float4 shadeTile(float sx, float sy, float px, TileInfo t) {
    float grow = 1.0 + 0.05 * t.glow;
    sx /= grow; sy /= grow; px /= grow;

    float3 k = turnAxis(t.axis);
    float D = 420.0 / t.size;                       // eye distance
    float z0 = 0.85;
    float3 ro = float3(sx * (1.0 - z0 / D), sy * (1.0 - z0 / D) + LEAN * z0, z0);
    float3 rd = normalize(float3(sx / D, sy / D - LEAN, -1.0));
    float3 o = local(ro, k, t);
    float3 d = local(rd, k, t);

    // Drop shadow on the surface, gets narrower while rotating.
    float squeeze = max(abs(cos(t.angle)), 0.14);
    float hx = 0.47, hy = 0.47;
    if (t.axis < 0.5) hy *= squeeze; else if (t.axis < 1.5) hx *= squeeze;
    else { hx *= 0.55 + 0.45 * squeeze; hy *= 0.55 + 0.45 * squeeze; }
    float sd = roundRect(sx - 0.015 * t.tiltX, sy - 0.085 - 0.015 * t.tiltY, hx, hy, min(CORNER, min(hx, hy)));
    float shadow = (1.0 - smoothstep(-0.05, 0.11, sd)) * (t.theme < 0.5 ? 0.26 : 0.6) * (0.45 + 0.55 * squeeze);
    float3 shadowTint = t.theme < 0.5 ? float3(0.33, 0.27, 0.18) : float3(0.0, 0.0, 0.0);
    float4 under = float4(shadowTint.x * shadow, shadowTint.y * shadow, shadowTint.z * shadow, shadow);

    float b = dot(o, d);
    float disc = b * b - dot(o, o) + 0.64;
    if (disc <= 0.0) return under;
    float s = max(-b - sqrt(disc), 0.0), far_ = -b + sqrt(disc);

    float nearest = 10.0, nearestAt = s;
    bool hit = false;
    for (int i = 0; i < 90; i++) {
        float dist = glassBody(o + d * s);
        if (dist < nearest) { nearest = dist; nearestAt = s; }
        if (dist < 0.0006) { hit = true; break; }
        s += dist;
        if (s > far_) break;
    }
    float cover = hit ? 1.0 : clamp(1.0 - nearest / px, 0.0, 1.0);
    if (cover <= 0.0) return under;
    if (!hit) s = nearestAt;

    float3 p = o + d * s;
    float3 n = glassNormal(p);
    float3 nw = world(n, k, t);
    float facing = clamp(-dot(d, n), 0.0, 1.0);

    // Refraction: the ray bends into the glass and hits the core or passes through.
    float3 r = refract(d, n, 0.69);
    float3 q = p - n * 0.002;
    float closest = 10.0;
    float3 closestAt = q;
    bool core = false;
    for (int i = 0; i < 48; i++) {
        float inner = coreBody(q);
        if (inner < closest) { closest = inner; closestAt = q; }
        if (inner < 0.0006) { core = true; break; }
        float outer = glassBody(q);
        if (outer > 0.0008) break;
        q = q + r * max(min(inner, max(-outer, 0.006)), 0.0015);
    }
    float coreCover = core ? 1.0 : clamp(1.0 - closest / px, 0.0, 1.0);
    if (!core) q = closestAt;

    // The core: one color in front, the other at the back.
    float black = q.z > 0.0 ? t.color : 1.0 - t.color;
    float3 away = world(float3(0.0, 0.0, q.z > 0.0 ? 1.0 : -1.0), k, t);
    float3 edgeN = world(normalize(float3(q.x, q.y, 0.0) + float3(0.0001, 0.0, 0.0)), k, t);
    float onSide = 1.0 - smoothstep(0.012, 0.03, THICK - COVER - abs(q.z));
    onSide = smoothstep(-0.012, 0.0, roundRect(q.x, q.y, 0.5 - INSET, 0.5 - INSET, CORNER - INSET));
    float3 cn = normalize(mix(away, edgeN, onSide));
    float lit = clamp(dot(cn, normalize(float3(-0.35, -0.55, 0.76))), 0.0, 1.0);
    float down = clamp(q.y + 0.5, 0.0, 1.0);
    float3 ink = black > 0.5
        ? float3(0.018, 0.019, 0.023) + float3(1.0, 1.0, 1.05) * (0.035 * lit * (1.0 - 0.6 * down))
        : float3(0.985, 0.985, 0.978) * (0.88 + 0.12 * lit - 0.04 * down);

    // Where there is no core, you see through the glass to the surface.
    float bend = 1.0 - facing;
    float clearA = 0.10 + 0.55 * bend * bend;
    float3 clearC = t.theme < 0.5 ? float3(0.42, 0.45, 0.48) : float3(0.62, 0.66, 0.74);
    // Clear glass lies in front of and behind the core: visible as a transparent band at the sides.
    float side = smoothstep(0.25, 0.65, sqrt(n.x * n.x + n.y * n.y));
    float band_ = smoothstep(THICK - COVER - 0.003, THICK - COVER + 0.003, abs(p.z)) * side;
    coreCover *= 1.0 - 0.82 * band_;
    float inside = 0.0;
    if (coreCover < 1.0) {
        float3 w = q;
        if (!core) {
            w = p - n * 0.002;
            for (int i = 0; i < 40; i++) {
                float outer = glassBody(w);
                if (outer > -0.0004) break;
                w = w + r * max(-outer, 0.002);
            }
        }
        float3 n2 = glassNormal(w);
        float graze = 1.0 - abs(dot(r, n2));
        float3 n2w = world(n2, k, t);
        clearA = clamp(clearA + 0.34 * graze * graze, 0.0, 0.85);
        inside = sq(graze) * graze * clamp(0.25 + dot(n2w, normalize(float3(0.5, 0.75, 0.3))), 0.0, 1.0);
    }
    float3 rgb = ink * coreCover + clearC * (clearA * (1.0 - coreCover));
    float a = coreCover + clearA * (1.0 - coreCover);

    rgb = rgb + (float3(1.0, 1.0, 1.0) * a - rgb) * (0.75 * inside * (1.0 - coreCover));

    // Reflection on the surface, imagined slightly curved.
    float3 nd = normalize(nw + float3(sx * 0.34 + t.tiltX * 0.13, sy * 0.34 + t.tiltY * 0.13, 0.0));
    float3 m = reflect(rd, nd);
    float box = smoothstep(0.55, 0.97, dot(m, normalize(float3(-0.55, -0.72, 0.42))));
    float stripe = smoothstep(-0.02, 0.02, -(m.x + m.y * 0.22) - 0.10) * (1.0 - smoothstep(0.0, 0.55, -(m.x + m.y * 0.22) - 0.10));
    float fresnel = 0.04 + 0.96 * pow(1.0 - facing, 5.0);
    float shine = box * 0.20 + stripe * 0.06 + fresnel * 0.20;

    // Bright edges top left and bottom right, like Apple's glass.
    float len = sqrt(nw.x * nw.x + nw.y * nw.y);
    float rim = smoothstep(0.12, 0.75, sqrt(n.x * n.x + n.y * n.y) + 0.0) * (1.0 - smoothstep(0.80, 1.0, abs(n.z)));
    float ux = nw.x / max(len, 0.001), uy = nw.y / max(len, 0.001);
    float3 lamp = normalize(float3(-0.6 + 0.9 * t.tiltX, -0.8 + 0.9 * t.tiltY, 0.0));
    float first = pow(max(lamp.x * ux + lamp.y * uy, 0.0), 3.0);
    float second = pow(max(-lamp.x * ux - lamp.y * uy, 0.0), 5.0);
    float band = exp(-sq((abs(n.z) - 0.62) / 0.2));
    shine += band * min(len * 1.6, 1.0) * (0.12 + 1.15 * first + 0.75 * second) + rim * 0.03;
    // fine light seam where the top face turns into the rounding
    float seam = exp(-sq((roundRect(p.x, p.y, 0.5, 0.5, CORNER) + FILLET * 1.1) / 0.006)) * step(0.5, abs(n.z));
    shine += seam * (0.14 + 0.55 * first + 0.3 * second);

    // Light edge where the core ends inside the glass, and at the outer rim of the glass layer
    float border = exp(-sq((abs(p.z) - (THICK - COVER)) / 0.0035)) * side;
    float lip = exp(-sq((abs(p.z) - (THICK - 0.011)) / 0.0045)) * side;
    shine += border * 0.30 + lip * 0.45;

    shine = clamp(shine + 0.25 * t.glow, 0.0, 1.0);
    rgb = rgb * (1.0 - shine) + float3(1.0, 1.0, 1.0) * shine;
    a = a + shine * (1.0 - a);

    float4 top = float4(rgb.x * cover, rgb.y * cover, rgb.z * cover, a * cover);
    return top + under * (1.0 - top.w);
}
// ---- CORE END ----

struct Instance {
    float4 a;   // center x, center y, size (points), angle
    float4 b;   // axis, color, flash, theme
    float4 c;   // tilt x, tilt y
};

struct Screen {
    float4 v;   // width, height (points), pixels per point
};

struct Pixel {
    float4 position [[position]];
    float2 local;
    float px;
    float4 a [[flat]];
    float4 b [[flat]];
    float4 c [[flat]];
};

vertex Pixel tileVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                        const device Instance *tiles [[buffer(0)]],
                        constant Screen &screen [[buffer(1)]]) {
    Instance t = tiles[iid];
    // margin around the tile for rotation and shadow
    float2 corner = float2((vid & 1) ? 0.86 : -0.86, (vid & 2) ? 0.86 : -0.86);
    float2 point = t.a.xy + corner * t.a.z;
    Pixel out;
    out.position = float4(point.x / screen.v.x * 2.0 - 1.0, 1.0 - point.y / screen.v.y * 2.0, 0.0, 1.0);
    out.local = corner;
    out.px = 1.2 / (t.a.z * screen.v.z);
    out.a = t.a;
    out.b = t.b;
    out.c = t.c;
    return out;
}

fragment float4 tileFragment(Pixel in [[stage_in]]) {
    TileInfo t;
    t.size = in.a.z;
    t.angle = in.a.w;
    t.axis = in.b.x;
    t.color = in.b.y;
    t.glow = in.b.z;
    t.theme = in.b.w;
    t.tiltX = in.c.x;
    t.tiltY = in.c.y;
    return shadeTile(in.local.x, in.local.y, in.px, t);
}
