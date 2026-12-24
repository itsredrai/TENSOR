// TENSOR: the layer's own upscaler (light.rs), three compute programs: PASS 0, one group, measures how bright the picture
// is; PASS 1 runs at the size the title draws at, PASS 2 at the size it is shown at. The bench tries them outside of the
// game on recorded frames, so nothing here knows of the layer.
//
// The place x of the scene, in drawn pixels, lies at x + g_jitter in the picture the title drew; pixel i of that picture
// is the scene at i + 0.5 - g_jitter. Colours are worked on as luma and chroma of c / (1 + the largest channel of c),
// so that one very bright sample does not outweigh the rest.

// What was tried on recorded frames (the bench gives others by /D).
#ifndef LEVEL
#define LEVEL 0.25              // the picture's middle brightness is brought to this before the curve
#endif
#ifndef LEVEL_FOLLOWS
#define LEVEL_FOLLOWS 0.1       // how fast that follows the picture, each frame
#endif
#ifndef LEVEL_STEP
#define LEVEL_STEP 0.5          // and only once it is off by so many times two: the past has to be brought along then
#endif
#ifndef HIDDEN_FROM
#define HIDDEN_FROM 1.03        // so many times nearer was what stood there: the pixel was hidden
#endif
#ifndef HIDDEN_FAST
#define HIDDEN_FAST 20.0
#endif
#ifndef HIDDEN_METRES
#define HIDDEN_METRES 0.5       // what a frame may bring something nearer by without that
#endif
#ifndef STANDS
#define STANDS 0.5              // it stands still: the title's vector is the camera's way but for so many drawn pixels,
#endif
#ifndef STANDS_FAST
#define STANDS_FAST 0.04        // and this share of the vector more
#endif
#ifndef BORROWED_FROM
#define BORROWED_FROM 2.0       // a pixel at an edge went so many shown pixels otherwise than what is in it: its past is another's
#endif
#ifndef REACTIVE
#define REACTIVE 1.0            // how much of the title's reactive mask counts
#endif
#ifndef REACTIVE_MOST
#define REACTIVE_MOST 0.8       // and at most: with nothing of the past the pixel shakes with the jitter
#endif
#ifndef VEILED
#define VEILED 1.0              // and how much of its mask of what has no motion of its own
#endif
#ifndef MEMORY_STILL
#define MEMORY_STILL 0.85       // how much of the neighbourhood's figures is the frame before's
#endif
#ifndef MEMORY_MOVING
#define MEMORY_MOVING 0.6
#endif
#ifndef CHANGE_FLOOR
#define CHANGE_FLOOR 0.01       // the neighbourhood's middle moved by so many spreads: the scene changed
#endif
#ifndef CHROMA_OF_LUMA
#define CHROMA_OF_LUMA 0.25     // the spread of the chroma is taken for this much of the luma's at least
#endif
#ifndef SAME_FROM
#define SAME_FROM 1.5
#endif
#ifndef SAME_FAST
#define SAME_FAST 1.0
#endif
#ifndef SAME_KEEPS
#define SAME_KEEPS 0.1          // what is left of the known there
#endif
#ifndef TRUST_FRAMES
#define TRUST_FRAMES 2.5        // so many frames known, and the narrow filter is trusted
#endif
#ifndef FIRST_FRAMES
#define FIRST_FRAMES 1.0        // what the first frame counts for
#endif
#ifndef CHEQUER
#define CHEQUER 1.0             // how much of a chequered pattern (hair, meshes) is smoothed where nothing is known yet
#endif
#ifndef CHEQUER_FROM
#define CHEQUER_FROM 0.0
#endif
#ifndef ONE_FROM
#define ONE_FROM 3.5            // so many shown pixels to a drawn one, and the nearest sample alone will do
#endif
#ifndef SPARK
#define SPARK 2.0               // a sample so many spreads over the middle is held back
#endif
#ifndef WIDE_CHANGED
#define WIDE_CHANGED 0.8        // the reach around the middle, in spreads: where the scene changed,
#endif
#ifndef WIDE_STILL
#define WIDE_STILL 4.0          // where it did not and stands still,
#endif
#ifndef WIDE_MOVING
#define WIDE_MOVING 1.5         // where it did not and moves
#endif
#ifndef SPEED_WIDE
#define SPEED_WIDE 0.25
#endif
#ifndef REACH_FLOOR
#define REACH_FLOOR 0.002
#endif
#ifndef FORGET
#define FORGET 3.0              // how fast what lies out of reach is forgotten
#endif
#ifndef FORGET_FLOOR
#define FORGET_FLOOR 0.03
#endif
#ifndef MOST_STILL
#define MOST_STILL 11.0         // the past's word at most, against a frame's of g_usual on the average
#endif
#ifndef FRAMES_BLURRED
#define FRAMES_BLURRED 4.0      // and in frames where it lies between its own pixels: each frame's filter takes some detail
#endif
#ifndef FRAMES_FAST
#define FRAMES_FAST 6.0         // and in fast motion
#endif
#ifndef SPEED_FAST
#define SPEED_FAST 0.05
#endif
#ifndef KEEN
#define KEEN 0.72               // the past's filter: how steeply it falls through zero a pixel away (Catmull-Rom has 0.5)
#endif
#ifndef KEEN_FAR
#define KEEN_FAR 0.11           // and rises again two away (0 there)
#endif
#ifndef RING
#define RING 0.1               // how far the past's filter may go beyond what it read
#endif
#ifndef OVERSHOOT
#define OVERSHOOT 0.15          // and the sharpening
#endif
#ifndef SHARPER
#define SHARPER 0.25            // the sharpening at a strength of 1
#endif
#ifndef SHARPER_MOVING
#define SHARPER_MOVING 0.08     // what is added for the past's blur in motion
#endif
#ifndef GRAIN
#define GRAIN 0.0               // against the rounding of the past's numbers, always to one side on some cards
#endif

