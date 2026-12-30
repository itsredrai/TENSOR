//! Our own compiled shaders in place of the translator's output, chosen by
//! the title program's hash (the binding contract: `shaders/replace/README.md`).
//!
//! The folder ([`folder`]) is `LARP_SHADER_REPLACE=<folder>` when that is
//! set, else the first that exists of `shader-replace` in the executable's
//! folder (a distribution's layout) and `..\..\shader-replace` from it (the
//! build tree: the executable is `target\<target>\<profile>\larp.exe`,
//! and the build compiles the replacements into `target\shader-replace`).
//! `larp run` and `translate` stop at their start, with the folders
//! they looked for, when none is found or it cannot be read ([`open`]):
//! the programs the layer runs are those with their replacements.
//!
//! The folder holds `<hash>.<stage>.dxil`: the 16 hex digits the layer
//! prints for a program, and `vertex`, `pixel`, `compute` or `mesh`. Only
//! the code is replaced: the translation still runs (or comes from the
//! shader cache, which therefore never holds a replacement) and its
//! [`HostShader`] is kept, its `dxil` swapped for the file's bytes. So a
//! replacement binds a subset of what the translation binds; that is
//! checked against the container's `PSV0` at the program's first use.
//!
//! The folder is read once per process, at [`open`]; every file is checked
//! then and a file that is not a usable container is refused with one
//! line. A refused file, or a replacement whose bindings the host does not
//! declare, leaves the translation in place.
//!
//! Beside a container, `<hash>.<stage>.views` declares the structure views
//! the replacement traces with ray queries ([`View`]): what the translation
//! of a program in `sites::TABLE` declares when its walk is substituted, for
//! a program whose walk is not. [`apply`] adds them to the translation's
//! interface. A view declared with `positions` also has its top level's
//! instance array and the pool of the triangles' positions (`crate::rt`) and
//! the counters (`u252`) bound, for the replacement's position reads. A
//! `heap` line says the replacement also traces structures it picks from the
//! view heap by index, which the layer shows in their slots (`crate::rt`
//! "heap slots").
//!
//! A program that does not translate has no interface to take. Its
//! replacement comes with `<hash>.<stage>.interface` ([`Interface`]): the
//! interface is made from the console's layout and that file
//! ([`without_translation`]).

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};

use larp_shader::emit::sites::{RTAS_VIEWS, SLOT_RT_COUNTS, SLOT_RTAS, USER_RTAS, is_rtas_slot};
use larp_shader::emit::{
    HostShader, ROOT_CBV_SPACE, SAMPLER_SPACE, SLOT_SHIFTS, SLOT_STRIDES, SLOT_TABLES, StaticSampler, USER_DATA_SPACE,
    USER_GROUP_BASE, USER_ZERO, UserData,
};
use larp_shader::{Container, DxilProgram, FourCC, HwStage, NativeProgram, ResourceType, RootType, ShaderKind};

/// The stages a replacement can be for, as the layer names them.
const STAGES: [(&str, ShaderKind); 4] = [
    ("vertex", ShaderKind::Vertex),
    ("pixel", ShaderKind::Pixel),
    ("compute", ShaderKind::Compute),
    ("mesh", ShaderKind::Mesh),
];

/// The layer's name of a translated program's stage.
pub fn stage_name(stage: HwStage) -> Option<&'static str> {
    match stage {
        HwStage::Vs => Some("vertex"),
        HwStage::Ps => Some("pixel"),
        HwStage::Cs => Some("compute"),
        HwStage::Ms => Some("mesh"),
        _ => None,
    }
}

/// A resource bound by register, as `PSV0` lists it.
#[derive(Debug, Clone, Copy)]
struct Binding {
    /// PSV resource type: 1 sampler, 2 CBV, 3 to 5 SRV (typed, raw,
    /// structured), 6 to 9 UAV (the same, and structured with a counter).
    kind: u32,
    space: u32,
    lower: u32,
    upper: u32,
    /// Whether the resource is a `RaytracingAccelerationStructure` (DXIL
    /// resource kind 16, in the records of `PSV0` version 1 and later; a raw
    /// SRV by its type).
    structure: bool,
}

/// DXIL's resource kind of a `RaytracingAccelerationStructure`.
const KIND_STRUCTURE: u32 = 16;

/// A structure view a replacement declares: the host top level bound at
/// `t<SLOT_RTAS + k> space1` is the one the title's view names that begins
/// at dword `dword` of the descriptor table at root parameter `slot`, as the
/// translation of a substituted walk declares it (`emit::sites`: root SRV
/// `SLOT_RTAS + k` and a user-data dword of kind `USER_RTAS + k` naming the
/// table and dword, which the shader does not read).
///
/// With `positions` (the word after the dword): also the root UAVs
/// `u<SLOT_INSTANCES + k> space1`, the instance array of that top level,
/// `u<SLOT_POOL> space1`, the pool of the bottom levels' copies of their
/// triangles' positions, and `u<SLOT_RT_COUNTS> space1`, the counters the
/// replacement adds to (`crate::rt::POSITION_COUNTS_AT`), all read only but
/// the counters.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct View {
    k: u8,
    slot: u8,
    dword: u32,
    positions: bool,
}

impl std::fmt::Display for Binding {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let (class, what) = match self.kind {
            4 if self.structure => ('t', "ray-tracing structure"),
            1 => ('s', "sampler"),
            2 => ('b', "constant buffer"),
            3 => ('t', "typed SRV"),
            4 => ('t', "raw SRV"),
            5 => ('t', "structured SRV"),
            6 => ('u', "typed UAV"),
            7 => ('u', "raw UAV"),
            8 => ('u', "structured UAV"),
            9 => ('u', "structured UAV with a counter"),
            _ => ('?', "resource of unknown type"),
        };
        write!(f, "{what} {class}{}", self.lower)?;
        if self.upper != self.lower {
            write!(f, "..{}", self.upper)?;
        }
        write!(f, " space{}", self.space)
    }
}

/// A replacement filename's 16 lowercase hexadecimal digits.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
struct ReplacementHash(u64);

impl ReplacementHash {
    fn parse(hash: &str) -> Option<Self> {
        if hash.len() != 16 || !hash.bytes().all(|b| matches!(b, b'0'..=b'9' | b'a'..=b'f')) {
            return None;
        }
        u64::from_str_radix(hash, 16).ok().map(Self)
    }
}

impl std::fmt::Display for ReplacementHash {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{:016x}", self.0)
    }
}

type ReplacementKey = (ReplacementHash, &'static str);

/// A usable file of the folder.
struct File {
    path: PathBuf,
    /// The container, its digest set if the file's did not match.
    bytes: Vec<u8>,
    /// Whether the file's digest was wrong (zero: compiled without
    /// validation) and was set.
    digest_set: bool,
    bindings: Vec<Binding>,
    /// The structure views its `.views` file declares (none without one).
    views: Vec<View>,
    /// Its `.views` file has a `heap` line: it picks structures from the view heap.
    heap: bool,
    /// Its `.interface` file, for a program that does not translate.
    interface: Option<Interface>,
}

/// The usable files of the folder, or why the folder was not read.
static FOLDER: OnceLock<Result<HashMap<ReplacementKey, File>, String>> = OnceLock::new();

/// TENSOR: a mesh program's hash and that of the pixel program it is drawn with.
type PairKey = (ReplacementHash, ReplacementHash);

/// TENSOR: the folder's pairs ([`pair`]): the code of the mesh program and of the pixel program.
static PAIRS: OnceLock<HashMap<PairKey, [File; 2]>> = OnceLock::new();

/// Programs replaced; files refused (when the folder was read, or at a
/// program's first use); files whose program does not translate.
static REPLACED: AtomicU64 = AtomicU64::new(0);
static REFUSED: AtomicU64 = AtomicU64::new(0);
static UNTRANSLATED: AtomicU64 = AtomicU64::new(0);
/// Programs replaced without a translation (an interface from the layout and the file).
static WITHOUT: AtomicU64 = AtomicU64::new(0);

/// The programs whose replacement in use picks structures from the view heap, by hash.
static HEAP: std::sync::Mutex<Vec<ReplacementHash>> = std::sync::Mutex::new(Vec::new());

/// What `<hash>.<stage>.interface` declares, one per line (`#` begins a comment):
/// - `user <index> group-base`: user-data dword `index` is the number of the first thread
///   group in x (`USER_GROUP_BASE`), which a dispatch in parts sets;
/// - `strides`: the root SRV `t<SLOT_STRIDES> space1`, the stride table of the view heap's
///   buffer views, which also has those views made ready for the dispatch;
/// - `sampler <n> <w0> <w1> <w2> <w3> [compare]`: the immediate sampler `s<n> space0`, the
///   console's four sampler words in hex (a comparison sampler with `compare`), `n` from 0
///   without gaps.
///
/// The rest of the interface is the console layout's (see [`without_translation`]).
#[derive(Debug, Clone, Default)]
struct Interface {
    group_base: Option<u32>,
    strides: bool,
    samplers: Vec<([u32; 4], bool)>,
}

/// The usable file for program `hash` of `stage`.
fn file(hash: &str, stage: &str) -> Option<&'static File> {
    let stage = STAGES.iter().find(|s| s.0 == stage)?.0;
    files().get(&(ReplacementHash::parse(hash)?, stage))
}

/// Reads the folder, once. Called at the start of `larp run` and
/// `translate`, before any program is translated; each stops on the error,
/// which names the folders looked for.
pub fn open() -> Result<(), String> {
    FOLDER.get_or_init(|| folder().and_then(|dir| read(&dir))).as_ref().map(|_| ()).map_err(Clone::clone)
}

/// The usable files, read by [`open`] at the start.
fn files() -> &'static HashMap<ReplacementKey, File> {
    FOLDER.get().and_then(|f| f.as_ref().ok()).expect("shader_replace::open succeeded at the start")
}

