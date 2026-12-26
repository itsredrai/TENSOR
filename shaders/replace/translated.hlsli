// TENSOR: what the programs made from a translation share: the views, by their place in the heap, and the console's
// bit operations. The rows of the user data are read as `user_data.hlsli` says.
cbuffer UserData : register(b0, space0) { uint4 ud[5]; };
ByteAddressBuffer t252 : register(t252, space1); ByteAddressBuffer t253 : register(t253, space1); ByteAddressBuffer t246 : register(t246, space1);
struct Rows4 { uint4 r[4096]; };
struct CB { uint slot; uint4 operator[](uint i) { ConstantBuffer<Rows4> c = ResourceDescriptorHeap[slot]; return c.r[i]; } };
CB H_CB(uint i) { CB c; c.slot = i; return c; }
Texture2D<float4> H_2D(uint i) { Texture2D<float4> t = ResourceDescriptorHeap[i]; return t; }
TextureCube<float4> H_Cube(uint i) { TextureCube<float4> t = ResourceDescriptorHeap[i]; return t; }
Texture2DArray<float4> H_2DA(uint i) { Texture2DArray<float4> t = ResourceDescriptorHeap[i]; return t; }
SamplerState H_Smp(uint i) { SamplerState s = SamplerDescriptorHeap[i]; return s; }
ByteAddressBuffer H_Raw(uint i) { ByteAddressBuffer t = ResourceDescriptorHeap[i]; return t; }
uint4 dims(Texture2D<float4> t, uint m) { uint4 d = 0; t.GetDimensions(m, d.x, d.y, d.w); return d; }
uint4 dims(TextureCube<float4> t, uint m) { uint4 d = 0; t.GetDimensions(m, d.x, d.y, d.w); return d; }
uint4 Uload1(ByteAddressBuffer b, uint o) { return uint4(b.Load(o), 0, 0, 0); }
float4 Fload1(ByteAddressBuffer b, uint o) { return asfloat(uint4(b.Load(o), 0, 0, 0)); }
float4 Fload2(ByteAddressBuffer b, uint o) { return asfloat(uint4(b.Load2(o), 0, 0)); }
float4 Fload4(ByteAddressBuffer b, uint o) { return asfloat(b.Load4(o)); }
uint ubfe(uint w, uint o, uint v) { return (v >> o) & ((1u << w) - 1u); }
uint ibfe(uint w, uint o, uint v) { return uint(int(v << (32u - w - o)) >> (32u - w)); }
uint2 imul64(uint a, uint b) { int64_t p = int64_t(int(a)) * int64_t(int(b)); return uint2(uint(p >> 32), uint(p)); }
uint imax(uint a, uint b) { return uint(max(int(a), int(b))); }
Texture1D<float4> H_1D(uint i) { Texture1D<float4> t = ResourceDescriptorHeap[i]; return t; }
Buffer<float4> H_Buf(uint i) { Buffer<float4> t = ResourceDescriptorHeap[i]; return t; }
uint4 dims(Texture1D<float4> t, uint m) { uint4 d = 0; t.GetDimensions(m, d.x, d.w); return d; }
uint4 Uload3(ByteAddressBuffer b, uint o) { return uint4(b.Load3(o), 0); }
float4 Fload3(ByteAddressBuffer b, uint o) { return asfloat(uint4(b.Load3(o), 0)); }
