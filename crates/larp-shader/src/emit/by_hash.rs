//! Rules for single programs, keyed by hash: what the general forms cannot give a program, and
//! what in its console code justifies the exception. The title is never updated, so a program's
//! code never changes and a rule here is for good. A rule belongs here when only that program
//! needs it; what many programs need is a rule of the translation itself.
//!
//! Three kinds of rule, each with the key available where it is consulted:
//!
//! - Replaced code ([`CODE`]): a stretch of the program's GFX10 code is swapped for other
//!   GFX10 code before the program is decoded (a program may have several such stretches),
//!   on a host of 32-lane waves or on every host as the rule says ([`replace_code`],
//!   consulted from [`crate::native::NativeProgram::patched_code`], which every translation
//!   path builds its IR from). What follows – IR, structurisation, lowering – then treats the
//!   program like any other. The key is the length and FNV-1a of the code, the only bytes
//!   that path holds.
//! - Lowering rules ([`Rules`], [`TABLE`]): what the lowering does differently for the
//!   program ([`rules`], entered in `emit` for every form tried). The key is the first 8
//!   bytes of the BLAKE3 hash of the container's `DXIL` part (the console code and its stage
//!   data): the 16 hex digits whose first 8 the `translate` tool prints as `~code` beside a
//!   container's `#hash`.
//!
//! - Rules by the program's own hash ([`Rule`], [`WHOLE`], [`IDLE_LDS_READS`], and the
//!   lowering lists [`ALIKE`], [`HALF_WAVE_LDS`], [`BATCHED_LANE_READS`], [`COUNTED_VIEWS`],
//!   [`CHOSEN_SAMPLERS`], [`OWN_BARRIERS`], [`ORDERED_VIEWS`], [`EXCHANGED_ADDS`],
//!   [`STRIPPED_GONE`]): a
//!   form chosen for the program in `emit`, or a lowering detail ([`rule`], [`idle_lds_reads`],
//!   [`lowering`], [`stripped_gone`]: the lists' analyses are general, the lists say for which
//!   programs they are on). The key is the hash a program is known by ([`hash`]): the first 16 hex digits of the BLAKE3 of
//!   its container, which the saved shaders, the logs and the crash reports name it with.
//!
//! Containers that differ only around the code share either of the first two keys, so such a
//! rule holds for each of them; a rule of the third kind is for the one container.

use crate::dxbc::{Container, FourCC};
use crate::ir::Reg;

/// A stretch of one program's code replaced by other code.
pub(crate) struct Code {
    /// The key: the length in bytes and the FNV-1a (64-bit) of the program's GFX10 code as
    /// stored, which is what is replaced. (Containers that differ only around the code share a
    /// rule.)
    pub len: usize,
    pub fnv: u64,
    /// The bytes replaced, `from..to`: `words`, then `s_nop` up to `to`.
    pub from: usize,
    pub to: usize,
    pub words: &'static [u32],
    /// Whether the rule holds on every host, or only on one of 32-lane waves (code that has
    /// no form there; a host with the console's waves runs the title's code as it is).
    pub every_host: bool,
}

/// The table.
pub(crate) const CODE: &[Code] = include!("by_hash/code.rs");

/// The replacement of CS_DefragHeap_ComputeRelocations' scan (0xcc..0x5dc), for the two builds
/// of the program in [`CODE`]: see the comment of the first.
const DEFRAG_SCAN: &[u32] = include!("by_hash/defrag_scan.rs");

const S_NOP: u32 = 0xBF80_0000;

/// The rules of [`CODE`] for a program's GFX10 code as stored, on this host, in the table's
/// order: a program may have several, each a stretch of its own.
pub(super) fn code_rules(code: &[u8]) -> impl Iterator<Item = &'static Code> {
    let (len, fnv) = (code.len(), code_key(code));
    CODE.iter()
        .filter(|r| r.every_host || super::host_uses_wave32())
        .filter(move |r| r.len == len && r.fnv == fnv)
}

/// `code` (a program's GFX10 code as stored) with what [`CODE`] replaces in that program on
/// this host.
pub(crate) fn replace_code(code: &mut [u8]) {
    let rules: Vec<&Code> = code_rules(code).collect();
    for rule in rules {
        let words = rule.words.iter().copied().chain(std::iter::repeat(S_NOP));
        for (at, word) in (rule.from..rule.to).step_by(4).zip(words) {
            code[at..at + 4].copy_from_slice(&word.to_le_bytes());
        }
    }
}

/// The FNV-1a (64-bit) of a program's code as stored: with the code's length, the key of a
/// [`Code`] rule.
pub fn code_key(bytes: &[u8]) -> u64 {
    bytes.iter().fold(0xcbf2_9ce4_8422_2325, |h, &b| {
        (h ^ u64::from(b)).wrapping_mul(0x0000_0100_0000_01b3)
    })
}

/// What is overridden for one program. The default overrides nothing.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub(super) struct Rules {
    /// `ds_swizzle_b32` gives 0 for a source lane outside EXEC, as the ISA has it (the
    /// instruction reads `thread_valid[j] ? data[j] : 0`), where every lane of the wave walks
    /// the code and EXEC is each lane's guard. Without the rule a swizzle reads whatever the
    /// source lane's register holds.
    pub swizzle_exec: bool,
    /// Registers whose values coming into a join over one of its edges the console never
    /// reads ([`Unread`]): the lowering takes those edges for dead (`Lower::live_edges`), so a
    /// value without a host form there stops nothing. The entry's comment says why no lane
    /// that comes that way reads them.
    pub unread: &'static [Unread],
}

/// Registers no lane carries to a read over one edge into a join: the join's and the
/// predecessor's block, each by the offset of its first instruction.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) struct Unread {
    pub join: usize,
    pub from: usize,
    pub regs: &'static [Reg],
}

/// (code hash, the saved container and the program's name, what is overridden).
const TABLE: &[(u64, &str, Rules)] = include!("by_hash/rules.rs");

/// The key of the program in `c`: see the module notes. None without a `DXIL` part.
fn key(c: &Container) -> Option<u64> {
    let code = c.part(FourCC::DXIL)?.data;
    let hash = blake3::hash(code);
    let mut first = [0u8; 8];
    first.copy_from_slice(&hash.as_bytes()[..8]);
    Some(u64::from_be_bytes(first))
}

/// The rules of the program in `c`.
pub(super) fn rules(c: &Container) -> Rules {
    let Some(key) = key(c) else {
        return Rules::default();
    };
    let Some(row) = TABLE.iter().find(|row| row.0 == key) else {
        return Rules::default();
    };
    row.2
}

thread_local! {
    /// The rules of the program being emitted on this thread ([`enter`]).
    static CURRENT: std::cell::Cell<Rules> =
        const { std::cell::Cell::new(Rules { swizzle_exec: false, unread: &[] }) };
}

/// Restores the rules that held before [`enter`] when dropped.
pub(super) struct Entered(Rules);

impl Drop for Entered {
    fn drop(&mut self) {
        CURRENT.set(self.0);
    }
}

/// Makes `rules` the current ones on this thread until the result is dropped: the lowering
/// reads them ([`current`]) for every form of the program it tries.
pub(super) fn enter(rules: Rules) -> Entered {
    Entered(CURRENT.replace(rules))
}

/// The rules of the program being emitted on this thread; none outside [`enter`].
pub(super) fn current() -> Rules {
    CURRENT.get()
}

thread_local! {
    /// The hash of the program being emitted on this thread ([`enter_hash`]).
    static HASH: std::cell::Cell<u64> = const { std::cell::Cell::new(0) };
}

/// Restores the hash that held before [`enter_hash`] when dropped.
pub(super) struct EnteredHash(u64);

impl Drop for EnteredHash {
    fn drop(&mut self) {
        HASH.set(self.0);
    }
}

