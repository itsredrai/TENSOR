// The batch skinning programs, CSComputeSkinningDefaultVelocity (3cf39f4495b908d0), CSComputeSkinningRigidVelocity
// (8f9eb68d0c6dd5cf) and CSComputeSkinningSecMotionVelocity (4518151afe8c6c09): one thread a vertex, groups of 32. A
// dispatch covers the vertices of `count` records (176 bytes each) one after the other; a thread finds the record that
// holds its vertex, unpacks the vertex, blends its bones for this pose and the one before, and writes the position
// (table 1 +0xe0), the packed frame and the packed velocity (the typed buffer the record names).
//
// What costs the time: the dispatches are small, a wave or a few, one after the other behind barriers, so a dispatch
// lasts as long as its longest wave; and a raw buffer read costs a wave the card's texture units for every lane and
// dword, also where all 32 lanes read the same place (0.4 of a microsecond for four dwords in 200 groups). The
// translation reads the lists, the record, the instance's matrices and the constants, some 85 dwords, in every lane.
// Here a wave whose vertices are of one record (nearly all of them) reads each of those once: every lane reads one row,
// and the rows go round with WaveReadLaneAt. The record is found the same way: each lane reads the span of one record,
// and only those that touch the wave's 32 vertices are compared, in the records' order. A wave at a record's border
// reads everything lane by lane, as the translation does (`fetch_own`). Then both poses' matrices of an influence are
// asked for together, where the translation goes through all influences twice, one after the other.
//
// The arithmetic is the translation's, operation by operation and in its order (mad where it has mad): positions are bit
// for bit the same, and the packed words too, but for the velocity of a vertex with second motion, whose pose before the
// driver rounds otherwise in its last bit now and then. The frame's products keep no test for nought where neither factor
// can be infinite. No `precise` here: dxc spreads the mark over everything a value is made of, and the driver then rounds in
// another way than in the translation, which marks single products.
//
// Interface: the translations'. User data b0 space0, 12 dwords (4: table 0, 5: table 1, 6: the first record, 7: the
// count, 8: flags, bit 1: remap tables and second matrices, 9: the byte offset of the height block in the parameters or
// -1, 11: the first group).

#include "view_heap_layout.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[3]; };
ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer view_shifts : register(t253, space1);

static const uint MAX_BYTE = 2147483584u;
static const uint RECORD = 176u;
static const uint NONE = 0xffffffffu;

uint list_word(uint table_, uint b) { return table_lists.Load(((table_ >> 5u) << 2u) + ((b >> 5u) << 2u)); }
uint slot_of(uint word) { return min(int(word) < 0 ? HEAP_VIEW_SLOT : word, NULL_SLOT); }
// Without a branch round the read: a choice of two values.
uint start_of(uint word) { uint own = view_shifts.Load(min(word, 2097151u) << 2u); return int(word) < 0 ? word << 4u : own; }
uint bounded(uint at, uint start) { return min(max(at, at + start), MAX_BYTE); }

// v_mul_legacy_f32: nought times anything is nought.
float mul_legacy(float a, float b) { return a == 0.0 || b == 0.0 ? 0.0 : a * b; }
float reciprocal(float x) { return 1.0 / x; }
bool nonzero(float x) { return 0.0 < x || 0.0 > x; }

struct Frame { float3 n, t; float side; };
struct Pose { float4 r0, r1, r2; };

// ---- What the record names ----

struct Vertex {
    uint4 r0, r16, r32, r48, r64;            // the record's rows: streams (offset, stride), bone base, span, buffers
    float remap, one_bone, bias, inst, before; uint second;
#ifdef BATCH_SECOND_MOTION
    float motion, block;                     // the record's share of second motion, and the place of its block:
    uint4 first, offset; float4 amount;      // by kind of motion: the first of its places, its weights' offset, its amount
    uint plain, bulge; float bulge_scale;
#endif
    uint3 d; uint normal, tangent, w0, w1; uint4 i0, i1; // the vertex as it lies in its buffer
    float4 low; float3 step_;                            // the buffer's head: where quantized positions begin, and their step
    float3 c0, c1, c2, c3, p0, p1, p2, p3;               // the instance's matrix, and the one before
    float3 s0, s1, s2, s3;                               // the record's second matrix
};

// The vertex's own streams, by the record's offsets and strides.
void fetch_streams(inout Vertex v, ByteAddressBuffer source, uint start, uint vertex) {
    uint local = vertex - v.r64.x, at = bounded(local * v.r0.y + v.r0.x, start);
    if (v.r0.y == 12u) v.d = source.Load3(at); else v.d.xy = source.Load2(at);
    v.normal = source.Load(bounded(local * v.r0.w + v.r0.z, start));
    if (v.r16.y != 0u) v.tangent = source.Load(bounded(local * v.r16.y + v.r16.x, start));
#ifdef BATCH_ONE_BONE
    // One bone: a byte or a word of the dword it lies in, or for the whole mesh the record's own.
    if (nonzero(v.one_bone)) {
        uint b = local * v.r16.w + v.r16.z;
        v.i0.x = v.r16.w != 0u ? (source.Load(bounded(b & ~3u, start)) >> (24u & (b << 3u))) & (v.r16.w == 2u ? 65535u : 255u) : v.r16.z;
        return;
    }
#else
    if (v.r16.w == 0u) return;
#endif
    v.w0 = source.Load(bounded(local * v.r32.y + v.r32.x, start));
    uint b0_ = bounded(local * v.r16.w + v.r16.z, start);
    if (v.r16.w == 16u) v.i0 = source.Load4(b0_); else if (v.r16.w == 8u) v.i0.xy = source.Load2(b0_); else v.i0.x = source.Load(b0_);
    if (v.r32.w != 0u) {
        v.w1 = source.Load(bounded(local * v.r48.y + v.r48.x, start));
        uint b1_ = bounded(local * v.r32.w + v.r32.z, start);
        if (v.r32.w == 16u) v.i1 = source.Load4(b1_); else if (v.r32.w == 8u) v.i1.xy = source.Load2(b1_); else v.i1.x = source.Load(b1_);
    }
}

