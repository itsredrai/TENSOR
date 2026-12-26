//! TENSOR: the copies between depth textures and their colour twins that
//! carry nothing new.
//!
//! The host gives a depth texture no unordered access, so the title's
//! shaders write a colour twin of it (`crate::resource::Twin`). The two are
//! copied at the title's barriers: the texture into the twin where one takes
//! it into UNORDERED_ACCESS, the twin into the texture where one takes it
//! out (`crate::host::HostList::twin_in`, `twin_out`). On a GTX 1650 that is
//! 1.0 ms of a frame of 59, and much of it moves texels that the next
//! program overwrites or that nobody changed.
//!
//! **Cached shadow maps** (`LARP_SHADOW_COPIES`, [`puts_off`]). The title
//! keeps the static part of each lamp's shadow map and copies it over the
//! map it draws into, two to eleven maps a frame, with `CS_DepthCopy`. On
//! the host that was three copies for one: map into twin (0.22 ms), the
//! program into the twin (0.09), twin into map (0.27). Now the copy at the
//! entry is put off ([`Held`]). Only programs known to look at no twin may
//! pass while it is ([`Program::Blind`]: the culls that stand between);
//! anything else has it recorded first, where it used to stand. If
//! `CS_DepthCopy` comes, it is recorded as what it does, a copy of whole
//! slices from one depth texture to the other ([`depth_copies`]), and the
//! map itself then holds what the title wrote: nothing is owed to it at the
//! barrier that takes it out. The bits are the same either way (the title's
//! translated program and the copy side by side on the card, five sizes,
//! random, ramp and drawn depth: no texel differs), and six maps of 256 x 256
//! x 3 take 135 us in place of 289.
//!
//! That barrier often stands in another list. The title records its lists
//! side by side, and submits them in an order of its own: a list being
//! recorded cannot know whether another one, recorded at the same moment,
//! left the texels in the map or in the twin. If it guessed, it would copy a
//! stale twin over a shadow map: a lamp without shadows, or with those of
//! its neighbour. So what a list does here is only written down, and the
//! answer is found where the order is known, at the submission, list after
//! list: each depth texture keeps which of its subresources *passed by* the
//! twin (`HostTexture::passed`: the title has them in unordered access and
//! the texture itself holds them). A list that takes such ones out of
//! unordered access copies nothing; one whose commands name the twin gets
//! the texture's texels into it ahead of it. Both work whatever the switch
//! says, so it can be turned between any two lists.
//!
//! **A twin that still holds what it gave** (`LARP_TWIN_KEPT`, [`keeps`]).
//! The lighting's material depth is taken out of unordered access, read by
//! some thirty programs and taken back in: 0.08 ms for a copy of the very
//! texels the twin gave a moment ago. Where the list wrote nothing into the
//! texture in between, the twin is left as it is. The title's barriers alone
//! do not show that: they take this texture to DEPTH_STENCIL_WRITE each time,
//! and only dispatches follow before it is read (two dumps, four frames). So
//! in that layout a texture counts as written once the list noted a draw or a
//! clear that does it ([`writes_noted`]).

use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering::Relaxed};

use crate::live::Live;

static SHADOW_COPIES: Live = Live::new("LARP_SHADOW_COPIES", true);
static TWIN_KEPT: Live = Live::new("LARP_TWIN_KEPT", true);

/// A copy recorded for a `CS_DepthCopy` was not what the program would have
/// done, as its list's submission found ([`refuse`]): no more of them.
static REFUSED: AtomicBool = AtomicBool::new(false);

/// Whether the copy into a twin is put off at the barrier that asks for it,
/// and `CS_DepthCopy` recorded as copies between the depth textures.
pub(crate) fn puts_off() -> bool {
    SHADOW_COPIES.on() && !REFUSED.load(Relaxed)
}

/// Whether a twin that still holds its texture's texels is not given them
/// again.
pub(crate) fn keeps() -> bool {
    TWIN_KEPT.on()
}

/// A recorded copy stands on something that was not so when its list was
/// submitted (`why`): said once, and the program runs itself from here on.
#[cold]
pub(crate) fn refuse(why: &str) {
    if !REFUSED.swap(true, Relaxed) {
        tracing::warn!("depth twins: a shadow map's copy was recorded on something that had changed by its submission ({why}): the title's program runs again from here on");
    }
}

/// For the twins' line in the log (`crate::resource::twins_line`), since the
/// start: copies into twins put off; those of them made after all; dispatches
/// recorded as copies between depth textures; barriers out of unordered
/// access with nothing to copy for that; copies into twins made at a
/// submission; and copies into twins left out because they held it.
pub(crate) static COUNTS: [AtomicU64; 6] = [const { AtomicU64::new(0) }; 6];
pub(crate) const PUT_OFF: usize = 0;
pub(crate) const MADE_AFTER_ALL: usize = 1;
pub(crate) const DEPTH_COPIES: usize = 2;
pub(crate) const NOTHING_OWED: usize = 3;
pub(crate) const LATE_IN: usize = 4;
pub(crate) const STILL_HELD: usize = 5;

pub(crate) fn count(what: usize) {
    COUNTS[what].fetch_add(1, Relaxed);
}

/// The host layout behind which a texture that had what its twin holds could
/// last be written ([`Gave`]), for the same line: with [`DEPTH_STENCIL_WRITE`]
/// there, a draw or a clear wrote it, and the copy back in was needed.
pub(crate) static WRITABLE: AtomicU32 = AtomicU32::new(u32::MAX);