/// Makes `hash` ([`hash`]) the current program's on this thread until the result is dropped.
pub(super) fn enter_hash(hash: u64) -> EnteredHash {
    EnteredHash(HASH.replace(hash))
}

/// The hash of the program being emitted on this thread; 0 outside [`enter_hash`].
pub(super) fn current_hash() -> u64 {
    HASH.get()
}

/// What is done differently for a program.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Rule {
    /// A console wave64 compute program whose thread group is one console wave, on a host of
    /// 32-lane waves: the program as it is, with the per-lane branches around its cross-lane
    /// code taken by the whole console wave (`widen` in the parent module) and the two host
    /// waves exchanging through group memory – before the forms that leave skips out and
    /// before any approximate form. For a program whose wave is its unit of work (a tile, a probe):
    /// each half-wave on its own would compute half-tile results.
    WaveWide,
    /// A console wave64 compute program on a host of 32-lane waves: before any other form
    /// for such a host, the program as the console runs it with every thread carrying two
    /// console lanes (`lane_pairs` in the parent module). A host wave then is a whole console
    /// wave and gives the wave-wide values itself: no group barrier, no group memory but the
    /// dword the host waves count themselves with. The entry's comment names the wave-wide
    /// values and why each half-wave's own would be wrong.
    LanePairs,
    /// A console wave64 compute program whose thread group is one console wave, on a host of
    /// 32-lane waves: before any approximate form, the program as the console runs it. The
    /// per-lane branches around its wave-wide values are taken by the whole console wave
    /// (`widen` in the parent module, on the program with every skip left in), and the two
    /// host waves exchange those values through group memory. The entry's comment names the
    /// wave-wide values and why each half-wave's own would be wrong.
    ///
    /// Unlike [`Rule::WaveWide`] it is tried after the exact forms, with the resources
    /// (waterfall proofs) tracked on the per-lane form of the program and with the lowering's
    /// rules for console branches (`lower::with_console_branches`: lane loops kept whole in
    /// their regions, values made of scalars read without an exchange).
    ConsoleBranches,
    /// A console wave64 compute program whose thread group is one console wave, on a host of
    /// 32-lane waves: the program as it is, with the per-lane branches around its cross-lane
    /// code taken by the whole console wave (`widen` in the parent module) and the two host
    /// waves exchanging through group memory – before the forms that leave skips out and
    /// before any approximate form – and its first-lane reads of values made of scalars alone
    /// given as what each thread's scalars make (`lower::with_made`, `made`), with no
    /// exchange. For a program whose wave is its unit of work: each half-wave on its own would
    /// compute half-wave results.
    ///
    /// Not `emit`'s own wave-wide form, which starts from the program with its skips left
    /// out: there a wave with no lane in EXEC walks into loops the console never enters with
    /// EXEC empty, and a loop left by a VCC test (`s_cbranch_vccz` back while no lane's compare
    /// holds) never ends, since no lane's compare can hold. It runs to the iteration limit
    /// with every group barrier inside it, which is what stood on the card in four runs
    /// (`ptfx_CS_lightAtlas_Sprite`, 0x3898..0x612c, entered with the skip at 0x377c gone).
    WaveWideMade,
    /// A console wave64 compute program on a host of 32-lane waves whose only wave-wide values
    /// are the allocation idiom's (`lower::wave_local` proves it, or the rule does nothing):
    /// before any other form, each host wave as a wave of its own (`lower::with_local_waves`).
    /// Each host wave counts its own lanes and reserves its own slots with its own atomic add:
    /// no group barrier and no group memory but the dword the host waves count themselves with.
    /// For a program whose first form translates, with the two host waves exchanging lane masks
    /// and the reservation's base through group memory, and loses one host wave's slots on a
    /// host: the entry's comment says what was seen.
    LocalWaves,
}

const WHOLE: &[(u64, Rule)] = include!("by_hash/whole.rs");

/// Programs whose LDS reads stay inside the group's memory in the lanes outside EXEC
/// (`lower::with_idle_lds_reads`). Each of them runs on a host of 32-lane waves in a form that
/// leaves skips or early-outs out, so that every lane walks to the group barriers its LDS
/// accesses need; the lanes the console keeps out of a region then stand at its `ds_read`s
/// with whatever their address registers last held (the places of each program with its
/// entries).
// The same holds for every program that reads LDS under a guard; the rule is by hash only so
// that the other programs' translations stay as they are.
const IDLE_LDS_READS: &[u64] = include!("by_hash/idle_lds_reads.rs");

/// Whether the program in `c` is one of [`IDLE_LDS_READS`].
pub(super) fn idle_lds_reads(c: &Container) -> bool {
    idle_lds_reads_of(hash(c))
}

fn idle_lds_reads_of(h: u64) -> bool {
    IDLE_LDS_READS.contains(&h)
}

/// Programs that are one console wave per group and keep wave-uniform data in VGPRs: the
/// lowering asks [`super::alike`] what every lane of the console wave holds alike and which
/// blocks the wave reaches together, instead of the plainer `lower::lane_uniform` and
/// `lower::all_lane_blocks`. A first-lane read of a value alike in every lane is then the
/// lane's own value (no exchange), and a branch on such values is one the wave takes
/// together (the two host waves can meet behind it).
const ALIKE: &[u64] = include!("by_hash/alike.rs");

/// Programs whose LDS is read and written in one lane-branch region that only lanes of one
/// half of the console wave enter (`lower::lds_meetings` with the lane's number): one host wave
/// holds all of them, and the halves meet before and after the region.
const HALF_WAVE_LDS: &[u64] = include!("by_hash/half_wave_lds.rs");

/// Programs whose lane reads (`v_readlane_b32` at a lane of the other host wave, in a block
/// every lane runs) that stand together in one block share their two group barriers, one LDS
/// dword each (`Lower::lane_reads`).
const BATCHED_LANE_READS: &[u64] = include!("by_hash/batched_lane_reads.rs");

/// Programs that load a 4-dword buffer view from their table only to read its record count
/// (dword 2) as a number, and use the view for nothing else (`Lower::descriptor_data`): the
/// count is the host view's size over the stride of the program's used-resource entry, as for
/// a view an instruction uses.
const COUNTED_VIEWS: &[u64] = include!("by_hash/counted_views.rs");

/// Programs whose immediate sampler is one of two constants by the branch the wave took
/// (`Lower::chosen_samplers`): each constant gets a static sampler of its own, the sample is made
/// with each at the same place and coordinates, and each channel is taken from the sample of the
/// edge the wave came into the join by. The host has no sampler handle that control flow picks
/// (neither a phi nor a select of handles), so the program does not translate otherwise. What
/// the console code does, and the places of each program: with the entries.
const CHOSEN_SAMPLERS: &[u64] = include!("by_hash/chosen_samplers.rs");

/// Programs of several console waves per group, on a host of 32-lane waves, whose LDS needs no
/// barrier beyond the console's own when each host wave runs as a wave of its own (local waves,
/// `lower::with_local_waves`): between two of the console's `s_barrier`s, every LDS dword that
/// one lane writes and another lane reads is touched only by atomics, or by one lane alone. The
/// two host waves of a console wave then keep every order the program relies on without the
/// group barriers a console wave split in two otherwise gets before its LDS accesses
/// (`lower::lds_meetings`), and the wave-wide values are the allocation idiom's, whose
/// reservation may be an atomic add on a counter in LDS (`lower::wave_local`), shared by the
/// whole group as a buffer counter is by every group. These programs' local waves reserve no
/// exchange dwords. (The host waves' own count, `wave_base`, keeps its barrier in the prologue.)
///
/// The number is the LDS the program's own arrays take, in dwords (the console allocates in
/// 512-byte steps): the dword the host waves count themselves with (`wave_base`) goes after it,
/// inside the 32 KiB a host group may have. Every form of the program gets its LDS cut to that
/// number, so the program must not reach past it: say in the entry what bounds its addresses.
const OWN_BARRIERS: &[(u64, u32)] = include!("by_hash/own_barriers.rs");