// The height block takes the matrix also where the record names none (then the rows' places wrap round).
bool has_second(Vertex v) { return (ud[2].x & 2u) != 0u && (v.second & ud[2].y) != NONE; }

// For a wave of one record: each lane reads one row of what they share, and hands it round.
Vertex fetch_shared(ByteAddressBuffer records, uint record_start, uint record, ByteAddressBuffer places, uint place_start, ByteAddressBuffer params, uint param_start, uint vertex) {
    Vertex v = (Vertex)0;
    uint lane = WaveGetLaneIndex();
    uint4 row = records.Load4(bounded(record, record_start) + min(lane, 10u) * 16u);
    v.r0 = WaveReadLaneAt(row, 0u); v.r16 = WaveReadLaneAt(row, 1u); v.r32 = WaveReadLaneAt(row, 2u); v.r48 = WaveReadLaneAt(row, 3u); v.r64 = WaveReadLaneAt(row, 4u);
    uint4 r96 = WaveReadLaneAt(row, 6u), r112 = WaveReadLaneAt(row, 7u); uint2 r168 = WaveReadLaneAt(row.zw, 10u);
    v.remap = asfloat(r96.x); v.one_bone = asfloat(r96.y); v.bias = asfloat(r112.y); v.second = r112.w; v.inst = asfloat(r168.x); v.before = asfloat(r168.y);
#ifdef BATCH_SECOND_MOTION
    v.motion = asfloat(r96.z); v.block = asfloat(r96.w);
    uint4 part = params.Load4(bounded(uint(v.block), param_start) + (lane % 4u == 3u ? 64u : (lane & 3u) * 16u));
#endif
    uint slot = min(v.r64.z & 0x7ffffffu, TITLE_LIMIT), start = view_shifts.Load(slot << 2u);
    ByteAddressBuffer source = ResourceDescriptorHeap[slot];
    float3 place = asfloat(places.Load3(bounded(uint(v.inst) << 7u, place_start) + (lane & 7u) * 16u));
    uint4 head = source.Load4(96u + (lane & 1u) * 16u + start);
    if (has_second(v)) {
        float3 m = asfloat(params.Load3(bounded(v.second + (lane & 3u) * 16u, param_start)));
        v.s0 = WaveReadLaneAt(m, 0u); v.s1 = WaveReadLaneAt(m, 1u); v.s2 = WaveReadLaneAt(m, 2u); v.s3 = WaveReadLaneAt(m, 3u);
    }
    fetch_streams(v, source, start, vertex);
#ifdef BATCH_SECOND_MOTION
    uint4 r64_ = WaveReadLaneAt(part, 3u);
    v.first = WaveReadLaneAt(part, 0u); v.amount = asfloat(WaveReadLaneAt(part, 1u)); v.offset = WaveReadLaneAt(part, 2u); v.plain = r64_.x; v.bulge = r64_.y; v.bulge_scale = asfloat(r64_.z);
#endif
    v.c0 = WaveReadLaneAt(place, 0u); v.c1 = WaveReadLaneAt(place, 1u); v.c2 = WaveReadLaneAt(place, 2u); v.c3 = WaveReadLaneAt(place, 3u);
    v.p0 = WaveReadLaneAt(place, 4u); v.p1 = WaveReadLaneAt(place, 5u); v.p2 = WaveReadLaneAt(place, 6u); v.p3 = WaveReadLaneAt(place, 7u);
    v.low = asfloat(WaveReadLaneAt(head, 0u)); v.step_ = asfloat(WaveReadLaneAt(head.xyz, 1u));
    return v;
}