/// What is known of a program of the title's here.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) enum Program {
    #[default]
    Other,
    /// Looks at no depth texture's twin: it stores to no texture at all, and
    /// stands between the barrier and `CS_DepthCopy`.
    Blind,
    /// `CS_DepthCopy`: whole slices of one texture into another
    /// ([`depth_copies`]).
    Copy,
    /// `CS_DepthUpscale` (`crate::depthshown`).
    Upscale,
    /// A pixel or compute program that stands behind that one and looks at no
    /// depth texture: the dither over the finished picture, the blur's copies,
    /// the minimap and the interface but for those of its programs that hide
    /// what they draw behind the scene.
    Plain,
}

/// The program of `stage` with hash `hash` (`crate::pipeline::Shader`). By
/// the hash and not the name: what is said of them here was read in the
/// code of these very containers.
pub(crate) fn program(stage: &str, hash: &str) -> Program {
    match (stage, hash) {
        // CS_BatchCullInitArgs, CS_BatchCullMeshlets_ParaboloidShadows and
        // CS_BatchCullPreSkinnedMeshlets_ParaboloidShadows.
        ("compute", "9146291b38ea9ce1" | "764ca63daec9c616" | "87bf9e3f2bf2f052") => Program::Blind,
        ("compute", "ec982aaadc623a49") => Program::Copy,
        ("compute", "53bf43a0abccda0e") => Program::Upscale,
        // ComputeLuxCompressionInfoSmooth.
        ("compute", "3fe821a8916a4564") => Program::Plain,
        // PS_CopyDithering, PS_BlitColour, PS_BlitDiffuse, PS_PassthroughCopy,
        // PS_GaussianPyramidAnalysis, PS_GaussianPyramidSynthesis, PS_Clear.
        (
            "pixel",
            "b30b0ce52e51bc0c" | "edc1cad8ffb79bc9" | "1092022f53279ee7" | "8653e7e2dc1e88dc" | "dfa53500ff122e4e"
            | "488bc9fa457323b5" | "06295fb1d1aefb78",
        ) => Program::Plain,
        // PS_MapBGSheen, PS_MinimapDraw, PS_MinimapWaterDraw,
        // PS_OutlinesRender, PS_DrawMask, PS_DrawRoundedMask,
        // PS_DrawRoundedBorder.
        (
            "pixel",
            "9c089a8d8d276cb7" | "af0cbb33fc5c402f" | "61d47169dce53a3b" | "a81ef4e3589ae3fa" | "4e0caf64565aac67"
            | "2b8d09f065b4908f" | "8048618c97ebcf51",
        ) => Program::Plain,
        // The interface's: FVertexCxformEAlpha (two), FTexTGCxformEAlpha,
        // FTexTGCxformEAlphaDither, FSolid, the two with a gradient's mask,
        // FVertexEAlpha (two), FTexTGEAlpha, FTexTGEAlphaDither, FText (two).
        (
            "pixel",
            "e370f602fa0db9b2" | "02c6cf86ca283ce1" | "46447d58f4954cd1" | "a1f23b1756077215" | "d6cb1d3aba5b7971"
            | "872592596b3651f0" | "ef39b3d17eb0a1ec" | "013b71326830b11b" | "a820d0c3bdb59905" | "82ba5eae46a856a4"
            | "de80067ca859ebbf" | "fb0b42420f99e5e7" | "59488c88b69f7bc5",
        ) => Program::Plain,
        _ => Program::Other,
    }
}

/// The subresources in a barrier's range `sub` of a texture of `shape` (mips,
/// slices, planes), a bit each by index. None for a texture of several planes
/// or more than 64 subresources, and for a range that leaves the texture:
/// those are copied where they always were.
pub(crate) fn mask(sub: [u32; 6], [mips, slices, planes]: [u32; 3]) -> Option<u64> {
    let all = all([mips, slices, planes])?;
    let [first_mip, mip_count, first_slice, slice_count, first_plane, plane_count] = sub;
    if mip_count == 0 {
        // The first field is one subresource's index, or all of them.
        return if first_mip == u32::MAX {
            Some(all)
        } else {
            (first_mip < mips * slices).then(|| 1 << first_mip)
        };
    }
    let end_mip = first_mip.checked_add(mip_count)?;
    let end_slice = first_slice.checked_add(slice_count)?;
    if end_mip > mips || end_slice > slices || slice_count == 0 || first_plane != 0 || plane_count != 1 {
        return None;
    }
    let bits = (first_slice..end_slice).flat_map(|slice| (first_mip..end_mip).map(move |mip| mip + slice * mips));
    Some(bits.fold(0, |mask, bit| mask | 1 << bit))
}

/// Every subresource of a texture of `shape`, as [`mask`] has them.
fn all([mips, slices, planes]: [u32; 3]) -> Option<u64> {
    let total = mips.checked_mul(slices)?;
    (planes == 1 && (1..=64).contains(&total)).then(|| u64::MAX >> (64 - total))
}

/// The subresources `mask` of a texture of `shape` as barrier ranges: the
/// whole texture, or one after the other.
pub(crate) fn ranges(mask: u64, shape: [u32; 3]) -> Vec<[u32; 6]> {
    if all(shape) == Some(mask) {
        return vec![crate::barriers::WHOLE];
    }
    (0..64).filter(|bit| mask & 1 << bit != 0).map(|bit| [bit, 0, 0, 0, 0, 0]).collect()
}