/// A deterministic digest of every active shader replacement (bytes, `.views`,
/// and `.interface`), for the pipeline warm manifest (`pipeline::manifest`).
pub(crate) fn identity() -> [u8; 32] {
    static IDENTITY: OnceLock<[u8; 32]> = OnceLock::new();
    *IDENTITY.get_or_init(|| {
        let mut hash = blake3::Hasher::new();
        hash.update(&[u8::from(larp_shader::soft_rt())]);
        let Some(Ok(files)) = FOLDER.get() else {
            hash.update(b"no shader replacements");
            return *hash.finalize().as_bytes();
        };
        let mut keys: Vec<&ReplacementKey> = files.keys().collect();
        keys.sort_unstable_by_key(|k| (k.0.0, k.1));
        hash.update(&(keys.len() as u64).to_le_bytes());
        for key in keys {
            let file = &files[key];
            hash.update(&key.0.0.to_le_bytes());
            hash.update(&(key.1.len() as u64).to_le_bytes());
            hash.update(key.1.as_bytes());
            hash.update(&(file.bytes.len() as u64).to_le_bytes());
            hash.update(&file.bytes);
            hash.update(&[u8::from(file.heap)]);
            hash.update(&(file.views.len() as u64).to_le_bytes());
            for v in &file.views {
                hash.update(&v.slot.to_le_bytes());
                hash.update(&v.dword.to_le_bytes());
                hash.update(&[u8::from(v.positions)]);
            }
            match &file.interface {
                Some(iface) => {
                    hash.update(&[1]);
                    hash.update(&[u8::from(iface.group_base.is_some())]);
                    hash.update(&iface.group_base.unwrap_or(0).to_le_bytes());
                    hash.update(&[u8::from(iface.strides)]);
                    hash.update(&(iface.samplers.len() as u64).to_le_bytes());
                    for (words, cmp) in &iface.samplers {
                        for w in words {
                            hash.update(&w.to_le_bytes());
                        }
                        hash.update(&[u8::from(*cmp)]);
                    }
                }
                None => {
                    hash.update(&[0]);
                }
            }
        }
        // TENSOR: and the pairs, in the order of their hashes.
        let mut pairs: Vec<_> = PAIRS.get().into_iter().flatten().collect();
        pairs.sort_unstable_by_key(|(k, _)| (k.0.0, k.1.0));
        for (key, both) in pairs {
            hash.update(&key.0.0.to_le_bytes());
            hash.update(&key.1.0.to_le_bytes());
            for file in both {
                hash.update(&(file.bytes.len() as u64).to_le_bytes());
                hash.update(&file.bytes);
            }
        }
        *hash.finalize().as_bytes()
    })
}

/// The replacements' folder: `LARP_SHADER_REPLACE` when set, else the
/// first that exists of `<executable's folder>\shader-replace` and
/// `<executable's folder>\..\..\shader-replace`.
fn folder() -> Result<PathBuf, String> {
    if let Some(dir) = std::env::var_os("LARP_SHADER_REPLACE") {
        return Ok(PathBuf::from(dir));
    }
    let exe = std::env::current_exe()
        .map_err(|e| format!("no replacement shaders: the executable's folder is not known ({e})"))?;
    let at = exe.parent().unwrap_or(Path::new("."));
    let looked: Vec<PathBuf> =
        [Some(at), at.parent().and_then(Path::parent)].into_iter().flatten().map(|d| d.join("shader-replace")).collect();
    looked.iter().find(|d| d.is_dir()).cloned().ok_or_else(|| {
        let looked: Vec<String> = looked.iter().map(|d| d.display().to_string()).collect();
        format!(
            "no replacement shaders: none of these folders exists: {} (LARP_SHADER_REPLACE=<folder> names another)",
            looked.join(", ")
        )
    })
}

/// Replacements that shipped broken and are no longer shipped. A launcher
/// update only adds and overwrites files, so their `.dxil` can still be in
/// an installed folder; skipping them by name keeps the translation in use.
/// Take a name out of this list when a fixed replacement comes back.
const RETIRED: &[&str] = &[
    // Issue #109 / #123 / #31 / #63 / #80: hand-written graphics-stage replacements whose constant-row
    // user-data cbuffer reads bypass the #2811 NVIDIA USER_ZERO fix (black objects, red foliage
    // flicker, and tree model swapping on NVIDIA). TENSOR: the ones that cover the card's time are
    // back with the reads cured (RETURNED, RETURNED_FOLIAGE); these are not worth it.
    "456f02b52910aabc.pixel",
    "2d0cace65bc05bb2.pixel",
    "e732a8b4bea4c0dd.vertex",
    "1d7b30217b395cd8.vertex",
    "23f70fe3863757dc.vertex",
    "25ebc92075b62822.vertex",
    "72c739b61097456d.vertex",
    // #663, #675: the 0.6.0 local light march leaves bright blocks in nightclub fog.
    "6697dff15287e544.compute",
    // TENSOR: the shallow water beside the islands came out dark with it (R107 G118 B112 where the
    // translation gives R115 G143 B136), and it gained no time.
    "6f225b641c5b0708.compute",
];

/// Whether `name` (`<hash>.<stage>.<extension>`) belongs to a retired replacement.
fn retired(name: &str) -> bool {
    RETIRED.iter().any(|r| belongs(name, r))
}

/// Whether the file `name` is one of the replacement `<hash>.<stage>`.
fn belongs(name: &str, replacement: &str) -> bool {
    name.strip_prefix(replacement).is_some_and(|rest| rest.starts_with('.'))
}

/// TENSOR: retired replacements that are back. They now read their user data as the translations do on
/// NVIDIA, at rows the driver cannot know (`shaders/replace/user_data.hlsli`); the stale values it gave
/// for the rows they named had drawn objects black and swapped the models of trees.
/// `LARP_GRAPHICS_REPLACEMENTS=0` leaves them out: their programs run translated.
const RETURNED: &[&str] = &[
    "b7a81f5b96f4ca93.mesh",
    "43e24028d4a1faef.pixel",
    "5bd95fdec765c0d6.mesh",
    "f841ad74ec6e7367.mesh",
    "64ea0f3428db6a24.pixel",
    "6539386abadf88c7.pixel",
    "43fc2af1f70920f1.pixel",
    "d4f7cbbbf181e452.pixel",
];

/// TENSOR: the two foliage mesh programs, back in the same way (`LARP_FOLIAGE_REPLACEMENTS=0` leaves them
/// out). They were retired for plants that exploded (issue #16). Their code does what the console's does,
/// packed meshlets included; what it did not do was these reads, which could give a draw the tables and
/// the pack size of another.
/// Each with the file that finds the wind once a plant instead of at every vertex. That one has the
/// program's hash but for the last digit, which no program has, and is loaded in place of the program's
/// own file unless `LARP_FOLIAGE_WIND_ONCE=0`.
const RETURNED_FOLIAGE: &[(&str, &str)] = &[
    ("adc5c689b0552cc2.mesh", "adc5c689b0552cc3.mesh"),
    ("89a622617919c92a.mesh", "89a622617919c92b.mesh"),
];

/// TENSOR: the foliage's mesh programs of the shadow cascades, with the wind once a plant
/// (`shaders/replace/foliage_mesh_fast.hlsli`). They have no file that finds it at every vertex: with
/// `LARP_FOLIAGE_REPLACEMENTS=0` or `LARP_FOLIAGE_WIND_ONCE=0` the translations run.
const FOLIAGE_SHADOWS: &[&str] = &["ff2afa5e9a460ff0.mesh", "9b330a4c15bc3e97.mesh", "93b71ecaee341239.mesh"];

/// TENSOR: our own mesh programs of the ground cover (`shaders/replace/ground_mesh.hlsli`): the plants the
/// wind bends, whose first replacement was retired for vertices that exploded (issue #16; most likely its
/// reads of root constants, as with the foliage) and is written anew, and those that also give way to what
/// walks through them, 1.2 ms of a heavy view on a GTX 1650. The wind is found at every vertex, as the
/// console's code does; what is saved (a sixth to two fifths of a group's time) is going through it once
/// for this frame and the one before together. `LARP_GROUND_REPLACEMENTS=0` leaves them out: the
/// translations run.
const GROUND: &[&str] = &["a6a6702e5c2a8ba9.mesh", "df4b2c7798c14c90.mesh"];

/// TENSOR: the final gathers of the screen probes, each with the file that leaves out the probes' own diffuse light near
/// the eye (HELD_LIGHT in `shaders/replace/final_gather_probes.hlsli`). It is loaded in place of the program's own where
/// the layer's estimate holds that light to itself (`crate::ambient::holds`), and has the program's hash but for the last
/// digit, as with the foliage. `LARP_HELD_LIGHT=0`: the light is read everywhere.
const HELD: &[(&str, &str)] = &[
    ("2dc364df5d3278b8.compute", "2dc364df5d3278b9.compute"),
    ("940c2635dc1312f4.compute", "940c2635dc1312f5.compute"),
];

/// TENSOR: the reflections resolved over time, with the file in which far paint believes a jump only once it lasts. It is
/// loaded in place of the program's own where no ray is traced (`LARP_SOFT_RT`, `LARP_RT=off`) and what the screen does not
/// show is an estimate: a real ray's jump is one of the scene's. `LARP_JUMPS_WAIT=0`: as with real rays.
const JUMPS_WAIT: (&str, &str) = ("71883e40620a567a.compute", "71883e40620a567b.compute");

/// TENSOR: the sun's shadow programs, each with the file that takes the edge at the pixel's angle and at the opposite one
/// (STEADY_EDGE in `shaders/replace/sun_shadows.hlsli`). Off unless `LARP_STEADY_SHADOW_EDGES=1`.
const STEADY_EDGES: &[(&str, &str)] = &[
    ("191ecaed66eea3b1.compute", "191ecaed66eea3b2.compute"),
    ("ab5455fc6abb804f.compute", "ab5455fc6abb8050.compute"),
];

/// TENSOR: the light of the probes' missed rays for a run where no ray hits: it does not ask the primary cache for what a
/// cache cannot give whose every depth is 0. That is so with the neutral gather alone ([`primary_gather_neutral_enabled`]).
/// `LARP_MISS_PROGRAMS=0`: the translation runs (0.24 ms of a frame in place of 0.13 on a GTX 1650).
const PROBE_MISS: &str = "b48d48f8304e5bd3.compute";

/// TENSOR: which of the returned replacements are used, read once with the folder. The programs a run
/// uses are part of what its pipelines are known by ([`identity`]), so a switch needs no more than that.
#[derive(Debug, Clone, Copy)]
struct Returned {
    graphics: bool,
    foliage: bool,
    wind_once: bool,
    ground: bool,
    held: bool,
    /// [`JUMPS_WAIT`].
    jumps_wait: bool,
    /// [`STEADY_EDGES`].
    steady_edges: bool,
    /// [`PROBE_MISS`].
    misses: bool,
    /// The primary cache's gather is the neutral one.
    neutral: bool,
}

impl Returned {
    fn wanted() -> Returned {
        static ON: [OnceLock<bool>; 7] = [const { OnceLock::new() }; 7];
        let on = |k: usize, var: &str, label: &str| crate::perf_flags::env_bool(&ON[k], var, label);
        Returned {
            graphics: on(0, "LARP_GRAPHICS_REPLACEMENTS", "our own PBR, ped, terrain and foliage pixel programs"),
            foliage: on(1, "LARP_FOLIAGE_REPLACEMENTS", "our own foliage mesh programs"),
            wind_once: on(2, "LARP_FOLIAGE_WIND_ONCE", "foliage wind found once a plant"),
            ground: on(3, "LARP_GROUND_REPLACEMENTS", "our own ground cover mesh programs"),
            held: on(4, "LARP_HELD_LIGHT", "the probes' diffuse light left out where the estimate holds it")
                && crate::ambient::holds(),
            jumps_wait: on(6, "LARP_JUMPS_WAIT", "far paint believes a jump of its reflection only once it lasts")
                && (larp_shader::soft_rt() || crate::rt::off()),
            steady_edges: std::env::var("LARP_STEADY_SHADOW_EDGES").is_ok_and(|v| v.trim() == "1"),
            misses: on(5, "LARP_MISS_PROGRAMS", "the probes' missed rays without questions to a cache that holds nothing"),
            neutral: primary_gather_neutral_enabled(),
        }
    }