// The same for a wave whose vertices are of different records: every lane for itself.
Vertex fetch_own(ByteAddressBuffer records, uint record_start, uint record, ByteAddressBuffer places, uint place_start, ByteAddressBuffer params, uint param_start, uint vertex) {
    Vertex v = (Vertex)0;
    uint r = bounded(record, record_start);
    v.r0 = records.Load4(r); v.r16 = records.Load4(r + 16u); v.r32 = records.Load4(r + 32u); v.r48 = records.Load4(r + 48u); v.r64 = records.Load4(r + 64u);
    uint4 r96 = records.Load4(r + 96u); uint3 r116 = records.Load3(r + 116u); uint2 r168 = records.Load2(r + 168u);
    v.remap = asfloat(r96.x); v.one_bone = asfloat(r96.y); v.bias = asfloat(r116.x); v.second = r116.z; v.inst = asfloat(r168.x); v.before = asfloat(r168.y);
#ifdef BATCH_SECOND_MOTION
    v.motion = asfloat(r96.z); v.block = asfloat(r96.w);
    uint part = bounded(uint(v.block), param_start); uint3 r64_ = params.Load3(part + 64u);
    v.first = params.Load4(part); v.amount = asfloat(params.Load4(part + 16u)); v.offset = params.Load4(part + 32u); v.plain = r64_.x; v.bulge = r64_.y; v.bulge_scale = asfloat(r64_.z);
#endif
    uint slot = min(v.r64.z & 0x7ffffffu, TITLE_LIMIT), start = view_shifts.Load(slot << 2u);
    ByteAddressBuffer source = ResourceDescriptorHeap[NonUniformResourceIndex(slot)];
    uint at = bounded(uint(v.inst) << 7u, place_start);
    v.c0 = asfloat(places.Load3(at)); v.c1 = asfloat(places.Load3(at + 16u)); v.c2 = asfloat(places.Load3(at + 32u)); v.c3 = asfloat(places.Load3(at + 48u));
    v.p0 = asfloat(places.Load3(at + 64u)); v.p1 = asfloat(places.Load3(at + 80u)); v.p2 = asfloat(places.Load3(at + 96u)); v.p3 = asfloat(places.Load3(at + 112u));
    v.low = asfloat(source.Load4(96u + start)); v.step_ = asfloat(source.Load3(112u + start));
    if (has_second(v)) {
        uint m = v.second;
        v.s0 = asfloat(params.Load3(bounded(m, param_start))); v.s1 = asfloat(params.Load3(bounded(m + 16u, param_start))); v.s2 = asfloat(params.Load3(bounded(m + 32u, param_start))); v.s3 = asfloat(params.Load3(bounded(m + 48u, param_start)));
    }
    fetch_streams(v, source, start, vertex);
    return v;
}

// ---- The vertex unpacked ----

float3 unpack_position(Vertex v) {
    if (v.r0.y == 12u) return asfloat(v.d);
    float3 q = float3(mad(float(v.d.x >> 8u), v.step_.x, v.low.x),
                      mad(float((v.d.x & 255u) | ((v.d.y & 255u) << 8u) | (((v.d.y >> 8u) & 255u) << 16u)), v.step_.y, v.low.y),
                      mad(float(v.d.y >> 16u), v.step_.z, v.low.z));
    uint order = asuint(v.low.w);
    return order == 0u ? q.zyx : order == 1u ? q.yzx : q.xyz;
}

float ten_bits(uint x) { return mad(0.0019550342, float(x & 1023u), -1.0); }

// The normal and the tangent: a dword each, or both in one, as a normal and an angle round it or as two octahedral
// directions.
Frame unpack_frame(uint q, uint t, bool two) {
    Frame f;
    if (two) {
        f.n = float3(ten_bits(q), ten_bits(q >> 10u), ten_bits(q >> 20u));
        f.t = float3(ten_bits(t), ten_bits(t >> 10u), ten_bits(t >> 20u));
        f.side = 0x3fffffffu < t ? 1.0 : -1.0;
        return f;
    }
    f.side = ((q >> 30u) & 1u) == 1u ? -1.0 : 1.0;
    if (int(q) < 0) {
        float x = ten_bits(q), y = ten_bits(q >> 10u), around = mad(float((q >> 20u) & 1023u), 0.0061419215, -3.1415927);
        float z = (1.0 - abs(x)) - abs(y), under = saturate(-z);
        float fy = (0.0 <= y ? -under : under) + y, fx = (0.0 <= x ? -under : under) + x;
        float l = rsqrt(mad(z, z, mad(fx, fx, fy * fy)));
        float nz = l * z, ny = fy * l, nx = fx * l;
        float a = mad(around, 0.15915494, -trunc(0.15915494 * around)), s = 0.0 <= nz ? 1.0 : -1.0;
        float w = (a - round(a)) * 6.2831855, sn = sin(w), cs = cos(w);
        float sx = s * nx, d = reciprocal(mad(l, z, s)), yd = ny * d, xy = yd * nx;
        f.t = float3(mad(mad(d * nx, sx, -1.0), cs, -(xy * sn)), mad(s * xy, cs, -(mad(yd, ny, -s) * sn)), mad(sx, cs, -(ny * sn)));
        f.n = float3(nx, ny, nz);
    } else {
        float x = mad(0.007843138, float(q & 255u), -1.0), y = mad(0.007843138, float((q >> 8u) & 255u), -1.0);
        float u = mad(0.015748031, float((q >> 16u) & 127u), -1.0), v = mad(0.015748031, float((q >> 23u) & 127u), -1.0);
        float z = (1.0 - abs(x)) - abs(y), w = (1.0 - abs(u)) - abs(v), under = saturate(-z), below = saturate(-w);
        float fy = (0.0 <= y ? -under : under) + y, fv = (0.0 <= v ? -below : below) + v;
        float fx = (0.0 <= x ? -under : under) + x, fu = (0.0 <= u ? -below : below) + u;
        float l = rsqrt(mad(z, z, mad(fx, fx, fy * fy))), m = rsqrt(mad(w, w, mad(fu, fu, fv * fv)));
        f.t = float3(fu * m, fv * m, m * w);
        f.n = float3(fx * l, fy * l, l * z);
    }
    return f;
}