/// Pixel programs whose unordered views are all rasterizer ordered on the console (its
/// primitive-ordered section, which waits for the earlier overlapping waves before it reads
/// and writes them): every UAV handle of the program is declared rasterizer ordered
/// (`Shader::heap_handle`). What in the console code shows which views the section orders:
/// with the entries.
const ORDERED_VIEWS: &[u64] = include!("by_hash/ordered_views.rs");

/// Compute programs whose LDS atomic adds (`ds_add_u32`, `ds_add_rtn_u32`) are emitted as a
/// compare-exchange loop on the dword (`lower::Lower::lds_exchanged_add`) instead of an
/// `atomicrmw add`: the same value stored, the same old value returned, for a host driver that
/// refuses the pipeline of the program with the atomic add. What the program adds and what
/// the driver refuses: with the entries.
const EXCHANGED_ADDS: &[u64] = include!("by_hash/exchanged_adds.rs");

/// Programs whose scalar buffer reads (`s_buffer_load_dword*`) of a table's SRV at an offset
/// the code computes must stop at the title's view (`Lower::smem`): each such entry is taken
/// as a slot alone (`HostShader::slot_views`), so the host binds a raw view with the title's
/// bounds and D3D12 gives zero past it, as the console's range check does. Elsewhere the
/// entry may be served from the whole-heap view (`BYTES_IN_HEAP`), which keeps the view's
/// start but not its end. What the program reads past its view: with the entries.
const BOUNDED_SCALAR_READS: &[u64] = include!("by_hash/bounded_scalar_reads.rs");
/// Programs whose point samples through an immediate sampler that rounds (truncation bit clear)
/// move their coordinates up by 1/512 of a texel, so the host reads the texel the console's
/// rounding grid reads at an edge (`lower`, `point_rounds`): the sun shadow's min/max pyramid,
/// built one texel off on NVIDIA (dark 16x16 squares under soft shadows). From clancy-larp
/// 5b8d3c9 (ka1qux, larp #4426), GPL-3.0.
const ROUNDED_POINT_SAMPLES: &[u64] = include!("by_hash/rounded_point_samples.rs");
/// TENSOR: programs that draw and keep the heap view for every read of the title's graphics heap
/// (`shader::root_records`): on a GTX 1650 three of the 15 mesh programs measured were slower with
/// the root view, by up to a fifth, and one of the 23 dearest pixel programs gained nothing.
const HEAP_VIEW_RECORDS: &[u64] = include!("by_hash/heap_view_records.rs");

/// TENSOR: more of them, in order: the pixel programs of [`TIMED_LATER`] and three of [`TIMED`]. With each program's
/// two forms changed for one another in the running game on a GTX 1650, the root view gave the 59 dearest pixel
/// programs nothing together (of 18 ms), and those three were slower with it each of six times, by 0.13 ms in all; so
/// no more pixel programs are given it. A list of its own for the reason [`TIMED_LATER`] is one.
const HEAP_VIEW_LATER: &[u64] = include!("by_hash/heap_view_later.rs");

/// Whether program `h` is one of [`HEAP_VIEW_RECORDS`] or, if [`lists`] has both, of [`HEAP_VIEW_LATER`].
fn heap_view_of(h: u64) -> bool {
    let later = matches!(lists(), Lists::Both | Lists::All);
    HEAP_VIEW_RECORDS.contains(&h) || (later && HEAP_VIEW_LATER.binary_search(&h).is_ok())
}

/// TENSOR: mesh programs that read a table's row for every part of a person's body and choose one behind them, in
/// order: they read the own part's row alone (`super::bitcode`'s `own_row`), which gives the same numbers. (The pixel
/// programs that do so too gained nothing by it on a GTX 1650.)
const OWN_ROWS: &[u64] = include!("by_hash/own_rows.rs");

/// Whether program `h` is one of [`OWN_ROWS`]. None is as [`as_before`] has it, nor with `LARP_OWN_ROWS=0`. (That is
/// not among `crate::SWITCHES`: all it changes is among the rules of these programs, [`rules_for`], and a run with it
/// keeps every other translation.)
fn own_rows_of(h: u64) -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    let on = *ON.get_or_init(|| !std::env::var("LARP_OWN_ROWS").is_ok_and(|v| matches!(v.trim(), "0" | "off")));
    on && matches!(lists(), Lists::Both | Lists::All) && OWN_ROWS.binary_search(&h).is_ok()
}

#[cfg(test)]
pub(crate) fn has_own_rows(h: u64) -> bool {
    OWN_ROWS.contains(&h)
}

/// TENSOR: programs with a test for NaN or infinity (`v_cmp_class_f32`) whose legacy products (0 times anything
/// is 0) are exact only where they reach such a test (`lower::legacy_mul`, `Module::plain_products`). Without the
/// list one test makes every such product of a program two compares and a select beside the product; the rest are
/// then what they are in a program without a test: plain where neither factor comes straight from a reciprocal
/// root, a logarithm, an exponent or a constant that is not finite. No sum is fused with one that was exact
/// before, so the results stay the same bits. What the tests ask: with the entries.
/// Besides the list, the programs a timed run saw at work ([`TIMED`]). VODKA 0.8 does the same in every program;
/// here the others keep their code, and with it the translations and the driver's code the user has.
/// `LARP_CLASS_CONES=all` takes every program for one of the list, `LARP_CLASS_CONES=none` none.
const CLASS_CONES: &[u64] = include!("by_hash/class_cones.rs");

fn class_cones_of(h: u64) -> bool {
    static ALL: std::sync::OnceLock<Option<bool>> = std::sync::OnceLock::new();
    let all = *ALL.get_or_init(|| match std::env::var("LARP_CLASS_CONES").ok()?.trim() {
        "all" => Some(true),
        "none" => Some(false),
        _ => None,
    });
    all.unwrap_or_else(|| CLASS_CONES.contains(&h) || timed_of(h))
}

/// TENSOR: programs with [`CLASS_CONES`] whose picture with all these products plain is the same bits on a GTX 1650
/// as with none of them: streets made for them at night, by day and in a room, with lights of radius zero and on a
/// surface, black surfaces and grazing normals. In every other program a product stays exact too where a factor is
/// made of a reciprocal, a reciprocal root, a logarithm or an exponent by products and sums
/// (`Module::scaled_non_finite`): with all constants 0 94d281151ca58b4f and ee8a444586dfe30d drew other targets
/// without that. In these seven that holds for the reciprocal of a value as it was read alone: the 13 to 17 products
/// under the second channel of the specular lookup, which were NaN on every pixel where that texture read as 0.
const CONES_COMPARED: &[u64] = &[
    0x0199_9631_eaaf_e981, // TL_PS_PBR_MATERIAL_SKIN
    0x0d95_a0ce_b34f_c6f1, // TL_PS_PBR_MATERIAL_TRANSLUCENCY_UNDERWATER
    0x1cd9_bc63_4417_a981, // TL_PS_PBR_MATERIAL_STANDARD
    0x21e7_1a82_55a2_3fba, // TL_PS_NoDir_PBR_MATERIAL_SHEEN
    0x48e7_4d16_cbfa_45e3, // TL_PS_NoDir_PBR_MATERIAL_STANDARD
    0x78a7_a69c_077e_cfdc, // TL_PS_PBR_MATERIAL_SHEEN
    0xa9a0_b814_cd93_8ec0, // TL_PS_PBR_MATERIAL_TRANSLUCENCY
];

