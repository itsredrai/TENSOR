// The inverse transform of 256 points, three signals at once (x, y: the two horizontal shifts, h: the height), by one
// group of 32 threads: radix 4 (two a thread), radix 8, radix 8. X[k] = sum of x[n] e^(+2 pi i n k / 256), the sum
// that the title's eight passes of radix 2 build.
cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
ByteAddressBuffer t_tables : register(t252, space1);
static const uint HEAP_VIEW_SLOT = 606783u, NULL_VIEW_SLOT = 999999u;
static const float TAU = 6.28318548f;

struct Z { float3 re, im; };                 // one point: x, y, h
groupshared float4 g_a[256];                 // x.re, x.im, y.re, y.im
groupshared float2 g_h[256];                 // h.re, h.im
void put(uint i, Z z) { g_a[i] = float4(z.re.x, z.im.x, z.re.y, z.im.y); g_h[i] = float2(z.re.z, z.im.z); }
Z get(uint i) { float4 a = g_a[i]; float2 h = g_h[i]; Z z; z.re = float3(a.x, a.z, h.x); z.im = float3(a.y, a.w, h.y); return z; }
Z add(Z a, Z b) { Z r; r.re = a.re + b.re; r.im = a.im + b.im; return r; }
Z sub(Z a, Z b) { Z r; r.re = a.re - b.re; r.im = a.im - b.im; return r; }
Z add_i(Z a, Z b) { Z r; r.re = a.re - b.im; r.im = a.im + b.re; return r; }   // a + i b
Z sub_i(Z a, Z b) { Z r; r.re = a.re + b.im; r.im = a.im - b.re; return r; }   // a - i b
Z turn(Z a, float2 w) { Z r; r.re = mad(a.re, w.x, -a.im * w.y); r.im = mad(a.im, w.x, a.re * w.y); return r; }
float2 unit(float a) { float s, c; sincos(a, s, c); return float2(c, s); }

void four(inout Z v0, inout Z v1, inout Z v2, inout Z v3)
{
    Z a = add(v0, v2), b = sub(v0, v2), c = add(v1, v3), d = sub(v1, v3);
    v0 = add(a, c); v1 = add_i(b, d); v2 = sub(a, c); v3 = sub_i(b, d);
}
void eight(inout Z v[8])
{
    static const float H = 0.707106769f;
    Z e0 = v[0], e1 = v[2], e2 = v[4], e3 = v[6], o0 = v[1], o1 = v[3], o2 = v[5], o3 = v[7];
    four(e0, e1, e2, e3); four(o0, o1, o2, o3);
    Z p, q; p.re = (o1.re - o1.im) * H; p.im = (o1.re + o1.im) * H; q.re = (o3.re + o3.im) * -H; q.im = (o3.re - o3.im) * H;   // o1 (1 + i) / sqrt 2, o3 (-1 + i) / sqrt 2
    v[0] = add(e0, o0); v[4] = sub(e0, o0); v[1] = add(e1, p); v[5] = sub(e1, p);
    v[2] = add_i(e2, o2); v[6] = sub_i(e2, o2); v[3] = add(e3, q); v[7] = sub(e3, q);
}
// v: the points t, t + 32 ... t + 224 of the input; after it: the points t, t + 32 ... of the output
void transform(uint t, inout Z v[8])
{
    uint r;
    four(v[0], v[2], v[4], v[6]); four(v[1], v[3], v[5], v[7]);                       // j = t and t + 32 of 64, out at 4 j + r
    [unroll] for (r = 0; r < 4; r++) { put(4 * t + r, v[2 * r]); put(4 * t + 128 + r, v[2 * r + 1]); }
    GroupMemoryBarrierWithGroupSync();
    [unroll] for (r = 0; r < 8; r++) v[r] = get(t + 32 * r);
    GroupMemoryBarrierWithGroupSync();
    [unroll] for (r = 1; r < 8; r++) v[r] = turn(v[r], unit((TAU / 32) * (float)(r * (t & 3))));
    eight(v);                                                                          // out at (t / 4) 32 + t % 4 + 4 r
    [unroll] for (r = 0; r < 8; r++) put(((t >> 2) << 5) + (t & 3) + 4 * r, v[r]);
    GroupMemoryBarrierWithGroupSync();
    [unroll] for (r = 0; r < 8; r++) v[r] = get(t + 32 * r);
    [unroll] for (r = 1; r < 8; r++) v[r] = turn(v[r], unit((TAU / 256) * (float)(r * t)));
    eight(v);
}