// The normal octahedral in ten bits an axis, the tangent as its angle round it, the side in the top bits.
uint pack_frame(Frame f) {
    float3 n = f.n, t = f.t;
    float d = reciprocal((abs(n.y) + abs(n.x)) + abs(n.z)), under = saturate(n.z * -d);
    float x = mad(n.x, d, 0.0 <= n.x ? under : -under), y = mad(n.y, d, 0.0 <= n.y ? under : -under);
    float z = (1.0 - abs(x)) - abs(y), low = saturate(-z);
    float fx = (0.0 <= x ? -low : low) + x, fy = (0.0 <= y ? -low : low) + y;
    float l = rsqrt(mad(z, z, mad(fx, fx, fy * fy)));
    float ny = fy * l, nx = fx * l, s = 0.0 <= l * z ? 1.0 : -1.0;
    float sx = s * nx, e = reciprocal(mad(l, z, s)), yd = ny * e, xy = yd * nx;
    float c = min(max(mad(t.z, sx, mad(t.x, mad(e * nx, sx, -1.0), t.y * (s * xy))), -1.0), 1.0), a = abs(c);
    float r = sqrt(1.0 - a), p = mad(a, mad(a, mad(a, -0.0187293, 0.074261), -0.2121144), 1.5707288);
    bool far = 0.0 > mad(t.z, ny, mad(t.x, xy, t.y * mad(yd, ny, -s)));
    float angle = !(0.0 <= c) ? mad(-r, p, 3.1415927) : r * p;
    return uint(mad(1023.0, saturate(mad(x, 0.5, 0.5)), 0.5)) | (0.0 > f.side ? 0xc0000000u : 0x80000000u) | uint(mad(1023.0, saturate(mad(y, 0.5, 0.5)), 0.5)) << 10u
        | uint(mad(1023.0, saturate(mad(far ? 0.15915494 : -0.15915494, angle, 0.5)), 0.5)) << 20u;
}

// Three parts with one exponent, nine bits each, the sign below them.
uint pack_velocity(float3 v) {
    float x = min(max(asfloat(0x7fffffffu & asuint(v.x)), 0.0), 65408.0), y = min(max(asfloat(0x7fffffffu & asuint(v.y)), 0.0), 65408.0), z = min(max(asfloat(0x7fffffffu & asuint(v.z)), 0.0), 65408.0);
    uint m = 0x7f800000u & (0x7804000u + asuint(max(max(max(1.5258789e-05, x), y), z)));
    float e = asfloat(m);
    return (!(0.0 <= v.x) ? 1u : 0u) | (0.0 <= v.y ? 0u : 512u) | (0.0 <= v.z ? 0u : 0x40000u) | (510u & asuint(e + x))
        | (0xfffbfc00u & (((asuint(e + z) << 18u) | ((m << 4u) + 0x10000000u)) | (asuint(e + y) << 9u)));
}

// ---- Bones ----

// A matrix with a nought on its diagonal moves nothing: the console puts the vertex at the origin.
bool holds(Pose m) { return nonzero(m.r2.z) && nonzero(m.r1.y) && nonzero(m.r0.x); }
float3 place(Pose m, float3 p) {
    return float3(mad(m.r0.z, p.z, mad(m.r0.y, p.y, p.x * m.r0.x)) + m.r0.w, mad(m.r1.z, p.z, mad(m.r1.y, p.y, p.x * m.r1.x)) + m.r1.w, mad(m.r2.z, p.z, mad(m.r2.y, p.y, p.x * m.r2.x)) + m.r2.w);
}
float3 turn(Pose m, float3 v) {
    float3 r = float3(mad(m.r0.z, v.z, mad(m.r0.y, v.y, m.r0.x * v.x)), mad(m.r1.z, v.z, mad(m.r1.y, v.y, m.r1.x * v.x)), mad(m.r2.z, v.z, mad(m.r2.y, v.y, m.r2.x * v.x)));
    float q = mad(r.z, r.z, mad(r.x, r.x, r.y * r.y)), l = q == 0.0 ? 0.0 : rsqrt(q);
    return float3(l * r.x, l * r.y, l * r.z);
}
Pose load_pose(ByteAddressBuffer bones, uint start, uint bone) {
    uint b = bounded(bone * 48u, start);
    Pose p;
    p.r0 = asfloat(bones.Load4(b)); p.r1 = asfloat(bones.Load4(b + 16u)); p.r2 = asfloat(bones.Load4(b + 32u));
    return p;
}
Pose scaled(Pose p, float w) { p.r0 *= w; p.r1 *= w; p.r2 *= w; return p; }
Pose added(Pose sum, Pose p, float w) { sum.r0 = mad(p.r0, w, sum.r0); sum.r1 = mad(p.r1, w, sum.r1); sum.r2 = mad(p.r2, w, sum.r2); return sum; }

// A bone's number (the low twelve bits) through a remap table: a word for 16 numbers, a bit for each that is there and
// the place of the first.
uint remapped(uint word, uint i) {
    uint bit = 1u << (i & 15u), mask = word & 65535u, above = i & 0xfffff000u;
    return (mask & bit) != 0u ? ((word >> 16u) + countbits(mask & (bit - 1u)) + 1u) | above : above;
}
uint4 remapped(ByteAddressBuffer params, uint start, uint table_, uint4 i) {
    uint4 at = (1020u & (i >> 2u)) + table_;
    uint4 w = uint4(params.Load(bounded(at.x, start)), params.Load(bounded(at.y, start)), params.Load(bounded(at.z, start)), params.Load(bounded(at.w, start)));
    return uint4(remapped(w.x, i.x), remapped(w.y, i.y), remapped(w.z, i.z), remapped(w.w, i.w));
}
uint4 unpack_indices(uint4 d, uint stride) {
    return stride == 16u ? d : stride == 8u ? uint4(d.x & 65535u, d.x >> 16u, d.y & 65535u, d.y >> 16u) : uint4(d.x & 255u, (d.x >> 8u) & 255u, (d.x >> 16u) & 255u, d.x >> 24u);
}
float4 unpack_weights(uint d) { return float4(0.003921569 * float(d & 255u), 0.003921569 * float((d >> 8u) & 255u), 0.003921569 * float((d >> 16u) & 255u), 0.003921569 * float(d >> 24u)); }

