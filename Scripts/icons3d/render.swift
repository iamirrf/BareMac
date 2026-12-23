// Path-traces BareMac's section objects on the GPU and writes images with real transparency.
//
//   swiftc -O Scripts/icons3d/render.swift -o /tmp/icons3d
//   /tmp/icons3d OUT_DIR [--size 1024] [--samples 1500] [--only speed,apps] [--yaws 0] [--format png|heic]
//
// The frames the app ships (about half an hour on an M4):
//   /tmp/icons3d Resources/Objects --size 800 --samples 2000 --yaws=-10,-7.5,-5,-2.5,0,2.5,5,7.5,10 --format heic --only checkup,cleanup,protection,speed,apps,files,history
// The objects on the result tiles are one picture each: --size 560 --only tile-developer,tile-box,…
// The app icon's ring and sparkle: --size 1024 --only icon-ring,icon-sparkle, then Scripts/make-icon.py.
//
// Nothing is painted on. The shapes are exact distance fields, light is followed for up to
// 14 bounces, glass refracts and absorbs, and every highlight is a softbox in the studio.
import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd
import UniformTypeIdentifiers

let shader = """
#include <metal_stdlib>
using namespace metal;

struct Params { float4x4 toObject; float4x4 toWorld; uint size; uint pass; uint perPass; int object; float scale; float pad0, pad1, pad2; };

// ---------------------------------------------------------------- shapes

static float rmax(float a, float b, float r) {            // intersection with a true round edge
    float2 u = max(float2(a, b) + r, 0.0);
    return min(max(a, b), -r) + length(u);
}
static float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}
static float box2(float2 p, float2 b, float r) { float2 q = abs(p) - b + r; return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r; }
static float capsule(float3 p, float3 a, float3 b, float r) {
    float3 pa = p - a, ba = b - a;
    return length(pa - ba * saturate(dot(pa, ba) / dot(ba, ba))) - r;
}
static float taper(float3 p, float3 a, float3 b, float ra, float rb) {
    float3 pa = p - a, ba = b - a;
    float h = saturate(dot(pa, ba) / dot(ba, ba));
    return (length(pa - ba * h) - mix(ra, rb, h)) * 0.95;
}
static float plate(float2 q, float radius, float y, float half_, float edge) { return rmax(q.x - radius, abs(q.y - y) - half_, edge); }
static float2 turn(float2 p, float degrees) { float a = degrees * M_PI_F / 180.0, c = cos(a), s = sin(a); return float2(c * p.x - s * p.y, s * p.x + c * p.y); }

struct Field { float glass, ivory, bronze, sand; };
static Field none() { return { 1e3, 1e3, 1e3, 1e3 }; }

static Field lifebuoy(float3 p) {
    Field f = none();
    float rho = length(p.xy), angle = atan2(p.y, p.x);
    f.glass = length(float2(rho - 1.02, p.z)) - 0.36;
    float a = angle - M_PI_F / 4; a -= M_PI_F / 2 * round(a / (M_PI_F / 2));
    float2 q = float2(rho * cos(a), abs(rho * sin(a)));
    float edge = dot(q, float2(-sin(0.25), cos(0.25)));
    f.ivory = rmax(length(float2(rho - 1.02, p.z)) - 0.392, edge, 0.035);
    float b = angle - M_PI_F / 2 * round(angle / (M_PI_F / 2));
    float t = saturate(b / (M_PI_F / 2) + 0.5);
    float line = 1.43 + 0.115 * sin(M_PI_F * t);
    f.bronze = (length(float2(rho - line, p.z)) - 0.040) * 0.85;
    f.bronze = min(f.bronze, length(float3(q.x - 1.425, rho * sin(a), p.z)) - 0.085);
    return f;
}

static float crumple(float3 p, float r, float seed) {
    if (length(p) > r + 0.25) return length(p) - r - 0.06;
    float3 s = p * 7.0 + seed;
    float folds = abs(sin(s.x + 1.7 * sin(s.y * 0.8 + seed))) + abs(sin(s.y * 1.1 + 1.5 * sin(s.z * 0.9))) + abs(sin(s.z + 1.6 * sin(s.x * 0.7 + 2.0)));
    return (length(p) - r + 0.045 * (folds - 1.6)) * 0.55;
}

static Field bin(float3 p) {
    Field f = none();
    float3 b = p + float3(0, 0.16, 0);
    float2 q = float2(length(b.xz), b.y);
    float side = (q.x - 0.80 - 0.135 * (q.y + 0.28)) * 0.991;
    float solid = rmax(side, -(q.y + 1.16), 0.20);
    f.glass = rmax(abs(solid + 0.045) - 0.045, q.y - 0.66, 0.03);
    f.bronze = length(float2(q.x - 0.885, q.y - 0.665)) - 0.066;
    f.ivory = crumple(b - float3(-0.27, -0.72, 0.12), 0.31, 0.3);
    f.ivory = min(f.ivory, crumple(b - float3(0.32, -0.68, -0.04), 0.30, 2.1));
    f.ivory = min(f.ivory, crumple(b - float3(0.03, -0.18, 0.10), 0.33, 4.4));
    f.ivory = min(f.ivory, crumple(b - float3(-0.36, -0.10, -0.28), 0.25, 5.9));
    float3 l = b - float3(0.13, 1.02, 0);
    l.xy = turn(l.xy, 14);
    float2 m = float2(length(l.xz), l.y);
    float dome = length(m - float2(0, -3.45)) - 3.64;
    f.ivory = min(f.ivory, rmax(max(m.x - 1.03, dome), -(m.y + 0.13), 0.05));
    float2 h = float2(length(float2(l.x, l.y - 0.15)) - 0.20, l.z);
    f.bronze = min(f.bronze, max(length(h) - 0.050, -(l.y - 0.10)));
    return f;
}

static float shield2(float2 p) {
    const float w = 1.0, R = 2.05, y0 = 0.22;
    float2 q = float2(p.x, min(p.y - y0, 0.0));
    float right = length(q - float2(w - R, 0)) - R, left = length(q - float2(R - w, 0)) - R;
    float top = length(p - float2(0, -2.6)) - 3.60;
    return rmax(rmax(left, right, 0.16), top, 0.20);
}

static Field shield(float3 p) {
    Field f = none();
    p.y -= 0.10;
    float d = shield2(p.xy);
    f.glass = rmax(d, abs(p.z) - 0.25, 0.21);
    f.bronze = length(float2(d + 0.235, p.z - 0.25)) - 0.034;
    float3 q = p - float3(0.02, -0.04, 0.325);
    f.ivory = min(capsule(q, float3(-0.34, -0.02, 0), float3(-0.09, -0.28, 0), 0.105), capsule(q, float3(-0.09, -0.28, 0), float3(0.37, 0.29, 0), 0.105));
    return f;
}

static Field gauge(float3 p) {
    Field f = none();
    float rho = length(p.xy);
    f.glass = rmax(rho - 1.14, abs(p.z) - 0.26, 0.22);
    f.bronze = length(float2(rho - 0.90, p.z - 0.26)) - 0.036;
    float step_ = 31.25 * M_PI_F / 180;
    float a = atan2(p.x, p.y);
    float k = clamp(round(a / step_), -4.0, 4.0);
    float b = -k * step_;
    float2 q = float2(cos(b) * p.x + sin(b) * p.y, -sin(b) * p.x + cos(b) * p.y);
    bool major = fmod(abs(k), 2.0) < 0.5;
    f.ivory = capsule(float3(q, p.z), float3(0, major ? 0.62 : 0.68, 0.275), float3(0, 0.75, 0.275), major ? 0.036 : 0.026);
    float2 n = float2(cos(0.80), sin(0.80));
    f.ivory = min(f.ivory, taper(p, float3(0, 0, 0.37), float3(0.58 * n, 0.37), 0.072, 0.026));
    f.bronze = min(f.bronze, rmax(rho - 0.165, abs(p.z - 0.36) - 0.115, 0.055));
    return f;
}

static Field apps(float3 p) {
    Field f = none();
    float3 q = p;
    if (p.x > 0 && p.y > 0) q = p;
    float d = 1e3;
    for (int i = 0; i < 3; ++i) {
        float2 c = i == 0 ? float2(-0.56, 0.56) : i == 1 ? float2(-0.56, -0.56) : float2(0.56, -0.56);
        d = min(d, rmax(box2(q.xy - c, float2(0.49), 0.24), abs(q.z) - 0.23, 0.15));
    }
    f.glass = d;
    float3 r = p - float3(0.60, 0.60, 0.34);
    f.ivory = rmax(box2(r.xy, float2(0.49), 0.24), abs(r.z) - 0.23, 0.15);
    f.bronze = rmax(length(r.xy) - 0.175, abs(r.z - 0.22) - 0.075, 0.05);
    return f;
}

static Field folder(float3 p) {
    Field f = none();
    float3 b = p - float3(0, 0, -0.30);
    float back = smin(box2(b.xy - float2(0, -0.03), float2(1.20, 0.86), 0.20), box2(b.xy - float2(-0.74, 0.70), float2(0.46, 0.36), 0.15), 0.16);
    f.bronze = rmax(back, abs(b.z) - 0.085, 0.07);
    float3 s = p - float3(-0.06, 0.26, -0.115); s.xy = turn(s.xy, -3.0);
    f.ivory = rmax(box2(s.xy, float2(0.96, 0.80), 0.10), abs(s.z) - 0.028, 0.022);
    s = p - float3(0.05, 0.12, 0.035); s.xy = turn(s.xy, 2.2);
    f.ivory = min(f.ivory, rmax(box2(s.xy, float2(0.98, 0.80), 0.10), abs(s.z) - 0.028, 0.022));
    float3 g = p - float3(0, -0.89, 0.22);
    g.yz = turn(g.yz, -11);
    g.y -= 0.72;
    f.glass = rmax(box2(g.xy, float2(1.23, 0.72), 0.24), abs(g.z) - 0.125, 0.11);
    f.bronze = min(f.bronze, capsule(g, float3(-0.88, -0.42, 0.135), float3(-0.46, -0.42, 0.135), 0.046));
    return f;
}

static Field hourglass(float3 p) {
    Field f = none();
    float2 q = float2(length(p.xz), p.y);
    float2 m = float2(q.x, abs(q.y));
    float bulb = length((m - float2(0, 0.52)) * float2(1, 0.96)) - 0.54;
    float neck = rmax(q.x - 0.075, abs(q.y) - 0.5, 0.02);
    float wall = smin(bulb, neck, 0.26);
    float shell = abs(wall + 0.024) - 0.024;
    f.glass = max(shell, m.y - 0.985) * 0.9;
    float inside = wall + 0.058;
    f.sand = rmax(inside, (q.y + 0.42 + 0.48 * q.x) * 0.90, 0.02);
    f.sand = max(f.sand, q.y - 0.0);
    f.sand = min(f.sand, rmax(max(inside, -(q.y - 0.02)), (q.y - 0.40 - 0.20 * q.x) * 0.97, 0.02));
    f.sand = min(f.sand, rmax(q.x - 0.012, abs(q.y + 0.22) - 0.26, 0.004));
    f.ivory = plate(m, 0.90, 1.10, 0.12, 0.095);
    f.bronze = plate(m, 0.50, 0.965, 0.045, 0.03);
    float a = atan2(p.z, p.x) - 0.45, third = 2 * M_PI_F / 3;
    a -= third * round(a / third);
    float2 c = float2(q.x * cos(a), q.x * sin(a));
    f.bronze = min(f.bronze, max(length(c - float2(0.76, 0)) - 0.046, m.y - 1.05));
    return f;
}

// ---------------------------------------------------------------- tiles
// One family: a thick glass shape, a gold line set into it, an ivory sign standing on it.

static Field slab(float outline, float z, float inset) {
    Field f = none();
    f.glass = rmax(outline, abs(z) - 0.25, 0.20);
    f.bronze = length(float2(outline + inset, z - 0.25)) - 0.032;
    return f;
}
static float sign(float outline, float z) { return rmax(outline, abs(z - 0.32) - 0.085, 0.07); }
static float line(float3 p, float2 a, float2 b, float r) { return capsule(p - float3(0, 0, 0.33), float3(a, 0), float3(b, 0), r); }
/// Part of a ring, centred on `middle` degrees and reaching `half_` degrees to each side.
static float arc(float3 p, float middle, float half_, float radius, float r) {
    p.xy = turn(p.xy, 90 - middle);
    p.x = abs(p.x);
    float2 sc = float2(sin(half_ * M_PI_F / 180), cos(half_ * M_PI_F / 180));
    float k = sc.y * p.x > sc.x * p.y ? dot(p.xy, sc) : length(p.xy);
    return sqrt(max(dot(p, p) + radius * radius - 2 * radius * k, 0.0)) - r;
}

static Field developer(float3 p) {
    Field f = slab(box2(p.xy, float2(1.02), 0.40), p.z, 0.20);
    f.ivory = min(line(p, float2(-0.30, 0.27), float2(-0.56, 0), 0.080), line(p, float2(-0.56, 0), float2(-0.30, -0.27), 0.080));
    f.ivory = min(f.ivory, min(line(p, float2(0.30, 0.27), float2(0.56, 0), 0.080), line(p, float2(0.56, 0), float2(0.30, -0.27), 0.080)));
    f.ivory = min(f.ivory, line(p, float2(0.11, 0.37), float2(-0.11, -0.37), 0.080));
    return f;
}

static Field leftovers(float3 p) {
    float2 q = p.xy + float2(0.13, 0.13);
    float d = box2(q, float2(0.80), 0.16);
    d = smin(d, length(q - float2(0.98, 0)) - 0.29, 0.10);
    d = smin(d, length(q - float2(0, 0.98)) - 0.29, 0.10);
    d = rmax(d, -(length(q - float2(-0.70, 0)) - 0.27), 0.08);
    d = rmax(d, -(length(q - float2(0, -0.70)) - 0.27), 0.08);
    Field f = none();
    f.glass = rmax(d, abs(p.z) - 0.25, 0.13);
    f.bronze = length(float2(d + 0.135, p.z - 0.25)) - 0.028;
    f.ivory = rmax(length(q - float2(0.06, 0.06)) - 0.20, abs(p.z - 0.29) - 0.085, 0.07);
    return f;
}

static Field trash(float3 p) {
    Field f = slab(length(p.xy) - 1.12, p.z, 0.22);
    float3 q = p - float3(0, 0.02, 0);
    f.ivory = line(q, float2(-0.45, 0.32), float2(0.45, 0.32), 0.068);
    f.ivory = min(f.ivory, line(q, float2(-0.13, 0.47), float2(0.13, 0.47), 0.060));
    f.ivory = min(f.ivory, min(line(q, float2(-0.34, 0.13), float2(-0.27, -0.50), 0.066), line(q, float2(0.34, 0.13), float2(0.27, -0.50), 0.066)));
    f.ivory = min(f.ivory, line(q, float2(-0.27, -0.50), float2(0.27, -0.50), 0.066));
    f.ivory = min(f.ivory, min(line(q, float2(-0.10, 0.08), float2(-0.085, -0.28), 0.045), line(q, float2(0.10, 0.08), float2(0.085, -0.28), 0.045)));
    return f;
}

static Field gear(float3 p) {
    Field f = none();
    float rho = length(p.xy), step_ = M_PI_F / 4, a = atan2(p.y, p.x);
    a -= step_ * round(a / step_);
    float2 q = float2(rho * cos(a), rho * sin(a));
    float d = smin(rho - 0.90, box2(q - float2(0.98, 0), float2(0.20, 0.17), 0.07), 0.12);
    f.glass = rmax(d, abs(p.z) - 0.25, 0.14);
    f.bronze = length(float2(rho - 0.68, p.z - 0.25)) - 0.034;
    f.ivory = rmax(abs(rho - 0.30) - 0.115, abs(p.z - 0.31) - 0.085, 0.07);
    return f;
}

static Field startup(float3 p) {
    Field f = slab(length(p.xy) - 1.12, p.z, 0.22);
    float3 q = p - float3(0, -0.05, 0.33);
    f.ivory = min(arc(q, -90, 140, 0.45, 0.082), capsule(q, float3(0, 0.12, 0), float3(0, 0.60, 0), 0.082));
    return f;
}

static Field chip(float3 p) {
    Field f = slab(box2(p.xy, float2(0.84), 0.24), p.z, 0.18);
    float2 q = abs(p.xy);
    q = q.x > q.y ? q : q.yx;
    float row = abs(q.y - 0.30) < 0.15 ? 0.30 : q.y < 0.15 ? 0.0 : 0.58;
    f.bronze = min(f.bronze, capsule(float3(q, p.z), float3(0.80, row, 0), float3(1.14, row, 0), 0.058));
    f.ivory = sign(box2(p.xy, float2(0.34), 0.10), p.z);
    return f;
}

static Field network(float3 p) {
    Field f = slab(length(p.xy) - 1.12, p.z, 0.22);
    float3 q = p - float3(0, -0.40, 0.33);
    f.ivory = min(arc(q, 90, 43, 0.86, 0.078), min(arc(q, 90, 43, 0.58, 0.078), arc(q, 90, 43, 0.30, 0.078)));
    f.bronze = min(f.bronze, length(q + float3(0, 0, 0.02)) - 0.115);
    return f;
}

static Field battery(float3 p) {
    Field f = slab(box2(p.xy + float2(0.10, 0), float2(1.12, 0.66), 0.30), p.z, 0.17);
    f.bronze = min(f.bronze, rmax(box2(p.xy - float2(1.12, 0), float2(0.13, 0.25), 0.09), abs(p.z) - 0.17, 0.08));
    f.ivory = 1e3;
    for (int i = 0; i < 3; ++i) f.ivory = min(f.ivory, sign(box2(p.xy - float2(-0.70 + 0.42 * i, 0), float2(0.135, 0.32), 0.07), p.z));
    return f;
}

static Field wrench(float3 p) {
    const float round_ = 0.22, side = 1.02 - round_;
    float2 h = abs(p.xy);
    h -= 2 * min(dot(float2(-0.8660254, 0.5), h), 0.0) * float2(-0.8660254, 0.5);
    h -= float2(clamp(h.x, -0.57735 * side, 0.57735 * side), side);
    float d = length(h) * (h.y < 0 ? -1.0 : 1.0) - round_;
    Field f = none();
    f.glass = rmax(d, abs(p.z) - 0.25, 0.20);
    f.bronze = length(float2(d + 0.21, p.z - 0.25)) - 0.032;
    float2 q = turn(p.xy, -45);                           // the shaft now runs along x
    float shaft = box2(q - float2(-0.14, 0), float2(0.50, 0.115), 0.11);
    float head = length(q - float2(0.40, 0)) - 0.30;
    float jaw = box2(q - float2(0.66, 0), float2(0.30, 0.125), 0.05);
    f.ivory = sign(rmax(smin(shaft, head, 0.10), -jaw, 0.04), p.z);
    return f;
}

static Field document(float3 p) {
    float d = box2(p.xy, float2(0.84, 1.08), 0.22);
    d = rmax(d, dot(p.xy - float2(0.53, 0.77), float2(0.70711)), 0.16);
    Field f = slab(d, p.z, 0.18);
    f.ivory = min(line(p, float2(-0.42, 0.22), float2(0.42, 0.22), 0.075), min(line(p, float2(-0.42, -0.10), float2(0.42, -0.10), 0.075), line(p, float2(-0.42, -0.42), float2(0.10, -0.42), 0.075)));
    return f;
}

static Field copies(float3 p) {
    float3 b = p - float3(0.32, 0.32, -0.34), g = p - float3(-0.20, -0.20, 0.16);
    Field f = slab(box2(g.xy, float2(0.82), 0.28), g.z, 0.18);
    f.ivory = rmax(box2(b.xy, float2(0.82), 0.28), abs(b.z) - 0.17, 0.13);
    f.ivory = min(f.ivory, min(line(g, float2(-0.32, 0.16), float2(0.32, 0.16), 0.085), line(g, float2(-0.32, -0.16), float2(0.32, -0.16), 0.085)));
    return f;
}

static float hill(float2 p, float2 peak, float base) { float2 q = float2(abs(p.x - peak.x), p.y - peak.y); return rmax(dot(q, float2(0.70711)), base - p.y, 0.05); }

static Field photos(float3 p) {
    Field f = slab(box2(p.xy, float2(1.16, 0.90), 0.28), p.z, 0.18);
    f.ivory = sign(min(hill(p.xy, float2(-0.28, 0.16), -0.44), hill(p.xy, float2(0.34, -0.06), -0.44)), p.z);
    f.bronze = min(f.bronze, rmax(length(p.xy - float2(0.50, 0.38)) - 0.145, abs(p.z - 0.31) - 0.075, 0.065));
    return f;
}

static float puff(float2 p) {
    float d = box2(p - float2(0, -0.36), float2(0.98, 0.36), 0.36);
    d = smin(d, length(p - float2(-0.16, 0.04)) - 0.57, 0.16);
    return smin(d, length(p - float2(0.50, -0.12)) - 0.45, 0.20);
}
static Field cloud(float3 p) {
    Field f = slab(puff((p.xy - float2(-0.10, -0.06)) / 1.12) * 1.12, p.z - 0.14, 0.15);
    f.ivory = rmax(puff((p.xy - float2(0.42, 0.40)) / 0.82) * 0.82, abs(p.z + 0.36) - 0.16, 0.15);
    return f;
}

static Field blocks(float3 p) {
    Field f = none();
    f.glass = rmax(box2(p.xy - float2(-0.47, 0.22), float2(0.58, 0.85), 0.16), abs(p.z) - 0.27, 0.13);
    f.glass = min(f.glass, rmax(box2(p.xy - float2(0.80, -0.44), float2(0.25, 0.60), 0.14), abs(p.z + 0.02) - 0.22, 0.12));
    f.ivory = rmax(box2(p.xy - float2(0.60, 0.65), float2(0.45, 0.42), 0.14), abs(p.z - 0.06) - 0.27, 0.12);
    f.bronze = rmax(box2(p.xy - float2(0.32, -0.28), float2(0.16, 0.44), 0.11), abs(p.z - 0.02) - 0.22, 0.09);
    f.ivory = min(f.ivory, rmax(box2(p.xy - float2(-0.27, -0.88), float2(0.78, 0.17), 0.12), abs(p.z) - 0.21, 0.10));
    return f;
}

static Field drive(float3 p) {
    Field f = slab(box2(p.xy, float2(0.88, 1.10), 0.28), p.z, 0.16);
    float3 q = p - float3(0, 0.22, 0);
    float rho = length(q.xy);
    f.ivory = rmax(abs(rho - 0.37) - 0.19, abs(p.z - 0.29) - 0.065, 0.05);
    f.bronze = min(f.bronze, rmax(rho - 0.13, abs(p.z - 0.31) - 0.085, 0.05));
    f.bronze = min(f.bronze, taper(p, float3(0.44, -0.66, 0.42), float3(0.20, 0.00, 0.42), 0.085, 0.034));
    return f;
}

static Field moon(float3 p) {
    Field f = slab(length(p.xy) - 1.12, p.z, 0.22);
    float d = rmax(length(p.xy - float2(-0.04, -0.02)) - 0.56, -(length(p.xy - float2(0.24, 0.20)) - 0.47), 0.05);
    f.ivory = sign(d, p.z);
    f.bronze = min(f.bronze, length(p - float3(0.34, 0.30, 0.30)) - 0.085);
    return f;
}

static Field bag(float3 p) {
    float y = p.y + 0.22, lean = 0.06 * (y + 0.8);
    Field f = slab(box2(float2(abs(p.x) + lean - 0.04, y), float2(0.96, 0.84), 0.24) * 0.98, p.z, 0.18);
    f.bronze = min(f.bronze, arc(p - float3(0, 0.60, 0), 90, 92, 0.42, 0.058));
    f.ivory = arc(p - float3(0, -0.06, 0.33), -90, 72, 0.40, 0.080);
    return f;
}

static Field installer(float3 p) {
    Field f = slab(box2(p.xy, float2(1.02), 0.34), p.z, 0.19);
    f.ivory = min(line(p, float2(0, 0.56), float2(0, -0.16), 0.090), min(line(p, float2(-0.30, 0.12), float2(0, -0.18), 0.090), line(p, float2(0.30, 0.12), float2(0, -0.18), 0.090)));
    f.ivory = min(f.ivory, line(p, float2(-0.46, -0.54), float2(0.46, -0.54), 0.080));
    return f;
}

/// The app icon's ring and sparkle, seen straight on. 1 unit is 262.7 of the icon's 1024 points.
static float ring(float3 p) { return arc(p - float3(-0.038, -0.046, 0), 221.5, 139.5, 0.860, 0.122); }
static float sparkle(float3 p) {
    float2 q = abs(p.xy - float2(0.606, 0.524));
    const float R = 0.372;
    float star = max(1.310 * R - length(q - 1.28 * R), (q.x + q.y - R) * 0.70711);
    return rmax(star, abs(p.z) - 0.105, 0.105) * 0.9;
}

static Field map(float3 p, int id) {
    switch (id) {
        case 7: return developer(p);
        case 8: return leftovers(p);
        case 9: return trash(p);
        case 10: return gear(p);
        case 11: return startup(p);
        case 12: return chip(p);
        case 13: return network(p);
        case 14: return battery(p);
        case 15: return wrench(p);
        case 16: return document(p);
        case 17: return copies(p);
        case 18: return photos(p);
        case 19: return cloud(p);
        case 20: return blocks(p);
        case 21: return drive(p);
        case 22: return moon(p);
        case 23: return bag(p);
        case 24: { Field f = none(); f.bronze = ring(p); return f; }
        case 25: { Field f = none(); f.bronze = sparkle(p); return f; }
        case 26: return installer(p);
        case 0: return lifebuoy(p);
        case 1: return bin(p);
        case 2: return shield(p);
        case 3: return gauge(p);
        case 4: return apps(p);
        case 5: return folder(p);
        default: return hourglass(p);
    }
}

// ---------------------------------------------------------------- studio

static float softbox(float3 d, float3 toward, float2 size, float feather) {
    float3 c = normalize(toward), u = normalize(cross(abs(c.y) > 0.95 ? float3(0, 0, 1) : float3(0, 1, 0), c)), v = cross(c, u);
    float facing = dot(d, c);
    if (facing <= 0.02) return 0;
    float2 q = abs(float2(dot(d, u), dot(d, v)) / facing);
    float2 w = 1.0 - smoothstep(size * (1 - feather), size, q);
    return w.x * w.y;
}

static float3 studio(float3 d) {
    float t = d.y * 0.5 + 0.5;
    float3 c = mix(float3(0.040, 0.033, 0.027), float3(0.205, 0.172, 0.142), smoothstep(0.05, 0.55, t));
    c = mix(c, float3(0.60, 0.515, 0.43), smoothstep(0.50, 1.0, t));
    const float3 warm = float3(1.0, 0.90, 0.78), soft = float3(1.0, 0.95, 0.88);
    c += soft * 13.0 * softbox(d, float3(-0.62, 0.70, 0.58), float2(0.40, 0.30), 0.30);
    c += warm * 13.0 * softbox(d, float3(0.90, 0.26, -0.42), float2(0.13, 0.75), 0.40);
    c += warm * 6.0 * softbox(d, float3(-0.95, -0.05, -0.40), float2(0.10, 0.70), 0.50);
    c += soft * 4.5 * softbox(d, float3(0.15, 1.0, -0.10), float2(0.75, 0.22), 0.50);
    c += soft * 5.5 * softbox(d, float3(-0.84, -0.10, 0.50), float2(0.55, 0.34), 0.95);
    c += soft * 0.9 * softbox(d, float3(0.45, -0.10, 0.90), float2(0.50, 0.60), 0.70);
    c += warm * 1.1 * softbox(d, float3(0.0, -1.0, 0.35), float2(0.8, 0.35), 0.70);
    return c;
}

// ---------------------------------------------------------------- light transport

struct Random {
    uint state;
    float next() { state = state * 747796405u + 2891336453u; uint w = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u; return float((w >> 22u) ^ w) / 4294967296.0; }
    float2 pair() { float a = next(); return float2(a, next()); }
};

static float3x3 frame(float3 n) {
    float s = n.z >= 0 ? 1.0 : -1.0, a = -1.0 / (s + n.z), b = n.x * n.y * a;
    return float3x3(float3(1 + s * n.x * n.x * a, s * b, -s * n.x), float3(b, s + n.y * n.y * a, -n.y), n);
}
static float3 microfacet(float3 n, float alpha, float2 u) {
    float c = sqrt((1 - u.x) / (1 + (alpha * alpha - 1) * u.x)), s = sqrt(max(0.0, 1 - c * c)), phi = 2 * M_PI_F * u.y;
    return normalize(frame(n) * float3(s * cos(phi), s * sin(phi), c));
}
static float fresnel(float cosine, float eta) {            // unpolarised dielectric; eta = from / to
    float s2 = eta * eta * (1 - cosine * cosine);
    if (s2 >= 1) return 1;
    float c2 = sqrt(1 - s2);
    float a = (eta * cosine - c2) / (eta * cosine + c2), b = (cosine - eta * c2) / (cosine + eta * c2);
    return 0.5 * (a * a + b * b);
}

struct Hit { bool found; float t; int kind; };

static float nearest(Field f, bool inside) { return min(min(inside ? -f.glass : f.glass, f.ivory), min(f.bronze, f.sand)); }

static Hit march(float3 o, float3 d, int id, bool inside) {
    float t = 0;
    for (int i = 0; i < 260; ++i) {
        Field f = map(o + d * t, id);
        float m = nearest(f, inside);
        if (m < 0.00022) {
            int kind = m == f.ivory ? 1 : m == f.bronze ? 2 : m == f.sand ? 3 : 0;
            return { true, t, kind };
        }
        t += m * 0.94;
        if (t > 14) break;
    }
    return { false, t, 0 };
}

static float part(float3 p, int id, int kind) { Field f = map(p, id); return kind == 0 ? f.glass : kind == 1 ? f.ivory : kind == 2 ? f.bronze : f.sand; }
static float3 normalAt(float3 p, int id, int kind) {
    const float e = 0.0007;
    const float3 a = float3(1, -1, -1), b = float3(-1, -1, 1), c = float3(-1, 1, -1), d = float3(1, 1, 1);
    return normalize(a * part(p + a * e, id, kind) + b * part(p + b * e, id, kind) + c * part(p + c * e, id, kind) + d * part(p + d * e, id, kind));
}

static float4 trace(float3 o, float3 d, constant Params& k, thread Random& rng) {
    const float ior = 1.46;
    float3 throughput = 1, light = 0;
    bool inside = false;
    float alpha = 0;
    // Skip the empty space in front of the object.
    float near = dot(-o, d) - 2.6;
    o += d * max(0.0, near);
    for (int bounce = 0; bounce < 14; ++bounce) {
        Hit hit = march(o, d, k.object, inside);
        if (!hit.found) {
            if (bounce == 0) return 0;
            light += throughput * min(studio((k.toWorld * float4(d, 0)).xyz), 14.0);
            break;
        }
        alpha = 1;
        if (inside) throughput *= exp(-float3(0.09, 0.165, 0.27) * hit.t * k.scale);
        float3 p = o + d * hit.t;
        float3 n = normalAt(p, k.object, hit.kind);
        if (hit.kind == 0) {
            float3 face = inside ? -n : n;
            float3 h = microfacet(face, 0.035, rng.pair());
            float cosine = dot(-d, h);
            if (cosine <= 0) { h = face; cosine = max(dot(-d, h), 0.001); }
            float eta = inside ? ior : 1 / ior;
            if (rng.next() < fresnel(cosine, eta)) {
                d = reflect(d, h);
                if (dot(d, face) <= 0) d = reflect(d, face);
                o = p + face * 0.0012;
            } else {
                d = normalize(refract(d, h, eta));
                o = p - face * 0.0012;
                inside = !inside;
            }
        } else {
            if (dot(n, d) > 0) n = -n;
            o = p + n * 0.0012;
            if (hit.kind == 2) {
                float3 h = microfacet(n, 0.085, rng.pair());
                float3 r = reflect(d, h);
                if (dot(r, n) <= 0) r = reflect(d, n);
                float3 base = float3(0.83, 0.645, 0.40);          // champagne gold
                throughput *= base + (1 - base) * pow(1 - saturate(dot(r, h)), 5.0);
                d = r;
            } else {
                float gloss = hit.kind == 1 ? fresnel(max(dot(-d, n), 0.001), 1 / 1.5) : 0.0;
                if (rng.next() < gloss) {
                    d = reflect(d, microfacet(n, 0.10, rng.pair()));
                    if (dot(d, n) <= 0) d = reflect(d, n);
                } else {
                    float2 u = rng.pair();
                    float r = sqrt(u.x), phi = 2 * M_PI_F * u.y;
                    d = normalize(frame(n) * float3(r * cos(phi), r * sin(phi), sqrt(max(0.0, 1 - u.x))));
                    throughput *= hit.kind == 1 ? float3(0.85, 0.79, 0.71) : float3(0.68, 0.54, 0.395);
                }
            }
        }
        if (bounce > 5) {
            float keep = clamp(max3(throughput.x, throughput.y, throughput.z), 0.1f, 0.98f);
            if (rng.next() > keep) break;
            throughput /= keep;
        }
    }
    return float4(min(light, 7.0), alpha);
}

kernel void render(texture2d<float, access::read_write> sum [[texture(0)]], constant Params& k [[buffer(0)]], uint2 at [[thread_position_in_grid]]) {
    Random rng = { (at.x * 1973u + at.y * 9277u + k.pass * 26699u) | 1u };
    rng.next(); rng.next();
    float4 total = sum.read(at);
    for (uint i = 0; i < k.perPass; ++i) {
        float2 jitter = rng.pair();
        float2 ndc = (float2(at) + jitter) / float(k.size) * 2 - 1;
        float3 eye = float3(0, 0, 9.2), ray = normalize(float3(ndc.x * 0.2118, -ndc.y * 0.2118, -1));
        float3 o = (k.toObject * float4(eye, 1)).xyz, d = normalize((k.toObject * float4(ray, 0)).xyz);
        float4 c = trace(o, d, k, rng);
        if (!any(isnan(c)) && !any(isinf(c))) total += c;
    }
    sum.write(total, at);
}
"""

