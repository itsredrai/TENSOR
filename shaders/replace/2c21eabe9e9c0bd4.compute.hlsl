// 2c21eabe9e9c0bd4, compute: CS_AdvectFromParentStep: one step of the wind's fluid solver around the player, a finer
// grid inside its parent. Per cell: the wind the emitters and the ground ask for, the curl's push, the velocity carried
// along by itself, and the damping by what stands in the cell.
//
// Interface (matches translation 1:1):
// - b0, space0: UserData (8 dwords): ud[1].x = table 0, ud[1].y = table 1
// - t252, space1: descriptor table slot lists; t253, space1: per-slot raw buffer view byte shifts
// - s0-s3, space0: immediate static samplers
// - table 0: +0 the wind's settings (raw), +192 the emitters (raw, 144 bytes each), +480 the ground's height
// - table 1: +0 the step's settings (raw), +32 the parent's velocity, +64 what stands in the cell, +96 the velocity,
//   +128 the curl's length, +160 noise, +192 out velocity, +224 out curl's length, +256 out what stands in the cell
//
// Against the translation:
// - a group reads its emitters once, into group memory (the translation read each of an emitter's 26 numbers for each
//   cell, one after the other): this is most of what is won
// - the other constants are read four dwords at a time, the parent's placement once
// - an emitter that gives nothing this high over the ground is left before its texture is looked at
// - the seven looks at a cell or at the parent beside it are one function

cbuffer UserData : register(b0, space0)
{
    uint4 ud[2];
};

ByteAddressBuffer t_tables : register(t252, space1);
ByteAddressBuffer t_shifts : register(t253, space1);

SamplerState s0 : register(s0, space0);
SamplerState s1 : register(s1, space0);
SamplerState s2 : register(s2, space0);
SamplerState s3 : register(s3, space0);

static const uint HEAP_VIEW_SLOT = 606783u;
static const uint LAST_VIEW_SLOT = 606782u;
static const uint NULL_VIEW_SLOT = 999999u;
static const uint SHIFT_MAX_SLOT = 2097151u;
static const uint RAW_MAX_OFFSET = 2147483584u;

// The console's multiplication: 0 times anything is 0.
float mul0(float a, float b)
{
    return ((a == 0.0f) | (b == 0.0f)) ? 0.0f : a * b;
}

float3 mul0(float a, float3 b)
{
    return float3(mul0(a, b.x), mul0(a, b.y), mul0(a, b.z));
}

float fract_below_1(float x)
{
    return min(frac(x), 0.99999994f);
}

ByteAddressBuffer raw_of(uint word, out uint base)
{
    const bool in_heap = (word >> 31u) != 0u;
    base = in_heap ? (word << 4u) : t_shifts.Load4(min(word, SHIFT_MAX_SLOT) << 2u).x;
    ByteAddressBuffer b = ResourceDescriptorHeap[min(in_heap ? HEAP_VIEW_SLOT : word, NULL_VIEW_SLOT)];
    return b;
}

Texture3D<float4> volume(uint word)
{
    Texture3D<float4> t = ResourceDescriptorHeap[min(word, NULL_VIEW_SLOT)];
    return t;
}

// Where the parent's grid lies, and this step's own in it.
struct Place
{
    float cell, per_cell;         // the size of a cell and one over it
    float3 origin;                // of the grid the cell indices count in
    uint3 dims;
    float3 parent_origin, parent_per_size;
    float parent_per_cell;
};

// The parent's velocity at a place in this grid's cells.
float4 parent_at(Texture3D<float4> parent, Place g, float3 cells)
{
    return parent.SampleLevel(s3, g.parent_per_size * (g.parent_per_cell * (mad(g.cell, cells, g.origin) - g.parent_origin)), 0.0f);
}

// A cell's velocity and its curl's length; outside of the grid the parent's velocity and no curl.
float4 beside(Texture3D<float4> velocity, Texture3D<float4> curl, Texture3D<float4> parent, Place g, int3 c)
{
    float4 r;
    [branch]
    if (all(uint3(c) < g.dims))
    {
        r = float4(velocity.Load(int4(c, 0)).xyz, curl.Load(int4(c, 0)).x);
    }
    else
    {
        r = float4(parent_at(parent, g, 0.5f + float3(c)).xyz, 0.0f);
    }
    return r;
}

// The first emitters, nine rows each, read once a group by all its threads. (What lies behind the last emitter is read and
// not used; past the view's end the card gives 0.)
static const uint KEPT = 14u;
groupshared float4 g_rows[128];

float4 emitter_row(ByteAddressBuffer emitters, uint e, uint i, uint row)
{
    float4 v;
    [branch]
    if (i < KEPT)
    {
        v = g_rows[i * 9u + row];
    }
    else
    {
        v = asfloat(emitters.Load4(min(e + i * 144u, RAW_MAX_OFFSET - 144u) + row * 16u));
    }
    return v;
}