/// What a list has done so far with a depth texture that it took into
/// unordered access and whose twin it gave nothing: a bit for each
/// subresource ([`mask`]).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) struct Held {
    /// The copy into the twin is put off. The texture holds the texels, and
    /// nothing that could look at the twin was recorded since.
    pending: u64,
    /// A copy between depth textures stands in for the program that would
    /// have written the twin: the texture holds what the title wrote.
    settled: u64,
    /// This list says how these stand behind it ([`Held::behind`]).
    known: u64,
}

impl Held {
    /// A barrier takes `mask` into unordered access, with what it holds.
    pub(crate) fn enters(&mut self, mask: u64) {
        self.pending |= mask;
        self.settled &= !mask;
        self.known |= mask;
    }

    /// A barrier drops what `mask` holds: whatever the twin has is as good.
    pub(crate) fn drops(&mut self, mask: u64) {
        self.pending &= !mask;
        self.settled &= !mask;
        self.known |= mask;
    }

    /// A barrier takes `mask` out of unordered access: those of them the
    /// twin has to be copied out for, as far as this list goes. First the
    /// ones this list took in itself: the copy belongs where the barrier is.
    /// Then those that lists ahead of it took in: where the texels are is
    /// known at the submission ([`left`]).
    pub(crate) fn leaves(&mut self, mask: u64) -> [u64; 2] {
        let owed = mask & !(self.pending | self.settled);
        let owed = [owed & self.known, owed & !self.known];
        self.drops(mask);
        owed
    }

    /// Whole subresources `mask` of the texture itself are about to be given
    /// what the title's program writes to them. None if this list did not
    /// take all of them into unordered access or gave some to the twin; else
    /// whether a copy of this list wrote one of them before.
    pub(crate) fn settles(&mut self, mask: u64) -> Option<bool> {
        if mask & !(self.pending | self.settled) != 0 {
            return None;
        }
        let again = self.settled & mask != 0;
        self.pending &= !mask;
        self.settled |= mask;
        Some(again)
    }

    /// Something that may look at the twin is about to be recorded (`all`;
    /// else something that may look at those put off alone): the
    /// subresources put off, and those a copy of this list wrote. The twin
    /// holds them from here.
    pub(crate) fn gives(&mut self, all: bool) -> [u64; 2] {
        let given = [self.pending, if all { self.settled } else { 0 }];
        self.pending = 0;
        self.settled &= !given[1];
        given
    }

    pub(crate) fn pending(&self) -> bool {
        self.pending != 0
    }

    pub(crate) fn settled(&self) -> bool {
        self.settled != 0
    }

    /// The subresources that passed by the twin once this list has run, of
    /// `passed` before it. (None is put off any more when a list closes.)
    pub(crate) fn behind(&self, passed: u64) -> u64 {
        passed & !self.known | self.settled
    }
}

/// At a submission: a list takes `mask` out of unordered access ahead of all
/// its commands. The subresources its twin is copied out for, and those that
/// passed by the twin from there on, of `passed` before it.
pub(crate) fn left(passed: u64, mask: u64) -> (u64, u64) {
    (mask & !passed, passed & !mask)
}

/// One side of a `CS_DepthCopy`: what its view shows of a depth texture of
/// one plane.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Slices {
    /// The texture's mips, slices and planes, and its size at mip 0.
    pub(crate) shape: [u32; 3],
    pub(crate) size: [u32; 2],
    pub(crate) mip: u32,
    pub(crate) first: u32,
    pub(crate) count: u32,
}

/// The mip, the first slice and the number of slices that view `desc` (its
/// words) shows of a texture of 16-bit depth, if it shows an array's texels
/// as they are: through one 16-bit channel, a shader view without a limit on
/// the mips. (A 16-bit normalized value goes through a float and back
/// unchanged; for 32-bit depth that is not so of every bit pattern.)
pub(crate) fn viewed(desc: &[u32; 10], unordered: bool) -> Option<[u32; 3]> {
    const ARRAY: u32 = 5;
    // R16 typeless, D16_UNORM, R16_UNORM.
    if desc[1] != ARRAY || !matches!(desc[0], 53 | 55 | 56) {
        return None;
    }
    if unordered {
        return (desc[5] == 0).then_some([desc[2], desc[3], desc[4]]);
    }
    let plain = desc[2] & 7 == 0 && desc[8] == 0 && f32::from_bits(desc[9]) <= 0.0;
    plain.then_some([desc[4], desc[6], desc[7]])
}

/// The copies a dispatch of `groups` groups of `CS_DepthCopy` comes to, each
/// the subresource read and the one written; none if it does anything else
/// than copy whole slices texel by texel.
///
/// The program (16 x 16 threads a group, one slice a group's z): thread p
/// gathers the four texels of `from` around (2 p + 0.5) times its constants'
/// first two words and stores them at 2 p, 2 p + (1, 0), (0, 1) and (1, 1) of
/// `to`; the slices are z plus the third and the fourth word. With 1 / width
/// and 1 / height for the first two, the four are the texels of the same
/// place. That is exact where the size is a power of two (the products are,
/// then), as a shadow map's is; any other is left to the program.
pub(crate) fn depth_copies(constants: [u32; 4], groups: [u32; 3], from: Slices, to: Slices) -> Option<Vec<[u32; 2]>> {
    // Texels a group covers in each direction.
    const GROUP: u32 = 32;
    let size = |s: Slices| s.size.map(|n| n.checked_shr(s.mip).unwrap_or(0));
    let [width, height] = size(from);
    if size(to) != [width, height] || !width.is_power_of_two() || !height.is_power_of_two() {
        return None;
    }
    if from.shape[2] != 1 || to.shape[2] != 1 {
        return None;
    }
    if constants[..2] != [width, height].map(|n| (1.0 / n as f32).to_bits()) {
        return None;
    }
    let covers = |n: u32, texels: u32| n.checked_mul(GROUP).is_some_and(|n| n >= texels);
    if !covers(groups[0], width) || !covers(groups[1], height) || groups[2] == 0 || groups[2] > to.count {
        return None;
    }
    let index = |s: Slices, base: u32, z: u32| {
        let [mips, slices, _] = s.shape;
        let shown = base.checked_add(z).filter(|n| *n < s.count)?;
        let slice = s.first.checked_add(shown).filter(|n| *n < slices)?;
        (s.mip < mips).then(|| s.mip + slice * mips)
    };
    (0..groups[2]).map(|z| Some([index(from, constants[2], z)?, index(to, constants[3], z)?])).collect()
}

