// TENSOR: 9b330a4c15bc3e97 (skinned prop foliage in the shadow cascades, bark) with the wind found once a plant instead of at every
// vertex. LARP_FOLIAGE_WIND_ONCE=0 leaves it out (crates/larp-gpu/src/shader_replace.rs, FOLIAGE_SHADOWS).
#define FOLIAGE_SHADOW         1
#define FOLIAGE_FLUTTER        0
#define FOLIAGE_SKINNED        1
#define FOLIAGE_CUR_INST_OFF   96u
#define FOLIAGE_MESHLET_OFF    128u
#define FOLIAGE_JITTER_OFF     160u
#define FOLIAGE_INST_META_OFF  224u
#define FOLIAGE_CULL_MASK_OFF  256u
#define FOLIAGE_WIND_CURVE_OFF 288u
#define FOLIAGE_CAM_CBV_OFF    320u
#include "foliage_mesh_fast.hlsli"