#ifdef BATCH_SECOND_MOTION
// ---- Second motion: a vertex tied to a triangle of moving places, each a dual quaternion in half floats ----

struct Motion { float4 q, d; float3 raw; float l; };

float4 mul_legacy(float4 a, float b) { return float4(mul_legacy(a.x, b), mul_legacy(a.y, b), mul_legacy(a.z, b), mul_legacy(a.w, b)); }
float pick(float4 v, uint kind) { return kind == 3u ? v.w : kind == 2u ? v.z : kind == 1u ? v.y : v.x; }
uint pick(uint4 v, uint kind) { return kind == 3u ? v.w : kind == 2u ? v.z : kind == 1u ? v.y : v.x; }
float byte_of(uint4 row, uint i) { return float((pick(row, (i >> 2u) & 3u) >> (24u & (i << 3u))) & 255u); }

// Three places blended by their weights, the quaternions on one side.
Motion blended(uint4 a, uint4 b, uint4 c, float3 w) {
    float4 p = w.x * f16tof32(a), q = f16tof32(b), r = f16tof32(c);
    float k = (0.0 > mad(p.z, q.z, mad(p.w, q.w, mad(p.x, q.x, p.y * q.y))) ? -1.0 : 1.0) * w.y;
    p = mad(k, q, p);
    float m = (0.0 > mad(p.z, r.z, mad(p.w, r.w, mad(p.x, r.x, p.y * r.y))) ? -1.0 : 1.0) * w.z;
    p = mad(m, r, p);
    float4 d = mad(m, f16tof32(c >> 16u), mad(k, f16tof32(b >> 16u), w.x * f16tof32(a >> 16u)));
    Motion o;
    o.l = rsqrt(mad(p.w, p.w, mad(p.z, p.z, mad(p.x, p.x, p.y * p.y))));
    o.q = mul_legacy(p, o.l); o.d = mul_legacy(d, o.l); o.raw = d.xyz;
    return o;
}
// q x v and what the products share.
float3 crossed(Motion o, float3 v) {
    return float3(mad(o.q.w, v.x, mad(o.q.y, v.z, -(o.q.z * v.y))), mad(o.q.w, v.y, mad(o.q.z, v.x, -(o.q.x * v.z))), mad(o.q.w, v.z, mad(o.q.x, v.y, -(o.q.y * v.x))));
}
float3 moved(Motion o, float3 p) {
    float x = o.q.x, y = o.q.y, z = o.q.z, w = o.q.w, e = -o.d.w;
    float3 c = crossed(o, p);
    return float3(mad(2.0, mad(mad(o.raw.z, o.l, c.z), y, mad(-c.y, z, mad(e, x, mad(w, o.d.x, -(z * o.d.y))))), p.x),
                  mad(2.0, mad(mad(o.raw.x, o.l, c.x), z, mad(-c.z, x, mad(e, y, mad(w, o.d.y, -(x * o.d.z))))), p.y),
                  mad(2.0, mad(mad(o.raw.y, o.l, c.y), x, mad(-c.x, y, mad(e, z, mad(w, o.d.z, -(y * o.d.x))))), p.z));
}
float3 turned(Motion o, float3 v, float3 from) {
    float x = o.q.x, y = o.q.y, z = o.q.z;
    float3 c = crossed(o, v);
    return float3(mad(2.0, mad(c.z, y, -(c.y * z)), from.x), mad(2.0, mad(c.x, z, -(c.z * x)), from.y), mad(2.0, mad(c.y, x, -(c.x * y)), from.z));
}
// Between two poses far apart the vertex is pushed out along its normal.
float3 bulged(float3 at, float3 apart, float3 n1, float3 n2, float3 n, float t, float scale) {
    float same = mad(n1.z, n2.z, mad(n1.x, n2.x, n1.y * n2.y)), far = mad(apart.z, apart.z, mad(apart.x, apart.x, apart.y * apart.y));
    float k = reciprocal(max(0.001, (1.0 - same) * 2.0)), l = rsqrt(max(1.1920929e-07, mad(n.z, n.z, mad(n.x, n.x, n.y * n.y))));
    float a = ((((4.0 * scale) * saturate(t)) * saturate(1.0 - t)) * (1.0 - sqrt(max(0.0, (same + 1.0) * 0.5)))) * sqrt(mul_legacy(far, k));
    return float3(mad(n.x * a, l, at.x), mad(n.y * a, l, at.y), mad(n.z * a, l, at.z));
}
#endif

