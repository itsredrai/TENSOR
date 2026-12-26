//! Translated shaders kept on disk (decision 0003): under the configured
//! cache folder, keyed by the container's content, by the translator
//! that translated it (the BLAKE3 of its sources and settings, [`build`]),
//! and by the rules by hash that apply to the container's program
//! (`larp_shader::emit::rules_for`), so a changed translator never serves
//! an old translation, one that did not change keeps its translations
//! through a rebuild, and a rule by hash edited, added or removed translates
//! again only the programs it applies to. The screen effects the screen effect
//! options leave out of a program are part of its key too, and only of the
//! keys of the programs they change ([`postfx_key`]). Entries go through
//! `larp-pipeline`'s content-addressed cache, which writes them
//! atomically; an entry that does not read back is translated again.
//!
//! The entry is our own encoding of [`HostShader`]: a field added to it
//! must be added to `encode` and `decode` too (entries of older builds
//! are ignored anyway).
//!
//! TENSOR: a translator that makes the same translations as an earlier one, but for programs whose rules
//! say so, keeps that one's keys ([`kept`]).

use std::path::{Path, PathBuf};
use std::sync::OnceLock;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

use larp_pipeline::{Cache, CacheKey, Converter};
use larp_shader::emit::{HostShader, StaticSampler, Strips, UserData};
use larp_shader::resource::RootIndexedView;
use larp_shader::{HwStage, RootType};

mod kept;

static CACHE: OnceLock<Cache> = OnceLock::new();
static HITS: AtomicU64 = AtomicU64::new(0);
static MISSES: AtomicU64 = AtomicU64::new(0);

/// Keeps translated shaders in `dir` from now on.
pub fn use_shader_cache(dir: PathBuf) {
    match Cache::open(dir) {
        Ok(cache) => {
            let _ = CACHE.set(cache);
        }
        Err(e) => tracing::warn!(error = %e, "shader cache: cannot be opened, every shader is translated afresh"),
    }
}

/// Shaders found in the cache and translated since the start.
pub(crate) fn counts() -> (u64, u64) {
    (HITS.load(Ordering::Relaxed), MISSES.load(Ordering::Relaxed))
}

/// Probes the host D3D12 device so view-heap limits and host wave width
/// match `larp run` before offline cache warming (`prepare-shaders`).
pub fn prepare_host_for_cache() {
    let _ = crate::host::host();
    crate::descriptor::host::probe_view_limit();
}

/// Translates `container` through the disk shader cache using the exact same
/// cache key as `larp run`.
pub fn warm_container(container: &[u8]) -> Result<HostShader, String> {
    host_shader(container)
}

/// Shaders found in the disk cache and newly translated during this process.
pub fn stats() -> (u64, u64) {
    counts()
}

/// What identifies this translator: the BLAKE3 of its sources
/// (`larp_shader::sources`: the rules by hash are not among them, each
/// program's key takes its own, [`cached`]), of this file (the entries' encoding), of
/// the package version, and of the translation settings it runs with (the loop limit, the view heap's null slot and the
/// end of the title's slots there, the clean-up passes, and every
/// `LARP_` switch a translation reads, `larp_shader::SWITCHES`).
///
/// What a Rust source file is hashed as: its length without comments (`//...`, `/*...*/`) and
/// inconsequential whitespace, and it without them, so comment-only edits never invalidate
/// the translated shader cache.
fn normalized(source: &str) -> Vec<u8> {
    let bytes = source.as_bytes();
    let mut norm = Vec::with_capacity(bytes.len());
    let mut i = 0;
    let mut in_str = false;
    let mut in_char = false;
    let mut block_depth = 0usize;
    let mut last_ws = true;
    while i < bytes.len() {
        let b = bytes[i];
        if block_depth > 0 {
            if b == b'/' && i + 1 < bytes.len() && bytes[i + 1] == b'*' {
                block_depth += 1;
                i += 2;
            } else if b == b'*' && i + 1 < bytes.len() && bytes[i + 1] == b'/' {
                block_depth -= 1;
                i += 2;
                if block_depth == 0 && !last_ws {
                    norm.push(b' ');
                    last_ws = true;
                }
            } else {
                i += 1;
            }
            continue;
        }
        if in_str {
            norm.push(b);
            if b == b'\\' && i + 1 < bytes.len() {
                norm.push(bytes[i + 1]);
                i += 2;
                continue;
            }
            if b == b'"' {
                in_str = false;
            }
            last_ws = false;
            i += 1;
            continue;
        }
        if in_char {
            norm.push(b);
            if b == b'\\' && i + 1 < bytes.len() {
                norm.push(bytes[i + 1]);
                i += 2;
                continue;
            }
            if b == b'\'' {
                in_char = false;
            }
            last_ws = false;
            i += 1;
            continue;
        }
        if b == b'/' && i + 1 < bytes.len() && bytes[i + 1] == b'/' {
            i += 2;
            while i < bytes.len() && bytes[i] != b'\n' {
                i += 1;
            }
            continue;
        }
        if b == b'/' && i + 1 < bytes.len() && bytes[i + 1] == b'*' {
            block_depth = 1;
            i += 2;
            continue;
        }
        if b.is_ascii_whitespace() {
            if !last_ws {
                norm.push(b' ');
                last_ws = true;
            }
            i += 1;
            continue;
        }
        if b == b'"' {
            in_str = true;
        } else if b == b'\'' && i + 2 < bytes.len() && (bytes[i + 1] == b'\\' || bytes[i + 2] == b'\'') {
            in_char = true;
        }
        norm.push(b);
        last_ws = false;
        i += 1;
    }
    while norm.last() == Some(&b' ') {
        norm.pop();
    }
    [&(norm.len() as u64).to_le_bytes(), &norm[..]].concat()
}