struct Params {
    var toObject: simd_float4x4
    var toWorld: simd_float4x4
    var size: UInt32
    var pass: UInt32
    var perPass: UInt32
    var object: Int32
    var scale: Float
    var pad: (Float, Float, Float) = (0, 0, 0)
}

let arguments = CommandLine.arguments
func option(_ name: String, _ fallback: String) -> String {
    if let joined = arguments.first(where: { $0.hasPrefix(name + "=") }) { return String(joined.dropFirst(name.count + 1)) }
    return arguments.firstIndex(of: name).map { arguments[$0 + 1] } ?? fallback
}
let out = arguments[1]
let size = Int(option("--size", "1024"))!
let samples = Int(option("--samples", "1500"))!
let only = option("--only", "").split(separator: ",").map(String.init)
let format = option("--format", "png")
let yaws = option("--yaws", "0").split(separator: ",").map { Float($0)! }

/// Name, then pitch, yaw, roll in degrees, then size.
let objects: [(String, SIMD3<Float>, Float)] = [
    ("checkup", [13, -24, 0], 1.02), ("cleanup", [15, -18, 0], 1.06), ("protection", [8, -25, 0], 1.20),
    ("speed", [10, -25, 0], 1.22), ("apps", [11, -23, 0], 1.16), ("files", [11, -24, 0], 1.14), ("history", [13, -22, -8], 1.10),
    ("tile-developer", [12, -26, 0], 1.24), ("tile-leftovers", [12, -26, 0], 1.20), ("tile-trash", [12, -26, 0], 1.24), ("tile-gear", [12, -26, 0], 1.16),
    ("tile-startup", [12, -26, 0], 1.24), ("tile-chip", [12, -26, 0], 1.18), ("tile-network", [12, -26, 0], 1.24), ("tile-battery", [12, -26, 0], 1.18),
    ("tile-wrench", [12, -26, 0], 1.24), ("tile-document", [12, -26, 0], 1.24), ("tile-copies", [12, -26, 0], 1.14), ("tile-photos", [12, -26, 0], 1.20),
    ("tile-cloud", [12, -26, 0], 1.12), ("tile-blocks", [12, -26, 0], 1.16), ("tile-drive", [12, -26, 0], 1.22), ("tile-moon", [12, -26, 0], 1.24),
    ("tile-bag", [12, -26, 0], 1.18), ("icon-ring", [0, 0, 0], 1), ("icon-sparkle", [0, 0, 0], 1), ("tile-box", [12, -26, 0], 1.20),
]