cbuffer Given : register(b0) {
    uint2 g_drawn;          // the size the title drew at
    uint2 g_shown;          // the size it is shown at
    float2 g_jitter;        // of this frame, in drawn pixels
    float2 g_jitter_was;    // of the frame before
    float2 g_to_drawn;      // g_drawn / g_shown
    float2 g_to_shown;      // g_shown / g_drawn
    float2 g_vectors;       // takes the title's vectors to drawn pixels
    float2 g_texel_drawn;   // 1 / the size of the textures of the drawn size
    float2 g_texel_shown;   // 1 / the size of the past
    float g_fixed;          // above 0: the exposure, and nothing is measured
    float g_sharpness;      // 0 to 1
    uint g_fresh;           // nothing is known of the frame before
    float g_narrow;         // how fast a sample's word fades with the distance (exp2 of minus this, a drawn pixel away)
    float g_usual;          // a frame's word of a pixel on the average
    float g_grain;          // 0 to 1, another each frame
    float g_per_metre;      // the title's depth times this is one over the distance in metres
    uint g_camera;          // the way of the camera is known:
    float2 g_spare;
    row_major float4x4 g_to_was; // a place in this picture and one over its metres, (u, v, 1, 1 / m), to that of the frame before, times w
};

#if PASS != 0
// What PASS 0 found.
cbuffer Light : register(b1) {
    float g_exposure;       // colours times this go into the curve
    float g_exposure_was;   // in the frame before
    float2 g_light_rest;
};
#else
static const float g_exposure = 1.0;
static const float g_exposure_was = 1.0;
#endif

SamplerState s_near : register(s0);
SamplerState s_smooth : register(s1);

float largest(float3 c) { return max(c.r, max(c.g, c.b)); }

float3 to_work(float3 c) {
    c = min(max(c, 0.0) * g_exposure, 60000.0);
    c *= rcp(1.0 + largest(c));
    float side = 0.25 * (c.r + c.b);
    float mid = 0.5 * c.g;
    return float3(side + mid, 0.5 * (c.r - c.b), mid - side);
}

// The largest channel of a worked colour: it stays below 1, or the way back has no end.
float top(float3 w) { return max(w.x + w.z, w.x - w.z + abs(w.y)); }

float3 from_work(float3 w) {
    float rest = w.x - w.z;
    float3 c = max(float3(rest + w.y, w.x + w.z, rest - w.y), 0.0);
    return c * rcp(max(1.0 - largest(c), 1.0 / 16384.0) * g_exposure);
}

// The past was gathered with another exposure: what a worked colour is multiplied by for this frame's.
float brought(float3 w) {
    float r = g_exposure / g_exposure_was;
    return r / (1.0 + saturate(top(w)) * (r - 1.0));
}

#if PASS == 0

Texture2D<float4> t_colour : register(t0);
RWByteAddressBuffer u_light : register(u3);         // the exposure, that of the frame before, the two means that are followed
groupshared float2 g_part[64];

