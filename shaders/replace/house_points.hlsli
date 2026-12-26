// TENSOR: what a vertex of a building's wall carries from mesh program 792314eae4f7da77 to pixel program
// 7bdefdfde461f6e3 in the pipelines that have both (`<mesh>-<pixel>.<stage>.hlsl`): 23 components where the
// title's programs take 58.
//
// A GTX 1650 keeps what mesh programs give out in 48 KB: a group takes four bytes for each of its 128 vertices and
// each component, from its start to its last triangle. With 48 components or more a group runs alone, with 24 to 31
// three run at a time, with 23 or fewer four. For these walls that wait was the most of what they cost, not their
// pixels. So every bit of the nine packed components is taken; one component more is a group less.
//
// Positions, texture coordinates and all that is compared with another surface's go over as they are. What is packed,
// and what that loses:
//  - the normal and the way into the room behind a window: two numbers of 15 bits by the octahedron, off by less than
//    1/10,000.
//  - the two tangents: their angle round the normal in 14 bits, off by less than 1/4,000. How far they lean out of the
//    plane across it is lost; the title's come in 7 and 10 bits a number and are square to it but for that rounding.
//  - the third axis of each frame is the cross product of the other two and a sign; the sign is what is kept.
//  - the two tints: 10 bits of the root of each colour, good for a quarter of a step in 255, or for a whole step
//    where one of them is above 1.
//  - the place in the window, the scale of the instance and TEXCOORD2: halves.
//  - what comes as bytes: those bytes, exact.
// The pixel program opens the packed ones at each vertex and weighs them by the barycentrics, as the card would have.
#ifndef HOUSE_POINTS
#define HOUSE_POINTS

struct Point
{
    noperspective float4 pos : SV_Position;
    float4 t0 : TEXCOORD0;
    float3 t3 : TEXCOORD3;                     // the place in the world
    float3 t19 : TEXCOORD19;                   // the last frame's position: x, y and w
    nointerpolation uint4 turned : TEXCOORD30; // TEXCOORD4, 5, 7 and 22; COLOR0
    nointerpolation uint4 looks : TEXCOORD31;  // COLOR2; TEXCOORD1; COLOR1 and TEXCOORD9; COLOR3
    nointerpolation uint size : TEXCOORD32;    // TEXCOORD2
};

// The title's own, whole.
struct Whole
{
    float4 color0;
    float2 color1;
    float3 color2;
    float4 color3;
    float4 t0;
    float2 t1;
    float t9;
    float2 t2;
    float3 t3, t4, t5, t6, t7, t8, t22, t23;
    float3 t19;
};

uint halves(float a, float b)
{
    return f32tof16(a) | f32tof16(b) << 16;
}

float2 floats(uint w)
{
    return float2(f16tof32(w & 0xffffu), f16tof32(w >> 16));
}

// A direction in two numbers of 15 bits, by the octahedron.
uint fold(float3 v)
{
    float s = max(abs(v.x) + abs(v.y) + abs(v.z), 1e-30f);
    float2 p = v.xy / s;
    if (v.z < 0.0f)
        p = (1.0f - abs(p.yx)) * float2(p.x >= 0.0f ? 1.0f : -1.0f, p.y >= 0.0f ? 1.0f : -1.0f);
    const int2 q = int2(round(clamp(p, -1.0f, 1.0f) * 16383.0f));
    return (uint(q.x) & 0x7fffu) | (uint(q.y) & 0x7fffu) << 15;
}

// `down`: of the lower half of the ball, by whole numbers: on an upright wall a direction lies on the border, where the
// last bit of a sum would say.
float3 unfold(uint w, out bool down)
{
    const int2 q = int2(int(w << 17) >> 17, int(w << 2) >> 17);
    down = abs(q.x) + abs(q.y) > 16383;
    float2 p = float2(q) / 16383.0f;
    if (down)
        p = (1.0f - abs(p.yx)) * float2(q.x >= 0 ? 1.0f : -1.0f, q.y >= 0 ? 1.0f : -1.0f);
    const float z = 1.0f - abs(p.x) - abs(p.y);
    return normalize(float3(p, down ? -abs(z) : abs(z)));
}

// The direction again, and two across it that both programs find alike.
struct Frame
{
    float3 n, u, v;
};

Frame frame(uint w)
{
    bool down;
    Frame f;
    f.n = unfold(w, down);
    const float s = down ? -1.0f : 1.0f, a = -1.0f / (s + f.n.z), b = f.n.x * f.n.y * a;
    f.u = float3(1.0f + s * f.n.x * f.n.x * a, s * b, -s * f.n.x);
    f.v = float3(b, s + f.n.y * f.n.y * a, -f.n.y);
    return f;
}

// A direction across a frame's first, by its angle round it in 14 bits (along a square instead of a circle).
uint turn(float3 t, Frame f)
{
    const float x = dot(t, f.u), y = dot(t, f.v), s = abs(x) + abs(y), at = s > 0.0f ? y / s : 0.0f;
    return uint(round((x >= 0.0f ? at + 1.0f : 3.0f - at) * 4096.0f)) & 0x3fffu;
}

