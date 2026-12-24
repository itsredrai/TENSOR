// TENSOR: 89a622617919c92a (skinned 4-bone prop foliage) with the wind found once a plant instead of at every vertex.
// No program has this hash: the layer loads the file in place of 89a622617919c92a's while LARP_FOLIAGE_WIND_ONCE is on
// (crates/larp-gpu/src/shader_replace.rs, RETURNED_FOLIAGE).
#define FOLIAGE_SHADOW         0
#define FOLIAGE_SKINNED        1
#define FOLIAGE_CUR_INST_OFF   160u
#define FOLIAGE_MESHLET_OFF    192u
#define FOLIAGE_JITTER_OFF     224u
#define FOLIAGE_INST_META_OFF  288u
#define FOLIAGE_CULL_MASK_OFF  320u
#define FOLIAGE_WIND_CURVE_OFF 352u
#define FOLIAGE_CAM_CBV_OFF    384u
#include "foliage_mesh_fast.hlsli"