/// AURA: under `LARP_SOFT_RT_MISS` every walk answers a miss, so a ray that only asks
/// whether the sun reaches a point says yes everywhere, indoors too. For the irradiance
/// cache's sun visibility (`IrradianceCache_ShadowTrace_WithFar`) that lit every room's
/// indirect light and fog by the sun in daytime (white rooms, blown-out windows; gone at
/// night). Its walks answer a hit instead: the sun's bounce is left to the cascaded shadow
/// maps' direct light, and the sky's to the gather, which still answers a miss.
/// `LARP_SOFT_RT_SUN_GI=1` gives the old answer.
const OCCLUDED_WALKS: &[u64] = &[0xf607_780a_a8e5_02d0];

fn occluded_walks_of(h: u64) -> bool {
    static OLD: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    let old = *OLD.get_or_init(|| {
        std::env::var("LARP_SOFT_RT_SUN_GI").is_ok_and(|v| matches!(v.trim(), "1" | "on" | "true"))
    });
    !old && crate::soft_rt_miss() && OCCLUDED_WALKS.contains(&h)
}

/// AURA: under `LARP_SOFT_RT_VOXELS` (with `LARP_SOFT_RT_MISS`) the walks of these programs march
/// the host's voxel grid of the scene (`intersect.rs` `voxel_march`): the sun's visibility of
/// the irradiance cache, the distant sun shadows with their leak plugs and upsamples, the
/// laser lights' shadows. They only ask whether something is in the way; the programs that
/// read what a ray hit (its instance, its material: the gathers, the reflections) keep a miss,
/// as the grid has no materials.
const VOXEL_WALKS: &[u64] = &[
    0xf607_780a_a8e5_02d0, // CS_IrradianceCache_ShadowTrace_WithFar
    0xa1b2_0bc4_7e3c_9597, // CS_RTDistantShadowTrace32_Tiled
    0x1782_9ac7_1aab_4e8d, // CS_RTDistantShadowTraceTemporalUpsample4X32_Tiled
    0xe8c9_6235_8d86_2e3f, // CS_RTDistantShadowTraceLeakPlug32_Tiled
    0xafee_a48b_bb99_13ad, // CS_RTDistantShadowTraceLeakPlugTemporalUpsample4X32_Tiled
    0x32ed_072b_9f84_5048, // CS_LaserLightShadowRaytracing
];

/// TENSOR: the programs that draw which timed runs on a GTX 1650 saw at work, in order. They take the forms
/// of code that are faster there and give the same picture: the title's constants through windows
/// (`super::shader::WINDOWS`), no mesh outputs that nobody reads (`super::translate_read_by`). Every other
/// program keeps the code it had, and with it the pipelines a driver has built already: were all changed,
/// the first start would build some 107,000 anew, for hours, and nearly all of them are never drawn.
const TIMED: &[u64] = include!("by_hash/timed.rs");

/// TENSOR: more of them, in order: the mesh programs that later runs drew with, and their pixel programs of the kinds
/// (the entry's name) that [`TIMED`] has. (No vertex program: it would only read the heap by address, which was never
/// found to be worth anything there.) A list of its own, as a PC that has played before has the pipelines of these in
/// the form they had ([`formed_anew`]).
const TIMED_LATER: &[u64] = include!("by_hash/timed_later.rs");

/// Whether program `h` is one of [`TIMED`] or [`TIMED_LATER`]. `LARP_TIMED=all` takes every program for one of
/// them, `LARP_TIMED=none` none, `LARP_TIMED=first` those of the first list alone, all as it was before there was a
/// second. All that this changes in a translation is among its rules ([`rules_for`]).
fn timed_of(h: u64) -> bool {
    lists().name(h)
}

fn lists() -> Lists {
    static LISTS: std::sync::OnceLock<Lists> = std::sync::OnceLock::new();
    let lists = *LISTS.get_or_init(|| Lists::asked(std::env::var("LARP_TIMED").ok().as_deref()));
    if AS_BEFORE.get() && lists == Lists::Both { Lists::First } else { lists }
}

thread_local! {
    /// See [`as_before`].
    static AS_BEFORE: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

/// Runs `f` with programs translated, on this thread, as the engine did before [`TIMED_LATER`],
/// [`HEAP_VIEW_LATER`] and [`OWN_ROWS`] were made.
pub fn as_before<R>(f: impl FnOnce() -> R) -> R {
    let was = AS_BEFORE.replace(true);
    let r = f();
    AS_BEFORE.set(was);
    r
}

/// Which programs [`timed_of`] names.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Lists {
    All,
    None,
    First,
    Both,
}

impl Lists {
    fn asked(word: Option<&str>) -> Lists {
        match word.map(str::trim) {
            Some("all") => Lists::All,
            Some("none") => Lists::None,
            Some("first") => Lists::First,
            _ => Lists::Both,
        }
    }

    fn name(self, h: u64) -> bool {
        let listed = |list: &[u64]| list.binary_search(&h).is_ok();
        match self {
            Lists::All => true,
            Lists::None => false,
            Lists::First => listed(TIMED),
            Lists::Both => listed(TIMED) || listed(TIMED_LATER),
        }
    }
}

/// Whether the program `hash` names (its first 16 hex digits) has another form than [`as_before`]: a PC that played
/// with an earlier version has built its pipelines in that one.
pub fn formed_anew(hash: &str) -> bool {
    let h = hash.get(..16).and_then(|digits| u64::from_str_radix(digits, 16).ok());
    h.is_some_and(|h| lowering_of(h) != as_before(|| lowering_of(h)))
}

/// [`timed_of`] of the program in `container`, for who changes its code outside the translator.
pub fn timed(container: &[u8]) -> bool {
    Container::parse(container).is_ok_and(|c| timed_of(hash(&c)))
}

/// TENSOR: mesh programs that are not among [`TIMED`] and that a timed run saw draw faster with two halves of their
/// outputs in a word (`super::ReadOutput::words`), in order: that is all they get.
const PACKED: &[u64] = &[0x0979_c518_9155_cf3f, 0x4ee6_e34d_8e00_8c63, 0xd6c4_91e1_d17d_60cb];

/// Whether the mesh program in `container` may hand halves on so: one of [`TIMED`] or of [`PACKED`]. Every other
/// keeps the pipelines a driver has built. (None in the form of [`as_before`].)
pub fn may_pack(container: &[u8]) -> bool {
    Container::parse(container).is_ok_and(|c| may_pack_of(hash(&c)))
}

fn may_pack_of(h: u64) -> bool {
    lists() != Lists::First && (timed_of(h) || PACKED.binary_search(&h).is_ok())
}

/// TENSOR: the pairs of a mesh and a pixel program that a timed run saw draw faster with the outputs of the first packed
/// by what they mean, and how (`super::meant`), in order.
const MEANT: &[(u64, u64, &str)] = include!("by_hash/meant.rs");

/// How the mesh program in `mesh` hands on what the one in `pixel` reads of it, if by a plan of [`MEANT`]: for
/// `super::ReadOutput::meant`. (None in the form of [`as_before`].)
pub fn meaning(mesh: &[u8], pixel: &[u8]) -> Option<&'static str> {
    let (mesh, pixel) = (hash(&Container::parse(mesh).ok()?), hash(&Container::parse(pixel).ok()?));
    if lists() == Lists::First {
        return None;
    }
    MEANT.binary_search_by_key(&(mesh, pixel), |m| (m.0, m.1)).ok().map(|k| MEANT[k].2)
}

/// Whether the mesh program `hash` names may hand halves on ([`may_pack`]) where it did not as [`as_before`] has it: its
/// translation is the same, but its pipelines may be others.
pub fn packs_anew(hash: &str) -> bool {
    let h = hash.get(..16).and_then(|digits| u64::from_str_radix(digits, 16).ok());
    h.is_some_and(|h| may_pack_of(h) && !as_before(|| may_pack_of(h)))
}