// The height block: the vertex swells and sinks near a sphere of influence and two planes.
float3 shaped(float3 p, Pose m, Vertex v, ByteAddressBuffer params, uint param_start, uint camera_word) {
    uint at = bounded(ud[2].y, param_start);
    float4 h16 = asfloat(params.Load4(at + 16u));
    if (0.0 >= h16.y - h16.x) return 0.0;
    float h80 = asfloat(params.Load(at + 80u)), r = asfloat(0x1fbd1df5u + uint(int(asuint(mad(p.z, p.z, p.y * p.y))) >> 1));
    if (h80 > r || h80 == 0.0) return p;
    float4 h0 = asfloat(params.Load4(at)), h32 = asfloat(params.Load4(at + 32u)), h48 = asfloat(params.Load4(at + 48u)), h64 = asfloat(params.Load4(at + 64u));
    ByteAddressBuffer camera_view = ResourceDescriptorHeap[slot_of(camera_word)];
    float3 camera = asfloat(camera_view.Load3(int(camera_word) < 0 ? camera_word << 4u : 0u));
    float3 s0 = v.s0, s1 = v.s1, s2 = v.s2, s3 = v.s3;
    float x = mad(m.r0.z, p.z, mad(m.r0.y, p.y, m.r0.x * p.x)) + m.r0.w, y = mad(m.r1.z, p.z, mad(m.r1.y, p.y, m.r1.x * p.x)) + m.r1.w, z = mad(m.r2.z, p.z, mad(m.r2.y, p.y, m.r2.x * p.x)) + m.r2.w;
    float span = h16.y - h32.y;
    float wy = camera.y + mad(z, s2.y, mad(y, s1.y, mad(x, s0.y, s3.y))), wx = camera.x + mad(z, s2.x, mad(y, s1.x, mad(x, s0.x, s3.x))), wz = camera.z + mad(z, s2.z, mad(y, s1.z, mad(x, s0.z, s3.z)));
    float inv = reciprocal(h16.w), inv0 = reciprocal(h0.x);
    float over = h32.x - mad(h48.z, wz, mad(h48.x, wx, h48.y * wy)), side = min(0.0, h64.w - mad(h64.z, wz, mad(h64.x, wx, h64.y * wy)));
    float a = max(0.0, over) * (0.0 > mad(span, inv, -r) ? 0.0 : 1.0), push = h0.w * saturate(mul_legacy(a, inv0)), swell = 0.0;
    if (0.0 <= over) {
        float s = span - h32.w, e = reciprocal(h16.y - s), g = reciprocal(h16.z - h32.y);
        float j = saturate(mul_legacy(h16.w * mad(-s, inv, r), e)), k = saturate(mul_legacy(push, g));
        swell = mad((k * k) * (0.70000005 * h32.z), mad(k, -2.0, 3.0), 0.5) * saturate(mad((j * j) * (h48.w - h32.x), mad(-2.0, j, 3.0), over));
    }
    float y1 = mad(h0.y, swell, p.y), z1 = mad(h0.z, swell, p.z);
    return float3(mad(push, p.x, p.x), mad(y1, side, y1), mad(z1, side, z1));
}

