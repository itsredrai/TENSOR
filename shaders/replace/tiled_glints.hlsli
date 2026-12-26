#ifndef LARP_TILED_GLINTS_INCLUDED
#define LARP_TILED_GLINTS_INCLUDED

// TENSOR: the glints of the ground (60aa3af524b8e3d4). The surface is strewn with tiny mirrors by chance. Of the n
// mirrors under a pixel each one turns towards the light with the chance p that the smooth lobe gives; the program
// throws the dice for how many do (a binomial count, by a hash of the place and of the half vector's cell), and that
// count takes the place of the smooth lobe. The dice are thrown on a grid that follows the pixel's footprint: four
// corners between grid sizes, one a pixel of the quad, and three corners of a triangle within each; the quad's four
// answers are averaged.
//
// GLINT_SURE: where n * p is large the count is as good as certain: it strays from n * p by at most sqrt(n * p) and
// gives the smooth lobe back. The dice are thrown only where the pixel can tell the difference: relative to all the
// light on the pixel they could move it by more than about 1 / GLINT_SURE. 0 throws them always, as the title does.
#ifndef GLINT_SURE
#define GLINT_SURE 100.0f
#endif
#define GLINT_FEW 48.0f           // below so many mirrors turned to the light they are always thrown

float quad_sum(float v) { float x = v + QuadReadAcrossX(v); return x + QuadReadAcrossY(x); }
float3 quad_sum(float3 v) { float3 x = v + QuadReadAcrossX(v); return x + QuadReadAcrossY(x); }
bool quad_any(bool b) { uint x = (b ? 1u : 0u) | QuadReadAcrossX(b ? 1u : 0u); return (x | QuadReadAcrossY(x)) != 0u; }

struct Glints
{
    bool on;                      // for the whole quad
    float mine, count;            // 1 where the pixel is of this material; how many of the quad are
    float peak;                   // of the lobe, times its roughness to the 4th
    float3 n, w;                  // mirrors at the three corners, and the corners' weight over all their mirrors
    float3 ox, oy;                // where each corner's dice begin
    float least;                  // the fewest mirrors at any corner of the quad, over all four pixels
};

static const float PI = 3.1415927f;
static const uint LOW24 = 0xffffffu;
uint step24(uint x) { return 0xc083c5u * (x & LOW24) + 0x3c6ef35fu; }
uint fold(uint x) { return ((x >> 12u) ^ x) & LOW24; }
float frac_below(float x) { return min(frac(x), 0.99999994f); }

// Three hashed numbers of 24 bits for a corner of the triangle.
uint3 corner_hash(uint x, uint y, uint z)
{
    x += (y & LOW24) * (z & LOW24);
    y += (x & LOW24) * (z & LOW24);
    uint w = (x & LOW24) * (y & LOW24) + z;
    x = fold(x); y = fold(y); w = fold(w);
    x = (y * w + x) & LOW24;
    y = (x * w + y) & LOW24;
    return uint3(x, y, (x * y + w) & LOW24);
}

// The angle of (x, -y), by a polynomial.
float way_of(float y, float x)
{
    float t = -y / x, a = abs(t), b = a <= 1.0f ? a : 1.0f / a, c = b * b;
    float r = b * ((((0.0208351f * c - 0.085133f) * c + 0.180141f) * c - 0.3302995f) * c + 0.999866f);
    if (!(a <= 1.0f)) r = 1.5707964f - r;
    if (!(0.0f <= t)) r = -r;
    if (x == 0.0f) return y > 0.0f ? -1.5707964f : 1.5707964f;
    return x < 0.0f ? (y > 0.0f ? r - PI : PI + r) : r;
}