[WaveSize(32)]
[numthreads(4, 4, 4)]
void main(uint3 cell : SV_DispatchThreadID, uint thread : SV_GroupIndex)
{
    const uint t0 = (ud[1].x >> 5u) << 2u, t1 = (ud[1].y >> 5u) << 2u;
    const uint4 list1 = t_tables.Load4(t1), list1b = t_tables.Load4(t1 + 16u);
    const uint list0 = t_tables.Load4(t0).x;

    uint p;
    ByteAddressBuffer own = raw_of(list1.x, p);
    const float4 p0 = asfloat(own.Load4(p)), p16 = asfloat(own.Load4(p + 16u)), p32 = asfloat(own.Load4(p + 32u));
    const float4 p48 = asfloat(own.Load4(p + 48u)), p64 = asfloat(own.Load4(p + 64u)), p112 = asfloat(own.Load4(p + 112u));
    const float4 p128 = asfloat(own.Load4(p + 128u)), p144 = asfloat(own.Load4(p + 144u)), p160 = asfloat(own.Load4(p + 160u));
    const float4 p176 = asfloat(own.Load4(p + 176u)), p192 = asfloat(own.Load4(p + 192u)), p208 = asfloat(own.Load4(p + 208u));
    const float4 p224 = asfloat(own.Load4(p + 224u)), p240 = asfloat(own.Load4(p + 240u)), p256 = asfloat(own.Load4(p + 256u));
    const uint p308 = own.Load4(p + 308u).x;

    const float dt = p0.x, size = p160.z;
    const float3 at = 0.5f + float3(cell);
    const float3 pos = mad(size, at, float3(p112.zw, p128.x));

    // The grid of the last step: this one moved against it by whole cells.
    Place g;
    g.cell = p256.z;
    g.per_cell = p256.w;
    g.origin = float3(p224.y, p224.z, p224.w);
    g.dims = asuint(p240.xyz);
    g.parent_origin = float3(p32.y, p32.z, p32.w);
    g.parent_per_size = float3(p48.w, p64.x, p64.y);
    g.parent_per_cell = p64.w;
    const float3 per_dims = float3(p240.w, p256.x, p256.y);
    const int3 c = int3(floor(g.per_cell * (pos - float3(p208.z, p208.w, p224.x))));

    Texture3D<float4> noise_tex = volume(list1b.y);
    const float3 noise_at = p176.z * mad(at, 1.0f / float3(asuint(p144.xyz) - 1u), float3(p0.w, p16.x, p16.y));
    const float noise = noise_tex.SampleLevel(s0, noise_at, 0.0f).x;

    uint w;
    ByteAddressBuffer wind = raw_of(list0, w);

    uint e;
    ByteAddressBuffer emitters = raw_of(t_tables.Load4(t0 + 24u).x, e);
    g_rows[thread] = asfloat(emitters.Load4(e + thread * 16u));
    g_rows[thread + 64u] = asfloat(emitters.Load4(e + thread * 16u + 1024u));
    GroupMemoryBarrierWithGroupSync();

    // What the wind should be here: the emitters', the usual one, turned along the ground near it.
    float3 wanted = 0.0f;
    [branch]
    if ((asuint(p0.y) & 1u) == 0u)
    {
        const uint emitters_count = wind.Load4(w).x;
        const float4 w160 = asfloat(wind.Load4(w + 160u)), w176 = asfloat(wind.Load4(w + 176u)), w224 = asfloat(wind.Load4(w + 224u));
        const float4 w240 = asfloat(wind.Load4(w + 240u)), w256 = asfloat(wind.Load4(w + 256u)), w272 = asfloat(wind.Load4(w + 272u));

        Texture2D<float4> ground = ResourceDescriptorHeap[min(t_tables.Load4(t0 + 60u).x, NULL_VIEW_SLOT)];
        uint2 ground_dims;
        ground.GetDimensions(ground_dims.x, ground_dims.y);
        const float2 ground_at = float2(w256.y * (pos.x - w224.w), mad(-(pos.y - w240.x), w256.z, 1.0f));
        const float4 h = ground.Gather(s1, ground_at);
        const float fx = fract_below_1(mad(float(ground_dims.x), ground_at.x, -0.5f)), fy = fract_below_1(mad(float(ground_dims.y), ground_at.y, -0.5f));
        const float up_x = w272.y, step_2 = w272.x + w272.x;
        const float low = mad(h.z - h.w, fx, h.w);
        const float height = mad(w256.x, mad(mad(h.y - h.x, fx, h.x) - low, fy, low), w240.y);
        const float slope_x = step_2 * mad(mad(up_x, h.y, mad(-up_x, h.z - h.w, -(up_x * h.x))), fy, up_x * (h.z - h.w));
        const float slope_y = (w256.w * -2.0f) * mad(up_x * ((h.y - h.z) - (h.x - h.w)), fx, up_x * (h.x - h.w));
        const float slope_z = step_2 * (w256.w + w256.w);
        const float per_len = rsqrt(mad(slope_z, slope_z, mad(slope_x, slope_x, slope_y * slope_y)));
        const float3 n = mul0(per_len, float3(slope_x, slope_y, -slope_z));

        float3 sum = 0.0f;
        if (emitters_count != 0u)
        {
            [loop]
            for (uint i = 0u; i < min(emitters_count, 4096u); i++)
            {
                const float4 e48 = emitter_row(emitters, e, i, 3u);
                const float above = saturate(((pos.z - height) - e48.z) * e48.w);
                [branch]
                if (above < 1.0f)
                {
                    const float4 e0 = emitter_row(emitters, e, i, 0u), e16 = emitter_row(emitters, e, i, 1u), e32 = emitter_row(emitters, e, i, 2u);
                    const float4 e64 = emitter_row(emitters, e, i, 4u), e80 = emitter_row(emitters, e, i, 5u), e96 = emitter_row(emitters, e, i, 6u);
                    const float4 e112 = emitter_row(emitters, e, i, 7u), e128 = emitter_row(emitters, e, i, 8u);
                    const uint kind = asuint(e128.z);
                    Texture2D<float4> shape = ResourceDescriptorHeap[min(asuint(e128.w) & 0x7ffffffu, LAST_VIEW_SLOT)];
                    const float2 uv = float2(e16.z * (pos.x - e0.x), mad(-(pos.y - e0.y), e16.w, 1.0f));
                    const float3 s = shape.SampleLevel(s2, uv, e128.y * (pos.z - e0.z)).xyz;
                    float3 v = mad(saturate((s - e64.xyz) * e80.xyz), e112.xyz, e96.xyz);
                    if ((kind == 1u) | (kind == 2u))
                    {
                        const float flat_len = mad(v.x, v.x, v.y * v.y), len = kind == 2u ? mad(v.z, v.z, flat_len) : flat_len;
                        const float per = 0.0000999999975f < len ? rsqrt(len) : 0.0f;
                        v = float3(mul0(per, v.x), mul0(per, v.y), kind == 2u ? mul0(per, v.z) : v.z);
                    }
                    const float below = saturate((e48.x + (height - pos.z)) * e48.y);
                    const float flat_push = 0.0f < above ? e32.z * above : e32.y * below;
                    sum = mad(float3(flat_push * v.x, flat_push * v.y, (e32.w * v.z) * (1.0f - max(above, below))), e128.x, sum);
                }
            }
        }

        const float3 v = sum + w160.xyz * mad(w176.y - w176.x, saturate(w160.w * pos.z), w176.x);
        const float into = -mad(n.z, v.z, mad(n.x, v.x, n.y * v.y));
        const float3 along = mad(n, into, v);
        const float along_len = mad(along.z, along.z, mad(along.x, along.x, along.y * along.y));
        float3 turned = 0.0f;
        if (0.00100000005f < along_len)
        {
            turned = mul0(rsqrt(along_len), along) * sqrt(mad(v.z, v.z, mad(v.y, v.y, v.x * v.x)));
        }
        const float near_ground = w224.z * saturate((w224.x + (height - pos.z)) * w224.y);
        wanted = mad(near_ground, turned - v, v);
    }
    const float4 w0 = asfloat(wind.Load4(w + 8u)), w24 = asfloat(wind.Load4(w + 24u));
    const float wanted_scale = asfloat(wind.Load4(w + 280u).x);

    Texture3D<float4> parent = volume(list1.y), velocity = volume(list1.w), curl = volume(list1b.x);

    // The cell as the last step left it.
    float3 v0;
    uint standing = 0u;
    [branch]
    if (all(uint3(c) < g.dims))
    {
        v0 = velocity.Load(int4(c, 0)).xyz;
        [branch]
        if ((p308 & 0x40000000u) != 0u)
        {
            Texture3D<float4> stands = volume(list1.z);
            standing = asuint(stands.Load(int4(c, 0)).x);
        }
    }
    else
    {
        v0 = parent_at(parent, g, 0.5f + float3(c)).xyz;
    }

    // The curl and its push towards where there is more of it.
    const float4 xm = beside(velocity, curl, parent, g, c + int3(-1, 0, 0)), xp = beside(velocity, curl, parent, g, c + int3(1, 0, 0));
    const float4 zp = beside(velocity, curl, parent, g, c + int3(0, 0, 1)), zm = beside(velocity, curl, parent, g, c + int3(0, 0, -1));
    const float4 yp = beside(velocity, curl, parent, g, c + int3(0, 1, 0)), ym = beside(velocity, curl, parent, g, c + int3(0, -1, 0));
    const float half_per = p160.w * 0.5f, per_size = mul0(1.0f / size, 0.5f);
    const float3 slope = half_per * float3(xp.w - xm.w, yp.w - ym.w, zp.w - zm.w);
    const float slope_len = mad(slope.z, slope.z, mad(slope.x, slope.x, slope.y * slope.y));
    const float3 to_more = 0.00100000005f < slope_len ? mul0(rsqrt(slope_len), slope) : 0.0f;
    const float3 turn = float3(
        (half_per * (((zm.y - zp.y) + yp.z) - ym.z)) * per_size,
        (half_per * (((xm.z - xp.z) + zp.x) - zm.x)) * per_size,
        (half_per * (((xp.y - xm.y) - yp.x) + ym.x)) * per_size);
    const float push = size * (p192.z * dt);
    const float turn_len = sqrt(mad(turn.z, turn.z, mad(turn.x, turn.x, turn.y * turn.y)));
    RWTexture3D<float4> out_curl = ResourceDescriptorHeap[min(list1b.w, NULL_VIEW_SLOT)];
    out_curl[cell] = turn_len;

    // The velocity from where the cell's air was a step ago; towards the grid's edge more and more the parent's.
    const float3 back = (g.per_cell * per_dims) * mad(0.5f + float3(c), g.cell, -(dt * v0));
    float4 carried = velocity.SampleLevel(s2, back, 0.0f);
    const float3 rim = float3(p144.w, p160.x, p160.y);
    const float3 over = float3(mad(rim.x, 0.5f, abs(back.x - 0.5f) - 0.5f), mad(rim.y, 0.5f, abs(back.y - 0.5f) - 0.5f), mad(rim.z, 0.5f, -0.5f) + abs(back.z - 0.5f));
    const float outer = max(max(mul0(over.x, 1.0f / (rim.x * 0.5f)), mul0(over.y, 1.0f / (rim.y * 0.5f))), mul0(over.z, 1.0f / (rim.z * 0.5f)));
    [branch]
    if (0.0f < outer)
    {
        const float4 from = parent.SampleLevel(s3, g.parent_per_size * (g.parent_per_cell * (mad(g.cell * float3(g.dims), back, g.origin) - g.parent_origin)), 0.0f);
        carried = mad(from - carried, saturate(outer), carried);
    }
    const float temper = mad(dt, p208.x * noise, carried.w);

    // What stands in the cell brakes each direction, up to its height.
    const float dense = 0.142857149f * float((standing >> 12u) & 7u);
    const float covers = saturate(mul0(w0.x - f16tof32(standing >> 16u), 1.0f / w0.y));
    const float3 blocks = float3(dense * float((standing >> 4u) & 1u), dense * float((standing >> 5u) & 1u), dense * float((standing >> 6u) & 1u));
    const float by_height = mad(w24.y - w24.x, saturate(mul0(pos.z - w0.w, 1.0f / (w0.z - w0.w))), w24.x);
    const float3 brakes = float3(mad(-((blocks.x * covers) * by_height), w24.z, 1.0f), mad(-((blocks.y * covers) * by_height), w24.z, 1.0f), mad(-(blocks.z * covers), w24.z, 1.0f));
    const float3 pushed = carried.xyz + push * float3(
        mad(turn.z, to_more.y, -mul0(turn.y, to_more.z)),
        mad(turn.x, to_more.z, -(turn.z * to_more.x)),
        mad(turn.y, to_more.x, -(turn.x * to_more.y)));

    const float3 goal = wanted_scale * wanted;
    const float strength = sqrt(mad(goal.z, goal.z, mad(goal.x, goal.x, goal.y * goal.y)));
    const float keep = saturate(exp2(dt * (-1.44269502f * saturate(1.0f - (-0.5f + strength)))));
    const float3 result = mad(keep, mad(brakes, pushed, -goal), goal);
    const float cool = mul0(exp2(dt * (-1.44269502f * p192.w)), temper);
    RWTexture3D<float4> out_velocity = ResourceDescriptorHeap[min(list1b.z, NULL_VIEW_SLOT)];
    out_velocity[cell] = float4(result, cool);
    [branch]
    if ((asuint(p208.y) & 0x40000000u) != 0u)
    {
        RWTexture3D<float4> out_stands = ResourceDescriptorHeap[min(t_tables.Load4(t1 + 32u).x, NULL_VIEW_SLOT)];
        out_stands[cell] = asfloat(standing);
    }
}