    /// The program (`<hash>.<stage>`) the folder's file `name` stands in for, if not the one its name says;
    /// or the switch that leaves the file out.
    fn place(self, name: &str) -> Result<Option<&'static str>, &'static str> {
        if !self.graphics && RETURNED.iter().any(|r| belongs(name, r)) {
            return Err("LARP_GRAPHICS_REPLACEMENTS");
        }
        if !self.ground && GROUND.iter().any(|r| belongs(name, r)) {
            return Err("LARP_GROUND_REPLACEMENTS");
        }
        if belongs(name, PROBE_MISS) {
            return match (self.misses, self.neutral) {
                (false, _) => Err("LARP_MISS_PROGRAMS"),
                (true, false) => Err("LARP_SOFT_RT_PRIMARY_GATHER_NEUTRAL"),
                (true, true) => Ok(None),
            };
        }
        if FOLIAGE_SHADOWS.iter().any(|r| belongs(name, r)) {
            return match (self.foliage, self.wind_once) {
                (false, _) => Err("LARP_FOLIAGE_REPLACEMENTS"),
                (true, false) => Err("LARP_FOLIAGE_WIND_ONCE"),
                (true, true) => Ok(None),
            };
        }
        if let Some(&(own, _)) = HELD.iter().find(|&&(_, held)| belongs(name, held)) {
            return if self.held { Ok(Some(own)) } else { Err("LARP_HELD_LIGHT") };
        }
        if let Some(&(own, _)) = STEADY_EDGES.iter().find(|&&(_, steady)| belongs(name, steady)) {
            return if self.steady_edges { Ok(Some(own)) } else { Err("LARP_STEADY_SHADOW_EDGES") };
        }
        if belongs(name, JUMPS_WAIT.1) {
            return if self.jumps_wait { Ok(Some(JUMPS_WAIT.0)) } else { Err("LARP_JUMPS_WAIT") };
        }
        for &(own, once) in RETURNED_FOLIAGE {
            let second = belongs(name, once);
            if !second && !belongs(name, own) {
                continue;
            }
            return match (self.foliage, second, self.wind_once) {
                (false, ..) => Err("LARP_FOLIAGE_REPLACEMENTS"),
                (true, false, _) => Ok(None),
                (true, true, true) => Ok(Some(own)),
                (true, true, false) => Err("LARP_FOLIAGE_WIND_ONCE"),
            };
        }
        Ok(None)
    }
}

/// TENSOR: whether the replacement for program `hash` of `stage` is one of the returned.
pub(crate) fn returned(hash: &str, stage: &str) -> bool {
    let foliage = RETURNED_FOLIAGE.iter().map(|&(own, _)| own).chain(FOLIAGE_SHADOWS.iter().copied());
    RETURNED.iter().chain(GROUND).copied().chain(foliage).any(|r| r.split_once('.') == Some((hash, stage)))
}

/// TENSOR: the replacements that read and write typed buffers of 16-bit floats as their translations do, as
/// unsigned integers. Each keeps its translation's list of those places (`HostShader::half_views`), so that it
/// is shown their views in the unsigned format of the same layout (`crate::halves`): in the title's own format
/// the numbers it reads there would not be the halves.
const HALVES: &[&str] = &["7de0f9db96ddd295.compute", "b22a16a178976e1b.compute"];

/// TENSOR: whether the replacement for program `hash` of `stage` is one of [`HALVES`].
fn moves_halves(hash: &str, stage: &str) -> bool {
    HALVES.iter().any(|r| r.split_once('.') == Some((hash, stage)))
}

/// TENSOR: the user-data dword the returned replacements add to every row they read (`ud[4].y` of
/// `shaders/replace/user_data.hlsli`): the first after the last of their console layouts.
const ZERO_DWORD: u32 = 17;

/// TENSOR: the other replacements that add the host's 0 to a row of their user data, each with the dword it stands at in
/// a GeForce's translation (behind the title's own, `emit/lower.rs` `host_word`). Another card's translation has no such
/// dword, and its root constants end before the row of the first four: what those read there then is anything.
const ZERO_ELSEWHERE: &[(&str, u32)] = &[
    ("1b14318ca02eeada.pixel", 15),
    ("1cd9bc634417a981.pixel", 15),
    ("60aa3af524b8e3d4.pixel", 15),
    ("a9a0b814cd938ec0.pixel", 15),
    ("6578e6455aa7bedc.pixel", 10),
    ("983a4ff5b7f5e8b6.pixel", 10),
];

/// TENSOR: the dword at which the replacement for program `hash` of `stage` reads the host's 0, if it reads one.
fn zero_of(hash: &str, stage: &str) -> Option<u32> {
    if returned(hash, stage) {
        return Some(ZERO_DWORD);
    }
    ZERO_ELSEWHERE.iter().find(|(name, _)| name.split_once('.') == Some((hash, stage))).map(|&(_, at)| at)
}

/// TENSOR: `host` with the host's 0 (`larp_shader::emit::USER_ZERO`) at dword `at` ([`zero_of`]). On NVIDIA the
/// translation asks for it at that very dword; on another card it is added. Why not, if the translation
/// has something else there.
fn with_zero(mut host: HostShader, at: u32) -> Result<HostShader, String> {
    let zero = UserData { index: at, slot: 0, root: RootType::Other(USER_ZERO), dword: 0 };
    let there = host.user_data.iter().copied().find(|u| u.index == at);
    match there {
        None => host.user_data.push(zero),
        Some(u) if u == zero => {}
        Some(u) => {
            return Err(format!(
                "it reads user-data dword {at} as the host's 0, and the translation has {}/{:?}/{} there",
                u.slot, u.root, u.dword
            ));
        }
    }
    Ok(host)
}

/// TENSOR: the pair and the stage a file is for by its name, `<mesh hash>-<pixel hash>.<mesh|pixel>.dxil`.
fn pair_key(name: &str) -> Option<(PairKey, usize)> {
    let (hashes, stage) = name.strip_suffix(".dxil")?.split_once('.')?;
    let (mesh, pixel) = hashes.split_once('-')?;
    let at = ["mesh", "pixel"].iter().position(|&s| s == stage)?;
    Some(((ReplacementHash::parse(mesh)?, ReplacementHash::parse(pixel)?), at))
}

/// TENSOR: the pairs among `paths`, each of two usable files, and the number of files refused.
/// `LARP_MESH_PAIRS=0` leaves them all out: those pipelines are made of the translations.
fn read_pairs(paths: &[PathBuf]) -> (HashMap<PairKey, [File; 2]>, u64) {
    static ON: OnceLock<bool> = OnceLock::new();
    if !crate::perf_flags::env_bool(&ON, "LARP_MESH_PAIRS", "our own pairs of a mesh and a pixel program") {
        return (HashMap::new(), 0);
    }
    let mut refused = 0;
    let mut halves: HashMap<PairKey, [Option<File>; 2]> = HashMap::new();
    for path in paths {
        let name = path.file_name().and_then(|n| n.to_str()).unwrap_or_default();
        let file = pair_key(name)
            .ok_or_else(|| "not named <mesh hash>-<pixel hash>.<mesh|pixel>.dxil".to_owned())
            .and_then(|(key, at)| {
                let bytes = std::fs::read(path).map_err(|e| format!("unreadable: {e}"))?;
                let (hash, stage, kind) =
                    [(key.0, "mesh", ShaderKind::Mesh), (key.1, "pixel", ShaderKind::Pixel)][at];
                Ok((key, at, load_bytes(path.clone(), bytes, hash, stage, kind)?.1))
            });
        match file {
            Ok((key, at, file)) => halves.entry(key).or_default()[at] = Some(file),
            Err(why) => {
                refused += 1;
                tracing::warn!(file = %path.display(), "shader replacement refused: {why}; the translation is used");
            }
        }
    }
    let mut pairs = HashMap::new();
    for (key, files) in halves {
        if let [Some(mesh), Some(pixel)] = files {
            pairs.insert(key, [mesh, pixel]);
        } else {
            refused += 1;
            tracing::warn!("shader replacement refused: half a pair, {}-{}; the translations are used", key.0, key.1);
        }
    }
    (pairs, refused)
}

/// TENSOR: our own code for mesh program `mesh` and pixel program `pixel` in the pipelines that have both,
/// where the first hands the second its values in fewer components than the title's do (the files
/// `<mesh>-<pixel>.<stage>.hlsl`). Each keeps its own program in every other pipeline. As with [`apply`] each binds
/// a part of what its translation does, and finds the host's 0 at [`ZERO_DWORD`].
pub(crate) fn pair(mesh: (&str, &HostShader), pixel: (&str, &HostShader)) -> Option<[&'static [u8]; 2]> {
    let key = (ReplacementHash::parse(mesh.0)?, ReplacementHash::parse(pixel.0)?);
    let files = PAIRS.get()?.get(&key)?;
    for (file, host) in files.iter().zip([mesh.1, pixel.1]) {
        if let Some(why) = unfit(file, host) {
            static SAID: std::sync::Once = std::sync::Once::new();
            SAID.call_once(|| {
                tracing::warn!(
                    file = %file.path.display(),
                    "a pair of programs of our own is not used (said once): {why}; the translations are"
                );
            });
            return None;
        }
    }
    Some([&files[0].bytes, &files[1].bytes])
}

/// TENSOR: why a program of a pair cannot run in the place of the translation `host`.
fn unfit(file: &File, host: &HostShader) -> Option<String> {
    let zero = UserData { index: ZERO_DWORD, slot: 0, root: RootType::Other(USER_ZERO), dword: 0 };
    if !host.user_data.contains(&zero) {
        return Some(format!("user-data dword {ZERO_DWORD} is not the host's 0"));
    }
    let outside = |b: &&Binding| {
        b.upper < b.lower || b.upper - b.lower >= 256 || (b.lower..=b.upper).any(|r| !declared(host, b, r))
    };
    file.bindings.iter().find(outside).map(|b| format!("it binds {b}, which the host does not declare"))
}