// A thousand places spread over the picture.
[numthreads(8, 8, 1)]
void main(uint3 id : SV_GroupThreadID, uint index : SV_GroupIndex) {
    float2 sum = 0.0;               // of the logarithms, and of the light itself
    [unroll]
    for (uint y = 0; y < 4; y++) {
        [unroll]
        for (uint x = 0; x < 4; x++) {
            float2 place = (float2(id.xy * 4 + uint2(x, y)) + 0.5) / 32.0;
            float3 c = t_colour[min(uint2(place * float2(g_drawn)), g_drawn - 1)].rgb;
            float light = min(max(0.25 * c.r + 0.5 * c.g + 0.25 * c.b, 1e-6), 60000.0);
            sum += float2(log2(light), light);
        }
    }
    g_part[index] = sum;
    GroupMemoryBarrierWithGroupSync();
    if (index != 0) {
        return;
    }
    float2 means = 0.0;
    [unroll]
    for (uint i = 0; i < 64; i++) {
        means += g_part[i];
    }
    means /= 1024.0;
    float4 was = asfloat(u_light.Load4(0));
    bool fresh = g_fresh != 0 || !(was.x > 0.0);
    // (More than four stops from one frame to the next is a cut, to black or from it, and no change of the light.)
    // (After a picture that was as good as black all over nothing is left to follow.)
    bool cut = fresh || was.z < -15.0 || abs(means.x - was.z) > 4.0;
    float level = cut ? means.x : lerp(was.z, means.x, LEVEL_FOLLOWS);
    // (Where much of the picture is black the rest would come to lie at the end of the curve. This mean is followed as
    // well: at night a lamp or two under the thousand places make most of it, and not the same ones in every frame.)
    float lit = cut ? log2(means.y) : lerp(was.w, log2(means.y), LEVEL_FOLLOWS);
    float wanted = g_fixed > 0.0 ? g_fixed : min(LEVEL * exp2(-level), 16.0 * exp2(-lit));
    float exposure = fresh || abs(log2(wanted / was.x)) > LEVEL_STEP ? wanted : was.x;
    u_light.Store4(0, asuint(float4(exposure, fresh ? exposure : was.x, level, lit)));
}

#elif PASS == 1