func rotation(_ degrees: Float, _ axis: SIMD3<Float>) -> simd_float4x4 { simd_float4x4(simd_quatf(angle: degrees * .pi / 180, axis: axis)) }

/// Khronos' neutral tone curve: keeps the neutrals' hue, rolls off only the highlights.
func tone(_ input: SIMD3<Float>) -> SIMD3<Float> {
    var c = input
    let low = min(c.x, min(c.y, c.z)), offset: Float = low < 0.08 ? low - 6.25 * low * low : 0.04
    c -= offset
    let peak = max(c.x, max(c.y, c.z)), start: Float = 0.76
    guard peak >= start else { return c }
    let d = 1 - start, newPeak = 1 - d * d / (peak + d - start)
    c *= newPeak / peak
    let g = 1 - 1 / (0.15 * (peak - newPeak) + 1)
    return c * (1 - g) + SIMD3(repeating: newPeak) * g
}
func encode(_ v: Float) -> UInt8 { let c = min(max(v, 0), 1); return UInt8((c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055) * 255 + 0.5) }

/// Averages each pixel with neighbours of nearly the same colour and the same coverage.
func smooth(_ source: [UInt8], _ size: Int) -> [UInt8] {
    var result = source
    let reach = 2
    source.withUnsafeBufferPointer { s in
        result.withUnsafeMutableBufferPointer { out in
            nonisolated(unsafe) let s = s, out = out
            DispatchQueue.concurrentPerform(iterations: size) { y in
                for x in 0..<size {
                    let i = (y * size + x) * 4
                    guard s[i + 3] == 255 else { continue }
                    var sum = SIMD3<Float>.zero, weight: Float = 0
                    let c = SIMD3<Float>(Float(s[i]), Float(s[i + 1]), Float(s[i + 2]))
                    for dy in -reach...reach {
                        for dx in -reach...reach {
                            let nx = x + dx, ny = y + dy
                            guard nx >= 0, ny >= 0, nx < size, ny < size else { continue }
                            let j = (ny * size + nx) * 4
                            guard s[j + 3] == 255 else { continue }
                            let n = SIMD3<Float>(Float(s[j]), Float(s[j + 1]), Float(s[j + 2]))
                            let w = exp(-simd_length_squared(n - c) / 220 - Float(dx * dx + dy * dy) / 5)
                            sum += n * w
                            weight += w
                        }
                    }
                    let v = sum / weight
                    out[i] = UInt8(v.x + 0.5); out[i + 1] = UInt8(v.y + 0.5); out[i + 2] = UInt8(v.z + 0.5)
                }
            }
        }
    }
    return result
}

