// TENSOR: the layer's own upscaler (light.rs), three compute programs: PASS 0, one group, measures how bright the picture
// is; PASS 1 runs at the size the title draws at, PASS 2 at the size it is shown at. The bench tries them outside of the
// game on recorded frames, so nothing here knows of the layer.
//
// The place x of the scene, in drawn pixels, lies at x + g_jitter in the picture the title drew; pixel i of that picture
// is the scene at i + 0.5 - g_jitter. Colours are worked on as luma and chroma of c / (1 + the largest channel of c),
// so that one very bright sample does not outweigh the rest.

// 1: PASS 1 writes the title's samples down in the numbers PASS 2 works in, for that to take by the card's own filter: the
// words of the four samples around a place are those of its two directions multiplied, and so is what the filter gives them.
// PASS 1 itself works each pixel once for its group. (On a GTX 1650 from 1120x624 to 1920x1080 0.95 ms and not 1.15 for
// the two; no more than 1 of 10,000 pixels differs by over 2 of 255.)
#ifndef WORKED
#define WORKED 1
#endif

// 1: thin things (wires, a fence, leaves, hair) keep their past in motion, the ground's is not pulled along, and lone samples
// are taken out where nothing is known. 0: as it was before.
#ifndef THIN
#define THIN 1
#endif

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
#ifndef SLOPE_PLAY
#define SLOPE_PLAY 0.01         // a corner is another thing's where it is this share nearer than the plane from the corner across
#endif
#ifndef LENT_KEEPS
#define LENT_KEEPS 0.5          // what is left of a past that was gathered by the motion of an edge that is gone by now,
#endif
#ifndef LENT_FROM
#define LENT_FROM 1.0           // and nothing of it where the neighbourhood's middle moved by this many spreads
#endif
#ifndef SPECK_FROM
#define SPECK_FROM 0.9          // a sample so many spreads off its neighbourhood's middle begins to be a lone one,
#endif
#ifndef SPECK_FAST
#define SPECK_FAST 2.5          // how fast it does,
#endif
#ifndef SPECK_KNOWN
#define SPECK_KNOWN 1.0         // and how much of the past keeps it as it is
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
// 1: only what lasts for two frames changed the scene. A roof's edge or a gutter thinner than a drawn pixel is hit by the
// jitter in one frame and missed in the next: that let go of the past each time, and it flashed.
#ifndef TWICE
#define TWICE 1
#endif
#ifndef TWICE_FROM
#define TWICE_FROM 0.5          // the neighbourhood's middle moved by so many spreads: it may have changed,
#endif
#ifndef TWICE_MOST
#define TWICE_MOST 4.0          // and by so many: it did, nothing that is two pixels thin moves it by more than two
#endif
#ifndef TWICE_SPEED
#define TWICE_SPEED 1.0         // up to so many shown pixels a frame; at one more a change counts at once, as shadows drawn along do
#endif
#ifndef TWICE_OF
#define TWICE_OF 3              // of the four pixels around the place in the frame before so many had it too
#endif
#ifndef STOOD_STILL
#define STOOD_STILL 0.03        // shown pixels a frame: what stood so still before a pixel and is gone was missed, not taken away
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
#if THIN
#define SHARPER_MOVING 0.0      // (what was added for the past's blur in motion made flecks of thin bars above all)
#else
#define SHARPER_MOVING 0.08     // what is added for the past's blur in motion
#endif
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
    float2 g_spare;         // x: above 0, what is no number is taken for black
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