Texture2D<float4> t_colour : register(t0);
Texture2D<float> t_depth : register(t1);            // nearer is larger
Texture2D<float2> t_vectors : register(t2);
Texture2D<float> t_reactive : register(t3);
Texture2D<float> t_depth_was : register(t4);        // below 0: the pixel went with something nearer than what is in it
Texture2D<float4> t_middle_was : register(t5);
Texture2D<float> t_veil : register(t6);
RWTexture2D<float4> u_middle : register(u0);        // the neighbourhood's middle colour, luma's spread: over the last frames
RWTexture2D<float4> u_moved : register(u1);         // from here to where it was, in drawn pixels; chroma's spread; how far the past holds
RWTexture2D<float> u_depth : register(u2);

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    int2 at = int2(id.xy);
    int2 last = int2(g_drawn) - 1;
    if (any(at > last)) {
        return;
    }
    float own = t_depth[at];
    float nearest = own;
    int2 from = at;
    float3 sum = 0.0;
    float3 squares = 0.0;
    [unroll]
    for (int y = -1; y <= 1; y++) {
        [unroll]
        for (int x = -1; x <= 1; x++) {
            int2 q = clamp(at + int2(x, y), int2(0, 0), last);
            float w = (x == 0 ? 0.5 : 0.25) * (y == 0 ? 0.5 : 0.25);
            float3 c = to_work(t_colour[q].rgb);
            sum += c * w;
            squares += c * c * w;
            // (An edge through the nine crosses the four corners or the middle.)
            if (x != 0 && y != 0) {
                float d = t_depth[q];
                if (d > nearest) {
                    nearest = d;
                    from = q;
                }
            }
        }
    }
    float3 spread = sqrt(max(squares - sum * sum, 0.0));

    // Where the nearest thing of the neighbourhood was: its edge then moves as one with it.
    float2 moved = t_vectors[from] * g_vectors;
    if (!all(abs(moved) < 16384.0)) {
        moved = 0.0;
    }
    float2 apart_by = (t_vectors[at] * g_vectors - moved) * g_to_shown;
    bool borrowed = dot(apart_by, apart_by) > BORROWED_FROM * BORROWED_FROM;
    float2 scene = float2(at) + 0.5 - g_jitter + moved;
    float hold = 0.0;
    float same = 1.0;
    [branch]
    if (g_fresh == 0 && all(scene > 0.0) && all(scene < float2(g_drawn))) {
        float2 was = clamp(scene + g_jitter_was, 0.5, float2(g_drawn) - 1.0) * g_texel_drawn;
        // Hidden in the frame before: even the farthest of the four samples there was well before it.
        float4 d = t_depth_was.GatherRed(s_near, was);
        float4 there = abs(d);
        float then = nearest;
        float play = HIDDEN_METRES * g_per_metre * nearest;
        // What stands still in the world was as near as the camera's way tells, and may have come no nearer by itself: the
        // road behind a car's bumper is but a little farther away than that is.
        [branch]
        if (g_camera != 0) {
            float2 here = (float2(from) + 0.5 - g_jitter) / float2(g_drawn);
            float4 to = mul(float4(here, 1.0, nearest * g_per_metre), g_to_was);
            float2 other = (to.xy / to.z - here) * float2(g_drawn) - moved;
            if (to.z > 0.0 && dot(other, other) < STANDS * STANDS * (1.0 + dot(moved, moved) * STANDS_FAST * STANDS_FAST)) {
                then = to.w / (to.z * g_per_metre);
                play = 0.0;
            }
        }
        float ratio = min(min(there.x, there.y), min(there.z, there.w)) / max(then, 1e-9);
        hold = 1.0 - saturate((ratio - HIDDEN_FROM - play) * HIDDEN_FAST);
        // Or taken along by an edge that is gone by now: what was gathered there is the edge's.
        hold = !borrowed && any(d < 0.0) ? 0.0 : hold;
        hold *= 1.0 - min(saturate(t_reactive[at] * REACTIVE), REACTIVE_MOST);
        // The figures of the neighbourhood are gathered over the frames: a wire that this frame's samples all miss is in
        // them still, and what the scene's light changed shows as a middle that moved by more than its spread.
        float4 old = t_middle_was.SampleLevel(s_smooth, was, 0.0);
        float bring = brought(old.xyz);
        old.xyz *= bring;
        old.w *= bring * bring * g_exposure_was / g_exposure;
        float3 apart = sum - old.xyz;
        float2 far = float2(abs(apart.x), max(abs(apart.y), abs(apart.z)))
            / (float2(max(spread.x, old.w), max(max(spread.y, spread.z), CHROMA_OF_LUMA * old.w)) + CHANGE_FLOOR);
        same = saturate(SAME_FROM - SAME_FAST * max(far.x, far.y));
        float2 shift = moved * g_to_shown;
        float pace = saturate(sqrt(dot(shift, shift)) * SPEED_WIDE);
        float k = hold * same * lerp(MEMORY_STILL, MEMORY_MOVING, pace);
        float3 between = k * (1.0 - k) * apart * apart;
        spread.x = sqrt(lerp(spread.x * spread.x, old.w * old.w, k) + between.x);
        spread.yz = sqrt(spread.yz * spread.yz + between.yz);
        sum = lerp(sum, old.xyz, k);
        same *= 1.0 - saturate(t_veil[at] * VEILED);
    }
    u_middle[at] = float4(sum, spread.x);
    u_moved[at] = float4(moved, max(spread.y, spread.z), hold * lerp(SAME_KEEPS, 1.0, same));
    u_depth[at] = borrowed ? -max(own, 1e-6) : own;
}

#else

Texture2D<float4> t_colour : register(t0);
Texture2D<float4> t_middle : register(t1);
Texture2D<float4> t_moved : register(t2);
Texture2D<float4> t_past : register(t3);            // luma, chroma; how much is known of the pixel
RWTexture2D<float4> u_past : register(u0);
RWTexture2D<float4> u_shown : register(u1);