/// The lowering details switched on for one program. The default switches nothing on.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub(super) struct Lowering {
    /// [`ALIKE`].
    pub alike: bool,
    /// [`HALF_WAVE_LDS`].
    pub halves: bool,
    /// [`BATCHED_LANE_READS`].
    pub batch: bool,
    /// [`COUNTED_VIEWS`].
    pub counted: bool,
    /// [`CHOSEN_SAMPLERS`].
    pub chosen_samplers: bool,
    /// [`OWN_BARRIERS`]: the dwords of LDS the program's own arrays take.
    pub own_barriers: Option<u32>,
    /// [`ORDERED_VIEWS`].
    pub ordered_views: bool,
    /// [`EXCHANGED_ADDS`].
    pub exchanged_adds: bool,
    /// [`BOUNDED_SCALAR_READS`].
    pub bounded_scalar_reads: bool,
    /// [`ROUNDED_POINT_SAMPLES`].
    pub rounded_points: bool,
    /// [`OCCLUDED_WALKS`].
    pub occluded_walks: bool,
    /// [`VOXEL_WALKS`].
    pub voxel_walks: bool,
    /// [`TIMED`].
    pub timed: bool,
    /// [`HEAP_VIEW_RECORDS`].
    pub heap_view_records: bool,
    /// [`OWN_ROWS`].
    pub own_rows: bool,
    /// [`CLASS_CONES`].
    pub class_cones: bool,
    /// [`CONES_COMPARED`].
    pub cones_compared: bool,
    /// Table view containing a scalar unsigned UAV: user-data index and table dword.
    pub uint_buffer: Option<(u8, u32)>,
}

/// The lowering details of the program in `c`.
pub(super) fn lowering(c: &Container) -> Lowering {
    lowering_of(hash(c))
}

fn lowering_of(h: u64) -> Lowering {
    Lowering {
        alike: ALIKE.contains(&h),
        halves: HALF_WAVE_LDS.contains(&h),
        batch: BATCHED_LANE_READS.contains(&h),
        counted: COUNTED_VIEWS.contains(&h),
        chosen_samplers: CHOSEN_SAMPLERS.contains(&h),
        own_barriers: OWN_BARRIERS.iter().find(|e| e.0 == h).map(|e| e.1),
        ordered_views: ORDERED_VIEWS.contains(&h),
        exchanged_adds: EXCHANGED_ADDS.contains(&h),
        bounded_scalar_reads: BOUNDED_SCALAR_READS.contains(&h),
        rounded_points: ROUNDED_POINT_SAMPLES.contains(&h),
        occluded_walks: occluded_walks_of(h),
        voxel_walks: crate::soft_rt_miss() && crate::soft_rt_voxels() && VOXEL_WALKS.contains(&h),
        timed: timed_of(h),
        heap_view_records: heap_view_of(h),
        own_rows: own_rows_of(h),
        class_cones: class_cones_of(h),
        cones_compared: class_cones_of(h) && CONES_COMPARED.contains(&h),
        // The shadow and raster classifiers access packed tile flags through R32_UINT.
        // Off by default (LARP_CLASSIFIER_UINT=1 turns it back on): with it on the
        // tiled shadows broke on the RTX 5060 (the scene lost most of its shadows).
        uint_buffer: (classifier_uint()
            && matches!(h, 0x9991e29feaa26e3e | 0x67353810417f6c19 | 0x4e9b58cc637d9272))
            .then_some((4, 480)),
    }
}

/// Whether the classifiers' packed tile flags are typed R32_UINT
/// (`LARP_CLASSIFIER_UINT`): off unless asked, see [`lowering_of`].
fn classifier_uint() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| std::env::var_os("LARP_CLASSIFIER_UINT").is_some())
}

thread_local! {
    /// The lowering details of the program being emitted on this thread ([`enter_lowering`]).
    static LOWERING: std::cell::Cell<Lowering> =
        const { std::cell::Cell::new(Lowering {
            alike: false,
            halves: false,
            batch: false,
            counted: false,
            chosen_samplers: false,
            own_barriers: None,
            ordered_views: false,
            exchanged_adds: false,
            bounded_scalar_reads: false,
            rounded_points: false,
            occluded_walks: false,
            voxel_walks: false,
            timed: false,
            heap_view_records: false,
            own_rows: false,
            class_cones: false,
            cones_compared: false,
            uint_buffer: None,
        }) };
}

/// Restores the details that held before [`enter_lowering`] when dropped.
pub(super) struct EnteredLowering(Lowering);

impl Drop for EnteredLowering {
    fn drop(&mut self) {
        LOWERING.set(self.0);
    }
}

/// Makes `l` the current details on this thread until the result is dropped: the lowering
/// reads them ([`current_lowering`]) for every form of the program it tries.
pub(super) fn enter_lowering(l: Lowering) -> EnteredLowering {
    EnteredLowering(LOWERING.replace(l))
}

/// The lowering details of the program being emitted on this thread; none outside
/// [`enter_lowering`].
pub(super) fn current_lowering() -> Lowering {
    LOWERING.get()
}

/// Programs whose stripped forms (`ir::without_early_outs`, `ir::without_skips`, alone or under
/// the wave-wide branches) keep each `s_cbranch_execz` they leave out as a mark, and keep a wave
/// that has no lane left there from what the console does not run behind it (`ir::gone_on`,
/// `lower::Lower::gone`): at an early-out it ends; behind a skip it loads and stores nothing and
/// leaves every loop at its next test. What in the console code asks for it: with the entries.
///
/// Keyed by hash so that no other program reaches the code: CS_ClusterLightsWorldSpace
/// (d3e5b737ea7cc150), whose APPROXIMATE local-waves form also leaves early-outs out, chose
/// another form with it and stays as it was.
pub(super) const STRIPPED_GONE: &[u64] = include!("by_hash/stripped_gone.rs");

/// Programs of [`STRIPPED_GONE`] whose stripped forms also leave out the cautious half of the
/// stall guard (`ir::loops_open`): the tiled shadow programs, which keep skips to it and fall
/// to the approximate local-waves form with them (5 each in the first three). Their marks already end every loop
/// of a region for a wave with no lane left. Keyed by hash so that the water program the guard
/// was written for (CS_TransmissionVolumetrics_Tiled, dark 8 x 8 slabs without it) keeps it.
pub(super) const LOOPS_OPEN: &[u64] = &[
    0xd7db57731ada919b, // CS_ShadowRenderTiledCascadesAlphaPPPC
    0xb4b0427232707598, // CS_ShadowRenderTiledMiscHairPPPC
    0xabd7a22106898c66, // CS_ShadowRenderTiledMiscHairAlphaPPPC
    0xf133e35efed2a48a, // CS_ShadowRenderTiledCascadesAlphaCBPPPC
    0x20b78ee12ecdb57d, // CS_ShadowRenderTiledCascadesCBPPPC
    0xce79e9eba7ae0348, // CS_ShadowRenderTiledCascadesPPPC
    0xfa0bd10a35bfef3c, // CS_ShadowRenderTiledMiscAlphaPPPC
    0x922e1d0ee1e19a85, // CS_ShadowRenderTiledCascadesAlphaCB
    0xbe6ce5d849d51127, // CS_ShadowRenderTiledCascadesCB
];

/// Whether the program in `c` is one of [`LOOPS_OPEN`].
pub(super) fn loops_open(c: &Container) -> bool {
    LOOPS_OPEN.contains(&hash(c))
}

/// Whether the program in `c` is one of [`STRIPPED_GONE`].
pub(super) fn stripped_gone(c: &Container) -> bool {
    stripped_gone_of(hash(c))
}

fn stripped_gone_of(h: u64) -> bool {
    STRIPPED_GONE.contains(&h)
}