[WaveSize(32)]
[numthreads(32, 1, 1)]
void main(uint group : SV_GroupID, uint lane : SV_GroupThreadID) {
    // The console ends its search after 4096 records.
    uint count = min(ud[1].w, 4096u), vertex = ((group + ud[2].w) << 5u) + lane;
    if (count == 0u) return;

    // The words of the lists and the starts of the views: a lane each, handed round.
    lane = WaveGetLaneIndex();
    uint word = list_word(lane < 3u ? ud[1].x : ud[1].y, lane == 0u ? 32u : lane == 1u ? 448u : lane == 2u ? 736u : lane == 3u ? 64u : lane == 4u ? 224u : lane == 6u ? 128u : lane == 7u ? 96u : 256u);
    uint begin = start_of(word);
    uint bone_word = WaveReadLaneAt(word, 0u), record_word = WaveReadLaneAt(word, 1u), param_word = WaveReadLaneAt(word, 2u), place_word = WaveReadLaneAt(word, 3u), out_word = WaveReadLaneAt(word, 4u), camera_word = WaveReadLaneAt(word, 5u);
    uint bone_start = WaveReadLaneAt(begin, 0u), record_start = WaveReadLaneAt(begin, 1u), param_start = WaveReadLaneAt(begin, 2u), place_start = WaveReadLaneAt(begin, 3u), out_start = WaveReadLaneAt(begin, 4u);
#ifdef BATCH_SECOND_MOTION
    uint moving_word = WaveReadLaneAt(word, 6u), moved_word = WaveReadLaneAt(word, 7u), moving_start = WaveReadLaneAt(begin, 6u), moved_start = WaveReadLaneAt(begin, 7u);
#endif
    ByteAddressBuffer records = ResourceDescriptorHeap[slot_of(record_word)];
    ByteAddressBuffer params = ResourceDescriptorHeap[slot_of(param_word)];
    ByteAddressBuffer places = ResourceDescriptorHeap[slot_of(place_word)];

    // The first record that holds the vertex (start <= v < start + count, unsigned): each lane reads one record's span,
    // and the wave goes through those that touch its vertices, in order.
    uint mine = NONE, low = vertex & ~31u;
    for (uint from = 0u; from < count; from += 32u) {
        uint2 span = records.Load2(bounded((from + lane + ud[1].z) * RECORD + 64u, record_start));
        span.y += span.x;
        uint near = WaveActiveBallot(from + lane < count && span.y > low && span.x <= low + 31u).x;
        while (near != 0u) {
            uint k = firstbitlow(near);
            near &= near - 1u;
            uint x = WaveReadLaneAt(span.x, k), y = WaveReadLaneAt(span.y, k);
            if (mine == NONE && y > vertex && x <= vertex) mine = from + k;
        }
        if (WaveActiveAllTrue(mine != NONE)) break;
    }
    // A lane without a record goes along with the others' one and leaves before anything is written.
    bool live = mine != NONE;
    uint common = WaveActiveMin(mine);
    if (common == NONE) return;
    bool shared_ = WaveActiveAllTrue(!live || mine == common);
    Vertex v;
    if (shared_) v = fetch_shared(records, record_start, (common + ud[1].z) * RECORD, places, place_start, params, param_start, vertex);
    if (!live) return;
    if (!shared_) v = fetch_own(records, record_start, (mine + ud[1].z) * RECORD, places, place_start, params, param_start, vertex);

    bool flag = (ud[2].x & 2u) != 0u;
#ifdef BATCH_ONE_BONE
    bool one_bone = nonzero(v.one_bone), skinned = true, eight = !one_bone && v.r32.w != 0u;
#else
    bool one_bone = false, skinned = v.r16.w != 0u, eight = v.r32.w != 0u;
#endif
    uint target = (v.r64.w & 0xffffffu) + vertex, bias = uint(v.bias), remap = flag ? uint(v.remap) : NONE;
    bool shape = ud[2].y != NONE && flag && bias == 0u && remap == NONE, second = !(shape || !flag) && v.second != NONE;

    float3 p = unpack_position(v), now = p, then = p;
    Frame f;
    if (skinned) {
        uint4 i0 = (one_bone ? v.i0 : unpack_indices(v.i0, v.r16.w)) + bias, i1 = unpack_indices(v.i1, v.r32.w) + bias;
        if (remap != NONE) {
            if (one_bone) i0.x = remapped(params.Load(bounded((1020u & (i0.x >> 2u)) + remap, param_start)), i0.x);
            else i0 = remapped(params, param_start, remap, i0);
            if (eight) i1 = remapped(params, param_start, remap, i1);
        }
#ifdef BATCH_SECOND_MOTION
        // A marked fourth index ties the vertex to three places: the indices' upper bits name them and weigh them.
        uint kind = ((i0.w >> 20u) & 15u) - 1u, base = pick(v.first, kind);
        bool moving = 0.0 < v.motion && (i0.w & 0xff000000u) == 0xb2000000u && kind < 4u && base != NONE;
        uint4 a_now, b_now, c_now, a_old, b_old, c_old; float3 weights; float share = 0.0;
        if (moving) {
            uint3 at = (i0.xyz >> 20u) - 1u, to = (base + at) << 4u;
            weights = 0.003921569 * float3((i0.xyz >> 12u) & 255u);
            ByteAddressBuffer places_now = ResourceDescriptorHeap[slot_of(moving_word)], places_old = ResourceDescriptorHeap[slot_of(moved_word)];
            a_now = places_now.Load4(bounded(to.x, moving_start)); b_now = places_now.Load4(bounded(to.y, moving_start)); c_now = places_now.Load4(bounded(to.z, moving_start));
            a_old = places_old.Load4(bounded(to.x, moved_start)); b_old = places_old.Load4(bounded(to.y, moved_start)); c_old = places_old.Load4(bounded(to.z, moved_start));
            float amount = pick(v.amount, kind);
            if (v.plain == 0u) {
                uint3 rows = ((base + (at >> 4u)) + pick(v.offset, kind)) << 4u;
                uint4 a = places_now.Load4(bounded(rows.x, moving_start)), b = places_now.Load4(bounded(rows.y, moving_start)), c = places_now.Load4(bounded(rows.z, moving_start));
                share = (0.003921569 * amount) * mad(byte_of(c, at.z), weights.z, mad(byte_of(b, at.y), weights.y, byte_of(a, at.x) * weights.x));
            } else share = amount * mad(-0.003921569, float((i0.w >> 12u) & 255u), 1.0);
            moving = 0.0 < share;
        }
#endif
        i0 &= 4095u; i1 &= 4095u;
        // The influences up to the first without weight.
        float4 w = one_bone ? float4(1.0, 0.0, 0.0, 0.0) : unpack_weights(v.w0), x = unpack_weights(v.w1);
        ByteAddressBuffer bones = ResourceDescriptorHeap[slot_of(bone_word)];
        uint bone = v.r48.z, bone_before = uint(v.before);
        Pose m = scaled(load_pose(bones, bone_start, i0.x + bone), w.x), n = scaled(load_pose(bones, bone_start, i0.x + bone_before), w.x);
#define INFLUENCE(i, weight) { Pose a_ = load_pose(bones, bone_start, (i) + bone), b_ = load_pose(bones, bone_start, (i) + bone_before); m = added(m, a_, weight); n = added(n, b_, weight); }
        if (!one_bone && (v.w0 & 0xff00u) != 0u) {
            INFLUENCE(i0.y, w.y)
            if ((v.w0 & 0xff0000u) != 0u) {
                INFLUENCE(i0.z, w.z)
                if ((v.w0 >> 24u) != 0u) {
                    INFLUENCE(i0.w, w.w)
                    if (eight && (v.w1 & 255u) != 0u) {
                        INFLUENCE(i1.x, x.x)
                        if ((v.w1 & 0xff00u) != 0u) {
                            INFLUENCE(i1.y, x.y)
                            if ((v.w1 & 0xff0000u) != 0u) {
                                INFLUENCE(i1.z, x.z)
                                if ((v.w1 >> 24u) != 0u) INFLUENCE(i1.w, x.w)
                            }
                        }
                    }
                }
            }
        }
#undef INFLUENCE
        f = unpack_frame(v.normal, v.tangent, v.r16.y != 0u);
        if (shape) p = shaped(p, m, v, params, param_start, camera_word);
        now = 0.0;
#ifdef BATCH_SECOND_MOTION
        Frame own = f;
#endif
        if (holds(m)) { now = place(m, p); f.n = turn(m, f.n); f.t = turn(m, f.t); }
#ifdef BATCH_SECOND_MOTION
        if (moving) {
            Motion o = blended(a_now, b_now, c_now, weights);
            float3 to = moved(o, p), n1 = f.n, n2 = turned(o, own.n, own.n), at = now;
            f.n = mad(n2 - n1, share, n1);
            now = mad(to - at, share, at);
            if (v.bulge != 0u) now = bulged(now, at - to, n1, n2, f.n, share, v.bulge_scale);
            f.t = mad(turned(o, own.t, own.t - f.t), share, f.t);
        }
#endif
        float3 old = p;
        if (second) {
            float3 s0 = v.s0, s1 = v.s1, s2 = v.s2, s3 = v.s3;
            now = float3(mad(s2.x, now.z, mad(s1.x, now.y, mad(s0.x, now.x, s3.x))), mad(s2.y, now.z, mad(s1.y, now.y, mad(s0.y, now.x, s3.y))), mad(s2.z, now.z, mad(s1.z, now.y, mad(s0.z, now.x, s3.z))));
            f.n = float3(mad(f.n.z, s2.x, mad(f.n.y, s1.x, s0.x * f.n.x)), mad(f.n.z, s2.y, mad(f.n.y, s1.y, s0.y * f.n.x)), mad(f.n.z, s2.z, mad(f.n.y, s1.z, s0.z * f.n.x)));
            f.t = float3(mad(f.t.z, s2.x, mad(f.t.y, s1.x, s0.x * f.t.x)), mad(f.t.z, s2.y, mad(f.t.y, s1.y, s0.y * f.t.x)), mad(f.t.z, s2.z, mad(f.t.y, s1.z, s0.z * f.t.x)));
            old = float3(mad(s2.x, p.z, mad(s1.x, p.y, s0.x * p.x)) + s3.x, mad(s2.y, p.z, mad(s1.y, p.y, s0.y * p.x)) + s3.y, mad(s2.z, p.z, mad(s1.z, p.y, s0.z * p.x)) + s3.z);
        }
        then = holds(n) ? place(n, old) : now;
#ifdef BATCH_SECOND_MOTION
        if (moving) {
            Motion o = blended(a_old, b_old, c_old, weights);
            float3 to = moved(o, p);
            then = mad(to - then, share, then);
            if (v.bulge != 0u) {
                float3 r = float3(mad(n.r0.z, own.n.z, mad(n.r0.y, own.n.y, n.r0.x * own.n.x)), mad(n.r1.z, own.n.z, mad(n.r1.y, own.n.y, n.r1.x * own.n.x)), mad(n.r2.z, own.n.z, mad(n.r2.y, own.n.y, n.r2.x * own.n.x)));
                float l = rsqrt(mad(r.z, r.z, mad(r.x, r.x, r.y * r.y)));
                float3 n1 = float3(mul_legacy(l, r.x), mul_legacy(l, r.y), mul_legacy(l, r.z)), n2 = turned(o, own.n, own.n);
                then = bulged(then, place(n, p) - to, n1, n2, mad(mad(-l, r, n2), share, n1), share, v.bulge_scale);
            }
        }
#endif
    } else f = unpack_frame(v.normal, v.tangent, v.r16.y != 0u);

    RWByteAddressBuffer positions = ResourceDescriptorHeap[min(out_word, NULL_SLOT)];
    positions.Store3(bounded(target * 12u, out_start), asuint(now));
    uint frame_word = pack_frame(f), velocity = 0u, element = target * (v.r48.w >> 24u);
    bool wide = v.r48.w > 0x1ffffffu;
    if (wide && skinned) {
        float3 c0 = v.c0, c1 = v.c1, c2 = v.c2, c3 = v.c3, p0 = v.p0, p1 = v.p1, p2 = v.p2, p3 = v.p3;
        velocity = pack_velocity(float3(mad(-p2.x, then.z, mad(-p1.x, then.y, mad(-p0.x, then.x, mad(c2.x, now.z, mad(c1.x, now.y, mad(c0.x, now.x, c3.x))))) - p3.x),
                                        mad(-p2.y, then.z, mad(-p1.y, then.y, mad(-p0.y, then.x, mad(c2.y, now.z, mad(c1.y, now.y, mad(c0.y, now.x, c3.y))))) - p3.y),
                                        mad(-p2.z, then.z, mad(-p1.z, then.y, mad(-p0.z, then.x, mad(c2.z, now.z, mad(c1.z, now.y, mad(c0.z, now.x, c3.z))))) - p3.z)));
    }
    uint frame_slot = min(v.r48.w & 0xffffffu, TITLE_LIMIT);
    if (shared_) {
        RWBuffer<float4> packed = ResourceDescriptorHeap[WaveReadLaneFirst(frame_slot)];
        packed[min(element, 0x7ffffffu)] = asfloat(frame_word).xxxx;
        if (wide) packed[min(1u + element, 0x7ffffffu)] = asfloat(velocity).xxxx;
    } else {
        RWBuffer<float4> packed = ResourceDescriptorHeap[NonUniformResourceIndex(frame_slot)];
        packed[min(element, 0x7ffffffu)] = asfloat(frame_word).xxxx;
        if (wide) packed[min(1u + element, 0x7ffffffu)] = asfloat(velocity).xxxx;
    }
}
