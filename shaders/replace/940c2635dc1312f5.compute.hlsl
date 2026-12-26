// 940c2635dc1312f4 without the light of the probes' harmonics near the eye (final_gather_probes.hlsli, HELD_LIGHT).
#define HELD_LIGHT 1
#define SLOTS_KEPT(linearZ) true // the light through thin things is of the four probes, near the eye too
#include "940c2635dc1312f4.compute.hlsl"
