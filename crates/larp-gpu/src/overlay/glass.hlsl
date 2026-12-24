// The glass a panel of the layer lies on: the frame under it, blurred, a dark tint, light along its upper edge, and what
// the panel shows over that. Four draws: the frame made eight times smaller, blurred along each axis, and the panes.

Texture2D<float4> under : register(t0);
ByteAddressBuffer ink : register(t1);
SamplerState stretch : register(s0);
cbuffer Params : register(b0) {
    // The part of the frame that was copied: its corner in the frame, its size.
    float4 part;
    // The panel's picture: its corner in the frame, its size.
    float4 picture;
    // Left, top, width and height in the picture.
    float4 panes[4];
    float4 radii;
    // Of the blur, in small texels.
    float sigma;
    uint count;
    // Bytes from one row of the picture to the next.
    uint pitch;
    // A design unit in pixels.
    float unit;
};

float4 corner(uint i : SV_VertexID) : SV_Position {
    return float4(float(i & 1) * 4.0 - 1.0, 1.0 - float(i >> 1) * 4.0, 0.0, 1.0);
}

float4 smaller(float4 at : SV_Position) : SV_Target {
    float2 size;
    under.GetDimensions(size.x, size.y);
    float2 from = floor(at.xy) * 8.0;
    float3 sum = 0.0;
    [unroll] for (int y = 0; y < 4; y++) {
        [unroll] for (int x = 0; x < 4; x++) {
            // Each between four texels. What lies beyond the copied part is another panel's.
            float2 texel = min(from + float2(x, y) * 2.0 + 1.0, part.zw - 0.5);
            sum += under.SampleLevel(stretch, texel / size, 0.0).rgb;
        }
    }
    return float4(sum / 16.0, 1.0);
}

float3 blurred(float2 at, int2 way) {
    int2 last = int2(ceil(part.zw / 8.0)) - 1;
    float3 sum = 0.0;
    float weight = 0.0;
    [unroll] for (int i = -12; i <= 12; i++) {
        float w = exp(-0.5 * float(i * i) / (sigma * sigma));
        sum += under.Load(int3(clamp(int2(at) + way * i, int2(0, 0), last), 0)).rgb * w;
        weight += w;
    }
    return sum / weight;
}

float4 across(float4 at : SV_Position) : SV_Target {
    return float4(blurred(at.xy, int2(1, 0)), 1.0);
}

float4 along(float4 at : SV_Position) : SV_Target {
    return float4(blurred(at.xy, int2(0, 1)), 1.0);
}

// How far `p` is outside a box with round corners, its middle at 0.
float outside(float2 p, float2 half_size, float radius) {
    float2 q = abs(p) - half_size + radius;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

float4 glass(float4 at : SV_Position) : SV_Target {
    float2 p = at.xy - picture.xy;
    [loop] for (uint n = 0; n < count; n++) {
        float4 pane = panes[n];
        float2 half_size = pane.zw * 0.5;
        float2 q = p - pane.xy - half_size;
        float d = outside(q, half_size, radii[n]);
        float cover = saturate(0.5 - d);
        if (cover <= 0.0) {
            continue;
        }
        float2 size;
        under.GetDimensions(size.x, size.y);
        float3 c = under.SampleLevel(stretch, (at.xy - part.xy) / (8.0 * size), 0.0).rgb;
        c = max(lerp(dot(c, float3(0.2126, 0.7152, 0.0722)), c, 1.5), 0.0);
        c = lerp(c, float3(16.0, 18.0, 22.0) / 255.0, 0.46);
        // The light falls from the upper left.
        float2 way = float2(0.342, 0.940);
        float t = dot(q, way) / dot(half_size, way) * 0.5 + 0.5;
        c = lerp(c, 1.0, lerp(0.17, 0.05, saturate(t / 0.45)));
        // A thin rim, and a brighter one where the light meets the upper edge.
        float rim = saturate(d + unit + 0.5);
        float lit = saturate(rim - saturate(outside(q - float2(0.0, unit), half_size, radii[n]) + unit + 0.5) + rim * saturate(-q.y / half_size.y - 0.9) * 10.0);
        c = lerp(c, 1.0, rim * 0.13 + lit * 0.2);
        // Less than a step of eight bits, so that slow shades make no bands.
        c += (frac(52.9829189 * frac(dot(at.xy, float2(0.06711056, 0.00583715)))) - 0.5) / 255.0;
        uint2 texel = min(uint2(p), uint2(picture.zw) - 1);
        uint word = ink.Load(texel.y * pitch + texel.x * 4);
        float4 over = float4(word & 255, word >> 8 & 255, word >> 16 & 255, word >> 24) / 255.0;
        c = over.rgb + saturate(c) * (1.0 - over.a);
        return float4(c * cover, cover);
    }
    discard;
    return 0.0;
}

// A picture over the frame as it is.
float4 sheer(float4 at : SV_Position) : SV_Target {
    uint2 texel = uint2(at.xy - picture.xy);
    uint word = ink.Load(texel.y * pitch + texel.x * 4);
    float4 over = float4(word & 255, word >> 8 & 255, word >> 16 & 255, word >> 24) / 255.0;
    // A soft shade has slow steps of its own.
    float noise = frac(52.9829189 * frac(dot(at.xy, float2(0.06711056, 0.00583715)))) - 0.5;
    over.a = saturate(over.a + (over.a > 0.0 && over.a < 1.0 ? noise / 255.0 : 0.0));
    return over;
}