/// The hash `c` is known by, as a number (its 16 hex digits).
pub(super) fn hash(c: &Container) -> u64 {
    let h = blake3::hash(c.raw);
    u64::from_be_bytes(h.as_bytes()[..8].try_into().expect("8 bytes"))
}

/// The rule for the program in `c`, if it has one.
pub(super) fn rule(c: &Container) -> Option<Rule> {
    rule_of(hash(c))
}

fn rule_of(h: u64) -> Option<Rule> {
    WHOLE.iter().find(|e| e.0 == h).map(|e| e.1)
}

// CS_TemporalResolve2_Water, the last smoothing of the water's reflections. TibixDev's cure
// (iceboerg00/larp-amd#720, by way of LEVVodka), adapted.
//
// A pixel whose ray hit nothing has no radiance: the pass before leaves its texel as it was, and
// the texture shares its memory with others, so what stands there is what another pass left. The
// program reads the ray's word (bit 29: no radiance here) for the pixel and for each of the
// neighbours it weighs by depth. The two searches it falls back on, five reads each, take the first
// neighbour that is not black without looking at the word. On the console the memory holds an older
// image of the same texture; here it holds anything, and it showed as violet dots in the water
// between leaves and along every edge in front of it.
const WATER_RESOLVE: u64 = 0x9a33_a94e_2820_9a2f;
/// The ten reads, by their offset in the program.
const WATER_SEARCH_READS: [usize; 10] = [
    0x12244, 0x12294, 0x122d0, 0x12314, 0x1236c, 0x1246c, 0x124bc, 0x124f8, 0x1253c, 0x12594,
];
/// Where the radiance and the rays' words are bound: (table, dword in it).
const WATER_RADIANCE: (u8, u32) = (1, 13 * 8);
const WATER_RAY_WORD: (u8, u32) = (1, 6 * 8);
/// Set in a ray's word when its pixel has no radiance (the word of a pixel without a ray has it too).
pub(super) const WATER_NO_RADIANCE: u32 = 1 << 29;

/// Whether `place` is the rays' words of [`WATER_RESOLVE`]: read as integers wherever it is read,
/// so that one view is not declared both ways.
pub(super) fn water_ray_word(hash: u64, place: Option<(u8, u32)>) -> bool {
    hash == WATER_RESOLVE && place == Some(WATER_RAY_WORD)
}

/// Whether the read at `offset` is one of the searches' ([`WATER_SEARCH_READS`]).
pub(super) fn water_search_read(hash: u64, offset: usize) -> bool {
    hash == WATER_RESOLVE && WATER_SEARCH_READS.contains(&offset)
}

/// Where the ray's word stands for a read of the radiance at `radiance`, when the program itself
/// reads both from one table (whose user data starts at `user_data`).
pub(super) fn water_ray_word_beside(
    radiance: Option<(u8, u32)>,
    user_data: u8,
    used: &[crate::UsedResource],
) -> Option<(u8, u32)> {
    let bound = used.iter().any(|u| {
        u.root == crate::RootType::Table
            && u.kind == crate::ResourceType::Srv
            && u.user_data == user_data
            && (u.slot, u.table_offset_dwords) == WATER_RAY_WORD
            && u.dwords == 8
    });
    (radiance == Some(WATER_RADIANCE) && bound).then_some(WATER_RAY_WORD)
}

fn feed_water_search(f: &mut Feed, hash: u64) -> bool {
    if hash != WATER_RESOLVE {
        return false;
    }
    f.u64(17);
    f.u32(WATER_NO_RADIANCE);
    for (table, dword) in [WATER_RADIANCE, WATER_RAY_WORD] {
        f.u8(table);
        f.u32(dword);
    }
    f.list(&WATER_SEARCH_READS, |f, &offset| f.usize(offset));
    true
}

/// [`rules_for`] of a program no table names.
pub const NO_RULES: [u8; 32] = [0; 32];

/// The rules by hash that apply to the program in `container`, as one digest of their values
/// (not of their source text, so that a comment or the order of a table's entries changes
/// nothing): what each lookup above gives for it, the same lookups [`super::translate`]
/// consults, and the [`super::sites`] entry ([`super::sites::feed`]), each in a canonical
/// encoding behind a tag of its own; [`NO_RULES`] when none applies. The shader cache keys
/// each translation on it (`larp-gpu` `shader_cache`), and the tables' data files
/// (`by_hash/`, `sites/`) are not among the translator's sources ([`crate::sources`]): an
/// entry edited, added or removed changes the key of the programs it applies to and of no
/// other. What an entry's fields mean is this file's and the lowering's code, which are.
pub fn rules_for(container: &[u8]) -> [u8; 32] {
    let Ok(c) = Container::parse(container) else {
        return NO_RULES;
    };
    let h = hash(&c);
    let mut f = Feed(blake3::Hasher::new());
    let mut any = false;
    // [`CODE`], by the code of the program `translate` builds from
    // (`NativeProgram::patched_code`), on this host
    let program = super::translated_program(&c).ok();
    for rule in program.iter().flat_map(|p| code_rules(&p.code)) {
        let Code { len, fnv, from, to, words, every_host } = rule;
        f.u64(1);
        f.usize(*len);
        f.u64(*fnv);
        f.usize(*from);
        f.usize(*to);
        f.list(words, |f, &w| f.u32(w));
        f.bool(*every_host);
        any = true;
    }
    // [`TABLE`], by the code's key
    let r = rules(&c);
    if r != Rules::default() {
        let Rules { swizzle_exec, unread } = r;
        f.u64(2);
        f.bool(swizzle_exec);
        f.list(unread, |f, u| {
            let Unread { join, from, regs } = u;
            f.usize(*join);
            f.usize(*from);
            f.list(regs, |f, &r| f.reg(r));
        });
        any = true;
    }
    // [`WHOLE`]
    if let Some(rule) = rule_of(h) {
        f.u64(3);
        f.u64(match rule {
            Rule::WaveWide => 0,
            Rule::LanePairs => 1,
            Rule::ConsoleBranches => 2,
            Rule::WaveWideMade => 3,
            Rule::LocalWaves => 4,
        });
        any = true;
    }
    // the lowering lists
    let l = lowering_of(h);
    if l != Lowering::default() {
        let Lowering {
            alike, halves, batch, counted, chosen_samplers, own_barriers, ordered_views, exchanged_adds,
            bounded_scalar_reads, rounded_points, occluded_walks, voxel_walks, timed, heap_view_records,
            own_rows, class_cones, cones_compared, uint_buffer,
        } = l;
        f.u64(4);
        for on in [alike, halves, batch, counted, chosen_samplers] {
            f.bool(on);
        }
        match own_barriers {
            None => f.u64(0),
            Some(dwords) => {
                f.u64(1);
                f.u32(dwords);
            }
        }
        f.bool(ordered_views);
        f.bool(exchanged_adds);
        if let Some((user_data, dword)) = uint_buffer {
            f.u64(8);
            f.u64(u64::from(user_data));
            f.u32(dword);
        }
        // Only when on, so that the digest of every program the list does not name stays
        // as it was.
        if bounded_scalar_reads {
            f.u64(9);
        }
        if rounded_points {
            f.u64(10);
        }
        if occluded_walks {
            f.u64(11);
        }
        if voxel_walks {
            f.u64(12);
        }
        if heap_view_records {
            f.u64(13);
        }
        if timed {
            f.u64(14);
        }
        if class_cones {
            f.u64(15);
        }
        if cones_compared {
            f.u64(16);
        }
        // (17: [`feed_water_search`])
        if own_rows {
            f.u64(18);
        }
        any = true;
    }
    if idle_lds_reads_of(h) {
        f.u64(5);
        any = true;
    }
    if stripped_gone_of(h) {
        f.u64(6);
        any = true;
    }
    // (tag 7)
    any |= super::sites::feed(h, &mut f);
    any |= feed_water_search(&mut f, h);
    if any { *f.0.finalize().as_bytes() } else { NO_RULES }
}