fn read(dir: &Path) -> Result<HashMap<ReplacementKey, File>, String> {
    let mut files = HashMap::new();
    let mut refused = 0u64;
    let entries = std::fs::read_dir(dir)
        .map_err(|e| format!("the replacement shaders' folder {} cannot be read: {e}", dir.display()))?;
    let mut paths: Vec<PathBuf> = entries.flatten().map(|e| e.path()).filter(|p| p.is_file()).collect();
    paths.sort();
    let (declarations, paths): (Vec<PathBuf>, Vec<PathBuf>) =
        paths.into_iter().partition(|p| p.extension().is_some_and(|e| e == "views"));
    let (interfaces, paths): (Vec<PathBuf>, Vec<PathBuf>) =
        paths.into_iter().partition(|p| p.extension().is_some_and(|e| e == "interface"));
    // TENSOR: files for two programs have both hashes in the name, a hyphen between.
    let (pairs, paths): (Vec<PathBuf>, Vec<PathBuf>) = paths
        .into_iter()
        .partition(|p| p.file_name().and_then(|n| n.to_str()).is_some_and(|n| n.contains('-') && n.ends_with(".dxil")));
    let (pairs, half) = read_pairs(&pairs);
    refused += half;
    let paired = pairs.len();
    let _ = PAIRS.set(pairs);
    let returned = Returned::wanted();
    for path in paths {
        if let Some(name) = path.file_name().and_then(|n| n.to_str()).filter(|n| retired(n)) {
            tracing::info!(file = %path.display(), "shader replacement {name} is retired; the translation is used");
            continue;
        }
        // TENSOR: a foliage program's second file comes after its own (the folder's order), so it takes
        // the place, and the program's own stays if the second is missing or refused.
        let name = path.file_name().and_then(|n| n.to_str()).unwrap_or_default();
        let program = match returned.place(name) {
            Ok(program) => program.and_then(|p| key(p, "")).map(|(hash, stage, _)| (hash, stage)),
            Err(switch) => {
                tracing::info!(file = %path.display(), "shader replacement {name} is left out by {switch}");
                continue;
            }
        };
        match load(&path) {
            Ok((key, file)) => {
                files.insert(program.unwrap_or(key), file);
            }
            Err(why) => {
                refused += 1;
                tracing::warn!(file = %path.display(), "shader replacement refused: {why}; the translation is used");
            }
        }
    }
    for path in declarations {
        let name = path.file_name().and_then(|n| n.to_str()).unwrap_or_default();
        let declared = key(name, ".views").ok_or_else(|| {
            "not named <16 lower-case hex digits>.<vertex|pixel|compute|mesh>.views".to_owned()
        });
        let declared = declared.and_then(|(hash, stage, _)| {
            let key = (hash, stage);
            if !files.contains_key(&key) {
                return Err(format!(
                    "a declaration of structure views with no usable {}.{}.dxil beside it",
                    key.0, key.1
                ));
            }
            let views = views(&path);
            match views {
                Ok((views, heap)) => {
                    let file = files.get_mut(&key).expect("checked above");
                    file.views = views;
                    file.heap = heap;
                    Ok(())
                }
                Err(why) => {
                    // The container was written to trace these views: without them it is not used.
                    let name = files.remove(&key).map(|f| f.path.display().to_string()).unwrap_or_default();
                    Err(format!("{why}; the replacement {name} beside it is not used"))
                }
            }
        });
        if let Err(why) = declared {
            refused += 1;
            tracing::warn!(file = %path.display(), "shader replacement refused: {why}; the translation is used");
        }
    }
    for path in interfaces {
        let name = path.file_name().and_then(|n| n.to_str()).unwrap_or_default();
        let declared = key(name, ".interface")
            .ok_or_else(|| "not named <16 lower-case hex digits>.<vertex|pixel|compute|mesh>.interface".to_owned())
            .and_then(|(hash, stage, _)| {
                let key = (hash, stage);
                if !files.contains_key(&key) {
                    return Err(format!("an interface with no usable {}.{}.dxil beside it", key.0, key.1));
                }
                let interface = read_interface(&path)?;
                files.get_mut(&key).expect("checked above").interface = Some(interface);
                Ok(())
            });
        if let Err(why) = declared {
            refused += 1;
            tracing::warn!(file = %path.display(), "shader replacement interface refused: {why}");
        }
    }
    if larp_shader::soft_rt() {
        let before = files.len();
        files.retain(|_, f| f.views.is_empty() && !f.heap);
        tracing::info!(
            skipped = before - files.len(),
            "LARP_SOFT_RT: replacements that trace host structures are not used (the translation's walks run)"
        );
    }
    #[cfg(windows)]
    if primary_gather_neutral_enabled() {
        let hash = ReplacementHash::parse(PRIMARY_GATHER_HASH).expect("valid PRIMARY_GATHER_HASH");
        match load_bytes(
            PathBuf::from("<embedded:primary_gather_neutral.dxil>"),
            PRIMARY_GATHER_NEUTRAL_DXIL.to_vec(),
            hash,
            "compute",
            ShaderKind::Compute,
        ) {
            Ok((key, file)) => {
                files.insert(key, file);
                tracing::warn!(
                    env = "LARP_SOFT_RT_PRIMARY_GATHER_NEUTRAL",
                    hash = PRIMARY_GATHER_HASH,
                    shader = "Primary_GatherVBuffer_WithFar",
                    soft_rt = larp_shader::soft_rt(),
                    soft_rt_miss = larp_shader::soft_rt_miss(),
                    "LARP_SOFT_RT_PRIMARY_GATHER_NEUTRAL: active at startup; embedded neutral stub replaces Primary_GatherVBuffer_WithFar"
                );
            }
            Err(why) => {
                refused += 1;
                // TENSOR: with the title's own gather the cache has depths.
                if let Some((probes, stage, _)) = key(PROBE_MISS, "") {
                    files.remove(&(probes, stage));
                }
                tracing::error!(
                    hash = PRIMARY_GATHER_HASH,
                    "LARP_SOFT_RT_PRIMARY_GATHER_NEUTRAL: failed to load embedded neutral stub: {why}"
                );
            }
        }
    }
    REFUSED.fetch_add(refused, Relaxed);
    tracing::info!(
        folder = %dir.display(),
        usable = files.len(),
        with_structure_views = files.values().filter(|f| !f.views.is_empty()).count(),
        with_interface = files.values().filter(|f| f.interface.is_some()).count(),
        paired,
        refused,
        "shader replacements: folder read"
    );
    Ok(files)
}

/// The (hash, stage name, stage) a file of the folder is for, by its name:
/// `<16 lower-case hex digits>.<stage><suffix>`.
fn key(name: &str, suffix: &str) -> Option<(ReplacementHash, &'static str, ShaderKind)> {
    let (hash, stage) = name.strip_suffix(suffix)?.split_once('.')?;
    let hash = ReplacementHash::parse(hash)?;
    STAGES.iter().find(|s| s.0 == stage).map(|s| (hash, s.0, s.1))
}

/// The structure views a `.views` file declares: one per line, `<k> <root
/// parameter> <dword>` (decimal; `#` begins a comment), `k` below
/// `RTAS_VIEWS` and each at most once, the dword a multiple of 8 (a view
/// descriptor is 32 bytes), optionally followed by the word `positions`
/// ([`View`]); and a line `heap` for a replacement that also picks
/// structures from the view heap. Whether it has that line.
fn views(path: &Path) -> Result<(Vec<View>, bool), String> {
    let text = std::fs::read_to_string(path).map_err(|e| format!("unreadable: {e}"))?;
    let mut views: Vec<View> = Vec::new();
    let mut heap = false;
    for (n, line) in text.lines().enumerate() {
        let line = line.split('#').next().unwrap_or_default().trim();
        if line.is_empty() {
            continue;
        }
        if line == "heap" {
            heap = true;
            continue;
        }
        let bad =
            |what: &str| format!("line {}: {what} (a line is `<k> <root parameter> <dword>` [positions])", n + 1);
        let mut words: Vec<&str> = line.split_whitespace().collect();
        let positions = words.len() == 4 && words[3] == "positions";
        if positions {
            words.pop();
        }
        let words: Vec<u32> = words
            .into_iter()
            .map(str::parse)
            .collect::<Result<_, _>>()
            .map_err(|_| bad("not three decimal numbers"))?;
        let &[k, slot, dword] = words.as_slice() else {
            return Err(bad("not three numbers"));
        };
        if k >= u32::from(RTAS_VIEWS) {
            return Err(bad(&format!("structure view {k}: there are {RTAS_VIEWS} (t{SLOT_RTAS}..)")));
        }
        let slot = u8::try_from(slot).map_err(|_| bad(&format!("root parameter {slot}")))?;
        if dword % 8 != 0 {
            return Err(bad(&format!("dword {dword} is not the start of a descriptor (a multiple of 8)")));
        }
        if views.iter().any(|v| u32::from(v.k) == k) {
            return Err(bad(&format!("structure view {k} declared twice")));
        }
        views.push(View { k: k as u8, slot, dword, positions });
    }
    if views.is_empty() {
        return Err("it declares no structure view".to_owned());
    }
    Ok((views, heap))
}

/// What an `.interface` file declares ([`Interface`]).
fn read_interface(path: &Path) -> Result<Interface, String> {
    let text = std::fs::read_to_string(path).map_err(|e| format!("unreadable: {e}"))?;
    let mut f = Interface::default();
    for (n, line) in text.lines().enumerate() {
        let line = line.split('#').next().unwrap_or_default().trim();
        if line.is_empty() {
            continue;
        }
        let bad = |what: &str| format!("line {}: {what}", n + 1);
        let words: Vec<&str> = line.split_whitespace().collect();
        match words.as_slice() {
            ["user", index, "group-base"] => {
                let index = index.parse().map_err(|_| bad("not a decimal user-data dword"))?;
                if f.group_base.replace(index).is_some() {
                    return Err(bad("the group base declared twice"));
                }
            }
            ["strides"] => f.strides = true,
            ["sampler", at, w @ ..] if (4..=5).contains(&w.len()) => {
                let at: usize = at.parse().map_err(|_| bad("not a decimal sampler number"))?;
                if at != f.samplers.len() {
                    return Err(bad(&format!("sampler {at} where s{} comes next", f.samplers.len())));
                }
                let compare = match w.get(4) {
                    None => false,
                    Some(&"compare") => true,
                    Some(_) => return Err(bad("the word after the sampler's four is not `compare`")),
                };
                let mut words = [0u32; 4];
                for (k, word) in w[..4].iter().enumerate() {
                    words[k] = u32::from_str_radix(word.trim_start_matches("0x"), 16)
                        .map_err(|_| bad("a sampler word that is not hex"))?;
                }
                f.samplers.push((words, compare));
            }
            _ => {
                return Err(bad(
                    "not `user <index> group-base`, `strides` or `sampler <n> <four hex words> [compare]`",
                ));
            }
        }
    }
    Ok(f)
}

pub const PRIMARY_GATHER_HASH: &str = "3592426e3e9142d8";

#[cfg(windows)]
const PRIMARY_GATHER_NEUTRAL_DXIL: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/primary_gather_neutral.dxil"));