float4 past(float x, float y) {
    return t_past.SampleLevel(s_smooth, min(float2(x, y), float2(g_shown) - 0.5) * g_texel_shown, 0.0);
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    if (any(id.xy >= g_shown)) {
        return;
    }
    int2 at = int2(id.xy);
    float2 here = float2(at) + 0.5;
    int2 last = int2(g_drawn) - 1;
    float2 place = here * g_to_drawn + g_jitter;
    int2 own = clamp(int2(floor(place)), int2(0, 0), last);
    float2 inside = clamp(place, 0.5, float2(g_drawn) - 0.5) * g_texel_drawn;
    float4 moved = t_moved[own];
    float4 middle = t_middle.SampleLevel(s_smooth, inside, 0.0);
    float2 rest = t_moved.SampleLevel(s_smooth, inside, 0.0).zw;

    // The past, by a cubic filter over six pixels each way, as a cross of nine taps (the corners' share is left out): the
    // four pixels of Catmull-Rom's take more of the detail at each frame than the samples bring back. Where the picture
    // stands still the past is taken as it is, and only its neighbours are read, for the sharpening.
    float2 shift = moved.xy * g_to_shown;
    shift = dot(shift, shift) < 1.5e-5 ? float2(0.0, 0.0) : shift;
    float speed = sqrt(dot(shift, shift));
    float2 was = here + shift;
    float2 centre = floor(was - 0.5) + 0.5;
    float2 f = was - centre;
    float2 v = 1.0 - f;
    float2 rise = f * v * v;
    float2 fall = f * v * f;
    float2 w2 = 1.0 - f * f * (3.0 - 2.0 * f) + KEEN * fall;
    float2 w3 = f * f * (3.0 - 2.0 * f) + KEEN * rise;
    float2 w23 = w2 + w3;
    float2 c = centre + w3 / w23;
    bool still = speed == 0.0;
    float2 far = still ? 1.0 : 2.0;
    float4 mid = past(c.x, c.y);
    float3 up = past(c.x, centre.y - 1.0).xyz;
    float3 left = past(centre.x - 1.0, c.y).xyz;
    float3 right = past(centre.x + far.x, c.y).xyz;
    float3 down = past(c.x, centre.y + far.y).xyz;
    float3 then = mid.xyz;
    [branch]
    if (!still) {
        float2 w1 = -KEEN * rise - KEEN_FAR * fall;
        float2 w4 = -KEEN * fall - KEEN_FAR * rise;
        then = mid.xyz * (w23.x * w23.y) + up * (w1.y * w23.x) + left * (w1.x * w23.y) + right * (w4.x * w23.y) + down * (w4.y * w23.x)
            + past(centre.x - 2.0, c.y).xyz * (KEEN_FAR * rise.x * w23.y) + past(centre.x + 3.0, c.y).xyz * (KEEN_FAR * fall.x * w23.y)
            + past(c.x, centre.y - 2.0).xyz * (KEEN_FAR * rise.y * w23.x) + past(c.x, centre.y + 3.0).xyz * (KEEN_FAR * fall.y * w23.x);
        then /= w23.x + w23.y - w23.x * w23.y;
    }
    [branch]
    if (g_exposure != g_exposure_was) {
        mid.xyz *= brought(mid.xyz);
        up *= brought(up);
        left *= brought(left);
        right *= brought(right);
        down *= brought(down);
        then *= brought(then);
    }
    float2 near_side = 1.0 + f;
    float2 far_side = far - f;
    // Its negative shares may not build a halo of their own, frame upon frame.
    float3 least = min(min(min(up, down), min(left, right)), mid.xyz);
    float3 most = max(max(max(up, down), max(left, right)), mid.xyz);
    float3 play = (most - least) * RING;
    then = clamp(then, least - play, most + play);

    bool there = g_fresh == 0 && all(was > 0.0) && all(was < float2(g_shown));
    float held = min(moved.w, rest.y);
    float known = there ? mid.w * held : 0.0;

    // This frame's samples around the place, each with a word that fades with its distance.
    float trust = saturate(known / (g_usual * TRUST_FRAMES));
    float3 now;
    float news;
    float seen;
    [branch]
    if (trust >= 1.0 && g_to_shown.x * g_to_shown.y >= ONE_FROM) {
        float2 off = place - (float2(own) + 0.5);
        now = to_work(t_colour[own].rgb);
        news = exp2(-g_narrow * dot(off, off));
        seen = top(now);
    } else {
        float2 base = floor(place - 0.5);
        float2 g = place - 0.5 - base;
        int2 a = clamp(int2(base), int2(0, 0), last);
        int2 b = clamp(int2(base) + 1, int2(0, 0), last);
        float3 s0 = to_work(t_colour[int2(a.x, a.y)].rgb);
        float3 s1 = to_work(t_colour[int2(b.x, a.y)].rgb);
        float3 s2 = to_work(t_colour[int2(a.x, b.y)].rgb);
        float3 s3 = to_work(t_colour[int2(b.x, b.y)].rgb);
        float2 wx = exp2(-g_narrow * float2(g.x * g.x, (1.0 - g.x) * (1.0 - g.x)));
        float2 wy = exp2(-g_narrow * float2(g.y * g.y, (1.0 - g.y) * (1.0 - g.y)));
        float4 narrow = float4(wx.x * wy.x, wx.y * wy.x, wx.x * wy.y, wx.y * wy.y);
        news = dot(narrow, 1.0);
        float4 smooth = float4((1.0 - g.x) * (1.0 - g.y), g.x * (1.0 - g.y), (1.0 - g.x) * g.y, g.x * g.y);
        float4 w = lerp(smooth, narrow / max(news, 1e-6), trust);
        now = s0 * w.x + s1 * w.y + s2 * w.z + s3 * w.w;
        // The title draws hair and the like as every other pixel, for the frames to fill in. Without them the smoothed
        // neighbourhood is nearer to what is meant than the pattern: an edge has none, a chequerboard only that.
        float4 l = float4(s0.x, s1.x, s2.x, s3.x);
        float range = max(max(l.x, l.y), max(l.z, l.w)) - min(min(l.x, l.y), min(l.z, l.w));
        float chequer = abs(l.x - l.y - l.z + l.w) / (2.0 * range + 0.01);
        now = lerp(now, middle.xyz, saturate((chequer - CHEQUER_FROM) / (1.0 - CHEQUER_FROM)) * CHEQUER * (1.0 - trust));
        news = lerp(max(news, g_usual * FIRST_FRAMES), news, trust);
        seen = max(max(top(s0), top(s1)), max(top(s2), top(s3)));
    }
    // One sample far over all that was seen around it, frame upon frame, is a spark: it is held back.
    float spark = middle.x + middle.w * SPARK + 0.02;
    now *= spark / max(now.x, spark);

    // What of the past the neighbourhood can bear out: near its middle, by its spread.
    float same = saturate((held - SAME_KEEPS) / (1.0 - SAME_KEEPS));
    float wide = lerp(WIDE_CHANGED, lerp(WIDE_STILL, WIDE_MOVING, saturate(speed * SPEED_WIDE)), same);
    float3 reach = float3(middle.w, max(rest.x, CHROMA_OF_LUMA * middle.w).xx) * wide + REACH_FLOOR;
    float3 borne = clamp(then, middle.xyz - reach, middle.xyz + reach);
    known *= rcp(1.0 + abs(then.x - borne.x) / (reach.x + FORGET_FLOOR) * FORGET);
    float2 between = 4.0 * f * (1.0 - f);
    float frames = lerp(MOST_STILL / g_usual, FRAMES_BLURRED, saturate(max(between.x, between.y)));
    frames = min(frames, lerp(MOST_STILL / g_usual, FRAMES_FAST, saturate(speed * SPEED_FAST)));
    known = min(known, frames * g_usual);

    float all_known = known + news;
    float3 is = lerp(borne, now, news / all_known);
    // Never much brighter than the brightest that was seen: near 1 the way back from the curve has no end.
    float roof = max(seen, top(mid.xyz));
    roof += 0.25 * max(1.0 - roof, 0.0);
    is.x -= max(top(is) - roof, 0.0);
    float grain = frac(52.9829189 * frac(dot(float2(at) + g_grain * 357.6, float2(0.06711056, 0.00583715))));
    u_past[at] = float4(is * (1.0 + grain * GRAIN), all_known);

    // Sharper by the past's curvature around the pixel: its neighbours lie so far to the two sides.
    float2 bend = 2.0 * (float2(left.x, up.x) / near_side + float2(right.x, down.x) / far_side) / (near_side + far_side)
        - 2.0 * mid.x / (near_side * far_side);
    float low = min(least.x, is.x);
    float high = max(most.x, is.x);
    float margin = (high - low) * OVERSHOOT;
    float amount = (g_sharpness * SHARPER + SHARPER_MOVING * saturate(speed * SPEED_WIDE)) * saturate(known / (g_usual * TRUST_FRAMES));
    float sharp = clamp(is.x - (bend.x + bend.y) * amount, low - margin, high + margin);
    sharp -= max(top(float3(sharp, is.yz)) - roof, 0.0);
    u_shown[at] = float4(from_work(float3(sharp, is.yz)), 1.0);
}

#endif