/// The encoding [`rules_for`] digests: every number as 8 bytes little-endian, a list with its
/// length first, a choice by a number of its own.
pub(super) struct Feed(blake3::Hasher);

impl Feed {
    pub(super) fn u64(&mut self, v: u64) {
        self.0.update(&v.to_le_bytes());
    }

    pub(super) fn usize(&mut self, v: usize) {
        self.u64(v as u64);
    }

    pub(super) fn u32(&mut self, v: u32) {
        self.u64(u64::from(v));
    }

    pub(super) fn u8(&mut self, v: u8) {
        self.u64(u64::from(v));
    }

    pub(super) fn bool(&mut self, v: bool) {
        self.u64(u64::from(v));
    }

    pub(super) fn reg(&mut self, r: Reg) {
        match r {
            Reg::S(n) => {
                self.u64(0);
                self.u8(n);
            }
            Reg::Scc => self.u64(1),
            Reg::V(n) => {
                self.u64(2);
                self.u8(n);
            }
        }
    }

    pub(super) fn list<T>(&mut self, items: &[T], mut each: impl FnMut(&mut Self, &T)) {
        self.usize(items.len());
        for item in items {
            each(self, item);
        }
    }
}

#[cfg(test)]
mod meant_tests {
    use super::*;

    #[test]
    fn the_plans_can_be_read_and_are_of_programs_that_may_pack() {
        assert!(MEANT.windows(2).all(|w| (w[0].0, w[0].1) < (w[1].0, w[1].1)));
        for &(mesh, pixel, plan) in MEANT {
            assert!(may_pack_of(mesh), "{mesh:016x}");
            // (Words for as many components would be for nothing.)
            let (words, of) = crate::emit::meant::Plan::read(plan).unwrap_or_else(|| panic!("{mesh:016x} {pixel:016x}")).size();
            assert!(3 * words < 2 * of, "{mesh:016x} {pixel:016x}: {words} words for {of}");
        }
    }
}

#[cfg(test)]
mod water_search_tests {
    use super::*;
    use crate::{ResourceType, RootType, UsedResource};

    #[test]
    fn only_the_two_searches_of_one_program_are_guarded() {
        for base in [0x12244, 0x1246c] {
            for later in [0, 0x50, 0x8c, 0xd0, 0x128] {
                assert!(water_search_read(WATER_RESOLVE, base + later));
                assert!(!water_search_read(WATER_RESOLVE ^ 1, base + later));
            }
        }
        // a neighbour weighed by depth, whose word the program reads itself, and the past
        assert!(!water_search_read(WATER_RESOLVE, 0x112bc));
        assert!(!water_search_read(WATER_RESOLVE, 0x127b8));
        // the rule is part of the program's key in the shader cache, and of no other's
        let none = Feed(blake3::Hasher::new()).0.finalize();
        let mut fed = Feed(blake3::Hasher::new());
        assert!(!feed_water_search(&mut fed, WATER_RESOLVE ^ 1));
        assert_eq!(fed.0.finalize(), none);
        assert!(feed_water_search(&mut fed, WATER_RESOLVE));
        assert_ne!(fed.0.finalize(), none);
    }

    #[test]
    fn the_ray_word_is_taken_from_the_radiances_own_table_only() {
        let word = UsedResource {
            kind: ResourceType::Srv,
            root: RootType::Table,
            table_offset_dwords: 48,
            lower_bound: 6,
            stride: 0,
            dwords: 8,
            user_data: 4,
            slot: 1,
        };
        assert!(water_ray_word(WATER_RESOLVE, Some((1, 48))));
        assert!(!water_ray_word(WATER_RESOLVE ^ 1, Some((1, 48))));
        for other in [None, Some((2, 48)), Some((1, 40)), Some((1, 104))] {
            assert!(!water_ray_word(WATER_RESOLVE, other));
        }
        assert_eq!(water_ray_word_beside(Some((1, 104)), 4, &[word]), Some((1, 48)));
        for other in [None, Some((2, 104)), Some((1, 96))] {
            assert_eq!(water_ray_word_beside(other, 4, &[word]), None);
        }
        assert_eq!(water_ray_word_beside(Some((1, 104)), 4, &[]), None);
        for other in [
            UsedResource { slot: 2, ..word },
            UsedResource { user_data: 5, ..word },
            UsedResource { table_offset_dwords: 56, ..word },
            UsedResource { root: RootType::Descriptor, ..word },
            UsedResource { kind: ResourceType::Uav, ..word },
            UsedResource { dwords: 4, ..word },
        ] {
            assert_eq!(water_ray_word_beside(Some((1, 104)), 4, &[other]), None);
        }
    }
}

#[cfg(test)]
mod loops_open_tests {
    use super::*;

    /// The nine tiled shadow programs that leave the cautious stall guard out.
    const SHADOWS: [u64; 9] = [
        0xd7db57731ada919b,
        0xb4b0427232707598,
        0xabd7a22106898c66,
        0xf133e35efed2a48a,
        0x20b78ee12ecdb57d,
        0xce79e9eba7ae0348,
        0xfa0bd10a35bfef3c,
        0x922e1d0ee1e19a85,
        0xbe6ce5d849d51127,
    ];

    /// CS_TV_Tiled, the water program the cautious guard was written for.
    const WATER: u64 = 0x5dc3b25986622949;

    #[test]
    fn the_table_holds_the_nine_shadow_programs_and_nothing_else() {
        let mut table = LOOPS_OPEN.to_vec();
        table.sort_unstable();
        let mut shadows = SHADOWS.to_vec();
        shadows.sort_unstable();
        assert_eq!(table, shadows);
    }

    #[test]
    fn every_shadow_program_is_also_stripped_gone() {
        // The table only narrows STRIPPED_GONE: a program outside it never reaches the guard.
        for h in SHADOWS {
            assert!(stripped_gone_of(h), "{h:#018x}");
        }
    }

    #[test]
    fn the_water_program_keeps_the_cautious_guard() {
        // It is stripped like the shadows, so only this table keeps the guard on for it.
        assert!(stripped_gone_of(WATER));
        assert!(!LOOPS_OPEN.contains(&WATER));
    }

    #[test]
    fn tables_name_each_program_once() {
        let tables: [(&str, Vec<u64>); 18] = [
            ("TABLE", TABLE.iter().map(|e| e.0).collect()),
            ("WHOLE", WHOLE.iter().map(|e| e.0).collect()),
            ("OWN_BARRIERS", OWN_BARRIERS.iter().map(|e| e.0).collect()),
            ("IDLE_LDS_READS", IDLE_LDS_READS.to_vec()),
            ("ALIKE", ALIKE.to_vec()),
            ("HALF_WAVE_LDS", HALF_WAVE_LDS.to_vec()),
            ("BATCHED_LANE_READS", BATCHED_LANE_READS.to_vec()),
            ("COUNTED_VIEWS", COUNTED_VIEWS.to_vec()),
            ("CHOSEN_SAMPLERS", CHOSEN_SAMPLERS.to_vec()),
            ("ORDERED_VIEWS", ORDERED_VIEWS.to_vec()),
            ("EXCHANGED_ADDS", EXCHANGED_ADDS.to_vec()),
            ("BOUNDED_SCALAR_READS", BOUNDED_SCALAR_READS.to_vec()),
            ("STRIPPED_GONE", STRIPPED_GONE.to_vec()),
            ("LOOPS_OPEN", LOOPS_OPEN.to_vec()),
            ("TIMED", [TIMED, TIMED_LATER].concat()),
            ("HEAP_VIEW_RECORDS", [HEAP_VIEW_RECORDS, HEAP_VIEW_LATER].concat()),
            ("CLASS_CONES", CLASS_CONES.to_vec()),
            ("OWN_ROWS", OWN_ROWS.to_vec()),
        ];
        for (name, table) in tables {
            let mut seen = std::collections::HashSet::new();
            let twice: Vec<String> = table
                .iter()
                .filter(|&&h| !seen.insert(h))
                .map(|h| format!("{h:016x}"))
                .collect();
            assert!(twice.is_empty(), "{name} names {twice:?} more than once");
        }
    }