pub fn primary_gather_neutral_enabled() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| {
        std::env::var("LARP_SOFT_RT_PRIMARY_GATHER_NEUTRAL")
            .is_ok_and(|v| matches!(v.trim().to_ascii_lowercase().as_str(), "1" | "on" | "true"))
    })
}

/// A file of the folder: its key (hash, stage) and contents, or why it is
/// refused.
fn load(path: &Path) -> Result<(ReplacementKey, File), String> {
    let name = path.file_name().and_then(|n| n.to_str()).unwrap_or_default();
    let Some((hash, stage, kind)) = key(name, ".dxil") else {
        return Err(
            "not named <16 lower-case hex digits>.<vertex|pixel|compute|mesh>.dxil (or .views, a declaration)".to_owned()
        );
    };
    let bytes = std::fs::read(path).map_err(|e| format!("unreadable: {e}"))?;
    load_bytes(path.to_owned(), bytes, hash, stage, kind)
}

fn load_bytes(
    path: PathBuf,
    mut bytes: Vec<u8>,
    hash: ReplacementHash,
    stage: &'static str,
    kind: ShaderKind,
) -> Result<(ReplacementKey, File), String> {
    let c = Container::parse(&bytes).map_err(|e| format!("its container does not parse ({e})"))?;
    if c.size != bytes.len() {
        return Err(format!("{} bytes, its container {}", bytes.len(), c.size));
    }
    let part = c.part(FourCC::DXIL).ok_or("a container without a DXIL part")?;
    let program = DxilProgram::parse(part.data).map_err(|e| format!("its DXIL part does not parse: {e}"))?;
    if program.kind != kind {
        return Err(format!("a {:?} program, named {stage}", program.kind));
    }
    if c.part(FourCC::RTS0).is_some() {
        return Err("it has a root signature of its own (RTS0); the host's is made from the translation".to_owned());
    }
    let bindings = bindings(&c)?;
    let digest = larp_shader::emit::container_digest(&bytes);
    let digest_set = bytes[4..20] != digest;
    if digest_set {
        bytes[4..20].copy_from_slice(&digest);
    }
    let file = File {
        path,
        bytes,
        digest_set,
        bindings,
        views: Vec::new(),
        heap: false,
        interface: None,
    };
    Ok(((hash, stage), file))
}

/// The resources a container binds by register (`PSV0`: the runtime
/// info's size and the info, the resource count, the record size, the
/// records, each starting type, space, lower and upper register, from
/// version 1 (24-byte records) then the resource kind and flags).
fn bindings(c: &Container) -> Result<Vec<Binding>, String> {
    let psv = c.part(FourCC::PSV0).ok_or("no PSV0 part: its bindings cannot be checked")?.data;
    let word = |at: usize| {
        psv.get(at..at + 4)
            .map(|b| u32::from_le_bytes(b.try_into().expect("4 bytes")))
            .ok_or_else(|| "a PSV0 part cut short".to_owned())
    };
    let info = word(0)? as usize;
    let count = word(4 + info)? as usize;
    if count == 0 {
        return Ok(Vec::new());
    }
    let stride = word(8 + info)? as usize;
    if stride < 16 {
        return Err(format!("PSV0 resource records of {stride} bytes"));
    }
    (0..count)
        .map(|i| {
            let at = 12 + info + i * stride;
            Ok(Binding {
                kind: word(at)?,
                space: word(at + 4)?,
                lower: word(at + 8)?,
                upper: word(at + 12)?,
                structure: stride >= 24 && word(at + 16)? == KIND_STRUCTURE,
            })
        })
        .collect()
}

/// Whether the host's root signature declares register `register` of
/// binding `b`'s kind for a stage translated as `host`
/// (`pipeline::host::HostPipeline::new`): user data as root constants at
/// `b0 space0`, root views at `b/t/u<root parameter> space1` (SRVs and UAVs
/// are raw views or, the layer's own, root descriptors), immediate samplers
/// at `s<n> space0`. A structure binds only at a host structure's slot
/// (`t<SLOT_RTAS + k>`), and nothing else does.
fn declared(host: &HostShader, b: &Binding, register: u32) -> bool {
    let root = |slots: &[u8]| b.space == ROOT_CBV_SPACE && u8::try_from(register).is_ok_and(|r| slots.contains(&r));
    match b.kind {
        2 => {
            (b.space == USER_DATA_SPACE && register == 0 && host.user_data_dwords() > 0) || root(&host.root_cbvs)
        }
        4 => root(&host.root_srvs) && u8::try_from(register).is_ok_and(is_rtas_slot) == b.structure,
        7 => root(&host.root_uavs),
        1 => b.space == SAMPLER_SPACE && (register as usize) < host.static_samplers.len(),
        _ => false,
    }
}

/// What the host declares for a stage translated as `host`, for the log.
fn interface(host: &HostShader) -> String {
    let slots = |s: &[u8]| s.iter().map(u8::to_string).collect::<Vec<_>>().join(",");
    let user = host
        .user_data
        .iter()
        .map(|u| format!("{}:{}/{:?}/{}", u.index, u.slot, u.root, u.dword))
        .collect::<Vec<_>>()
        .join(" ");
    let (structures, raw): (Vec<u8>, Vec<u8>) = host.root_srvs.iter().partition(|&&s| is_rtas_slot(s));
    format!(
        "user data b0 space0 {} dwords [dword:root parameter/type/dword {user}]; root CBVs b space1 [{}]; raw SRVs t \
         space1 [{}]; structures t space1 [{}]; raw UAVs u space1 [{}]; immediate samplers s0..s{} space0",
        host.user_data_dwords(),
        slots(&host.root_cbvs),
        slots(&raw),
        slots(&structures),
        slots(&host.root_uavs),
        host.static_samplers.len() as i64 - 1,
    )
}

/// The declared structure views, for the log: `t<slot>=<root parameter>/<dword>`, and
/// `+positions` for one declared with them.
fn views_text(views: &[View]) -> String {
    if views.is_empty() {
        return "none declared".to_owned();
    }
    let positions = |v: &View| {
        if v.positions {
            format!("+positions(u{},u{})", crate::rt::SLOT_INSTANCES + v.k, crate::rt::SLOT_POOL)
        } else {
            String::new()
        }
    };
    views
        .iter()
        .map(|v| format!("t{}={}/{}{}", SLOT_RTAS + v.k, v.slot, v.dword, positions(v)))
        .collect::<Vec<_>>()
        .join(" ")
}

/// Whether a container binds the positions' pool (`u<SLOT_POOL> space1`).
fn reads_positions(file: &File) -> bool {
    file.bindings.iter().any(|b| {
        b.kind == 7 && b.space == ROOT_CBV_SPACE && (b.lower..=b.upper).contains(&u32::from(crate::rt::SLOT_POOL))
    })
}

/// vkd3d-proton's hash of a shader (`vkd3d_shader_hash`, FNV-1 over the
/// bytes): the name of its dumps (`VKD3D_SHADER_DUMP_PATH`).
fn fnv1(bytes: &[u8]) -> u64 {
    bytes.iter().fold(0xcbf2_9ce4_8422_2325u64, |h, &b| h.wrapping_mul(0x0000_0100_0000_01b3) ^ u64::from(b))
}

/// `host` with the structure views `views` declared as the translation of a
/// substituted walk declares them (`emit::sites`): root SRV `SLOT_RTAS + k`,
/// and a user-data dword of kind `USER_RTAS + k` naming the view's table and
/// dword, at the first dword after the translation's last (so the root
/// constants, `user_data_dwords`, cover it). A view the translation already
/// declares must be declared at the same place; why not otherwise.
fn with_views(host: &HostShader, views: &[View]) -> Result<HostShader, String> {
    let mut with = host.clone();
    for v in views {
        let root = RootType::Other(USER_RTAS + u32::from(v.k));
        if let Some(u) = host.user_data.iter().find(|u| u.root == root) {
            if (u.slot, u.dword) != (v.slot, v.dword) {
                return Err(format!(
                    "it declares structure view {} at root parameter {} dword {}, the translation at root parameter {} \
                     dword {}",
                    v.k, v.slot, v.dword, u.slot, u.dword
                ));
            }
        } else {
            let index = with.user_data.iter().map(|u| u.index + 1).max().unwrap_or(0);
            with.user_data.push(UserData { index, slot: v.slot, root, dword: v.dword });
        }
        let slot = SLOT_RTAS + v.k;
        if !with.root_srvs.contains(&slot) {
            with.root_srvs.push(slot);
        }
        if v.positions {
            for slot in [crate::rt::SLOT_INSTANCES + v.k, crate::rt::SLOT_POOL, SLOT_RT_COUNTS] {
                if !with.root_uavs.contains(&slot) {
                    with.root_uavs.push(slot);
                }
            }
        }
    }
    Ok(with)
}

/// Puts the replacement for program `hash` of `stage`, if the folder has a
/// usable one, in place of `host`'s code, with the structure views it
/// declares added to the interface. The file's path when it did.
pub fn apply(hash: &str, stage: &str, host: &mut HostShader) -> Option<&'static Path> {
    let file = file(hash, stage)?;
    let returned = returned(hash, stage);
    let with = with_views(host, &file.views).and_then(|with| match zero_of(hash, stage) {
        Some(at) => with_zero(with, at),
        None => Ok(with),
    });
    let with = match with {
        Ok(with) => with,
        Err(why) => {
            REFUSED.fetch_add(1, Relaxed);
            tracing::warn!(
                hash,
                stage,
                file = %file.path.display(),
                "shader replacement refused: {why}; the translation is used"
            );
            return None;
        }
    };
    let undeclared = file.bindings.iter().find_map(|b| {
        let unbounded = b.upper < b.lower || b.upper - b.lower >= 256;
        (unbounded || (b.lower..=b.upper).any(|r| !declared(&with, b, r))).then_some(b)
    });
    if let Some(b) = undeclared {
        REFUSED.fetch_add(1, Relaxed);
        tracing::warn!(
            hash,
            stage,
            file = %file.path.display(),
            "shader replacement refused: it binds {b}, which the host does not declare for this program (it \
             declares: {}); the translation is used",
            interface(&with)
        );
        return None;
    }
    *host = with;
    host.dxil = file.bytes.clone();
    // TENSOR: nor does it read the title's heap through the root view the translation may have for that
    // (`larp_shader::emit::root_records`): a pipeline without it needs no parameter for one.
    let records = u32::from(larp_shader::emit::SLOT_RECORDS);
    if !file.bindings.iter().any(|b| b.kind == 4 && b.space == ROOT_CBV_SPACE && (b.lower..=b.upper).contains(&records)) {
        host.root_srvs.retain(|&slot| u32::from(slot) != records);
    }
    // The replacement's own code says how it reads its views: no place is
    // shown an unsigned twin for it (`crate::halves`).
    // TENSOR: but for one that moves halves as its translation does.
    if !moves_halves(hash, stage) {
        host.half_views.clear();
        host.half_accesses = 0;
    }
    // And it takes every entry of its tables as a view's slot alone: none
    // is named by its bytes' place for it
    // (`larp_shader::emit::BYTES_IN_HEAP`).
    // TENSOR: but for a returned one. It takes an entry in either form and reads the size of just the
    // view the translation does, so it keeps the translation's list: with every entry a view, each of its
    // several hundred draws a frame would have its own copy of its tables' lists, and views made for it.
    if !returned {
        host.slot_views = host
            .user_data
            .iter()
            .filter(|u| u.root == RootType::Table)
            .map(|u| (u.slot, larp_shader::emit::EVERY_ENTRY))
            .collect::<std::collections::BTreeSet<_>>()
            .into_iter()
            .collect();
    }
    // (nor are the translation's meetings its)
    host.lds_meetings = [0; 2];
    REPLACED.fetch_add(1, Relaxed);
    if file.heap {
        let hash = ReplacementHash::parse(hash).expect("file validated the replacement hash");
        let mut heap = HEAP.lock().unwrap_or_else(|e| e.into_inner());
        if !heap.contains(&hash) {
            heap.push(hash);
        }
    }
    tracing::info!(
        hash,
        stage,
        file = %file.path.display(),
        size = file.bytes.len(),
        blake3 = %&blake3::hash(&file.bytes).to_hex()[..16],
        vkd3d_hash = format_args!("{:016x}", fnv1(&file.bytes)),
        digest = if file.digest_set { "set (the file's did not match)" } else { "kept" },
        structure_views = %views_text(&file.views),
        heap_structures = file.heap,
        positions = if reads_positions(file) { "read" } else { "not read" },
        interface = %interface(host),
        "shader replaced"
    );
    Some(&file.path)
}