let device = MTLCreateSystemDefaultDevice()!
let queue = device.makeCommandQueue()!
let options = MTLCompileOptions()
options.mathMode = .safe
let library = try device.makeLibrary(source: shader, options: options)
let state = try device.makeComputePipelineState(function: library.makeFunction(name: "render")!)
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

for (index, (name, pose, scale)) in objects.enumerated() where only.isEmpty || only.contains(name) {
    for (frame, yaw) in yaws.enumerated() {
        let started = Date()
        let turn = rotation(pose.x, [1, 0, 0]) * rotation(pose.y + yaw, [0, 1, 0]) * rotation(pose.z, [0, 0, 1])
        let toWorld = turn * simd_float4x4(diagonal: [scale, scale, scale, 1])
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: size, height: size, mipmapped: false)
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .shared
        let sum = device.makeTexture(descriptor: descriptor)!
        var zero = [Float](repeating: 0, count: size * size * 4)
        sum.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: &zero, bytesPerRow: size * 16)
        // Short passes, one at a time, so the rest of the Mac stays smooth.
        let perPass = 4
        for pass in 0..<max(1, samples / perPass) {
            var params = Params(toObject: toWorld.inverse, toWorld: turn, size: UInt32(size), pass: UInt32(pass), perPass: UInt32(perPass), object: Int32(index), scale: scale)
            let buffer = queue.makeCommandBuffer()!, encoder = buffer.makeComputeCommandEncoder()!
            encoder.setComputePipelineState(state)
            encoder.setTexture(sum, index: 0)
            encoder.setBytes(&params, length: MemoryLayout<Params>.stride, index: 0)
            encoder.dispatchThreads(MTLSize(width: size, height: size, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
            encoder.endEncoding()
            buffer.commit()
            buffer.waitUntilCompleted()
            if let error = buffer.error { fatalError("\(error)") }
        }
        sum.getBytes(&zero, bytesPerRow: size * 16, from: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0)
        let taken = Float(max(1, samples / perPass) * perPass)
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        for i in 0..<size * size {
            let alpha = zero[i * 4 + 3] / taken
            guard alpha > 0 else { continue }
            let c = tone(SIMD3(zero[i * 4], zero[i * 4 + 1], zero[i * 4 + 2]) / taken / alpha)
            pixels[i * 4] = encode(c.x); pixels[i * 4 + 1] = encode(c.y); pixels[i * 4 + 2] = encode(c.z)
            pixels[i * 4 + 3] = UInt8(min(alpha, 1) * 255 + 0.5)
        }
        pixels = smooth(pixels, size)
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let image = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let file = yaws.count > 1 ? "\(name)-\(String(format: "%02d", frame))" : name
        let destination = CGImageDestinationCreateWithURL(URL(filePath: "\(out)/\(file).\(format)") as CFURL, (format == "heic" ? UTType.heic : .png).identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        CGImageDestinationFinalize(destination)
        print(file, String(format: "%.1f s", Date().timeIntervalSince(started)))
        fflush(stdout)
    }
}