// A sample that is no number: one of them made black would be a hole in the picture, and in the frames after. (Asked of the
// bits, the compiler may take a comparison for always true. What is over all numbers is a colour: the sun is.)
bool lost(float3 c) { return g_spare.x <= 0.0 && any((asuint(c) & 0x7FFFFFFF) > 0x7F800000); }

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
// Below 0: the pixel went with something nearer than what is in it. Its last bits: it stood still; its neighbourhood's middle
// moved up, down or in its colours (1, 2, 3 in the next two).
Texture2D<float> t_depth_was : register(t4);
Texture2D<float4> t_middle_was : register(t5);
Texture2D<float> t_veil : register(t6);
RWTexture2D<float4> u_middle : register(u0);        // the neighbourhood's middle colour, luma's spread: over the last frames
RWTexture2D<float4> u_moved : register(u1);         // from here to where it was, in drawn pixels; chroma's spread; how far the past holds
RWTexture2D<float> u_depth : register(u2);
#if WORKED
RWTexture2D<float4> u_worked : register(u4);        // this frame's sample, worked, and its largest channel

// The group's pixels and those around them: worked once, and not once for each of the nine that look at them.
groupshared float4 g_work[100];                     // w: it is a number
groupshared float g_deep[100];

void take(uint2 group, uint k) {
    int2 q = clamp(int2(group * 8) + int2(k % 10, k / 10) - 1, int2(0, 0), int2(g_drawn) - 1);
    float3 c = t_colour[q].rgb;
    g_work[k] = float4(to_work(c), lost(c) ? 0.0 : 1.0);
    g_deep[k] = t_depth[q];
}
#endif

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID, uint3 group : SV_GroupID, uint3 inside : SV_GroupThreadID, uint index : SV_GroupIndex) {
    int2 at = int2(id.xy);
    int2 last = int2(g_drawn) - 1;
#if WORKED
    take(group.xy, index);
    if (index < 36) {
        take(group.xy, index + 64);
    }
    GroupMemoryBarrierWithGroupSync();
    uint middle = (inside.y + 1) * 10 + inside.x + 1;
#endif
    if (any(at > last)) {
        return;
    }
#if WORKED
    float own = g_deep[middle];
#else
    float own = t_depth[at];
#endif
    float nearest = own;
    int2 from = at;
    float3 sum = 0.0;
    float3 squares = 0.0;
    float whole = 0.0;
    float4 mine = 0.0;
    [unroll]
    for (int y = -1; y <= 1; y++) {
        [unroll]
        for (int x = -1; x <= 1; x++) {
            int2 q = clamp(at + int2(x, y), int2(0, 0), last);
            float w = (x == 0 ? 0.5 : 0.25) * (y == 0 ? 0.5 : 0.25);
#if WORKED
            uint k = middle + y * 10 + x;
            float3 c = g_work[k].xyz;
            float counts = g_work[k].w * w;
#else
            float3 c = t_colour[q].rgb;
            float counts = lost(c) ? 0.0 : w;
            c = to_work(c);
#endif
            sum += c * counts;
            squares += c * c * counts;
            whole += counts;
            if (x == 0 && y == 0) {
                mine = float4(c, counts);
            }
            // (An edge through the nine crosses the four corners or the middle.)
            if (x != 0 && y != 0) {
#if WORKED
                float d = g_deep[k];
#else
                float d = t_depth[q];
#endif
                if (d > nearest) {
                    nearest = d;
                    from = q;
                }
            }
        }
    }
    // (The nine words make 1, and without what is no number are made to.)
    sum /= max(whole, 0.01);
    squares /= max(whole, 0.01);
    float3 spread = sqrt(max(squares - sum * sum, 0.0));
#if WORKED && THIN
    // The hair on an arm is drawn as single pixels here and there, for the frames to make one of them: how much this sample
    // is one that nothing around it is like, and what is around it.
    float lone = saturate((abs(mine.x - sum.x) / (spread.x + 0.005) - SPECK_FROM) * SPECK_FAST);
    float3 round_it = (sum * whole - mine.xyz * mine.w) / max(whole - mine.w, 0.01);
    lone *= whole > 0.9 ? 1.0 : 0.0;
#endif

#if THIN
    // The road is nearer in the row below as well, and is no edge for that: with the motion of that row its past crept away
    // from it by a tenth of a pixel a frame. On one plane the corners across from each other lie as far to the two sides.
    if (any(from != at)) {
#if WORKED
        int2 step_to = from - at;
        float across = g_deep[middle - step_to.y * 10 - step_to.x];
#else
        float across = t_depth[clamp(2 * at - from, int2(0, 0), last)];
#endif
        if (nearest + across < own * (2.0 + SLOPE_PLAY)) {
            nearest = own;
            from = at;
        }
    }
#endif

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
    uint mark = 0;
    float2 shift = moved * g_to_shown;
    float speed = sqrt(dot(shift, shift));
    [branch]
    if (g_fresh == 0 && all(scene > 0.0) && all(scene < float2(g_drawn))) {
        float2 was = clamp(scene + g_jitter_was, 0.5, float2(g_drawn) - 1.0) * g_texel_drawn;
        // Hidden in the frame before: even the farthest of the four samples there was well before it.
        float4 d = t_depth_was.GatherRed(s_near, was);
        uint4 kept = f32tof16(abs(d));
        float4 there = f16tof32(kept & ~7u);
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
#if TWICE
        hold = speed < STOOD_STILL && all((kept & 1) != 0) ? 1.0 : hold;
#endif
        // Or taken along by an edge that is gone by now: what was gathered there is the edge's.
        bool lent = !borrowed && any(d < 0.0);
#if !THIN
        hold = lent ? 0.0 : hold;
#endif
        hold *= 1.0 - min(saturate(t_reactive[at] * REACTIVE), REACTIVE_MOST);
        // The figures of the neighbourhood are gathered over the frames: a wire that this frame's samples all miss is in
        // them still, and what the scene's light changed shows as a middle that moved by more than its spread.
        float4 old = t_middle_was.SampleLevel(s_smooth, was, 0.0);
        float bring = brought(old.xyz);
        old.xyz *= bring;
        old.w *= bring * bring * g_exposure_was / g_exposure;
        if (whole == 0.0) {
            // Not one of the nine is a number: it stays what it was.
            sum = old.xyz;
            spread.x = old.w;
        }
        float3 apart = sum - old.xyz;
        float2 far = float2(abs(apart.x), max(abs(apart.y), abs(apart.z)))
            / (float2(max(spread.x, old.w), max(max(spread.y, spread.z), CHROMA_OF_LUMA * old.w)) + CHANGE_FLOOR);
        same = saturate(SAME_FROM - SAME_FAST * max(far.x, far.y));
        float doubt = 0.0;
#if TWICE
        mark = max(far.x, far.y) < TWICE_FROM ? 0 : far.y > far.x ? 3 : apart.x > 0.0 ? 1 : 2;
        [flatten]
        if (dot(float4(((kept >> 1) & 3) == mark), 1.0) < float(TWICE_OF)) {
            doubt = same;
            same = max(same, saturate(TWICE_MOST - max(far.x, far.y)) * saturate(TWICE_SPEED + 1.0 - speed));
            doubt = same - doubt;
        }
#endif
#if THIN
        // (Behind a fence, between leaves and in hair every pixel is beside such an edge every other frame, and would never
        // know anything. There the neighbourhood is what it was, behind a car that drove on it is not.)
        hold *= lent ? LENT_KEEPS * saturate(LENT_FROM - max(far.x, far.y)) : 1.0;
#endif
        float pace = saturate(speed * SPEED_WIDE);
        // (Until it is known the figures stay as they were, for the next frame to be held against.)
        float k = hold * lerp(same * lerp(MEMORY_STILL, MEMORY_MOVING, pace), 1.0, doubt);
        float3 between = k * (1.0 - k) * apart * apart;
        spread.x = sqrt(lerp(spread.x * spread.x, old.w * old.w, k) + between.x);
        spread.yz = sqrt(spread.yz * spread.yz + between.yz);
        sum = lerp(sum, old.xyz, k);
        same *= 1.0 - saturate(t_veil[at] * VEILED);
    }
#if WORKED
    // (What is no number is taken for the middle of its neighbourhood.)
    float3 known = mine.w > 0.0 ? mine.xyz : sum;
#if THIN
    known = lerp(known, round_it, lone * saturate(1.0 - hold * lerp(SAME_KEEPS, 1.0, same) * SPECK_KNOWN));
#endif
    u_worked[at] = float4(known, top(known));
#endif
    u_middle[at] = float4(sum, spread.x);
    u_moved[at] = float4(moved, max(spread.y, spread.z), hold * lerp(SAME_KEEPS, 1.0, same));
    float deep = f16tof32((f32tof16(borrowed ? max(own, 1e-6) : own) & ~7u) | (speed < STOOD_STILL ? 1 : 0) | (mark << 1));
    u_depth[at] = borrowed ? -deep : deep;
}