/// TENSOR: for the bench. `LARP_SHADER_AB=<folder>` holds other code for some programs, in files named as
/// replacements are (`<hash>.<stage>.dxil`). A pipeline with such a program gets a second state, made with
/// that code in place of what the program runs, and binds as before; while [`SECOND`] is on (the lever
/// `switch LARP_SHADER_AB_NOW:1`, `crate::live`) the card runs the second ones. So two versions of a program
/// are timed in one place, seconds apart. The other code must bind no more than the program's own does:
/// the host refuses the state otherwise, and the pipeline has none. Folders in it named `1` to `9` hold more
/// such sets, each with a lever of its own (`switch LARP_SHADER_AB_3:1`): many versions in one run. And when the
/// file `again` in the folder is written, the folder is read again while the title runs ([`follow_seconds`]).
pub(crate) static SECOND: [crate::live::Live; 10] = [
    crate::live::Live::new("LARP_SHADER_AB_NOW", false),
    crate::live::Live::new("LARP_SHADER_AB_1", false),
    crate::live::Live::new("LARP_SHADER_AB_2", false),
    crate::live::Live::new("LARP_SHADER_AB_3", false),
    crate::live::Live::new("LARP_SHADER_AB_4", false),
    crate::live::Live::new("LARP_SHADER_AB_5", false),
    crate::live::Live::new("LARP_SHADER_AB_6", false),
    crate::live::Live::new("LARP_SHADER_AB_7", false),
    crate::live::Live::new("LARP_SHADER_AB_8", false),
    crate::live::Live::new("LARP_SHADER_AB_9", false),
];

/// The other code, by its set and the program.
type Seconds = HashMap<(usize, ReplacementKey), std::sync::Arc<[u8]>>;

fn seconds_in(dir: &Path) -> Seconds {
    let mut files = Seconds::new();
    for set in 0..SECOND.len() {
        let dir = if set == 0 { dir.to_owned() } else { dir.join(set.to_string()) };
        for path in std::fs::read_dir(&dir).into_iter().flatten().flatten().map(|entry| entry.path()) {
            if path.extension().is_none_or(|e| e != "dxil") {
                continue;
            }
            match load(&path) {
                Ok((key, file)) => drop(files.insert((set, key), file.bytes.into())),
                Err(why) => tracing::warn!(file = %path.display(), "second code of a program refused: {why}"),
            }
        }
    }
    files
}

fn second_folder() -> Option<&'static Path> {
    static DIR: OnceLock<Option<PathBuf>> = OnceLock::new();
    DIR.get_or_init(|| std::env::var_os("LARP_SHADER_AB").filter(|dir| !dir.is_empty()).map(Into::into)).as_deref()
}

/// Whether the launch names a folder of other code: pipelines then keep what their second states are made of.
pub(crate) fn compares() -> bool {
    second_folder().is_some()
}

/// The other code there is now, read when first asked for.
static SECONDS: std::sync::RwLock<Option<std::sync::Arc<Seconds>>> = std::sync::RwLock::new(None);

fn second_files() -> std::sync::Arc<Seconds> {
    let Some(dir) = second_folder() else { return Default::default() };
    if let Some(files) = &*SECONDS.read().unwrap_or_else(|e| e.into_inner()) {
        return files.clone();
    }
    let mut now = SECONDS.write().unwrap_or_else(|e| e.into_inner());
    let read = || {
        let files = seconds_in(dir);
        tracing::info!("second code to compare with: {} programs from {}", files.len(), dir.display());
        follow_seconds(dir);
        std::sync::Arc::new(files)
    };
    now.get_or_insert_with(read).clone()
}

/// The keys of the code that is in one of the two and not, or other, in the other.
fn unlike(before: &Seconds, now: &Seconds) -> std::collections::HashSet<(usize, ReplacementKey)> {
    let other = |a: &Seconds, b: &Seconds| -> Vec<(usize, ReplacementKey)> {
        a.iter().filter(|(key, code)| b.get(key) != Some(code)).map(|(key, _)| *key).collect()
    };
    other(before, now).into_iter().chain(other(now, before)).collect()
}

/// Follows the file `again` of the folder on a thread of its own: when it is written, the folder is read again, and
/// every pipeline that runs a program whose other code is new or changed gets new second states while the title runs.
/// `again.done` then holds what `again` held and what came of it, for the script that waits.
fn follow_seconds(dir: &'static Path) {
    let follow = move || {
        let stamp = || std::fs::metadata(dir.join("again")).and_then(|file| file.modified()).ok();
        let mut last = stamp();
        loop {
            std::thread::sleep(std::time::Duration::from_millis(200));
            let now = stamp();
            if now.is_none() || now == last {
                continue;
            }
            last = now;
            let began = std::time::Instant::now();
            let asked = std::fs::read_to_string(dir.join("again")).unwrap_or_default();
            let files = std::sync::Arc::new(seconds_in(dir));
            let before = SECONDS.write().unwrap_or_else(|e| e.into_inner()).replace(files.clone()).unwrap_or_default();
            let changed = unlike(&before, &files);
            let [made, refused] = crate::pipeline::host::seconds_again(|set, hash, stage| {
                key(&format!("{hash}.{stage}"), "").is_some_and(|(hash, stage, _)| changed.contains(&(set, (hash, stage))))
            });
            let said = format!(
                "{} programs, {} new or changed, {made} states made, {refused} refused, {:.1} s",
                files.len(),
                changed.len(),
                began.elapsed().as_secs_f64()
            );
            tracing::info!("second code read again: {said}");
            let _ = std::fs::write(dir.join("again.done"), format!("{}\n{said}\n", asked.trim()));
        }
    };
    let _ = std::thread::Builder::new().name("larp-second-code".into()).spawn(follow);
}

thread_local! {
    /// The set whose code the state being made on this thread runs; none: the pipeline's own state.
    static MAKING_SECOND: std::cell::Cell<Option<usize>> = const { std::cell::Cell::new(None) };
}

/// The sets with second code for one of `programs` (hash and stage).
pub(crate) fn second_sets<'a>(programs: impl Iterator<Item = (&'a str, &'a str)> + Clone) -> Vec<usize> {
    if !compares() || second_files().is_empty() {
        return Vec::new();
    }
    let has = |&set: &usize| programs.clone().any(|(hash, stage)| second_of(set, hash, stage).is_some());
    (0..SECOND.len()).filter(has).collect()
}

fn second_of(set: usize, hash: &str, stage: &str) -> Option<std::sync::Arc<[u8]>> {
    let (hash, stage, _) = key(&format!("{hash}.{stage}"), "")?;
    second_files().get(&(set, (hash, stage))).cloned()
}

/// Makes a pipeline's state with the code of `set`: [`second_code`] answers on this thread while `make` runs.
pub(crate) fn making_second<T>(set: usize, make: impl FnOnce() -> T) -> T {
    MAKING_SECOND.set(Some(set));
    let made = make();
    MAKING_SECOND.set(None);
    made
}

/// The second code of program `hash` of `stage`, while a second state is made.
pub(crate) fn second_code(hash: &str, stage: &str) -> Option<std::sync::Arc<[u8]>> {
    second_of(MAKING_SECOND.get()?, hash, stage)
}

/// TENSOR: the replacement, by the name its file has, for program `hash` of `stage` translated with just
/// the screen effects `strips` left out ([`edgeless`]), if the folder has it. Turning the vignette and
/// the screen gradient off had taken the final composite's replacement away, and the pass over the whole
/// output ran longer than with them.
pub(crate) fn without_edges(hash: &str, stage: &str, strips: larp_shader::emit::Strips) -> Option<&'static str> {
    edgeless(hash, stage, strips).filter(|name| has(name, stage))
}

/// The name of the replacement written for program `hash` of `stage` without the screen effects `strips`:
/// the final composite's without the vignette and the screen gradient, and the local-exposure grid's
/// (`CS_ComputeLuminanceBilateralGrid`) without the gradient. The grid's was written from the translation
/// without it and has no other form: with the gradient left in the composite the grid must have it too
/// (`larp_shader::emit`'s `find_grid_gradient_muls`), so the translation runs then.
fn edgeless(hash: &str, stage: &str, strips: larp_shader::emit::Strips) -> Option<&'static str> {
    let gradient = larp_shader::emit::Strips { gradient: true, ..Default::default() };
    let (written_without, name) = match (hash, stage) {
        ("7c649c422f6208e4", "pixel") => {
            (larp_shader::emit::Strips { vignette: true, ..gradient }, "7c649c422f6208e5")
        }
        ("fd46520032208bed", "compute") => (gradient, "fd46520032208bee"),
        _ => return None,
    };
    (strips == written_without).then_some(name)
}

/// Whether the folder has a usable replacement for program `hash` of `stage`.
pub fn has(hash: &str, stage: &str) -> bool {
    file(hash, stage).is_some()
}

/// Program `hash` of `stage` does not translate: said if the folder has a
/// replacement for it, which then is not used.
pub fn untranslated(hash: &str, stage: &str) {
    let Some(file) = file(hash, stage) else {
        return;
    };
    if file.interface.is_some() {
        // Its interface from the layout was refused: said there.
        return;
    }
    UNTRANSLATED.fetch_add(1, Relaxed);
    tracing::warn!(
        hash,
        stage,
        file = %file.path.display(),
        "shader replacement not used: the program does not translate, and its binding interface comes from the \
         translation"
    );
}