/// The sources a translation of this engine is made by.
fn present_sources() -> impl Iterator<Item = &'static str> {
    larp_shader::sources().iter().copied().chain([include_str!("shader_cache.rs")])
}

fn build() -> &'static [u8; 32] {
    static BUILD: OnceLock<[u8; 32]> = OnceLock::new();
    BUILD.get_or_init(|| {
        let limit = larp_shader::emit::loop_limit();
        if limit != larp_shader::emit::DEFAULT_LOOP_LIMIT {
            tracing::info!(
                limit,
                "LARP_SHADER_LOOP_LIMIT: translated loops stop sooner"
            );
        }
        let kept = kept::build(present_sources());
        tracing::info!(kept = kept.is_some(), "shader cache: whether an earlier translator's keys are kept");
        kept.unwrap_or_else(|| build_of(present_sources(), larp_shader::SWITCHES.iter().copied()))
    })
}

/// What [`build`] is for a translator of these `sources` that reads these `switches`, in this run.
fn build_of<'a>(sources: impl Iterator<Item = &'a str>, switches: impl Iterator<Item = &'a str>) -> [u8; 32] {
    let mut hash = blake3::Hasher::new();
    for source in sources {
        hash.update(&normalized(source));
    }
    hash.update(&settings(switches, &[]));
    *hash.finalize().as_bytes()
}

/// What the hash of [`build_of`] takes behind the sources: this run's settings, with each of the `switches` and its
/// value; those in `unset` as if they had none.
fn settings<'a>(switches: impl Iterator<Item = &'a str>, unset: &[&str]) -> Vec<u8> {
    let mut all = Vec::new();
    let mut hash = |bytes: &[u8]| all.extend_from_slice(bytes);
    hash(&larp_shader::emit::loop_limit().to_le_bytes());
    // So are the view heap's null slot (it differs by host GPU) and the
    // null slot that ends the title's slots there (it follows from the
    // host's own regions, `descriptor/host.rs`): a translation cached
    // with another clamp must not be served.
    crate::descriptor::host::probe_view_limit();
    hash(&larp_shader::emit::view_heap_limit().to_le_bytes());
    hash(&larp_shader::emit::view_title_limit().to_le_bytes());
    // And whether the host runs waves of 32 (wave64 programs are made
    // for them then) plus its reported max wave size for wave-bound folds:
    // known once the host is made, as it is now.
    hash(&[u8::from(larp_shader::emit::host_uses_wave32())]);
    hash(&larp_shader::emit::host_max_wave().to_le_bytes());
    hash(&larp_shader::emit::host_float_bits().to_le_bytes());
    // And whether the host is NVIDIA's, whose graphics stages read user
    // data at rows the driver cannot know (`larp_shader::emit::USER_ZERO`).
    hash(&[u8::from(larp_shader::emit::host_nvidia())]);
    // So are the switches a translation reads: without them here a
    // run with a translator switch set is served the translations an
    // earlier run of the same executable cached with the switch unset.
    for name in switches {
        hash(name.as_bytes());
        hash(b"=");
        if let Some(value) = std::env::var_os(name).filter(|_| !unset.contains(&name)) {
            hash(value.as_encoded_bytes());
        }
        hash(&[0]);
    }
    // And which clean-up passes ran over the translated code.
    hash(&larp_shader::emit::shader_opt().to_le_bytes());
    all
}

/// TENSOR: the [`build`] of an earlier translator whose entries may be taken over, `LARP_TRANSLATIONS_OF=<file>`
/// (unset for everybody but us, when a new engine is made ready before its first start).
///
/// A change of the translator that only the programs of `larp_shader::emit::timed` see gives a new key to the
/// other 18,000 too, and to translate those again, to the same bytes, keeps the whole processor busy for the better
/// part of an hour. The file says what the earlier build was made of: lines `source <path>`, its
/// `larp_shader::sources()` and then its `shader_cache.rs`, and lines `switch <name>`, its `SWITCHES`, both in
/// their order. A program that is not one of the timed then gets the entry it had ([`Translate::earlier`]).
/// That the bytes are the same is not believed: every sixteenth program is translated all the same and compared, and
/// the first that differs ends the taking over ([`taken_over`]).
fn earlier() -> Option<&'static [u8; 32]> {
    static EARLIER: OnceLock<Option<[u8; 32]>> = OnceLock::new();
    EARLIER
        .get_or_init(|| {
            let list = PathBuf::from(std::env::var_os("LARP_TRANSLATIONS_OF")?);
            match earlier_of(&list) {
                Ok(build) => {
                    tracing::info!(list = %list.display(), "shader cache: entries of an earlier translator are taken over");
                    Some(build)
                }
                Err(e) => {
                    tracing::warn!(error = %e, "shader cache: no entries are taken over, the list cannot be used");
                    None
                }
            }
        })
        .as_ref()
}

