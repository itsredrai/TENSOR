// af0cbb33fc5c402f, pixel: the meshes of the small map.
//
// Interface (matches translation 1:1):
// - b0, space0: UserData of a mesh pipeline: ud[2].y = table B
// - t252, space1: descriptor table slot lists
// - table B: +64 the pass's constants
// - out: SV_Target0 colour, SV_Target1 normal and two values
//
// All it did was to read a dozen rows of constants for every pixel through a raw view. They are rows of a constant
// buffer here (own_rows.hlsli).

cbuffer UserData : register(b0, space0)
{
    uint4 ud[4];
};

ByteAddressBuffer t_tables : register(t252, space1);

#include "own_rows.hlsli"

// The console's multiplication: 0 times anything is 0.
float mul0(float a, float b)
{
    return ((a == 0.0f) | (b == 0.0f)) ? 0.0f : a * b;
}

struct PSInput
{
    noperspective   float4 svPos : SV_Position;
    linear          float4 col   : COLOR0;
    linear          float3 n     : TEXCOORD0;
    linear          float  far   : COLOR1;
    linear          float4 tc1   : TEXCOORD1;
    nointerpolation uint   which : COLOR2;
    nointerpolation float  value : COLOR3;
};

struct PSOutput
{
    float4 color  : SV_Target0;
    float4 normal : SV_Target1;
};

PSOutput main(PSInput inp)
{
    // A row that the driver cannot know when it compiles this: at a row the code names it gives the pixel programs of mesh
    // pipelines stale values (user_data.hlsli). No pixel lies left of 0.
    const uint row = 2u + uint(inp.svPos.x < 0.0f);
    const Own c = own_of(t_tables.Load(((ud[row].y + 64u) >> 5u) << 2u));
    const float3 n = inp.n;

    const float3 tint = row_of(c, inp.which).xyz;
    const float4 r14 = row_of(c, 14u), r15 = row_of(c, 15u), r19 = row_of(c, 19u);
    precise float3 color = mad(r14.w, mad(inp.col.xyz, -tint, r14.xyz), tint * inp.col.xyz);
    [branch]
    if (!(r19.w <= 0.0f))
    {
        const float4 r16 = row_of(c, 16u), r17 = row_of(c, 17u), r18 = row_of(c, 18u);
        const float a = 0.488602519f * n.z, b = -0.488602519f * n.y, d = -0.488602519f * n.x;
        const float3 light = float3(
            mad(r16.z, b, mad(r16.w, d, mad(0.282094806f, r16.x, r16.y * a))),
            mad(r17.z, b, mad(r17.w, d, mad(0.282094806f, r17.x, r17.y * a))),
            mad(r18.z, b, mad(r18.w, d, mad(0.282094806f, r18.x, r18.y * a))));
        const float3 lit = (r19.y + max(r19.x, light)) * color;
        const float power = 1.0f / r19.z;
        const float3 l = log2(lit);
        color = saturate(exp2(float3(mul0(l.x, power), mul0(l.y, power), mul0(l.z, power)))) * lit;
    }

    float alpha = inp.col.w;
    [branch]
    if (r15.x != 0.0f)
    {
        const float t = saturate(mul0(inp.far - r15.y, 1.0f / (r15.z - r15.y)));
        alpha = max(r15.w, mad(-(t * t), mad(-2.0f, t, 3.0f), 1.0f));
    }

    const float whole = 1.0f / (abs(n.y) + abs(n.x) + abs(n.z));
    const float2 p = float2(mul0(n.x, whole), mul0(n.y, whole));
    const bool below = 0.0f > mul0(n.z, whole);
    const float2 side = select(p >= 0.0f, 1.0f, -1.0f);
    const float2 oct = below ? (1.0f - abs(p.yx)) * side : p;

    const float4 r12 = row_of(c, 12u);
    PSOutput r;
    r.color = float4(color, r12.w * alpha);
    r.normal = float4((oct + 1.0f) * 0.5f, inp.value, r12.y);
    return r;
}