// The four corners round a place between two angles, two stretches and two sizes of the grid: pixel `lane` of the quad
// takes one of them, with its weight. `round_cell`: without stretch the angle means nothing, the box is a pyramid.
float grid_corner(bool round_cell, float angle, float stretch, float size, uint lane, out float3 corner)
{
    float3 a, b, c, d;            // for the lanes 3, 2, 1, 0: angle, stretch, size
    bool upper = size > 1.0f - stretch;
    float top = saturate((size - 1.0f + stretch) / stretch);
    if (round_cell)
    {
        bool k = top <= angle;
        angle *= stretch;
        if (!upper) { a = float3(0, 0, 1); b = float3(1, 1, 0); c = float3(0, 1, 0); d = 0.0f; }
        else if (k) { a = float3(0, 1, 0); b = float3(1, 1, 0); c = float3(0, 0, 1); d = 1.0f; }
        else { a = 1.0f; b = float3(0, 1, 1); c = float3(0, 0, 1); d = float3(0, 1, 0); }
    }
    else if (angle < 0.5f && 2.0f * angle < stretch)
    {
        bool k = top <= saturate(2.0f * angle / stretch);
        a = float3(0, 0, 1);
        if (!upper) { b = float3(0.5f, 1, 0); c = float3(0, 1, 0); d = 0.0f; }
        else if (k) { b = float3(0.5f, 1, 1); c = float3(0, 1, 0); d = float3(0.5f, 1, 0); }
        else { b = float3(0.5f, 1, 1); c = float3(0, 1, 1); d = float3(0, 1, 0); }
    }
    else if (2.0f - 2.0f * angle > stretch)
    {
        bool k = saturate(size / (1.0f - stretch)) <= saturate((angle - 0.5f * stretch) / (1.0f - stretch));
        if (!(size < 1.0f - stretch)) { a = float3(1, 0, 1); b = float3(0.5f, 1, 1); c = float3(0, 0, 1); d = float3(0.5f, 1, 0); }
        else if (k) { a = float3(1, 0, 1); b = float3(0.5f, 1, 0); c = 0.0f; d = float3(1, 0, 0); }
        else { a = float3(0.5f, 1, 0); b = float3(1, 0, 1); c = float3(0, 0, 1); d = 0.0f; }
    }
    else
    {
        bool k = top <= saturate((stretch - 2.0f + 2.0f * angle) / stretch);
        if (!upper) { a = float3(1, 0, 1); b = float3(0.5f, 1, 0); c = float3(1, 1, 0); d = float3(1, 0, 0); }
        else if (k) { a = 1.0f; b = float3(0.5f, 1, 0); c = float3(1, 0, 1); d = float3(1, 1, 0); }
        else { a = float3(1, 0, 1); b = float3(0.5f, 1, 1); c = 1.0f; d = float3(0.5f, 1, 0); }
    }
    float3 e = b - a, f = c - a, g = d - a, at = float3(angle, stretch, size) - a, fg = cross(f, g);
    float over = 1.0f / dot(e, fg);
    float3 k = float3(dot(at, fg), dot(e, cross(at, g)), dot(e, cross(f, at))) * over;
    corner = lane == 3u ? a : lane == 2u ? b : lane == 1u ? c : d;
    return lane == 3u ? 1.0f - k.x - k.y - k.z : lane == 2u ? k.x : lane == 1u ? k.y : k.z;
}