fn earlier_of(list: &Path) -> Result<[u8; 32], String> {
    let (sources, switches) = listed_sources(list)?;
    Ok(build_of(sources.iter().map(String::as_str), switches.iter().map(String::as_str)))
}

/// The sources' texts and the switches such a list names.
fn listed_sources(list: &Path) -> Result<(Vec<String>, Vec<String>), String> {
    let read = |path: &Path| std::fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()));
    let text = read(list)?;
    let (mut sources, mut switches) = (Vec::new(), Vec::new());
    for line in text.lines().filter(|line| !line.is_empty()) {
        match line.split_once(' ') {
            Some(("source", path)) => sources.push(read(Path::new(path))?),
            Some(("switch", name)) => switches.push(name.to_owned()),
            _ => return Err(format!("neither a source nor a switch: {line}")),
        }
    }
    Ok((sources, switches))
}

/// Entries taken over from an earlier translator, programs that had one and were translated all the same, and
/// those of them whose translation is not that entry.
static TAKEN: [AtomicU64; 3] = [const { AtomicU64::new(0) }; 3];

/// [`TAKEN`], for the offline translator's last line.
pub fn taken_over() -> [u64; 3] {
    TAKEN.each_ref().map(|n| n.load(Ordering::Relaxed))
}

/// The translation of a console shader container, from the cache when
/// there is one.
pub(crate) fn host_shader(container: &[u8]) -> Result<HostShader, String> {
    let translate = |c: &[u8]| larp_shader::emit::translate(c).map_err(|e| e.to_string());
    translation(container, "shader.dxil", &[], translate)
}

/// TENSOR: the translation of a mesh program for a pipeline whose pixel program reads of its vertex
/// outputs only `read` (`larp_shader::emit::translate_read_by`), from the cache when there is one: an
/// entry of its own for each such list.
pub(crate) fn host_shader_read_by(container: &[u8], read: &[larp_shader::emit::ReadOutput]) -> Result<HostShader, String> {
    let mut key = Vec::new();
    for r in read {
        key.extend(r.name.bytes().map(|b| b.to_ascii_uppercase()));
        key.push(0);
        key.extend(r.index.to_le_bytes());
        key.push(r.mask);
    }
    let translate = |c: &[u8]| larp_shader::emit::translate_read_by(c, read).map_err(|e| e.to_string());
    translation(container, "shader-read-by.dxil", &key, translate)
}

/// TENSOR: the translation of a program that draws (`quad`: its quad mask variant) without the root view
/// of the title's heap (`larp_shader::emit::without_root_records`), for a pipeline whose root signature
/// has no room for one: from the cache when there is one, an entry of its own.
pub(crate) fn host_shader_without_records(container: &[u8], quad: bool) -> Result<HostShader, String> {
    use larp_shader::emit::{translate, translate_quad_masked, without_root_records};
    let translate = |c: &[u8]| {
        without_root_records(|| if quad { translate_quad_masked(c) } else { translate(c) }).map_err(|e| e.to_string())
    };
    translation(container, "shader-heap-view.dxil", &[u8::from(quad)], translate)
}

/// The quad mask variant of a pixel program's translation
/// (`larp_shader::emit::translate_quad_masked`), from the cache when there
/// is one: an entry of its own, beside the program's translation.
pub(crate) fn host_shader_quad_masked(container: &[u8]) -> Result<HostShader, String> {
    let translate = |c: &[u8]| larp_shader::emit::translate_quad_masked(c).map_err(|e| e.to_string());
    translation(container, "shader-quad-mask.dxil", &[], translate)
}

/// TENSOR: whether the store has the translation of `container` that this thread would make now
/// (`larp_shader::emit::as_before` counts): looked for, never made. Without a store there is none to miss.
pub(crate) fn has_translation(container: &[u8]) -> bool {
    let Some(cache) = CACHE.get() else { return true };
    let rules = postfx_key(larp_shader::emit::rules_for(container), postfx_strips(container));
    let marks = [
        u8::from(larp_shader::emit::host_uses_wave32()),
        u8::from(larp_shader::emit::differs_by_diagnostics(container)),
    ];
    let input = [&build()[..], &marks, &rules, container].concat();
    debug_assert_eq!(input.len(), KEYED + container.len());
    let translate = |_: &[u8]| -> Result<HostShader, String> { Err("only looked for".to_owned()) };
    let name = Translate { id: "shader.dxil", translate, ran: AtomicBool::new(false), asked: 0, earlier: None };
    cache.path_for(&CacheKey::new(&name, &input)).is_file()
}