/// For program `hash` of `stage`, which does not translate, the interface
/// its replacement's `.interface` file asks for, if the folder has both: what
/// [`apply`] then puts the replacement in. Made from the console layout
/// `native`, as the translation binds the same parameters:
/// - user data for each `Constants` and `Table` parameter: dword `d` of the
///   parameter at index `user_data + d` (a parameter's ranges share it);
/// - the table lists `t<SLOT_TABLES>` when a table holds views;
/// - root descriptors (`Descriptor` parameters) as root views `b`, `t` or
///   `u<root parameter> space1` by the kind the used-resource list gives (a
///   root UAV gets no bias dword: the replacement reads it from its start);
/// - what the file adds ([`Interface`]).
///
/// A program with a spilled user-data table is refused (its parameters'
/// dwords are not where the layout says), as is a layout parameter of another
/// kind.
pub fn without_translation(hash: &str, stage: &str, native: &NativeProgram) -> Option<HostShader> {
    let file = file(hash, stage)?;
    let f = file.interface.as_ref()?;
    let refuse = |why: String| {
        REFUSED.fetch_add(1, Relaxed);
        tracing::warn!(hash, stage, file = %file.path.display(), "shader replacement refused: {why}");
        None
    };
    if larp_shader::spill::is_spilled(native) {
        return refuse("the program does not translate and has a spilled user-data table".to_owned());
    }
    let mut host = HostShader {
        stage: native.stage,
        dxil: Vec::new(),
        user_data: Vec::new(),
        samplers: Vec::new(),
        static_samplers: Vec::new(),
        root_cbvs: Vec::new(),
        root_srvs: Vec::new(),
        root_uavs: Vec::new(),
        root_indexed_views: Vec::new(),
        half_views: Vec::new(),
        half_accesses: 0,
        lds_meetings: [0; 2],
        constant_reads: Vec::new(),
        slot_views: Vec::new(),
    };
    for p in &native.layout {
        match p.root {
            RootType::Constants | RootType::Table => {
                for dword in 0..p.sgprs.max(1) {
                    let index = u32::from(p.user_data) + dword;
                    if !host.user_data.iter().any(|u| u.index == index) {
                        host.user_data.push(UserData { index, slot: p.slot, root: p.root, dword });
                    }
                }
            }
            RootType::Descriptor => {
                let kinds: Vec<ResourceType> =
                    native.used.iter().filter(|u| u.slot == p.slot && u.root == p.root).map(|u| u.kind).collect();
                let list = match kinds.first() {
                    Some(ResourceType::Cbv) => &mut host.root_cbvs,
                    Some(ResourceType::Srv) => &mut host.root_srvs,
                    Some(ResourceType::Uav) => &mut host.root_uavs,
                    _ => return refuse(format!("root descriptor parameter {} is read as {kinds:?}", p.slot)),
                };
                if !list.contains(&p.slot) {
                    list.push(p.slot);
                }
            }
            RootType::ImmediateSampler | RootType::ResourceHeap | RootType::SamplerHeap => {}
            RootType::Other(n) => return refuse(format!("a layout parameter of kind {n}")),
        }
    }
    let views_in_tables =
        native.used.iter().any(|u| u.root == RootType::Table && !matches!(u.kind, ResourceType::Sampler));
    if views_in_tables {
        host.root_srvs.push(SLOT_TABLES);
    }
    if f.strides {
        host.root_srvs.push(SLOT_STRIDES);
    }
    // The bytes each raw buffer view of the heap begins early by, as the
    // translation binds them for a program that reads views from tables or
    // the heap.
    if views_in_tables || f.strides {
        host.root_srvs.push(SLOT_SHIFTS);
    }
    if let Some(index) = f.group_base {
        if host.user_data.iter().any(|u| u.index == index) {
            return refuse(format!("user-data dword {index} is the layout's and the group base's"));
        }
        host.user_data.push(UserData { index, slot: 0, root: RootType::Other(USER_GROUP_BASE), dword: 0 });
    }
    for &(words, compare) in &f.samplers {
        let mut s = StaticSampler::from_words(words);
        if compare {
            s.filter |= 0x80;
        }
        host.samplers.push(words);
        host.static_samplers.push(s);
    }
    host.user_data.sort_by_key(|u| u.index);
    WITHOUT.fetch_add(1, Relaxed);
    tracing::debug!(
        hash,
        stage,
        file = %file.path.display(),
        interface = %interface(&host),
        "shader replacement: the program does not translate, the replacement's interface is made from the console \
         layout and its .interface file"
    );
    Some(host)
}

/// Whether the replacement in use for program `hash` picks structures from
/// the view heap (its `.views` file's `heap` line).
pub fn heap_structures(hash: &str) -> bool {
    ReplacementHash::parse(hash).is_some_and(|hash| HEAP.lock().unwrap_or_else(|e| e.into_inner()).contains(&hash))
}

/// Programs replaced, files refused and files for programs that do not
/// translate (and have no interface of their own), since the start.
pub fn counts() -> [u64; 3] {
    [REPLACED.load(Relaxed), REFUSED.load(Relaxed), UNTRANSLATED.load(Relaxed)]
}