/// Whether a texture in host layout `layout` can only be read, by the
/// specification's table of what each layout is compatible with: GENERIC_READ,
/// DEPTH_STENCIL_READ, SHADER_RESOURCE, COPY_SOURCE, RESOLVE_SOURCE, and the
/// direct queue's own of these. (Not COMMON, which a copy may write in.)
pub(crate) fn only_read(layout: u32) -> bool {
    matches!(layout, 1 | 5 | 6 | 7 | 9 | 19 | 21 | 22)
}

/// The layout for depth writes, by its number.
pub(crate) const DEPTH_STENCIL_WRITE: u32 = 4;

/// Whether a list notes whatever it writes into a depth texture that is in
/// host layout `layout`: there is nothing to note where it can only be read
/// ([`only_read`]), and [`DEPTH_STENCIL_WRITE`] allows no other writes than
/// those of draws and clears, each of which is noted
/// (`crate::host::HostList::uses`). In any other layout a copy or a shader may
/// write it.
pub(crate) fn writes_noted(layout: u32) -> bool {
    layout == DEPTH_STENCIL_WRITE || only_read(layout)
}

/// The depth textures with a stencil plane whose twins still hold what they
/// gave them in this list, each with that twin, by address: since then nothing
/// of the list could write either. (The list names both, which keeps them.)
#[derive(Default)]
pub(crate) struct Gave(Vec<(usize, usize)>);

impl Gave {
    /// The whole of `twin` was copied into `depth`.
    pub(crate) fn gives(&mut self, depth: usize, twin: usize) {
        self.0.push((depth, twin));
    }

    /// `depth` or its twin may be written from here. Whether the twin held
    /// what it gave until now.
    pub(crate) fn differs(&mut self, depth: usize) -> bool {
        let had = self.0.len();
        self.0.retain(|gave| gave.0 != depth);
        self.0.len() != had
    }

    /// Whether `twin` holds what `depth` does, asked where the texture enters
    /// unordered access: no longer, from here.
    pub(crate) fn still(&mut self, depth: usize, twin: usize) -> bool {
        let holds = self.0.contains(&(depth, twin));
        self.differs(depth);
        holds
    }

    pub(crate) fn is_empty(&self) -> bool {
        self.0.is_empty()
    }