fn translation(
    container: &[u8],
    id: &'static str,
    asked: &[u8],
    translate: impl Fn(&[u8]) -> Result<HostShader, String> + Send + Sync,
) -> Result<HostShader, String> {
    // The screen effects left out of this program ([`postfx_strips`]): set around the
    // translation itself, so every way to it (a cache miss, the retry of an entry that does
    // not read back, no cache) on whatever thread asks for it (a pipeline worker, the prewarm
    // of earlier runs' pipelines, a title thread) translates with them; and part of the key
    // of this program's entry alone ([`postfx_key`]).
    let strips = postfx_strips(container);
    let translate = |c: &[u8]| larp_shader::emit::with_postfx_strips(strips, || translate(c));
    let out = match CACHE.get() {
        Some(cache) => cached(
            cache,
            id,
            build(),
            larp_shader::emit::host_uses_wave32(),
            larp_shader::emit::differs_by_diagnostics(container),
            &postfx_key(larp_shader::emit::rules_for(container), strips),
            container,
            asked,
            earlier().filter(|_| asked.is_empty() && !larp_shader::emit::timed(container)),
            translate,
        ),
        None => translate(container),
    };
    if strips.any() {
        stripped(container, id, strips, &out);
    }
    out
}

/// Whether each screen effect is kept, as the settings asked ([`ask_depth_of_field`],
/// [`ask_vignette`], [`ask_dark_edges`], [`ask_heat_haze`]); kept unless asked otherwise.
static KEEP_DEPTH_OF_FIELD: AtomicBool = AtomicBool::new(true);
static KEEP_VIGNETTE: AtomicBool = AtomicBool::new(true);
static KEEP_DARK_EDGES: AtomicBool = AtomicBool::new(true);
static KEEP_HEAT_HAZE: AtomicBool = AtomicBool::new(true);

/// The screen effects left out, as they were asked at the first translation ([`postfx_asked`]).
static ASKED: OnceLock<Strips> = OnceLock::new();

/// Keeps the title's depth of field (`kept`) or leaves it out of the programs that work out a
/// circle of confusion (the `F10` `depth_of_field` row, `LARP_DEPTH_OF_FIELD`). Given by
/// `larp_hle::settings` when it loads, before the title runs: read once, at the first
/// translation, so a later ask changes nothing until the next start.
pub fn ask_depth_of_field(kept: bool) {
    ask(&KEEP_DEPTH_OF_FIELD, kept, "depth_of_field", |s| s.dof);
}

/// Keeps the vignette of the title's final composite (`kept`) or leaves it out (the `F10`
/// `vignette` row, `LARP_VIGNETTE`); as [`ask_depth_of_field`].
pub fn ask_vignette(kept: bool) {
    ask(&KEEP_VIGNETTE, kept, "vignette", |s| s.vignette);
}

/// Keeps the screen gradient behind the dark screen edges (`kept`) or leaves it out of the
/// composite and of the local-exposure grid together (the `F10` `dark_edges` row,
/// `LARP_DARK_EDGES`); as [`ask_depth_of_field`].
pub fn ask_dark_edges(kept: bool) {
    ask(&KEEP_DARK_EDGES, kept, "dark_edges", |s| s.gradient);
}

/// Keeps the heat-haze shimmer distortion (`kept`) or takes the built-in zero-heat-haze skip
/// path in `PS_EarlyComposite_HeatHaze_*` and `CS_*ApplyDiffusionInScattering_HeatHaze` (the
/// `F10` `heat_haze` row, `LARP_HEAT_HAZE`); as [`ask_depth_of_field`].
pub fn ask_heat_haze(kept: bool) {
    ask(&KEEP_HEAT_HAZE, kept, "heat_haze", |s| s.heat_haze);
}

fn ask(keep: &AtomicBool, kept: bool, row: &str, left_out: fn(Strips) -> bool) {
    keep.store(kept, Ordering::Relaxed);
    if let Some(&asked) = ASKED.get()
        && left_out(asked) == kept
    {
        tracing::warn!(
            row,
            kept,
            "screen effects: asked after the first translation, it takes effect at the next start"
        );
    }
}

/// The strips for the screen effects kept or not.
fn strips_of(depth_of_field: bool, vignette: bool, dark_edges: bool, heat_haze: bool) -> Strips {
    Strips {
        vignette: !vignette,
        gradient: !dark_edges,
        dof: !depth_of_field,
        heat_haze: !heat_haze,
    }
}

/// The screen effects left out, read once at the first translation (the settings ask before
/// the title runs, [`ask_depth_of_field`]) and said then when any is. Ported from Darner's
/// `darner-gpu` `shader_cache` (GPL-3.0-or-later, release v2026.12.04.01). The translator reads
/// none of them, so they are not in `larp_shader::SWITCHES`: only the programs they change get
/// keys of their own ([`postfx_key`]).
pub(crate) fn postfx_asked() -> Strips {
    *ASKED.get_or_init(|| {
        let asked = strips_of(
            KEEP_DEPTH_OF_FIELD.load(Ordering::Relaxed),
            KEEP_VIGNETTE.load(Ordering::Relaxed),
            KEEP_DARK_EDGES.load(Ordering::Relaxed),
            KEEP_HEAT_HAZE.load(Ordering::Relaxed),
        );
        if asked.any() {
            tracing::info!(
                depth_of_field = !asked.dof,
                vignette = !asked.vignette,
                dark_edges = !asked.gradient,
                heat_haze = !asked.heat_haze,
                "screen effects left out (F10 depth_of_field / vignette / dark_edges / heat_haze, \
                 LARP_DEPTH_OF_FIELD / LARP_VIGNETTE / LARP_DARK_EDGES / LARP_HEAT_HAZE = 0): \
                 the programs they change are translated without them"
            );
        }
        asked
    })
}