    /// [`timed_of`] looks a program up by halves.
    #[test]
    fn the_timed_programs_stand_in_order() {
        assert!(TIMED.is_sorted());
        assert!(TIMED_LATER.is_sorted());
        assert!(HEAP_VIEW_LATER.is_sorted());
        assert!(OWN_ROWS.is_sorted());
    }

    /// Only the programs of the list have another key by it, and none has as they were before.
    #[test]
    fn the_own_row_is_a_rule_of_the_programs_listed() {
        let lowered = |h: u64| Lowering { own_rows: false, ..lowering_of(h) };
        // (As the lists are when no switch is set, which this process may have.)
        if lists() == Lists::Both && std::env::var_os("LARP_OWN_ROWS").is_none() {
            for &h in OWN_ROWS {
                assert!(lowering_of(h).own_rows && formed_anew(&format!("{h:016x}")), "{h:016x}");
                assert!(!as_before(|| own_rows_of(h)), "{h:016x}");
                assert!(timed_of(h), "{h:016x}");
            }
        }
        let others = TIMED.iter().chain(TIMED_LATER).chain(HEAP_VIEW_RECORDS).filter(|h| !OWN_ROWS.contains(h));
        for &h in others {
            assert_eq!(lowering_of(h), lowered(h), "{h:016x}");
        }
    }

    /// `LARP_TIMED` picks the lists, and only a program of the later one is new to a PC that has played before.
    #[test]
    fn the_later_timed_programs_can_be_left_out() {
        let (first, later) = (TIMED[0], TIMED_LATER[0]);
        let named = |word: Option<&str>| [first, later, 1].map(|h| Lists::asked(word).name(h));
        assert_eq!(named(None), [true, true, false]);
        assert_eq!(named(Some("")), [true, true, false]);
        assert_eq!(named(Some(" first ")), [true, false, false]);
        assert_eq!(named(Some("all")), [true; 3]);
        assert_eq!(named(Some("none")), [false; 3]);
        // (As the lists are when no switch is set, which this process may have.)
        if lists() == Lists::Both {
            assert!(timed_of(later) && !as_before(|| timed_of(later)) && as_before(|| timed_of(first)));
            assert!(formed_anew(&format!("{later:016x}")));
            assert!(may_pack_of(first) && !as_before(|| may_pack_of(first)) && packs_anew(&format!("{first:016x}")));
            for &h in HEAP_VIEW_LATER {
                assert!(timed_of(h), "{h:016x}: it has the heap view in any case");
                assert!(formed_anew(&format!("{h:016x}")) && !as_before(|| heap_view_of(h)));
            }
            let same = TIMED.iter().find(|h| !HEAP_VIEW_LATER.contains(h)).unwrap();
            assert!(!formed_anew(&format!("{same:016x}")));
        }
        assert!(!formed_anew("no hash"));
    }

    /// The decoration blur's two programs, and no other, read their table's SRV with bounds.
    #[test]
    fn bounded_scalar_reads_name_the_decoration_blur_only() {
        for h in [0xfd67_a8f1_ed9d_bd52, 0x99c7_7b68_6a2d_332c] {
            let on = Lowering { bounded_scalar_reads: true, timed: timed_of(h), ..Lowering::default() };
            assert_eq!(lowering_of(h), on, "{h:016x}");
        }
        assert!(!lowering_of(0xfd67_a8f1_ed9d_bd53).bounded_scalar_reads);
        assert_eq!(BOUNDED_SCALAR_READS.len(), 2);
    }
}

/// What [`CLASS_CONES`] would do for the title's programs.
#[cfg(test)]
mod class_cone_tests {
    /// `LARP_CLASS_CONES=all LARP_KNOWN_PIPELINES=<folder> cargo test -p larp-shader class_cones_of_the_local_list
    /// -- --ignored --nocapture`: of every program of a run's list that tests for NaN or infinity, how many of its
    /// legacy products no tested value is made of.
    #[test]
    #[ignore = "reads a local list of the title's programs (LARP_KNOWN_PIPELINES=<its folder>)"]
    fn class_cones_of_the_local_list() {
        use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
        let dir = std::path::PathBuf::from(std::env::var_os("LARP_KNOWN_PIPELINES").expect("LARP_KNOWN_PIPELINES names the folder"));
        crate::emit::set_view_heap_limit(999_999);
        crate::emit::set_view_title_limit(606_782);
        crate::emit::set_host_nvidia(true);
        crate::emit::set_host_max_wave(32);
        let b = std::fs::read(dir.join("created-shaders.bin")).unwrap();
        let (mut at, mut all) = (8, Vec::new());
        while at + 4 <= b.len() {
            let len = u32::from_le_bytes(b[at..at + 4].try_into().unwrap()) as usize;
            if at + 4 + len > b.len() {
                break;
            }
            all.push(&b[at + 4..at + 4 + len]);
            at += 4 + len;
        }
        let next = AtomicUsize::new(0);
        std::thread::scope(|s| {
            for _ in 0..std::thread::available_parallelism().map_or(4, |n| n.get().saturating_sub(2).max(1)) {
                s.spawn(|| {
                    while let Some(c) = all.get(next.fetch_add(1, Relaxed)) {
                        if !crate::Container::parse(c).is_ok_and(|c| super::class_cones_of(super::hash(&c))) {
                            continue;
                        }
                        crate::emit::lower::HELD_PRODUCTS.set([0; 3]);
                        let Ok(made) = crate::emit::translate(c) else { continue };
                        let [held, plain, tested] = crate::emit::lower::HELD_PRODUCTS.get();
                        if held != 0 {
                            let h = crate::Container::parse(c).map_or(0, |c| super::hash(&c));
                            println!("cone {h:016x} {:?} held {held} plain {plain} tested {tested} timed {}", made.stage, super::timed_of(h));
                        }
                    }
                });
            }
        });
    }
}

#[cfg(test)]
mod tiled_shadow_tests {
    use super::stripped_gone_of;

    #[test]
    fn tiled_shadows_keep_distinct_routes_and_guarded_fallbacks() {
        let paired = [
            0xab5455fc6abb804f, 0x31d703207b51549a, 0x1d44a723bdebbf27,
            0x65de113e23fa4fdd, 0x466ec41d3f9d24c0, 0x56f3bf2d9388e5a7,
            0x240cb516c1af0bc3, 0xb4b0427232707598, 0xabd7a22106898c66,
            0xd7db57731ada919b, 0x804b342cb4b9d1e9, // existing MiscCB route
        ];
        for h in paired {
            assert_eq!(super::rule_of(h), Some(super::Rule::LanePairs), "{h:016x}");
            assert!(stripped_gone_of(h), "missing guarded fallback: {h:016x}");
        }
        // The six #432 routes, plus the translated fallback for plain Cascades.
        for h in [0xf133e35efed2a48a, 0x20b78ee12ecdb57d, 0xce79e9eba7ae0348,
                  0xfa0bd10a35bfef3c, 0x922e1d0ee1e19a85, 0xbe6ce5d849d51127,
                  0x191ecaed66eea3b1] {
            assert_eq!(super::rule_of(h), None, "{h:016x}");
            assert!(stripped_gone_of(h), "missing guarded form: {h:016x}");
        }
    }
}