#else

Texture2D<float4> t_colour : register(t0);
Texture2D<float4> t_middle : register(t1);
Texture2D<float4> t_moved : register(t2);
Texture2D<float4> t_past : register(t3);            // luma, chroma; how much is known of the pixel
Texture2D<float4> t_worked : register(t4);
RWTexture2D<float4> u_past : register(u0);
RWTexture2D<float4> u_shown : register(u1);

float3 sample_of(int2 at, float3 instead) {
    float3 c = t_colour[at].rgb;
    return lost(c) ? instead : to_work(c);
}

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
#if WORKED
    [branch]
    if (trust >= 1.0 && g_to_shown.x * g_to_shown.y >= ONE_FROM) {
        float2 off = place - (float2(own) + 0.5);
        float4 one = t_worked[own];
        now = one.xyz;
        news = exp2(-g_narrow * dot(off, off));
        seen = one.w;
    } else {
        float2 base = floor(place - 0.5);
        float2 g = place - 0.5 - base;
        float2 near_word = exp2(-g_narrow * g * g);
        float2 far_word = exp2(-g_narrow * (1.0 - g) * (1.0 - g));
        float2 words = near_word + far_word;
        news = words.x * words.y;
        float2 corner = (base + 1.0) * g_texel_drawn;
        float4 tops = t_worked.GatherAlpha(s_smooth, corner);
        seen = max(max(tops.x, tops.y), max(tops.z, tops.w));
        // Between the pixels' middles, as far over as the words are to each other.
        float2 narrow = (base + 0.5 + far_word / words) * g_texel_drawn;
        now = t_worked.SampleLevel(s_smooth, narrow, 0.0).xyz;
        [branch]
        if (trust < 1.0) {
            now = lerp(t_worked.SampleLevel(s_smooth, inside, 0.0).xyz, now, trust);
            // The title draws hair and the like as every other pixel, for the frames to fill in. Without them the smoothed
            // neighbourhood is nearer to what is meant than the pattern: an edge has none, a chequerboard only that.
            float4 l = t_worked.GatherRed(s_smooth, corner);
            float range = max(max(l.x, l.y), max(l.z, l.w)) - min(min(l.x, l.y), min(l.z, l.w));
            float chequer = abs(l.x - l.y + l.z - l.w) / (2.0 * range + 0.01);
            now = lerp(now, middle.xyz, saturate((chequer - CHEQUER_FROM) / (1.0 - CHEQUER_FROM)) * CHEQUER * (1.0 - trust));
            news = lerp(max(news, g_usual * FIRST_FRAMES), news, trust);
        }
    }
#else
    [branch]
    if (trust >= 1.0 && g_to_shown.x * g_to_shown.y >= ONE_FROM) {
        float2 off = place - (float2(own) + 0.5);
        now = sample_of(own, middle.xyz);
        news = exp2(-g_narrow * dot(off, off));
        seen = top(now);
    } else {
        float2 base = floor(place - 0.5);
        float2 g = place - 0.5 - base;
        int2 a = clamp(int2(base), int2(0, 0), last);
        int2 b = clamp(int2(base) + 1, int2(0, 0), last);
        float3 s0 = sample_of(int2(a.x, a.y), middle.xyz);
        float3 s1 = sample_of(int2(b.x, a.y), middle.xyz);
        float3 s2 = sample_of(int2(a.x, b.y), middle.xyz);
        float3 s3 = sample_of(int2(b.x, b.y), middle.xyz);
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
#endif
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