float2 turned(uint w)
{
    const float at = float(w & 0x3fffu) / 4096.0f - 1.0f, y = at <= 1.0f ? at : 2.0f - at;
    return normalize(float2(at <= 1.0f ? 1.0f - abs(at) : abs(y) - 1.0f, y));
}

// A colour in three numbers of 10 bits, of its root, for the dark ones to keep theirs; two bits are left. `far`: up to
// 16.
uint tint(float3 c, bool far, uint two)
{
    const uint3 w = uint3(round(sqrt(saturate(far ? c / 16.0f : c)) * 1023.0f));
    return w.x | w.y << 10 | w.z << 20 | two << 30;
}

float3 tinted(uint w, bool far)
{
    const float3 c = float3(w & 1023u, w >> 10 & 1023u, w >> 20 & 1023u) / 1023.0f;
    return c * c * (far ? 16.0f : 1.0f);
}

// Bit k of `against`: the third axis of frame k points against the cross product of the other two.
Point shut(float4 pos, Whole a, uint against)
{
    Point p;
    p.pos = pos;
    p.t0 = a.t0;
    p.t3 = a.t3;
    p.t19 = a.t19;
    const uint n = fold(a.t4);
    const Frame f = frame(n);
    const bool far = any(max(a.color0.xyz, a.color2) > 1.0f);
    const uint room = fold(a.t22);
    p.turned = uint4(n | room << 30, turn(a.t5, f) | turn(a.t7, f) << 14 | (room >> 2) << 28,
                     (room >> 6) | uint(round(saturate(a.color0.w) * 255.0f)) << 24,
                     tint(a.color0.xyz, far, against & 3u));
    const uint2 c = uint2(round(a.color1 * 255.0f));
    const uint4 d = uint4(round(a.color3 * 255.0f));
    p.looks = uint4(tint(a.color2, far, against >> 2 | (far ? 2u : 0u)), halves(a.t1.x - 0.5f, a.t1.y - 0.5f),
                    c.x | c.y << 8 | f32tof16(a.t9) << 16, d.x | d.y << 8 | d.z << 16 | d.w << 24);
    p.size = halves(a.t2.x, a.t2.y);
    return p;
}

#ifdef HOUSE_POINTS_READ
Whole open(Point p, float3 bary)
{
    const float byte_ = 0.003921569f;
    Whole a = (Whole)0;
    a.t0 = p.t0;
    a.t3 = p.t3;
    a.t19 = p.t19;
    const uint last = GetAttributeAtVertex(p.looks, 0).w;
    a.color3 = float4(last & 255u, last >> 8 & 255u, last >> 16 & 255u, last >> 24) * byte_;
    a.t2 = floats(GetAttributeAtVertex(p.size, 0));
    uint4 r[3] = { GetAttributeAtVertex(p.turned, 0), GetAttributeAtVertex(p.turned, 1),
                   GetAttributeAtVertex(p.turned, 2) };
    uint4 l[3] = { GetAttributeAtVertex(p.looks, 0), GetAttributeAtVertex(p.looks, 1),
                   GetAttributeAtVertex(p.looks, 2) };
    [unroll] for (uint k = 0; k < 3; k++)
    {
        const float w = bary[k];
        const Frame f = frame(r[k].x);
        const float2 t = turned(r[k].y), u = turned(r[k].y >> 14);
        bool down;
        const float3 room = unfold(r[k].x >> 30 | (r[k].y >> 28) << 2 | (r[k].z & 0xffffffu) << 6, down);
        const float3 high = cross(room, f.n);
        const uint signs = r[k].w >> 30 | (l[k].x >> 28 & 4u);
        const bool far = l[k].x >> 31 != 0u;
        a.t4 += w * f.n;
        a.t5 += w * (t.x * f.u + t.y * f.v);
        a.t7 += w * (u.x * f.u + u.y * f.v);
        a.t22 += w * room;
        // (cross(f.u, n) = -f.v and cross(f.v, n) = f.u)
        a.t6 += (signs & 1u ? -w : w) * (t.y * f.u - t.x * f.v);
        a.t8 += (signs & 2u ? -w : w) * (u.y * f.u - u.x * f.v);
        a.t23 += (signs & 4u ? -w : w) * rsqrt(max(dot(high, high), 1e-30f)) * high;
        a.color0 += w * float4(tinted(r[k].w, far), float(r[k].z >> 24) * byte_);
        a.color2 += w * tinted(l[k].x, far);
        a.t1 += w * (floats(l[k].y) + 0.5f);
        a.color1 += w * float2(l[k].z & 255u, l[k].z >> 8 & 255u) * byte_;
        a.t9 += w * f16tof32(l[k].z >> 16);
    }
    return a;
}
#endif
#endif