    pub(crate) fn clear(&mut self) {
        self.0.clear();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::barriers::WHOLE;

    #[test]
    fn a_range_names_its_subresources() {
        assert_eq!(mask(WHOLE, [1, 3, 1]), Some(0b111));
        assert_eq!(mask(WHOLE, [1, 64, 1]), Some(u64::MAX));
        assert_eq!(mask([2, 0, 0, 0, 0, 0], [1, 3, 1]), Some(0b100));
        assert_eq!(mask([0, 1, 1, 2, 0, 1], [1, 3, 1]), Some(0b110));
        // Mip 1 of slices 0 and 1, of two mips.
        assert_eq!(mask([1, 1, 0, 2, 0, 1], [2, 3, 1]), Some(0b1010));
        // Outside the texture, no slice, another plane, too many, two planes.
        assert_eq!(mask([3, 0, 0, 0, 0, 0], [1, 3, 1]), None);
        assert_eq!(mask([0, 1, 1, 3, 0, 1], [1, 3, 1]), None);
        assert_eq!(mask([0, 1, 1, u32::MAX, 0, 1], [1, 3, 1]), None);
        assert_eq!(mask([0, 1, 0, 0, 0, 1], [1, 3, 1]), None);
        assert_eq!(mask([0, 1, 0, 3, 1, 1], [1, 3, 1]), None);
        assert_eq!(mask(WHOLE, [1, 65, 1]), None);
        assert_eq!(mask(WHOLE, [1, 1, 2]), None);
        assert_eq!(ranges(0b111, [1, 3, 1]), [WHOLE]);
        assert_eq!(ranges(0b101, [1, 3, 1]), [[0, 0, 0, 0, 0, 0], [2, 0, 0, 0, 0, 0]]);
        assert_eq!(ranges(u64::MAX, [1, 64, 1]), [WHOLE]);
        assert!(ranges(0, [1, 3, 1]).is_empty());
    }

    #[test]
    fn programs_are_known_by_their_hash_and_stage() {
        assert_eq!(program("compute", "ec982aaadc623a49"), Program::Copy);
        assert_eq!(program("compute", "9146291b38ea9ce1"), Program::Blind);
        assert_eq!(program("compute", "764ca63daec9c616"), Program::Blind);
        assert_eq!(program("compute", "87bf9e3f2bf2f052"), Program::Blind);
        assert_eq!(program("pixel", "ec982aaadc623a49"), Program::Other);
        assert_eq!(program("compute", "53bf43a0abccda0e"), Program::Upscale);
        assert_eq!(program("pixel", "b30b0ce52e51bc0c"), Program::Plain);
        assert_eq!(program("vertex", "b30b0ce52e51bc0c"), Program::Other);
        // A marker hidden behind the scene reads that depth.
        assert_eq!(program("pixel", "91cbe89832eb575b"), Program::Other);
        assert_eq!(program("compute", "71883e40620a567a"), Program::Other);
    }

    /// The title's shadow map of a lamp: 256 x 256, three slices.
    fn lamp() -> Slices {
        Slices { shape: [1, 3, 1], size: [256, 256], mip: 0, first: 0, count: 3 }
    }

    fn one_over(width: u32, height: u32, from: u32, to: u32) -> [u32; 4] {
        [(1.0 / width as f32).to_bits(), (1.0 / height as f32).to_bits(), from, to]
    }

    #[test]
    fn a_plain_copy_of_slices_is_known() {
        let whole = Some(vec![[0, 0], [1, 1], [2, 2]]);
        assert_eq!(depth_copies(one_over(256, 256, 0, 0), [8, 8, 3], lamp(), lamp()), whole);
        // One slice, from the views' first and the constants' third and fourth words.
        let view = Slices { first: 1, count: 2, ..lamp() };
        assert_eq!(depth_copies(one_over(256, 256, 1, 0), [8, 8, 1], view, lamp()), Some(vec![[2, 0]]));
        assert_eq!(depth_copies(one_over(256, 256, 0, 1), [8, 8, 1], lamp(), view), Some(vec![[0, 2]]));
        // More groups than the texture is wide write outside it, which does nothing.
        assert_eq!(depth_copies(one_over(256, 256, 0, 0), [9, 8, 3], lamp(), lamp()), whole);
        // Into mip 1 of a larger one.
        let large = Slices { shape: [2, 3, 1], size: [512, 512], mip: 1, first: 0, count: 3 };
        assert_eq!(
            depth_copies(one_over(256, 256, 0, 0), [8, 8, 3], lamp(), large),
            Some(vec![[0, 1], [1, 3], [2, 5]])
        );
        // Not square.
        let long = Slices { size: [256, 512], ..lamp() };
        assert_eq!(depth_copies(one_over(256, 512, 0, 0), [8, 16, 3], long, long), whole);
    }

    #[test]
    fn anything_else_runs_the_program() {
        let copies = |constants, groups, from, to| depth_copies(constants, groups, from, to).is_some();
        let same = one_over(256, 256, 0, 0);
        // Another scale, a part of the texture, no slice, too many slices.
        assert!(!copies(one_over(512, 512, 0, 0), [8, 8, 3], lamp(), lamp()));
        assert!(!copies(one_over(256, 512, 0, 0), [8, 8, 3], lamp(), lamp()));
        assert!(!copies(same, [7, 8, 3], lamp(), lamp()));
        assert!(!copies(same, [8, 4, 3], lamp(), lamp()));
        assert!(!copies(same, [8, 8, 0], lamp(), lamp()));
        assert!(!copies(same, [8, 8, 4], lamp(), lamp()));
        // The program takes the last slice of the view for one behind it.
        assert!(!copies(one_over(256, 256, 1, 0), [8, 8, 3], lamp(), lamp()));
        assert!(!copies(one_over(256, 256, 0, 1), [8, 8, 3], lamp(), lamp()));
        assert!(!copies(one_over(256, 256, u32::MAX, 0), [8, 8, 1], lamp(), lamp()));
        // A view past the texture's slices or mips.
        assert!(!copies(same, [8, 8, 3], Slices { first: 1, ..lamp() }, lamp()));
        assert!(!copies(same, [8, 8, 3], Slices { mip: 1, size: [512, 512], ..lamp() }, lamp()));
        assert!(!copies(same, [8, 8, 3], Slices { mip: 40, ..lamp() }, lamp()));
        // Two sizes, a size the product is not exact for, a stencil plane.
        assert!(!copies(same, [8, 8, 3], lamp(), Slices { size: [256, 128], ..lamp() }));
        let odd = Slices { size: [320, 320], ..lamp() };
        assert!(!copies(one_over(320, 320, 0, 0), [10, 10, 3], odd, odd));
        assert!(!copies(same, [8, 8, 3], Slices { shape: [1, 3, 2], ..lamp() }, lamp()));
    }

    #[test]
    fn a_view_has_to_show_the_texels_as_they_are() {
        // R16_UNORM, a texture array, red alone, mips from 0, slices 1 and 2.
        let read = [56, 5, 0x1688, 0, 0, 1, 1, 2, 0, 0];
        assert_eq!(viewed(&read, false), Some([0, 1, 2]));
        let written = [56, 5, 0, 1, 2, 0, 0, 0, 0, 0];
        assert_eq!(viewed(&written, true), Some([0, 1, 2]));
        let with = |at: usize, word: u32| {
            let mut view = read;
            view[at] = word;
            viewed(&view, false)
        };
        // 32-bit depth, no array, another channel, another plane, a limit on the mips.
        assert_eq!(with(0, 41), None);
        assert_eq!(with(1, 4), None);
        assert_eq!(with(2, 0x1689), None);
        assert_eq!(with(8, 1), None);
        assert_eq!(with(9, 1.0f32.to_bits()), None);
        assert_eq!(viewed(&[56, 5, 0, 1, 2, 1, 0, 0, 0, 0], true), None);
    }

    #[test]
    fn a_twin_holds_what_it_gave_until_either_is_written() {
        let mut gave = Gave::default();
        assert!(!gave.still(1, 2));
        gave.gives(1, 2);
        gave.gives(3, 4);
        assert!(gave.still(1, 2));
        // (Shaders write it from there.)
        assert!(!gave.still(1, 2));
        assert!(gave.differs(3) && !gave.differs(3));
        assert!(!gave.still(3, 4) && gave.is_empty());
        // Another twin of the texture's does not count.
        gave.gives(1, 2);
        assert!(!gave.still(1, 5));
        assert!([1, 5, 6, 7, 9, 19, 21, 22].into_iter().all(only_read));
        assert!(![0, 2, 3, 4, 8, 10, 11, 18, 20, 23, 24, u32::MAX].into_iter().any(only_read));
        assert!([1, 4, 5, 6, 7, 9, 19, 21, 22].into_iter().all(writes_noted));
        assert!(![0, 2, 3, 8, 10, 11, 18, 20, 23, 24, u32::MAX].into_iter().any(writes_noted));
    }

    /// The title's material depth, as its frames have it: out of unordered
    /// access to depth writes, on to a shader's read, and back in.
    #[test]
    fn the_material_depth_is_kept_unless_something_draws_into_it() {
        let passes = |gave: &mut Gave, layout| {
            if !writes_noted(layout) {
                gave.differs(1);
            }
        };
        let mut gave = Gave::default();
        gave.gives(1, 2);
        passes(&mut gave, DEPTH_STENCIL_WRITE);
        passes(&mut gave, 1);
        assert!(gave.still(1, 2));
        // With a draw or a clear in between, which the list notes as a write.
        gave.gives(1, 2);
        passes(&mut gave, DEPTH_STENCIL_WRITE);
        assert!(gave.differs(1));
        passes(&mut gave, 1);
        assert!(!gave.still(1, 2));
        // By way of a layout a copy may write in.
        gave.gives(1, 2);
        passes(&mut gave, 0);
        assert!(!gave.still(1, 2));
    }

    // One texture of three slices, its twin, and lists of the title's that are
    // recorded side by side and submitted in the title's order: whatever the
    // interleaving, every read finds what the title's one texture would hold.

    struct Dice(u64);

    impl Dice {
        fn roll(&mut self, below: u64) -> u64 {
            self.0 ^= self.0 << 13;
            self.0 ^= self.0 >> 7;
            self.0 ^= self.0 << 17;
            (self.0 >> 11) % below
        }

        /// Some of `of`, mostly all of it.
        fn some(&mut self, of: u64) -> u64 {
            let part = of & self.roll(8);
            if self.roll(3) == 0 && part != 0 { part } else { of }
        }
    }

    const ALL: u64 = 0b111;
    /// A slice's texels as one number; None: undefined.
    type Texels = [Option<u32>; 3];

    /// What the title records, over slices.
    #[derive(Clone, Copy, Debug)]
    enum Does {
        Enters(u64),
        Leaves(u64),
        /// Into unordered access with nothing kept.
        Drops(u64),
        Draws(u64, u32),
        /// A shader reads the depth texture: what it has to find.
        Reads(u64, Texels),
        /// A program known to look at no twin.
        Blind,
        /// `CS_DepthCopy`.
        Copies(u64, u32),
        /// Another program writes a part of the slices, through unordered access,
        Writes(u64, u32),
        /// or reads them so.
        Loads(u64, Texels),
    }

    /// What the host runs.
    #[derive(Clone, Copy, Debug)]
    enum Runs {
        In(u64),
        Out(u64),
        Draws(u64, u32),
        Reads(u64, Texels),
        /// A copy into the depth texture, or the program's writes to the twin.
        Fills { twin: bool, mask: u64, texels: u32 },
        Writes(u64, u32),
        Loads(u64, Texels),
    }

    #[derive(Default)]
    struct Recorded {
        does: Vec<Does>,
        next: usize,
        runs: Vec<Runs>,
        held: Held,
        left: Vec<(u64, bool)>,
        names: bool,
        /// Commands of the title's, or a list it goes on with.
        behind: bool,
        /// Texture and twin match there (`crate::host`'s `TwinSync`).
        synced: u64,
        closed: bool,
    }

    struct World {
        depth: [u32; 3],
        twin: [u32; 3],
        made: bool,
        past: bool,
        passed: u64,
        /// The submission asks what passed by the twin.
        asks: bool,
        /// Copies into the twin, out of it, and between depth textures.
        copies: [u32; 3],
        wrong: Option<String>,
    }

    fn slices(mask: u64) -> impl Iterator<Item = usize> {
        (0..3).filter(move |s| mask & 1 << s != 0)
    }

    impl Recorded {
        fn holds(&self) -> bool {
            self.held.pending() || self.held.settled()
        }

        fn copy(&mut self, w: &mut World, into_twin: bool, mask: u64) {
            w.made = true;
            self.names = true;
            if self.synced & mask != mask {
                self.runs.push(if into_twin { Runs::In(mask) } else { Runs::Out(mask) });
                self.synced = mask;
            }
        }

        fn gives(&mut self, w: &mut World, all: bool) {
            let [pending, settled] = self.held.gives(all);
            if pending | settled != 0 {
                // (Written by a copy of the list's own since they matched.)
                self.synced &= !settled;
                self.copy(w, true, pending | settled);
            }
        }

        /// As `crate::barriers` and `crate::host` record it, with the switch `on`.
        fn step(&mut self, w: &mut World, on: bool) {
            let Some(&does) = self.does.get(self.next) else {
                self.gives(w, false);
                self.closed = true;
                return;
            };
            self.next += 1;
            let opening = !self.behind;
            match does {
                Does::Enters(mask) if on || self.holds() => self.held.enters(mask),
                Does::Enters(mask) => self.copy(w, true, mask),
                Does::Leaves(mask) => {
                    let seen_to = on || self.holds();
                    let [mut here, before] = if seen_to { self.held.leaves(mask) } else { [0, mask] };
                    let named = w.made && self.names;
                    if before != 0 && opening && !named && (!w.made || seen_to && w.past) {
                        self.left.push((before, w.made));
                    } else {
                        here |= before;
                    }
                    if here != 0 {
                        self.copy(w, false, here);
                    }
                }
                Does::Drops(mask) => {
                    self.synced = 0;
                    w.made |= !self.holds();
                    self.held.drops(mask);
                }
                Does::Draws(..) | Does::Reads(..) => {
                    self.gives(w, false);
                    self.runs.push(match does {
                        Does::Draws(mask, texels) => Runs::Draws(mask, texels),
                        Does::Reads(mask, texels) => Runs::Reads(mask, texels),
                        _ => unreachable!(),
                    });
                    (self.behind, self.synced) = (true, 0);
                }
                Does::Blind => (self.behind, self.synced) = (true, 0),
                Does::Copies(mask, texels) if on && self.holds() && self.held.settles(mask).is_some() => {
                    w.past = true;
                    self.runs.push(Runs::Fills { twin: false, mask, texels });
                    (self.behind, self.synced) = (true, 0);
                }
                Does::Copies(..) | Does::Writes(..) | Does::Loads(..) => {
                    (w.made, self.names) = (true, true);
                    self.gives(w, true);
                    self.runs.push(match does {
                        Does::Copies(mask, texels) => Runs::Fills { twin: true, mask, texels },
                        Does::Writes(mask, texels) => Runs::Writes(mask, texels),
                        Does::Loads(mask, texels) => Runs::Loads(mask, texels),
                        _ => unreachable!(),
                    });
                    self.behind = true;
                    if !matches!(does, Does::Loads(..)) {
                        self.synced = 0;
                    }
                }
            }
        }
    }

    impl World {
        fn new(made: bool) -> World {
            World { depth: [901, 902, 903], twin: [801, 802, 803], made, past: false, passed: 0, asks: true, copies: [0; 3], wrong: None }
        }

        fn run(&mut self, runs: Runs) {
            match runs {
                Runs::In(mask) => {
                    self.copies[0] += 1;
                    slices(mask).for_each(|s| self.twin[s] = self.depth[s]);
                }
                Runs::Out(mask) => {
                    self.copies[1] += 1;
                    slices(mask).for_each(|s| self.depth[s] = self.twin[s]);
                }
                Runs::Draws(mask, texels) => slices(mask).for_each(|s| self.depth[s] = texels),
                Runs::Fills { twin: true, mask, texels } => slices(mask).for_each(|s| self.twin[s] = texels),
                Runs::Fills { twin: false, mask, texels } => {
                    self.copies[2] += 1;
                    slices(mask).for_each(|s| self.depth[s] = texels);
                }
                Runs::Writes(mask, texels) => slices(mask).for_each(|s| self.twin[s] = part_written(self.twin[s], texels)),
                Runs::Reads(mask, texels) | Runs::Loads(mask, texels) => {
                    let has = if matches!(runs, Runs::Reads(..)) { self.depth } else { self.twin };
                    if slices(mask).any(|s| texels[s].is_some_and(|t| t != has[s])) {
                        self.wrong.get_or_insert_with(|| format!("{runs:?} finds {has:?}"));
                    }
                }
            }
        }

        /// As `HostList::late_twins` and the list behind it.
        fn submit(&mut self, list: &Recorded) {
            for &(mask, had) in &list.left {
                let (owed, passed) = if self.asks { left(self.passed, mask) } else { (mask, 0) };
                self.passed = passed;
                if owed != 0 && (had || self.made) {
                    self.run(Runs::Out(owed));
                }
            }
            if list.names && self.passed != 0 {
                if self.asks {
                    self.run(Runs::In(self.passed));
                }
                self.passed = 0;
            }
            self.passed = list.held.behind(self.passed);
            list.runs.iter().for_each(|&runs| self.run(runs));
        }

        /// Records `lists` side by side, a step of one of them at a time, and
        /// submits each once it and all ahead of it are there.
        fn play(&mut self, mut lists: Vec<Recorded>, dice: &mut Dice, mut on: impl FnMut(&mut Dice) -> bool) {
            let mut sent = 0;
            while sent < lists.len() {
                if lists[sent].closed && dice.roll(2) == 0 {
                    self.submit(&lists[sent]);
                    sent += 1;
                    continue;
                }
                let open: Vec<usize> = (sent..lists.len().min(sent + 5)).filter(|&i| !lists[i].closed).collect();
                if !open.is_empty() {
                    let i = open[dice.roll(open.len() as u64) as usize];
                    let on = on(dice);
                    lists[i].step(self, on);
                }
            }
        }
    }

    /// What a slice of `texels` is after a program wrote a part of it.
    fn part_written(texels: u32, by: u32) -> u32 {
        texels.wrapping_mul(31).wrapping_add(by)
    }

    /// Lists as a title could record them: a valid order of barriers and uses.
    fn title(dice: &mut Dice) -> Vec<Recorded> {
        let mut unordered = if dice.roll(2) == 0 { ALL } else { 0 };
        let mut holds: Texels = [None; 3];
        let mut stamp = 1000;
        (0..8)
            .map(|_| {
                let mut does = Vec::new();
                for _ in 0..1 + dice.roll(7) {
                    stamp += 1;
                    let (inside, outside) = (unordered, ALL & !unordered);
                    let next = match dice.roll(12) {
                        0 | 1 if outside != 0 => Does::Enters(dice.some(outside)),
                        2 | 3 if inside != 0 => Does::Leaves(dice.some(inside)),
                        4 if dice.roll(3) == 0 => Does::Drops(dice.some(ALL)),
                        5 if outside != 0 => Does::Draws(dice.some(outside), stamp),
                        6 if outside != 0 => Does::Reads(dice.some(outside), holds),
                        7 | 8 if inside != 0 => Does::Copies(dice.some(inside), stamp),
                        9 if inside != 0 => Does::Writes(dice.some(inside), stamp),
                        10 if inside != 0 => Does::Loads(dice.some(inside), holds),
                        _ => Does::Blind,
                    };
                    match next {
                        Does::Enters(mask) => unordered |= mask,
                        Does::Leaves(mask) => unordered &= !mask,
                        Does::Drops(mask) => {
                            unordered |= mask;
                            slices(mask).for_each(|s| holds[s] = None);
                        }
                        Does::Draws(mask, t) | Does::Copies(mask, t) => slices(mask).for_each(|s| holds[s] = Some(t)),
                        Does::Writes(mask, t) => {
                            slices(mask).for_each(|s| holds[s] = holds[s].map(|has| part_written(has, t)));
                        }
                        Does::Reads(..) | Does::Loads(..) | Does::Blind => {}
                    }
                    does.push(next);
                }
                // What the lists leave is read by a last one's end.
                does.push(Does::Reads(ALL & !unordered, holds));
                Recorded { does, behind: dice.roll(4) == 0, ..Recorded::default() }
            })
            .collect()
    }

    #[test]
    fn every_read_finds_what_the_titles_one_texture_holds() {
        let mut copied = [0u32; 3];
        for seed in 1..30_000u64 {
            let mut dice = Dice(seed.wrapping_mul(0x9e37_79b9_7f4a_7c15) | 1);
            let lists = title(&mut dice);
            let said: Vec<_> = lists.iter().map(|l| l.does.clone()).collect();
            let mut w = World::new(dice.roll(2) == 0);
            // On, off, and turned at any moment.
            let how = seed % 4;
            w.play(lists, &mut dice, |dice| if how == 0 { false } else { how < 3 || dice.roll(2) == 0 });
            assert_eq!(w.wrong, None, "seed {seed}: {said:?}");
            copied.iter_mut().zip(w.copies).for_each(|(all, n)| *all += n);
        }
        assert!(copied.iter().all(|&n| n > 1_000), "{copied:?}");
    }

    /// A list that takes the copy out for granted puts a stale twin over the
    /// map: what the submission has to be asked for.
    #[test]
    fn a_list_alone_cannot_know() {
        let wrong = (1..2_000u64).any(|seed| {
            let mut dice = Dice(seed.wrapping_mul(0x9e37_79b9_7f4a_7c15) | 1);
            let lists = title(&mut dice);
            let mut w = World::new(true);
            w.asks = false;
            w.play(lists, &mut dice, |_| true);
            w.wrong.is_some()
        });
        assert!(wrong);
    }

    /// The title's frames: the map taken into unordered access, the culls,
    /// `CS_DepthCopy`, and out of it in the same list or in one that is
    /// recorded before that one is.
    #[test]
    fn a_shadow_maps_copy_is_one_copy() {
        let frame = |at: u32, apart: bool| {
            let mut first = vec![Does::Enters(ALL), Does::Blind, Does::Blind, Does::Copies(ALL, at)];
            let holds = [Some(at); 3];
            let mut second = Vec::new();
            if apart {
                first.push(Does::Blind);
                first.push(Does::Draws(0, 0));
                second.push(Does::Leaves(ALL));
            } else {
                first.push(Does::Leaves(ALL));
            }
            second.push(Does::Draws(0b1, at + 1));
            let third = vec![Does::Reads(ALL, [Some(at + 1), holds[1], holds[2]])];
            [first, second, third].map(|does| Recorded { does, ..Recorded::default() }).into_iter()
        };
        for (apart, made) in [(false, false), (false, true), (true, false), (true, true)] {
            for seed in 1..200 {
                let mut dice = Dice(seed * 77 + 1);
                let mut w = World::new(made);
                w.play(frame(1, apart).collect(), &mut dice, |_| true);
                // (With a twin from before, the first list to leave does not
                // know yet that its texture is written past it.)
                assert!(w.copies[2] == 1 && (made && apart || w.copies == [0, 0, 1]), "{:?}", w.copies);
                w.copies = [0; 3];
                w.play((1..5).flat_map(|f| frame(f * 10, apart)).collect(), &mut dice, |_| true);
                assert_eq!((w.copies, w.wrong), ([0, 0, 4], None));
            }
        }
        // As it was: three.
        let mut w = World::new(false);
        w.play(frame(1, true).collect(), &mut Dice(5), |_| false);
        assert_eq!((w.copies, w.wrong), ([1, 1, 0], None));
    }
}