/// Which of the screen effects asked to be left out ([`postfx_asked`]) change the program of
/// `container` (`larp_shader::emit::postfx_strips_for`: only a program of exactly the shape
/// looked for); none when none is asked, without a look at the container.
pub(crate) fn postfx_strips(container: &[u8]) -> Strips {
    let asked = postfx_asked();
    if !asked.any() {
        return Strips::default();
    }
    larp_shader::emit::postfx_strips_for(container, asked)
}

/// The key part of a program's rules by hash (`larp_shader::emit::rules_for`), with the screen
/// effects left out of it: `rules` unchanged when none is, so every other program keeps its
/// entry, whatever the options; else a digest of its own for each set of them, so a
/// translation is never served to a run that leaves out other effects.
fn postfx_key(rules: [u8; 32], strips: Strips) -> [u8; 32] {
    if !strips.any() {
        return rules;
    }
    let mut hasher = blake3::Hasher::new();
    hasher.update(&rules);
    hasher.update(b"postfx strips");
    hasher.update(&[
        u8::from(strips.vignette),
        u8::from(strips.gradient),
        u8::from(strips.dof),
        u8::from(strips.heat_haze),
    ]);
    *hasher.finalize().as_bytes()
}

/// Says that a program was given out with screen effects left out: a warning when it does not
/// translate without them.
fn stripped(container: &[u8], id: &'static str, strips: Strips, out: &Result<HostShader, String>) {
    let hash = blake3::hash(container).to_hex();
    let hash = &hash[..16];
    match out {
        Err(e) => tracing::warn!(
            hash,
            entry = id,
            ?strips,
            error = %e,
            "screen effects left out: the program does not translate without them"
        ),
        Ok(_) => tracing::debug!(hash, entry = id, ?strips, "screen effects left out of this program"),
    }
}

/// The cache entry's converter: the build, host wave mode, diagnostics mark,
/// rules and container in ([`KEYED`] bytes before the container), the encoded
/// translation out. `ran` tells a miss from a hit.
struct Translate<'a, F> {
    /// The converter's name: the translation or its quad mask variant.
    id: &'static str,
    translate: F,
    ran: AtomicBool,
    /// The bytes of the key behind the container.
    asked: usize,
    /// The build whose entry may be taken over in place of translating ([`earlier`]), and where it lies.
    earlier: Option<(&'a Cache, &'a [u8; 32])>,
}

impl<F: Fn(&[u8]) -> Result<HostShader, String> + Send + Sync> Translate<'_, F> {
    /// The entry the earlier build made for the key `input`, if it is there, reads back and no other of its
    /// entries was found to differ.
    fn earlier(&self, input: &[u8]) -> Option<Vec<u8>> {
        let (cache, build) = self.earlier?;
        if TAKEN[2].load(Ordering::Relaxed) > 0 {
            return None;
        }
        let input = [&build[..], &input[build.len()..]].concat();
        let entry = std::fs::read(cache.path_for(&CacheKey::new(self, &input))).ok()?;
        decode(&entry).is_some().then_some(entry)
    }
}

impl<F: Fn(&[u8]) -> Result<HostShader, String> + Send + Sync> Converter for Translate<'_, F> {
    fn id(&self) -> &'static str {
        self.id
    }
    fn version(&self) -> u32 {
        // Version 1 did not distinguish translations made for 32-lane hosts.
        2
    }
    fn convert(&self, input: &[u8]) -> anyhow::Result<Vec<u8>> {
        self.ran.store(true, Ordering::Relaxed);
        let container = &input[KEYED..input.len() - self.asked];
        let earlier = self.earlier(input);
        if let Some(entry) = &earlier
            && !blake3::hash(container).as_bytes()[0].is_multiple_of(16)
        {
            TAKEN[0].fetch_add(1, Ordering::Relaxed);
            return Ok(entry.clone());
        }
        let shader = (self.translate)(container);
        let _zone = larp_tracy::zone!("shader cache: encode");
        let made = shader.map(|shader| encode(&shader));
        if let Some(entry) = earlier {
            TAKEN[1].fetch_add(1, Ordering::Relaxed);
            if made.as_ref().ok() != Some(&entry) {
                TAKEN[2].fetch_add(1, Ordering::Relaxed);
                let hash = blake3::hash(container).to_hex();
                tracing::warn!(
                    hash = &hash[..16],
                    entry = self.id,
                    "shader cache: the earlier translator's entry is not what this one makes: no more are taken over"
                );
            }
        }
        made.map_err(anyhow::Error::msg)
    }
}

/// The key's bytes before the container: the build, the host wave mode, the
/// diagnostics mark and the rules.
const KEYED: usize = 32 + 1 + 1 + 32;