// `place`: from the world's origin. `kind` is the material's number of glints, `worn` how much of them is left.
Glints open_glints(Small table, float2 kinds_at, float spread, float3 place, uint2 px, bool mine, uint kind, float worn, float3 colour, float rough)
{
    Glints g = (Glints)0;
    float amount = 1.0f, chance = 0.0f;
    uint takes = 1u;
    g.peak = PI_INV;
    [branch] if (kind != 0u && kind < 16u)
    {
        float4 r0 = row_of(table, kind * 3u), r1 = row_of(table, kind * 3u + 1u), r2 = row_of(table, kind * 3u + 2u);
        float light = gray(colour);
        if (asuint(r2.y) == 2u) takes = 0.0f > kinds_at.y ? 0u : 0.0f <= kinds_at.x ? 1u : 2u;   // those of a wet film: there is none
        g.peak = PI_INV * max(1.0f, r2.x);
        amount = lerp(lerp(r0.x, r0.y, light), lerp(r0.z, r0.w, light), rough);
        chance = lerp(lerp(r1.x, r1.y, light), lerp(r1.z, r1.w, light), rough);
    }
    // The pixel's footprint on the plane the quad faces most.
    float3 p0 = QuadReadLaneAt(place, 0u), dx = QuadReadLaneAt(place, 1u) - p0, dy = QuadReadLaneAt(place, 2u) - p0;
    float3 n = abs(cross(dx, dy));
    float most = max(max(n.x, n.y), n.z);
    float2 uv = most == n.x ? place.yz : most == n.y ? place.xz : place.xy, du = most == n.x ? dx.yz : most == n.y ? dx.xz : dx.xy, dv = most == n.x ? dy.yz : most == n.y ? dy.xz : dy.xy;
    float4 q = float4(uv, amount, chance);
    q += QuadReadAcrossX(q);
    q += QuadReadAcrossY(q);
    uv = 0.25f * q.xy;
    amount = 32.0f * ((0.25f * q.z - 1.0f) * worn + 1.0f);
    chance = 12.5f * worn * q.w;
    uint t2 = min(takes, QuadReadAcrossX(takes));
    takes = min(t2, QuadReadAcrossY(t2));
    g.mine = mine ? 1.0f : 0.0f;
    g.count = quad_sum(g.mine);
    float det = du.x * dv.y - du.y * dv.x;
    g.on = takes == 1u && g.count > 0.0f && (det > 0.0f || det < 0.0f);
    [branch] if (g.on)
    {
        // The ellipse of it.
        float over = 1.0f / det;
        float2 a = float2(du.x, -dv.x) * over, b = float2(-du.y, dv.y) * over;
        float aa = dot(a, a), bb = dot(b, b), ab = dot(a, b);
        float half_ = 0.5000006f * (aa + bb), root = sqrt(half_ * half_ + ab * ab - aa * bb), lo = half_ - root, hi = half_ + root;
        float2 axis = float2(ab, lo - aa);
        axis *= rsqrt(dot(axis, axis));
        float ratio = min(1024.0f, rsqrt(lo) * sqrt(hi)), angle = way_of(axis.y, axis.x);
        float size = log2(max(0.0001f, spread * rsqrt(hi) * 0.5f));
        // The box of the grid it falls into.
        float whole = exp2(trunc(log2(ratio))), level = max(1.0f, whole), sides = max(whole, 2.0f);
        float stretch = saturate((ratio - level) / level), turn = 1.5707964f / sides;
        float first = trunc(angle * (1.0f / turn)), half_turn = (first + 0.5f) * turn, base = angle < half_turn ? first * turn : half_turn;
        float3 corner;
        uint2 low = px & 1u;
        float share = grid_corner(level == 1.0f, saturate((angle - base) * 1.2732395f * sides), stretch, frac_below(size), low.x * 2u + low.y, corner);
        uint bin = uint(corner.x * 2.0f);
        bool longer = corner.y == 1.0f, bigger = corner.z == 1.0f;
        float way = bin == 3u || (!longer && level == 1.0f) ? 0.0f : bin == 2u ? base + 0.7853982f / sides : bin == 1u ? base + 0.3926991f / sides : base <= 0.0f ? PI + base : base;
        float whole_size = float(int(size) + (bigger ? 1 : 0)), side = exp2(whole_size);
        level = longer ? level + level : level;
        // The triangle in that grid.
        float2 sc;
        sincos(way, sc.x, sc.y);
        float2 at = float2(sc.y * uv.x + sc.x * uv.y, sc.y * uv.y - sc.x * uv.x) / float2(side, level * side);
        at = float2(at.x - 0.57735026f * at.y, 1.1547005f * at.y);
        float2 cell = floor(at), f = float2(frac_below(at.x), frac_below(at.y));
        float left = 1.0f - f.x - f.y;
        float flip = left > 0.0f ? 0.0f : 1.0f, sign_ = 2.0f * flip - 1.0f;
        // The dice of the box: a hash of its angle, stretch and size.
        float3 h = float3(frac_below(0.1031f * level), frac_below(0.1031f * (way - 6.2831855f * trunc(0.15915494f * way))), frac_below(0.1031f * whole_size));
        float m = h.x * (33.33f + h.z) + h.z * (33.33f + h.x) + h.y * (33.33f + h.y);
        uint seed = step24(uint(4294967300.0f * frac_below((2.0f * m + h.y + h.z) * (m + h.x))));
        uint2 c0 = uint2(int2(cell) + int(flip)), c1 = uint2(int2(cell) + int(1.0f - flip));
        uint3 r0 = corner_hash(step24(c0.x), step24(c0.y), seed), r1 = corner_hash(step24(c0.x), step24(c1.y), seed), r2 = corner_hash(step24(c1.x), step24(c0.y), seed);
        float3 u = 1.1920929e-7f * float3(r0.x, r1.x, r2.x) - 1.0f, v = max(0.0f, abs(u) - 0.247836f);
        float3 bell = (1.2533141f * abs(u) - 0.256091f * log2(1.0f - 1.76662f * v * v)) * sign(u);
        float3 all = max(0.0001f, exp2(1.442695f * clamp(bell * chance + amount, 0.0f, 50.0f)) * (side * side * level));
        g.n = all * share;
        g.w = float3(abs(left), flip - sign_ * f.y, flip - sign_ * f.x) / all;
        g.ox = 0.000030517578f * float3(r0.y, r1.y, r2.y);
        g.oy = 0.000030517578f * float3(r0.z, r1.z, r2.z);
        float least = min(all.x, min(all.y, all.z));
        least = min(least, QuadReadAcrossX(least));
        g.least = min(least, QuadReadAcrossY(least));
    }
    return g;
}