/// The diagnostics report's line.
#[cfg(feature = "diagnostics")]
pub(crate) fn report() {
    let [replaced, refused, untranslated] = counts();
    let without_translation = WITHOUT.load(Relaxed);
    tracing::debug!(
        replaced,
        without_translation,
        refused,
        untranslated,
        "shader replacements since the start: programs replaced, of which without a translation (an interface \
         from the layout), files refused (when the folder was read or at the program's first use), files for \
         programs that do not translate"
    );
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pairs_are_named_by_both_hashes() {
        let key = |name: &str| pair_key(name).map(|((mesh, pixel), at)| (mesh.0, pixel.0, at));
        assert_eq!(key("0123456789abcdef-00000000000000ff.mesh.dxil"), Some((0x0123_4567_89ab_cdef, 0xff, 0)));
        assert_eq!(key("0123456789abcdef-00000000000000ff.pixel.dxil"), Some((0x0123_4567_89ab_cdef, 0xff, 1)));
        for other in ["0123456789abcdef.mesh.dxil", "0123456789abcdef-ff.mesh.dxil", "0123456789abcdef-00000000000000ff.vertex.dxil"] {
            assert_eq!(key(other), None);
        }
    }

    #[test]
    fn half_a_pair_or_no_container_is_refused() {
        let dir = std::env::temp_dir().join(format!("larp-pairs-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("0123456789abcdef-00000000000000ff.mesh.dxil");
        std::fs::write(&path, b"no container").unwrap();
        let (pairs, refused) = read_pairs(&[path]);
        assert_eq!((pairs.len(), refused), (0, 1));
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn numbered_folders_of_second_code_are_sets_of_their_own() {
        let dir = std::env::temp_dir().join(format!("larp-second-code-{}", std::process::id()));
        std::fs::create_dir_all(dir.join("3")).unwrap();
        std::fs::create_dir_all(dir.join("12")).unwrap();
        for file in ["0123456789abcdef.pixel.dxil", "3/0123456789abcdef.pixel.dxil", "12/0123456789abcdef.pixel.dxil"] {
            std::fs::write(dir.join(file), b"no container").unwrap();
        }
        // What is no container is refused, and none of a folder that is no set is even looked at.
        assert!(seconds_in(&dir).is_empty());
        std::fs::remove_dir_all(&dir).unwrap();
        assert_eq!(second_sets([("0123456789abcdef", "pixel")].into_iter()), Vec::<usize>::new());
    }

    #[test]
    fn second_code_that_is_new_gone_or_other_is_unlike() {
        let of = |files: &[(usize, &str, u8)]| -> Seconds {
            let key = |set: usize, hash: &str| key(&format!("{hash}.pixel"), "").map(|(hash, stage, _)| (set, (hash, stage))).unwrap();
            files.iter().map(|&(set, hash, code)| (key(set, hash), vec![code].into())).collect()
        };
        let before = of(&[(0, "0123456789abcdef", 1), (1, "0123456789abcdef", 1), (2, "0123456789abcdef", 1)]);
        let now = of(&[(0, "0123456789abcdef", 1), (1, "0123456789abcdef", 2), (3, "0123456789abcdef", 1)]);
        let mut sets: Vec<usize> = unlike(&before, &now).into_iter().map(|(set, _)| set).collect();
        sets.sort();
        assert_eq!(sets, [1, 2, 3]);
        assert!(unlike(&now, &now).is_empty());
    }

    #[test]
    fn retired_replacements_match_whole_names_only() {
        assert!(retired("72c739b61097456d.vertex.dxil"));
        assert!(retired("72c739b61097456d.vertex.views"));
        assert!(retired("6697dff15287e544.compute.dxil"));
        assert!(!retired("6697dff15287e544.pixel.dxil"));
        assert!(!retired("72c739b61097456d.vertexx.dxil"));
        assert!(!retired("72c739b61097456d.pixel.dxil"));
        assert!(!retired("0000caed66eea3b1.compute.dxil"));
    }

    /// A replacement written without some screen effects is the program's when just those are left out.
    #[test]
    fn a_replacement_without_screen_effects_is_for_the_run_that_leaves_out_those() {
        use larp_shader::emit::Strips;
        let (gradient, vignette) =
            (Strips { gradient: true, ..Default::default() }, Strips { vignette: true, ..Default::default() });
        let both = Strips { vignette: true, gradient: true, ..Default::default() };
        let (composite, grid) = (("7c649c422f6208e4", "pixel"), ("fd46520032208bed", "compute"));
        for strips in [Strips::default(), gradient, vignette, both, Strips { dof: true, ..both }] {
            let of = |(hash, stage)| edgeless(hash, stage, strips);
            assert_eq!(of(composite), (strips == both).then_some("7c649c422f6208e5"));
            assert_eq!(of(grid), (strips == gradient).then_some("fd46520032208bee"));
            assert_eq!(edgeless(grid.0, "pixel", strips), None);
            // The names are no program's: nothing asks for one by itself.
            assert!(["7c649c422f6208e5", "fd46520032208bee"].iter().all(|name| of((name, "compute")).is_none()));
        }
    }

    const ALL: Returned = Returned {
        graphics: true,
        foliage: true,
        wind_once: true,
        ground: true,
        held: true,
        jumps_wait: true,
        steady_edges: true,
        misses: true,
        neutral: true,
    };

    #[test]
    fn returned_replacements_are_loaded_for_their_programs() {
        for name in RETURNED.iter().chain(GROUND) {
            let file = format!("{name}.dxil");
            assert!(!retired(&file) && key(&file, ".dxil").is_some(), "{file}");
            assert_eq!(ALL.place(&file), Ok(None), "{file}");
            let (hash, stage) = name.split_once('.').unwrap();
            assert!(returned(hash, stage), "{file}");
        }
        for &(own, once) in RETURNED_FOLIAGE {
            let [first, second] = [own, once].map(|name| format!("{name}.dxil"));
            // The folder is read in the order of its names: the second must come last to take the place.
            assert!(first < second && !retired(&first) && !retired(&second), "{first}, {second}");
            assert_eq!(ALL.place(&first), Ok(None));
            assert_eq!(ALL.place(&second), Ok(Some(own)));
            let own = key(own, "").unwrap();
            assert!(returned(&own.0.to_string(), own.1));
            assert!(!returned(&key(once, "").unwrap().0.to_string(), own.1));
        }
        for name in FOLIAGE_SHADOWS {
            let file = format!("{name}.dxil");
            assert!(!retired(&file) && ALL.place(&file) == Ok(None), "{file}");
            let (hash, stage) = name.split_once('.').unwrap();
            assert!(returned(hash, stage), "{file}");
        }
        assert!(!returned("64ea0f3428db6a24", "mesh"));
        assert!(!returned("7c649c422f6208e5", "pixel"));
    }

    #[test]
    fn the_program_for_missed_rays_needs_its_switch_and_the_neutral_gather() {
        let file = &format!("{PROBE_MISS}.dxil");
        assert!(!retired(file) && key(file, ".dxil").is_some(), "{file}");
        assert_eq!(ALL.place(file), Ok(None), "{file}");
        assert_eq!(Returned { misses: false, ..ALL }.place(file), Err("LARP_MISS_PROGRAMS"));
        let native = Returned { neutral: false, ..ALL };
        assert_eq!(native.place(file), Err("LARP_SOFT_RT_PRIMARY_GATHER_NEUTRAL"));
        assert_eq!(native.place("2dc364df5d3278b8.compute.dxil"), Ok(None));
    }

    #[test]
    fn far_paint_waits_only_where_the_card_traces_no_rays() {
        let [own, waits] = [JUMPS_WAIT.0, JUMPS_WAIT.1].map(|name| format!("{name}.dxil"));
        // As with the foliage: the second comes last and takes the place.
        assert!(own < waits && !retired(&own) && !retired(&waits));
        assert_eq!([ALL.place(&own), ALL.place(&waits)], [Ok(None), Ok(Some(JUMPS_WAIT.0))]);
        let traces = Returned { jumps_wait: false, ..ALL };
        assert_eq!([traces.place(&own), traces.place(&waits)], [Ok(None), Err("LARP_JUMPS_WAIT")]);
    }

    #[test]
    fn replacements_that_move_halves_are_named_as_files_are() {
        for name in HALVES {
            let file = format!("{name}.dxil");
            assert!(!retired(&file) && key(&file, ".dxil").is_some(), "{file}");
            assert_eq!(ALL.place(&file), Ok(None), "{file}");
            let (hash, stage) = name.split_once('.').unwrap();
            assert!(moves_halves(hash, stage) && !moves_halves(hash, "pixel"), "{file}");
        }
        assert!(!moves_halves("7ddd1b511732d145", "compute"));
    }

    #[test]
    fn each_switch_leaves_out_its_own_replacements_only() {
        let (own, once) = ("89a622617919c92a.mesh.dxil", "89a622617919c92b.mesh.dxil");
        let shadow = "ff2afa5e9a460ff0.mesh.dxil";
        let pbr = "b7a81f5b96f4ca93.mesh.dxil";
        let other = "191ecaed66eea3b1.compute.dxil";
        let no_ground = Returned { ground: false, ..ALL };
        for name in GROUND {
            let file = format!("{name}.dxil");
            assert_eq!(no_ground.place(&file), Err("LARP_GROUND_REPLACEMENTS"));
            // Ground cover's pixel programs and the foliage have their own switches.
            for others in [ALL, Returned { graphics: false, foliage: false, wind_once: false, held: false, ..ALL }] {
                assert_eq!(others.place(&file), Ok(None));
            }
        }
        assert_eq!(no_ground.place("43fc2af1f70920f1.pixel.dxil"), Ok(None));
        assert_eq!(no_ground.place(once), Ok(Some("89a622617919c92a.mesh")));
        let no_graphics = Returned { graphics: false, ..ALL };
        assert_eq!(no_graphics.place(pbr), Err("LARP_GRAPHICS_REPLACEMENTS"));
        assert_eq!(no_graphics.place(once), Ok(Some("89a622617919c92a.mesh")));
        let no_foliage = Returned { foliage: false, ..ALL };
        assert_eq!(no_foliage.place(own), Err("LARP_FOLIAGE_REPLACEMENTS"));
        assert_eq!(no_foliage.place(once), Err("LARP_FOLIAGE_REPLACEMENTS"));
        assert_eq!(no_foliage.place(shadow), Err("LARP_FOLIAGE_REPLACEMENTS"));
        assert_eq!(no_foliage.place(pbr), Ok(None));
        let not_once = Returned { wind_once: false, ..ALL };
        assert_eq!(not_once.place(own), Ok(None));
        assert_eq!(not_once.place(once), Err("LARP_FOLIAGE_WIND_ONCE"));
        assert_eq!(not_once.place(shadow), Err("LARP_FOLIAGE_WIND_ONCE"));
        let not_held = Returned { held: false, ..ALL };
        for &(own, held) in HELD {
            let [first, second] = [own, held].map(|name| format!("{name}.dxil"));
            // As with the foliage: the second comes last and takes the place.
            assert!(first < second && !retired(&first) && !retired(&second), "{first}, {second}");
            assert_eq!([ALL.place(&first), ALL.place(&second)], [Ok(None), Ok(Some(own))]);
            assert_eq!([not_held.place(&first), not_held.place(&second)], [Ok(None), Err("LARP_HELD_LIGHT")]);
        }
        let not_steady = Returned { steady_edges: false, ..ALL };
        for &(own, steady) in STEADY_EDGES {
            let [first, second] = [own, steady].map(|name| format!("{name}.dxil"));
            assert!(first < second && !retired(&first) && !retired(&second), "{first}, {second}");
            assert_eq!([ALL.place(&first), ALL.place(&second)], [Ok(None), Ok(Some(own))]);
            let off = [not_steady.place(&first), not_steady.place(&second)];
            assert_eq!(off, [Ok(None), Err("LARP_STEADY_SHADOW_EDGES")]);
        }
        for switches in [ALL, no_graphics, no_foliage, not_once, no_ground, not_held, not_steady] {
            assert_eq!(switches.place(other), Ok(None));
        }
    }

    fn host(user_data: Vec<UserData>) -> HostShader {
        HostShader {
            stage: HwStage::Ms,
            dxil: Vec::new(),
            user_data,
            samplers: Vec::new(),
            static_samplers: Vec::new(),
            root_cbvs: Vec::new(),
            root_srvs: Vec::new(),
            root_uavs: Vec::new(),
            root_indexed_views: Vec::new(),
            half_views: Vec::new(),
            half_accesses: 0,
            lds_meetings: [0; 2],
            constant_reads: Vec::new(),
            slot_views: Vec::new(),
        }
    }

    #[test]
    fn a_returned_replacement_reads_the_hosts_zero_at_dword_17() {
        let table = UserData { index: 8, slot: 0, root: RootType::Table, dword: 0 };
        let zero = UserData { index: 17, slot: 0, root: RootType::Other(USER_ZERO), dword: 0 };
        // Another card's translation does not ask for it; NVIDIA's has it there already.
        assert_eq!(with_zero(host(vec![table]), ZERO_DWORD).unwrap().user_data, [table, zero]);
        let nvidia = with_zero(host(vec![table, zero]), ZERO_DWORD).unwrap();
        assert_eq!(nvidia.user_data, [table, zero]);
        assert_eq!(nvidia.user_data_dwords(), 20);
        // The title's own dword there: the replacement would read it as the row to add.
        assert!(with_zero(host(vec![UserData { index: 17, ..table }]), ZERO_DWORD).is_err());
    }

    #[test]
    fn the_programs_of_the_tiles_find_the_hosts_zero_on_every_card() {
        let table = |index| UserData { index, slot: index as u8, root: RootType::Table, dword: 0 };
        for &(name, at) in ZERO_ELSEWHERE {
            let (hash, stage) = name.split_once('.').unwrap();
            assert!(key(name, "").is_some() && !returned(hash, stage) && zero_of(hash, stage) == Some(at), "{name}");
            // Their translations read two tables, in dwords 8 and 9; without the 0 the constants end at 12.
            let made = with_zero(host(vec![table(8), table(9)]), at).unwrap();
            assert!(made.user_data_dwords() > at, "{name}");
            assert_eq!(with_zero(made.clone(), at).unwrap().user_data, made.user_data, "{name}");
        }
        assert_eq!(zero_of("d4f7cbbbf181e452", "pixel"), Some(ZERO_DWORD));
        assert_eq!(zero_of("71883e40620a567a", "compute"), None);
    }

    /// A program of ours binds what the translation it replaces binds, and one that is formed anew may bind less: ours
    /// would be refused, and nobody would see more than a line in the log.
    #[test]
    fn no_replaced_program_is_formed_anew() {
        let folder = concat!(env!("CARGO_MANIFEST_DIR"), "/../../shaders/replace");
        let names = std::fs::read_dir(folder).unwrap().map(|e| e.unwrap().file_name().into_string().unwrap());
        let hashes: Vec<String> = names.filter(|n| n.ends_with(".hlsl")).map(|n| n.split('.').next().unwrap().to_owned()).collect();
        assert!(hashes.len() > 100);
        let anew: Vec<&String> = hashes.iter().filter(|hash| larp_shader::emit::formed_anew(hash)).collect();
        assert!(anew.is_empty(), "take these from the later lists of by_hash: {anew:?}");
    }

    #[test]
    fn replacement_hash_preserves_the_filename_format() {
        let (hash, stage, _) = key("0000caed66eea3b1.compute.dxil", ".dxil").unwrap();
        assert_eq!(hash, ReplacementHash(0x0000_caed_66ee_a3b1));
        assert_eq!(hash.to_string(), "0000caed66eea3b1");
        assert_eq!(stage, "compute");
        for invalid in ["0000CAED66EEA3B1", "0000caed66eea3", "0000caed66eea3bZ"] {
            assert!(ReplacementHash::parse(invalid).is_none());
        }
    }
}

#[cfg(all(test, windows))]
mod neutral_tests {
    use super::*;

    #[test]
    fn the_neutral_primary_gather_is_a_usable_replacement() {
        let hash = ReplacementHash::parse(PRIMARY_GATHER_HASH).unwrap();
        let (_, file) =
            load_bytes(PathBuf::from("embedded"), PRIMARY_GATHER_NEUTRAL_DXIL.to_vec(), hash, "compute", ShaderKind::Compute).unwrap();
        assert!(file.views.is_empty() && !file.heap);
    }
}