/// `diagnostics`: whether this build's translation of the container is one a
/// build without the diagnostics feature does not make
/// (`larp_shader::emit::differs_by_diagnostics`). Only those entries are
/// kept apart: every other translation is the same in both builds, which
/// share them. `rules`: the digest of the rules by hash that apply to the
/// container's program (`larp_shader::emit::rules_for`). `asked`: what else
/// the variant was asked for with, behind the container. `earlier`: the build whose entry
/// may be taken over ([`earlier`]).
fn cached(
    cache: &Cache,
    id: &'static str,
    build: &[u8; 32],
    wave32: bool,
    diagnostics: bool,
    rules: &[u8; 32],
    container: &[u8],
    asked: &[u8],
    earlier: Option<&[u8; 32]>,
    translate: impl Fn(&[u8]) -> Result<HostShader, String> + Send + Sync,
) -> Result<HostShader, String> {
    let input = [&build[..], &[u8::from(wave32)], &[u8::from(diagnostics)], &rules[..], container, asked].concat();
    debug_assert_eq!(input.len(), KEYED + container.len() + asked.len());
    let converter = Translate {
        id,
        translate,
        ran: AtomicBool::new(false),
        asked: asked.len(),
        earlier: earlier.map(|build| (cache, build)),
    };
    for _ in 0..2 {
        let path = cache
            .get_or_convert(&converter, &input)
            .map_err(|e| format!("{e:#}"))?;
        let read = {
            let _zone = larp_tracy::zone!("shader cache: read");
            std::fs::read(&path).ok().and_then(|b| decode(&b))
        };
        if let Some(shader) = read {
            let (counter, what) = if converter.ran.load(Ordering::Relaxed) {
                (&MISSES, "translated and cached")
            } else {
                (&HITS, "from the cache")
            };
            counter.fetch_add(1, Ordering::Relaxed);
            tracing::trace!(path = %path.display(), "shader cache: {what}");
            return Ok(shader);
        }
        tracing::debug!(path = %path.display(), "shader cache: entry unreadable, translated again");
        let _ = std::fs::remove_file(&path);
    }
    MISSES.fetch_add(1, Ordering::Relaxed);
    (converter.translate)(container)
}

const MAGIC: &[u8; 4] = b"VSH1";
const STAGES: [HwStage; 8] = [
    HwStage::Ls,
    HwStage::Hs,
    HwStage::Es,
    HwStage::Gs,
    HwStage::Vs,
    HwStage::Ps,
    HwStage::Ms,
    HwStage::Cs,
];

fn root_code(r: RootType) -> u32 {
    match r {
        RootType::Constants => 0,
        RootType::Descriptor => 1,
        RootType::Table => 2,
        RootType::ImmediateSampler => 3,
        RootType::ResourceHeap => 4,
        RootType::SamplerHeap => 5,
        RootType::Other(x) => 6 + x,
    }
}

fn root_type(code: u32) -> RootType {
    match code {
        0 => RootType::Constants,
        1 => RootType::Descriptor,
        2 => RootType::Table,
        3 => RootType::ImmediateSampler,
        4 => RootType::ResourceHeap,
        5 => RootType::SamplerHeap,
        x => RootType::Other(x - 6),
    }
}

/// Little-endian words and length-prefixed lists.
fn encode(s: &HostShader) -> Vec<u8> {
    let mut out = MAGIC.to_vec();
    let word = |out: &mut Vec<u8>, v: u32| out.extend(v.to_le_bytes());
    let stage = STAGES.iter().position(|&x| x == s.stage).unwrap_or(0) as u32;
    word(&mut out, stage);
    word(&mut out, s.dxil.len() as u32);
    out.extend(&s.dxil);
    word(&mut out, s.user_data.len() as u32);
    for u in &s.user_data {
        for v in [u.index, u32::from(u.slot), root_code(u.root), u.dword] {
            word(&mut out, v);
        }
    }
    word(&mut out, s.samplers.len() as u32);
    for sampler in &s.samplers {
        for &v in sampler {
            word(&mut out, v);
        }
    }
    word(&mut out, s.static_samplers.len() as u32);
    for t in &s.static_samplers {
        let [u, v, w] = t.address;
        let words = [
            t.filter,
            u,
            v,
            w,
            t.mip_lod_bias.to_bits(),
            t.max_anisotropy,
            t.comparison,
            t.border,
            t.min_lod.to_bits(),
            t.max_lod.to_bits(),
        ];
        for v in words {
            word(&mut out, v);
        }
    }
    for slots in [&s.root_cbvs, &s.root_srvs, &s.root_uavs] {
        word(&mut out, slots.len() as u32);
        out.extend(slots);
    }
    word(&mut out, s.root_indexed_views.len() as u32);
    for view in &s.root_indexed_views {
        for value in [
            u32::from(view.table_slot),
            u32::from(view.constant_slot),
            view.constant_dword,
            view.byte_offset,
            u32::from(view.shift),
        ] {
            word(&mut out, value);
        }
    }
    word(&mut out, s.half_views.len() as u32);
    for &(slot, dword) in &s.half_views {
        word(&mut out, u32::from(slot));
        word(&mut out, dword);
    }
    word(&mut out, s.half_accesses);
    for n in s.lds_meetings {
        word(&mut out, n);
    }
    word(&mut out, s.constant_reads.len() as u32);
    for &(slot, dword, end, computed) in &s.constant_reads {
        for value in [u32::from(slot), dword, end, computed] {
            word(&mut out, value);
        }
    }
    word(&mut out, s.slot_views.len() as u32);
    for &(slot, entry) in &s.slot_views {
        word(&mut out, u32::from(slot));
        word(&mut out, entry);
    }
    out
}