// How many of n mirrors turn to the light, over n, at the place `at` of the half vector's grid: p the chance, none
// the chance that none does.
float throw_dice(float2 at, float n, float p)
{
    float none = exp2(log2(1.0f - p) * n), hit = 1.0f - none, soft = 0.1f * saturate(10.0f * hit) * saturate(10.0f * none);
    float mean = p * (n - 1.0f), dev = sqrt(mean * (1.0f - p));
    uint2 cell = uint2(floor(at)) & LOW24;
    float2 f = float2(frac_below(at.x), frac_below(at.y));
    uint a = 0xc083c5u * cell.y + 0x3c6ef35fu, b = 0xc083c5u * ((cell.x * 0xc083c5u + 0x61c88639u) & LOW24) + 0x3c6ef35fu;
    uint c = (a & LOW24) * (b & LOW24) + (0xc083c5u * cell.x + 0x3c6ef35fu), c24 = c & LOW24;
    uint2 x = c24 * uint2(0xee4306u, 0x59aa47u) + a, y = c24 * (x & LOW24) + uint2(0x98ee4306u, 0x9359aa47u), z = (x & LOW24) * (y & LOW24) + b;
    c = fold(c);
    x = ((x >> 12u) ^ x) & LOW24;
    y = ((y >> 12u) ^ y) & LOW24;
    z = ((z >> 12u) ^ z) & LOW24;
    uint2 w = (x * z + c) & LOW24;
    x = (w * y + x) & LOW24;
    y = (w * x + y) & LOW24;
    z = (x * y + z) & LOW24;
    float4 u = 5.9604645e-8f * float4(w.x, x.x, y.x, z.x), v = 1.1920929e-7f * float4(w.y, x.y, y.y, z.y) - 1.0f;
    float4 some = soft > 1e-7f ? saturate((u - (soft + hit)) * (-0.5f / soft)) : select(u < hit, 1.0f, 0.0f);
    some *= 1.0f + clamp(floor(v * dev + mean), min(n, 0.0f), max(n, 0.0f));
    return lerp(lerp(some.x, some.z, f.x), lerp(some.y, some.w, f.x), f.y);
}

// The lobe with its glints, over the smooth lobe `d` (roughness squared `a`, half vector `h` in the world), called by
// the whole quad. `fade` draws the glints back to the smooth lobe; `share` is the lobe's part of the pixel's light.
float glint_lobe(Glints g, float3 h, float a, float d, float fade, float share)
{
    float3 mean = g.mine * float3(g.peak / (a * a), d, min(0.9999f, a));
    mean = quad_sum(mean) / g.count;
    float p = mean.z * mean.y / mean.x;
    float sure = GLINT_SURE > 0.0f ? max(GLINT_FEW, 0.44f * GLINT_SURE * GLINT_SURE * share * share) : 1e30f;
    float with = mean.y;
    [branch] if (quad_any(fade < 1.0f && g.least * p < sure))
    {
        float over = 1.0f / mean.z;
        float2 at = abs(h.xy) * over;
        // One corner after the other: side by side they are slower on a small card. The corners are turned past the first
        // place, which is quicker than an index into them.
        float sum = 0.0f;
        float3 n = g.n, w = g.w, ox = g.ox, oy = g.oy;
        [loop] for (uint i = 0u; i < 3u; i++)
        {
            sum += throw_dice(at + float2(ox.x, oy.x), n.x, p) * w.x;
            n = n.yzx;
            w = w.yzx;
            ox = ox.yzx;
            oy = oy.yzx;
        }
        with = 4.0f * mean.x * over * (quad_sum(sum * g.mine) + sum * (1.0f - g.mine)) / (g.count + 1.0f - g.mine);
    }
    return lerp(with, d, fade);
}

// The glints end near the camera and far from it, by the size of a pixel there.
float glint_fade(float2 near_, float2 far_, float pixel)
{
    float end = near_.x + near_.y;
    if (end > pixel) return saturate((end - pixel) / near_.y);
    return far_.x - far_.y < pixel ? saturate((pixel - far_.x + far_.y) / far_.y) : 0.0f;
}

#endif