fn decode(bytes: &[u8]) -> Option<HostShader> {
    struct Reader<'a>(&'a [u8]);
    impl<'a> Reader<'a> {
        fn take(&mut self, n: usize) -> Option<&'a [u8]> {
            let (head, rest) = self.0.split_at_checked(n)?;
            self.0 = rest;
            Some(head)
        }
        fn word(&mut self) -> Option<u32> {
            Some(u32::from_le_bytes(self.take(4)?.try_into().ok()?))
        }
        fn list(&mut self) -> Option<Vec<u8>> {
            let n = self.word()? as usize;
            Some(self.take(n)?.to_vec())
        }
    }
    let mut r = Reader(bytes);
    if r.take(4)? != MAGIC {
        return None;
    }
    let stage = *STAGES.get(r.word()? as usize)?;
    let dxil = r.list()?;
    let n = r.word()? as usize;
    let mut user_data = Vec::with_capacity(n.min(256));
    for _ in 0..n {
        user_data.push(UserData {
            index: r.word()?,
            slot: u8::try_from(r.word()?).ok()?,
            root: root_type(r.word()?),
            dword: r.word()?,
        });
    }
    let n = r.word()? as usize;
    let mut samplers = Vec::with_capacity(n.min(256));
    for _ in 0..n {
        samplers.push([r.word()?, r.word()?, r.word()?, r.word()?]);
    }
    let n = r.word()? as usize;
    let mut static_samplers = Vec::with_capacity(n.min(256));
    for _ in 0..n {
        static_samplers.push(StaticSampler {
            filter: r.word()?,
            address: [r.word()?, r.word()?, r.word()?],
            mip_lod_bias: f32::from_bits(r.word()?),
            max_anisotropy: r.word()?,
            comparison: r.word()?,
            border: r.word()?,
            min_lod: f32::from_bits(r.word()?),
            max_lod: f32::from_bits(r.word()?),
        });
    }
    let root_cbvs = r.list()?;
    let root_srvs = r.list()?;
    let root_uavs = r.list()?;
    let n = r.word()? as usize;
    let mut root_indexed_views = Vec::with_capacity(n.min(256));
    for _ in 0..n {
        root_indexed_views.push(RootIndexedView {
            table_slot: u8::try_from(r.word()?).ok()?,
            constant_slot: u8::try_from(r.word()?).ok()?,
            constant_dword: r.word()?,
            byte_offset: r.word()?,
            shift: u8::try_from(r.word()?).ok().filter(|&s| s < 32)?,
        });
    }
    let n = r.word()? as usize;
    let mut half_views = Vec::with_capacity(n.min(256));
    for _ in 0..n {
        half_views.push((u8::try_from(r.word()?).ok()?, r.word()?));
    }
    let half_accesses = r.word()?;
    let lds_meetings = [r.word()?, r.word()?];
    let n = r.word()? as usize;
    let mut constant_reads = Vec::with_capacity(n.min(256));
    for _ in 0..n {
        constant_reads.push((u8::try_from(r.word()?).ok()?, r.word()?, r.word()?, r.word()?));
    }
    let n = r.word()? as usize;
    let mut slot_views = Vec::with_capacity(n.min(256));
    for _ in 0..n {
        slot_views.push((u8::try_from(r.word()?).ok()?, r.word()?));
    }
    r.0.is_empty().then_some(HostShader {
        stage,
        dxil,
        user_data,
        samplers,
        static_samplers,
        root_cbvs,
        root_srvs,
        root_uavs,
        root_indexed_views,
        half_views,
        half_accesses,
        lds_meetings,
        constant_reads,
        slot_views,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_stripped_program_gets_a_key_of_its_own() {
        let none = Strips::default();
        // Nothing left out: the key part is the rules' own, as before the strips existed.
        assert_eq!(postfx_key([7; 32], none), [7; 32]);
        assert_eq!(postfx_key([0; 32], none), [0; 32]);
        let keys = [
            postfx_key([7; 32], Strips { vignette: true, ..none }),
            postfx_key([7; 32], Strips { gradient: true, ..none }),
            postfx_key([7; 32], Strips { dof: true, ..none }),
            postfx_key([7; 32], Strips { heat_haze: true, ..none }),
            postfx_key([7; 32], Strips { vignette: true, gradient: true, ..none }),
            postfx_key([7; 32], Strips { vignette: true, gradient: true, dof: true, heat_haze: true }),
        ];
        for (n, key) in keys.iter().enumerate() {
            assert_ne!(*key, [7; 32]);
            assert!(keys[n + 1..].iter().all(|other| other != key));
        }
        // And of the rules too.
        assert_ne!(postfx_key([8; 32], Strips { vignette: true, ..none }), keys[0]);
    }

    /// An entry the earlier translator made is taken over as it is, but for the sixteenth of the programs that is
    /// translated and compared; one that differs ends it, and what nobody made before is translated.
    #[test]
    fn entries_of_an_earlier_translator_are_taken_over_and_every_sixteenth_is_compared() {
        let dir = std::env::temp_dir().join(format!("larp-taken-over-{}", std::process::id()));
        let cache = Cache::open(&dir).unwrap();
        let shader = |dxil: &[u8]| {
            // An empty program's entry with this code.
            let entry = [&MAGIC[..], &5u32.to_le_bytes(), &(dxil.len() as u32).to_le_bytes(), dxil, &[0; 256]].concat();
            (0..entry.len()).find_map(|end| decode(&entry[..entry.len() - end])).expect("an entry that reads back")
        };
        let translated = AtomicU64::new(0);
        let ask = |build: u8, n: u32, earlier: Option<&[u8; 32]>, code: &[u8]| {
            let translate = |_: &[u8]| {
                translated.fetch_add(1, Ordering::Relaxed);
                Ok(shader(code))
            };
            let done = cached(&cache, "test.dxil", &[build; 32], true, false, &[0; 32], &n.to_le_bytes(), &[], earlier, translate);
            (done.unwrap().dxil, translated.swap(0, Ordering::Relaxed))
        };
        let compared = |n: &u32| blake3::hash(&n.to_le_bytes()).as_bytes()[0].is_multiple_of(16);
        for n in 0..200 {
            assert_eq!(ask(1, n, None, b"same"), (b"same".to_vec(), 1));
        }
        for n in 0..200 {
            // The code this translator would make is told apart from the one taken over, where nothing compares them.
            let own: &[u8] = if compared(&n) { b"same" } else { b"never asked for" };
            assert_eq!(ask(2, n, Some(&[1; 32]), own), (b"same".to_vec(), u64::from(compared(&n))));
            // It is this build's own entry from then on.
            assert_eq!(ask(2, n, None, b"never asked for"), (b"same".to_vec(), 0));
        }
        let several = (0..200).filter(compared).count() as u64;
        assert_eq!(taken_over(), [200 - several, several, 0]);
        // A program the earlier translator never had.
        assert_eq!(ask(2, 1000, Some(&[1; 32]), b"new"), (b"new".to_vec(), 1));
        // One that differs: this translator's own is kept, and the next is not taken over.
        let odd = (0..200).find(compared).unwrap();
        assert_eq!(ask(3, odd, Some(&[1; 32]), b"other"), (b"other".to_vec(), 1));
        assert_eq!(taken_over()[2], 1);
        let next = (0..200).find(|n| !compared(n)).unwrap();
        assert_eq!(ask(3, next, Some(&[1; 32]), b"own"), (b"own".to_vec(), 1));
        TAKEN.iter().for_each(|n| n.store(0, Ordering::Relaxed));
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// The build is one digest of the sources, comments aside, and of the switches, each in its order.
    #[test]
    fn a_build_is_known_by_its_sources_and_switches() {
        let of = |sources: &[&str], switches: &[&str]| build_of(sources.iter().copied(), switches.iter().copied());
        let one = of(&["fn a() {}", "fn b() {}"], &["LARP_X"]);
        assert_eq!(one, of(&["fn a() {} // a note", "fn b() {}"], &["LARP_X"]));
        assert_ne!(one, of(&["fn b() {}", "fn a() {}"], &["LARP_X"]));
        assert_ne!(one, of(&["fn a() {}", "fn b() {}"], &["LARP_Y"]));
        let own = build_of(present_sources(), larp_shader::SWITCHES.iter().copied());
        assert_eq!(*build(), kept::build(present_sources()).unwrap_or(own));
        // And a list that names files says the same as the files' text.
        let dir = std::env::temp_dir().join(format!("larp-earlier-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let (a, b, list) = (dir.join("a.rs"), dir.join("b.rs"), dir.join("list.txt"));
        std::fs::write(&a, "fn a() {}").unwrap();
        std::fs::write(&b, "fn b() {}").unwrap();
        std::fs::write(&list, format!("source {}\nsource {}\nswitch LARP_X\n", a.display(), b.display())).unwrap();
        assert_eq!(earlier_of(&list), Ok(one));
        std::fs::write(&list, "nonsense\n").unwrap();
        assert!(earlier_of(&list).is_err());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn each_effect_left_out_is_its_own_strip() {
        let none = Strips::default();
        // Every effect kept, as by default: nothing is left out.
        assert_eq!(strips_of(true, true, true, true), none);
        assert!(!strips_of(true, true, true, true).any());
        assert_eq!(strips_of(false, true, true, true), Strips { dof: true, ..none });
        assert_eq!(strips_of(true, false, true, true), Strips { vignette: true, ..none });
        assert_eq!(strips_of(true, true, false, true), Strips { gradient: true, ..none });
        assert_eq!(strips_of(true, true, true, false), Strips { heat_haze: true, ..none });
        assert_eq!(
            strips_of(false, false, false, false),
            Strips { vignette: true, gradient: true, dof: true, heat_haze: true }
        );
    }
}
