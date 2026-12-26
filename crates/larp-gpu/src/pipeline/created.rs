//! Every pipeline the title creates, kept on disk as the title described
//! it with the containers of its shaders, so that the next start can make
//! the host pipeline of each before the title creates it (`make::listed`).
//!
//! The title creates its whole set while it loads, the same in every run:
//! some 60,000 in its first seconds, before its menu (54,474 vertex and
//! pixel pipelines, its 2,682 compute, 2,829 with a mesh stage), and some
//! 23,500 after the start is pressed, about 23 s before its world's first
//! frame (21,984 of them with a mesh stage: the world's materials); tens
//! more in minutes of play. It never says which of
//! them a place in the world draws with: its own are precompiled, so it
//! creates every permutation and binds what it needs. Compiled anew the
//! second batch takes minutes (3.5 of them on 32 threads) and
//! the title gives it 23 seconds; with this list they are compiled while
//! the menu shows.
//!
//! A record is one creation: its shaders by stage and container hash, then
//! the subobjects of its stream that the graphics state reads
//! (`GraphicsState::read`), as the title passed them, with an input
//! layout's elements and names written out in place of its pointers. A
//! record replayed goes through the same reading as the title's call, so
//! the list outlives a change to how those subobjects are read, and a
//! change to the translator. A subobject type the reading newly takes is
//! not in the records written before: the runs after such a change list
//! those creations again, and the files are then to be deleted for a run
//! to write anew.
//!
//! Three files beside the pipelines' blobs. [`FILE`]: [`TAG`], then each record
//! behind its length. [`SHADERS_FILE`]: the containers the records name.
//! [`QUADS_FILE`]: the keys of the pipelines a draw asked a quad mask
//! variant of, which the title says only at the draw ([`note_quad`]). A
//! run appends what the files lack; creations are told apart by the key a
//! title pipeline has across runs (`make::key_of`: the title's bytes can
//! differ in their padding). The creating thread only puts its record
//! aside ([`note`]); the files are read and written by whoever saves
//! ([`save`]: the blobs' writer, and the end). The first save indexes the
//! files a record at a time, keeping only their keys. A file's
//! reading ends at the first record that does not read (one a kill cut
//! short), and the next append writes over it.

use std::collections::{HashMap, HashSet};
use std::ffi::{CStr, CString};
use std::io::{self, BufRead, BufReader, BufWriter, Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::DXGI_FORMAT;
use windows::core::PCSTR;

use super::Shader;
use super::host::GraphicsState;

const FILE: &str = "created-pipelines.bin";
const TAG: &[u8; 8] = b"VICPSOS1";
/// The containers of the listed creations' shaders, each behind its length.
const SHADERS_FILE: &str = "created-shaders.bin";
const SHADERS_TAG: &[u8; 8] = b"VICPSHD1";
/// The keys of the pipelines a draw asked a quad mask variant of, a line each.
const QUADS_FILE: &str = "quad-pipelines.txt";
/// The keys of the pipelines actually drawn in earlier runs, a line each, so
/// the next launch preloads them into RAM during startup (`make::listed`).
const DRAWN_FILE: &str = "drawn-pipelines.txt";

/// The stages a record names, by their number in it.
const STAGES: [&str; 8] = ["vertex", "pixel", "domain", "hull", "geometry", "compute", "amplification", "mesh"];

/// The input layout's subobject type: the one whose data is pointers.
const INPUT_LAYOUT: u32 = 12;

/// One creation, taken down while the title's description is read.
pub(crate) struct Record {
    /// Per shader: its stage's number, then its container hash.
    shaders: Vec<u8>,
    count: u8,
    /// The subobjects of a stream, each as its type, its length and its
    /// data; `None` for a description that is no stream.
    state: Option<Vec<u8>>,
}

impl Record {
    pub(crate) fn new(stream: bool) -> Record {
        Record { shaders: Vec::new(), count: 0, state: stream.then(Vec::new) }
    }

    pub(crate) fn shader(&mut self, s: &Shader) {
        let (Some(stage), Ok(hash)) = (STAGES.iter().position(|&n| n == s.stage), u64::from_str_radix(&s.hash, 16))
        else {
            return;
        };
        self.shaders.push(stage as u8);
        self.shaders.extend_from_slice(&hash.to_le_bytes());
        self.count += 1;
    }

    /// Takes down a subobject the graphics state read.
    ///
    /// # Safety
    /// `at` points at a whole subobject of type `kind`, `size` bytes long.
    pub(crate) unsafe fn subobject(&mut self, kind: u32, at: *const u8, size: usize) {
        let Some(state) = &mut self.state else { return };
        let mut data = Vec::new();
        if kind == INPUT_LAYOUT {
            // SAFETY: an input layout's description lies at +8; its
            // elements and their names are the title's, alive for the call.
            unsafe {
                let layout = at.add(8).cast::<D3D12_INPUT_LAYOUT_DESC>().read_unaligned();
                if layout.pInputElementDescs.is_null() {
                    return;
                }
                let elements = std::slice::from_raw_parts(layout.pInputElementDescs, layout.NumElements as usize);
                data.extend_from_slice(&layout.NumElements.to_le_bytes());
                for e in elements {
                    let name = CStr::from_ptr(e.SemanticName.0.cast()).to_bytes();
                    data.extend_from_slice(&(name.len() as u32).to_le_bytes());
                    data.extend_from_slice(name);
                    for field in [
                        e.SemanticIndex,
                        e.Format.0 as u32,
                        e.InputSlot,
                        e.AlignedByteOffset,
                        e.InputSlotClass.0 as u32,
                        e.InstanceDataStepRate,
                    ] {
                        data.extend_from_slice(&field.to_le_bytes());
                    }
                }
            }
        } else {
            // SAFETY: the caller's subobject; its data begins at +4.
            data.extend_from_slice(unsafe { std::slice::from_raw_parts(at.add(4), size.saturating_sub(4)) });
        }
        state.extend_from_slice(&kind.to_le_bytes());
        state.extend_from_slice(&(data.len() as u32).to_le_bytes());
        state.extend_from_slice(&data);
    }

    fn body(&self) -> Vec<u8> {
        let mut body = vec![self.count];
        body.extend_from_slice(&self.shaders);
        body.push(u8::from(self.state.is_some()));
        body.extend_from_slice(self.state.as_deref().unwrap_or_default());
        body
    }
}

/// This run's creations: their keys and their shaders' hashes, and what
/// of them is not looked up in the files yet (records by key, containers
/// by hash); and the pipelines a draw asked a quad mask variant of.
#[derive(Default)]
struct Noted {
    keys: HashSet<String>,
    fresh: Vec<(String, Vec<u8>)>,
    shaders: HashSet<String>,
    // The shared shader already owns its immutable container until the end of the run.
    fresh_shaders: Vec<Arc<Shader>>,
    quads: HashSet<String>,
    fresh_quads: Vec<String>,
    drawn: HashSet<String>,
    fresh_drawn: Vec<String>,
}

static NOTED: Mutex<Option<Noted>> = Mutex::new(None);

/// The title created the pipeline with `key`, described by `record`, of
/// `shaders`: put aside for the next save, with the containers of its
/// shaders, if this run has not seen the key. Nothing is kept without a
/// cache folder.
pub(crate) fn note(key: &str, record: &Record, shaders: &[Arc<Shader>]) {
    if super::blobs::dir().is_none() {
        return;
    }
    let mut noted = NOTED.lock().unwrap_or_else(|e| e.into_inner());
    let noted = noted.get_or_insert_with(Noted::default);
    if noted.keys.insert(key.to_owned()) {
        noted.fresh.push((key.to_owned(), record.body()));
        for s in shaders {
            if noted.shaders.insert(s.hash.clone()) {
                noted.fresh_shaders.push(Arc::clone(s));
            }
        }
    }
}

/// A draw asked for the quad mask variant of the pipeline with `key`.
pub(crate) fn note_quad(key: &str) {
    if super::blobs::dir().is_none() {
        return;
    }
    let mut noted = NOTED.lock().unwrap_or_else(|e| e.into_inner());
    let noted = noted.get_or_insert_with(Noted::default);
    if noted.quads.insert(key.to_owned()) {
        noted.fresh_quads.push(key.to_owned());
    }
}

/// A draw actually bound the graphics pipeline with `key`, so future runs
/// preload its host PSO into RAM during startup.
pub(crate) fn note_drawn(key: &str) {
    if super::blobs::dir().is_none() {
        return;
    }
    let mut noted = NOTED.lock().unwrap_or_else(|e| e.into_inner());
    let noted = noted.get_or_insert_with(Noted::default);
    if noted.drawn.insert(key.to_owned()) {
        noted.fresh_drawn.push(key.to_owned());
    }
}

/// Whether anything waits for a save.
pub(crate) fn waiting() -> bool {
    NOTED
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .as_ref()
        .is_some_and(|n| {
            !n.fresh.is_empty()
                || !n.fresh_shaders.is_empty()
                || !n.fresh_quads.is_empty()
                || !n.fresh_drawn.is_empty()
        })
}

/// The files as the saves of this run know them: the keys of the list's
/// records, the hashes of the stored containers, each file's length up to
/// its last whole record, and the pipelines with a quad mask variant.
struct Disk {
    keys: HashSet<String>,
    whole: u64,
    shaders: HashSet<String>,
    shaders_whole: u64,
    quads: HashSet<String>,
    drawn: HashSet<String>,
}

static DISK: Mutex<Option<Disk>> = Mutex::new(None);

const IO_BUFFER: usize = 1024 * 1024;

/// A missing file has no entries. Propagate other errors so a subsequent
/// save retries the scan before truncating either file.
fn index_file(path: &Path, tag: &[u8; 8], key: fn(&[u8]) -> Option<String>) -> io::Result<(HashSet<String>, u64)> {
    let file = match std::fs::File::open(path) {
        Ok(file) => file,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok((HashSet::new(), 0)),
        Err(e) => return Err(e),
    };
    index_records(BufReader::with_capacity(IO_BUFFER, file), tag, key)
}

/// Follow replay's stopping rules. Reuse storage for one record, growing
/// only with bytes actually read, even if the last length is torn.
fn index_records(
    mut input: impl Read,
    tag: &[u8; 8],
    key: fn(&[u8]) -> Option<String>,
) -> io::Result<(HashSet<String>, u64)> {
    let mut keys = HashSet::new();
    let mut body = Vec::new();
    input.by_ref().take(tag.len() as u64).read_to_end(&mut body)?;
    if body.as_slice() != tag {
        return Ok((keys, 0));
    }
    let mut whole = tag.len() as u64;
    loop {
        let mut len = [0; 4];
        match input.read_exact(&mut len) {
            Ok(()) => {}
            Err(e) if e.kind() == io::ErrorKind::UnexpectedEof => break,
            Err(e) => return Err(e),
        }
        let len = u64::from(u32::from_le_bytes(len));
        body.clear();
        if input.by_ref().take(len).read_to_end(&mut body)? as u64 != len {
            break;
        }
        let Some(key) = key(&body) else { break };
        keys.insert(key);
        whole += 4 + len;
    }
    Ok((keys, whole))
}

fn load_disk(dir: &Path) -> io::Result<Disk> {
    let (keys, whole) = index_file(&dir.join(FILE), TAG, |body| Some(listed(body)?.key()))?;
    let (shaders, shaders_whole) = index_file(&dir.join(SHADERS_FILE), SHADERS_TAG, |body| {
        Some(blake3::hash(body).to_hex()[..16].to_owned())
    })?;
    Ok(Disk {
        keys,
        whole,
        shaders,
        shaders_whole,
        quads: read_keys(&dir.join(QUADS_FILE)),
        drawn: read_keys(&dir.join(DRAWN_FILE)),
    })
}

/// Writes `bodies`, each behind its length, at `whole` of the file at
/// `path` (behind `tag` in a new file); the file's length then.
fn append<'a>(path: &Path, whole: u64, tag: &[u8; 8], bodies: impl Iterator<Item = &'a [u8]>) -> std::io::Result<u64> {
    let mut file = std::fs::OpenOptions::new().create(true).truncate(false).write(true).open(path)?;
    // (Windows cuts nothing off a file that is mapped, [`map`]: an end torn in this run is then written over. What is
    // mapped lies before `whole`, and the batch that broke off is part of the next one.)
    let len = file.metadata()?.len();
    if len != whole
        && let Err(e) = file.set_len(whole)
        && len < whole
    {
        return Err(e);
    }
    file.seek(SeekFrom::Start(whole))?;
    let mut out = BufWriter::with_capacity(IO_BUFFER, file);
    if whole == 0 {
        out.write_all(tag)?;
    }
    for body in bodies {
        let len = u32::try_from(body.len()).map_err(|_| std::io::ErrorKind::InvalidInput)?;
        out.write_all(&len.to_le_bytes())?;
        out.write_all(body)?;
    }
    out.flush()?;
    out.get_ref().sync_data()?;
    out.stream_position()
}

/// Keep the text lists streaming too. Repeated lines after a failed
/// append are harmless because the reader collects them into a set.
fn append_keys(path: &Path, keys: &[String]) -> io::Result<()> {
    let file = std::fs::OpenOptions::new().create(true).append(true).open(path)?;
    let mut out = BufWriter::new(file);
    for key in keys {
        writeln!(out, "{key}")?;
    }
    out.flush()
}

fn read_keys(path: &Path) -> HashSet<String> {
    let Ok(file) = std::fs::File::open(path) else { return HashSet::new() };
    BufReader::new(file).lines().map_while(Result::ok).filter(|line| !line.is_empty()).collect()
}

/// Appends what was put aside and the files lack: the containers first,
/// so that the list names no shader the store has not. How many creations
/// it wrote and how many the list holds then; `None` with no cache folder
/// or nothing put aside. What a failed write leaves unwritten is put aside
/// again.
pub(crate) fn save() -> Option<std::io::Result<(usize, usize)>> {
    let dir = super::blobs::dir()?;
    // Held over the writes: one save at a time.
    let mut disk = DISK.lock().unwrap_or_else(|e| e.into_inner());
    let disk = match disk.as_mut() {
        Some(disk) => disk,
        None if !waiting() => return None,
        None => match load_disk(dir) {
            Ok(index) => disk.insert(index),
            Err(e) => return Some(Err(e)),
        },
    };
    let (fresh, fresh_shaders, fresh_quads, fresh_drawn) = {
        let mut noted = NOTED.lock().unwrap_or_else(|e| e.into_inner());
        let noted = noted.as_mut()?;
        (
            std::mem::take(&mut noted.fresh),
            std::mem::take(&mut noted.fresh_shaders),
            std::mem::take(&mut noted.fresh_quads),
            std::mem::take(&mut noted.fresh_drawn),
        )
    };
    if fresh.is_empty() && fresh_shaders.is_empty() && fresh_quads.is_empty() && fresh_drawn.is_empty() {
        return None;
    }
    let new_shaders: Vec<_> = fresh_shaders.into_iter().filter(|s| !disk.shaders.contains(&s.hash)).collect();
    let new: Vec<_> = fresh.into_iter().filter(|(key, _)| !disk.keys.contains(key)).collect();
    let new_quads: Vec<_> = fresh_quads.into_iter().filter(|key| !disk.quads.contains(key)).collect();
    let new_drawn: Vec<_> = fresh_drawn.into_iter().filter(|key| !disk.drawn.contains(key)).collect();
    let put_back = |new_shaders, new, new_quads: Vec<String>, new_drawn: Vec<String>| {
        if let Some(noted) = NOTED.lock().unwrap_or_else(|e| e.into_inner()).as_mut() {
            noted.fresh_shaders.extend::<Vec<_>>(new_shaders);
            noted.fresh.extend::<Vec<_>>(new);
            noted.fresh_quads.extend(new_quads);
            noted.fresh_drawn.extend(new_drawn);
        }
    };
    if !new_shaders.is_empty() {
        let bodies = new_shaders.iter().map(|s| &s.container[..]);
        match append(&dir.join(SHADERS_FILE), disk.shaders_whole, SHADERS_TAG, bodies) {
            Ok(whole) => {
                disk.shaders_whole = whole;
                disk.shaders.extend(new_shaders.into_iter().map(|s| s.hash.clone()));
            }
            Err(e) => {
                put_back(new_shaders, new, new_quads, new_drawn);
                return Some(Err(e));
            }
        }
    }
    if !new.is_empty() {
        match append(&dir.join(FILE), disk.whole, TAG, new.iter().map(|(_, body)| body.as_slice())) {
            Ok(whole) => disk.whole = whole,
            Err(e) => {
                put_back(Vec::new(), new, new_quads, new_drawn);
                return Some(Err(e));
            }
        }
    }
    let count = new.len();
    disk.keys.extend(new.into_iter().map(|(key, _)| key));
    if !new_quads.is_empty() {
        match append_keys(&dir.join(QUADS_FILE), &new_quads) {
            Ok(()) => disk.quads.extend(new_quads),
            Err(e) => {
                put_back(Vec::new(), Vec::new(), new_quads, new_drawn);
                return Some(Err(e));
            }
        }
    }
    if !new_drawn.is_empty() {
        match append_keys(&dir.join(DRAWN_FILE), &new_drawn) {
            Ok(()) => disk.drawn.extend(new_drawn),
            Err(e) => {
                put_back(Vec::new(), Vec::new(), Vec::new(), new_drawn);
                return Some(Err(e));
            }
        }
    }
    Some(Ok((count, disk.keys.len())))
}

/// The stored containers of a file's bytes by their hash as logged, and
/// the length up to the last whole one. Parallelizes blake3 hashing across
/// up to 8 threads for large shader stores (`larpcity/larp#4038`).
fn parse_shaders(bytes: &[u8]) -> (HashMap<String, Vec<u8>>, u64) {
    let (stored, whole) = shaders_in(bytes);
    (stored.into_iter().map(|(hash, container)| (hash, container.to_vec())).collect(), whole)
}

/// [`parse_shaders`], each container where it lies in `bytes`.
fn shaders_in(bytes: &[u8]) -> (HashMap<String, &[u8]>, u64) {
    if !bytes.starts_with(SHADERS_TAG) {
        return (HashMap::new(), 0);
    }
    let mut at = Reader(&bytes[SHADERS_TAG.len()..]);
    let mut whole = SHADERS_TAG.len();
    let mut slices: Vec<&[u8]> = Vec::new();
    while let Some(container) = at.u32().and_then(|len| at.bytes(len as usize)) {
        whole += 4 + container.len();
        slices.push(container);
    }
    if slices.is_empty() {
        return (HashMap::new(), whole as u64);
    }
    let max_threads = std::thread::available_parallelism().map_or(1, |n| n.get()).min(8);
    let threads = max_threads.min(slices.len() / 64).max(1);
    let mut stored = HashMap::with_capacity(slices.len());
    if threads <= 1 || bytes.len() < 256 * 1024 {
        for container in slices {
            stored.insert(blake3::hash(container).to_hex()[..16].to_owned(), container);
        }
        return (stored, whole as u64);
    }
    let chunk_size = (slices.len() / (threads * 4)).clamp(16, 256);
    let chunks: Vec<&[&[u8]]> = slices.chunks(chunk_size).collect();
    let next_chunk = std::sync::atomic::AtomicUsize::new(0);
    let results: Vec<Mutex<Option<Vec<String>>>> = (0..chunks.len()).map(|_| Mutex::new(None)).collect();
    std::thread::scope(|s| {
        for _ in 0..threads {
            s.spawn(|| loop {
                let idx = next_chunk.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                let Some(&chunk) = chunks.get(idx) else { break };
                let mut hashes = Vec::with_capacity(chunk.len());
                for &container in chunk {
                    hashes.push(blake3::hash(container).to_hex()[..16].to_owned());
                }
                *results[idx].lock().unwrap_or_else(|e| e.into_inner()) = Some(hashes);
            });
        }
    });
    for (chunk, slot) in chunks.into_iter().zip(results) {
        let hashes = slot.into_inner().unwrap_or_else(|e| e.into_inner()).expect("all chunks hashed");
        for (&container, hash) in chunk.iter().zip(hashes) {
            stored.insert(hash, container);
        }
    }
    (stored, whole as u64)
}

/// The container of every shader a listed creation names, by its hash as
/// logged; empty with no cache folder or no file.
pub(crate) fn containers() -> HashMap<String, Stored> {
    let Some(dir) = super::blobs::dir() else { return HashMap::new() };
    let path = dir.join(SHADERS_FILE);
    if std::env::var("LARP_MAPPED_CONTAINERS").is_ok_and(|v| v.trim() == "0") {
        return parse_shaders(&std::fs::read(path).unwrap_or_default()).0.into_iter().map(|(h, c)| (h, Stored::Own(c))).collect();
    }
    mapped_containers(&path)
}

/// [`containers`] of the file at `path`, mapped if it is whole to its end and read if it is not: the next save cuts a
/// torn end off ([`append`]), which Windows refuses for as long as that part is mapped.
fn mapped_containers(path: &Path) -> HashMap<String, Stored> {
    if let Some(bytes) = map(path) {
        let (stored, whole) = shaders_in(bytes);
        if whole == bytes.len() as u64 {
            MAPPED.store(whole, std::sync::atomic::Ordering::Relaxed);
            return stored.into_iter().map(|(hash, container)| (hash, Stored::Mapped(container))).collect();
        }
        // SAFETY: nothing made from the view is left.
        unsafe { unmap(bytes.as_ptr()) };
    }
    parse_shaders(&std::fs::read(path).unwrap_or_default()).0.into_iter().map(|(h, c)| (h, Stored::Own(c))).collect()
}

/// The bytes of [`SHADERS_FILE`] this run has mapped, for the memory line.
pub(crate) static MAPPED: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);

/// The file at `path` as it is now, mapped for reading; `None` for an empty one, or if Windows does not. It stays
/// mapped until it is unmapped by hand. What is appended later ([`append`]) lies behind the mapped part.
fn map(path: &Path) -> Option<&'static [u8]> {
    use std::os::windows::io::AsRawHandle;
    use windows_sys::Win32::Foundation::CloseHandle;
    use windows_sys::Win32::System::Memory::{CreateFileMappingW, FILE_MAP_READ, MapViewOfFile, PAGE_READONLY};
    let file = std::fs::File::open(path).ok()?;
    let len = usize::try_from(file.metadata().ok()?.len()).ok().filter(|&len| len > 0)?;
    // SAFETY: a live file; the section's handle is closed once the view, which keeps it, is there. The file is only
    // ever appended to while the game runs (`append`), so the mapped bytes do not change.
    unsafe {
        let section =
            CreateFileMappingW(file.as_raw_handle(), std::ptr::null(), PAGE_READONLY, 0, 0, std::ptr::null());
        if section.is_null() {
            return None;
        }
        let view = MapViewOfFile(section, FILE_MAP_READ, 0, 0, len).Value;
        CloseHandle(section);
        (!view.is_null()).then(|| std::slice::from_raw_parts(view.cast::<u8>(), len))
    }
}

/// Ends the view [`map`] made that begins at `view`.
///
/// # Safety
/// Nothing reads the view's bytes any more.
unsafe fn unmap(view: *const u8) {
    use windows_sys::Win32::System::Memory::{MEMORY_MAPPED_VIEW_ADDRESS, UnmapViewOfFile};
    // SAFETY: the caller's promise.
    unsafe { UnmapViewOfFile(MEMORY_MAPPED_VIEW_ADDRESS { Value: view.cast_mut().cast() }) };
}

/// TENSOR: a shader container's bytes: a copy of ours, or where they lie in the mapped [`SHADERS_FILE`]. Every one of the
/// list's 20,000 and more is kept for the run, to be translated from if a pipeline is made late, and most are never
/// looked at again: 200 MB of the PC's memory that Windows can only put into the page file, where a mapped file's pages
/// are let go and read again (`LARP_MAPPED_CONTAINERS=0`: copies).
#[derive(Clone)]
pub(crate) enum Stored {
    Own(Vec<u8>),
    Mapped(&'static [u8]),
}

impl std::ops::Deref for Stored {
    type Target = [u8];

    fn deref(&self) -> &[u8] {
        match self {
            Stored::Own(bytes) => bytes,
            Stored::Mapped(bytes) => bytes,
        }
    }
}

impl AsRef<[u8]> for Stored {
    fn as_ref(&self) -> &[u8] {
        self
    }
}

impl From<Vec<u8>> for Stored {
    fn from(bytes: Vec<u8>) -> Stored {
        Stored::Own(bytes)
    }
}

/// TENSOR: [`FILE`], [`QUADS_FILE`] and [`DRAWN_FILE`] as many runs of the title left them, for a PC where it has not run
/// yet, or not to the end of its start; each behind its two lengths, packed (zlib) and whole. Hashes and pipeline states:
/// the shaders themselves are the title's, and are taken from the player's own files ([`keep`]).
static KNOWN: &[u8] = include_bytes!("known.bin");

/// The files in [`KNOWN`].
fn known() -> Option<[Vec<u8>; 3]> {
    let mut at = Reader(KNOWN);
    let mut file = || {
        let (packed, whole) = (at.u32()? as usize, at.u32()? as usize);
        let mut out = vec![0; whole];
        let (text, done) = zlib_rs::decompress_slice(&mut out, at.bytes(packed)?, zlib_rs::InflateConfig::default());
        (done == zlib_rs::ReturnCode::Ok && text.len() == whole).then_some(out)
    };
    Some([file()?, file()?, file()?])
}

/// TENSOR: the shaders [`KNOWN`] names and this PC's store has not, by their hash as logged.
pub(crate) fn lacking() -> HashSet<String> {
    let (Some(dir), Some([list, ..])) = (super::blobs::dir(), known()) else { return HashSet::new() };
    let Ok(disk) = load_disk(dir) else { return HashSet::new() };
    let named = parse(&list).0.into_iter().flat_map(|l| l.shaders).map(|(_, hash)| hash);
    named.filter(|hash| !disk.shaders.contains(hash)).collect()
}

/// TENSOR: puts `found`, containers taken from the player's files, into this PC's store, those it has not.
pub(crate) fn keep(found: &[Vec<u8>]) -> io::Result<()> {
    keep_in(super::blobs::dir().ok_or(io::ErrorKind::NotFound)?, found)
}

fn keep_in(dir: &Path, found: &[Vec<u8>]) -> io::Result<()> {
    if found.is_empty() {
        return Ok(());
    }
    std::fs::create_dir_all(dir)?;
    let mut disk = load_disk(dir)?;
    let new = found.iter().filter(|c| disk.shaders.insert(blake3::hash(c).to_hex()[..16].to_owned()));
    let new: Vec<&[u8]> = new.map(Vec::as_slice).collect();
    if !new.is_empty() {
        append(&dir.join(SHADERS_FILE), disk.shaders_whole, SHADERS_TAG, new.into_iter())?;
    }
    Ok(())
}

/// TENSOR: what the title draws its whole map with: this PC's list and behind it what [`KNOWN`] has more, and with them
/// the keys of [`quads`] and of [`drawn`]. The files stay as they are: a start makes all they list before the title goes
/// on, and much of this may have no blob yet.
pub(crate) fn whole_map() -> (Vec<Listed>, [HashSet<String>; 2]) {
    with_known(list(), [quads(), drawn()], known())
}

fn with_known(
    mut list: Vec<Listed>,
    mut keys: [HashSet<String>; 2],
    known: Option<[Vec<u8>; 3]>,
) -> (Vec<Listed>, [HashSet<String>; 2]) {
    if let Some([more, quads, drawn]) = known {
        let there: HashSet<String> = list.iter().map(Listed::key).collect();
        list.extend(parse(&more).0.into_iter().filter(|l| !there.contains(&l.key())));
        for (keys, more) in keys.iter_mut().zip([quads, drawn]) {
            keys.extend(String::from_utf8_lossy(&more).lines().map(str::to_owned));
        }
    }
    (list, keys)
}

/// TENSOR: whether a run of the title, or [`keep`], has left shaders to make its pipelines of.
pub(crate) fn there() -> bool {
    let size = |dir: &PathBuf| std::fs::metadata(dir.join(SHADERS_FILE)).map_or(0, |m| m.len());
    super::blobs::dir().is_some_and(|dir| size(dir) > SHADERS_TAG.len() as u64)
}

/// The keys of the pipelines a draw of some run asked a quad mask variant
/// of.
pub(crate) fn quads() -> HashSet<String> {
    let Some(dir) = super::blobs::dir() else { return HashSet::new() };
    read_keys(&dir.join(QUADS_FILE))
}

/// The keys of the graphics pipelines actually drawn in earlier runs.
pub(crate) fn drawn() -> HashSet<String> {
    let Some(dir) = super::blobs::dir() else { return HashSet::new() };
    read_keys(&dir.join(DRAWN_FILE))
}

/// One creation read back from the file.
pub(crate) struct Listed {
    /// Stage and container hash, as `Shader` has them.
    pub(crate) shaders: Vec<(&'static str, String)>,
    /// A stream's subobjects, type and data; `None` if it was no stream.
    state: Option<Vec<(u32, Vec<u8>)>>,
}

impl Listed {
    /// The graphics state the title's call made of these subobjects.
    pub(crate) fn graphics(&self) -> Option<Box<GraphicsState>> {
        let mut graphics = Box::new(GraphicsState::default());
        for (kind, data) in self.state.as_ref()? {
            if *kind == INPUT_LAYOUT {
                let Some((names, elements)) = input_layout(data) else { continue };
                let layout =
                    D3D12_INPUT_LAYOUT_DESC { pInputElementDescs: elements.as_ptr(), NumElements: elements.len() as u32 };
                let mut subobject = [0u64; 3];
                subobject[0] = u64::from(*kind);
                // SAFETY: the layout fits at +8 of the 24 bytes; the state
                // copies the elements and their names (`names` and
                // `elements` live until after the call).
                unsafe {
                    subobject.as_mut_ptr().cast::<u8>().add(8).cast::<D3D12_INPUT_LAYOUT_DESC>().write_unaligned(layout);
                    graphics.read(*kind, subobject.as_ptr().cast());
                }
                drop(names);
            } else {
                // The type, then the data as the title had it at +4; the
                // room of the largest subobject, so a short record reads
                // zeros.
                let mut subobject = [0u8; 4 + 336];
                subobject[..4].copy_from_slice(&kind.to_le_bytes());
                let len = data.len().min(336);
                subobject[4..4 + len].copy_from_slice(&data[..len]);
                // SAFETY: a whole subobject of any type the state reads.
                unsafe { graphics.read(*kind, subobject.as_ptr()) };
            }
        }
        Some(graphics)
    }

    /// The key the title pipeline has across runs (`make::key_of`).
    pub(crate) fn key(&self) -> String {
        super::make::key_of(self.shaders.iter().map(|(stage, hash)| (*stage, hash.as_str())), self.graphics().as_deref())
    }
}

/// An input layout's names and elements from a record's data.
fn input_layout(data: &[u8]) -> Option<(Vec<CString>, Vec<D3D12_INPUT_ELEMENT_DESC>)> {
    let mut at = Reader(data);
    let count = at.u32()?;
    let mut names = Vec::new();
    let mut fields = Vec::new();
    for _ in 0..count {
        let len = at.u32()? as usize;
        names.push(CString::new(at.bytes(len)?).ok()?);
        fields.push([at.u32()?, at.u32()?, at.u32()?, at.u32()?, at.u32()?, at.u32()?]);
    }
    let elements = names
        .iter()
        .zip(fields)
        .map(|(name, f)| D3D12_INPUT_ELEMENT_DESC {
            SemanticName: PCSTR(name.as_ptr().cast()),
            SemanticIndex: f[0],
            Format: DXGI_FORMAT(f[1] as i32),
            InputSlot: f[2],
            AlignedByteOffset: f[3],
            InputSlotClass: D3D12_INPUT_CLASSIFICATION(f[4] as i32),
            InstanceDataStepRate: f[5],
        })
        .collect();
    Some((names, elements))
}

struct Reader<'a>(&'a [u8]);

impl<'a> Reader<'a> {
    fn bytes(&mut self, len: usize) -> Option<&'a [u8]> {
        let (taken, rest) = self.0.split_at_checked(len)?;
        self.0 = rest;
        Some(taken)
    }

    fn u8(&mut self) -> Option<u8> {
        self.bytes(1).map(|b| b[0])
    }

    fn u32(&mut self) -> Option<u32> {
        self.bytes(4).and_then(|b| b.try_into().ok()).map(u32::from_le_bytes)
    }

    fn u64(&mut self) -> Option<u64> {
        self.bytes(8).and_then(|b| b.try_into().ok()).map(u64::from_le_bytes)
    }
}

/// One record's body.
fn listed(body: &[u8]) -> Option<Listed> {
    let mut at = Reader(body);
    let mut shaders = Vec::new();
    for _ in 0..at.u8()? {
        let stage = *STAGES.get(usize::from(at.u8()?))?;
        shaders.push((stage, format!("{:016x}", at.u64()?)));
    }
    let state = match at.u8()? {
        0 => None,
        _ => {
            let mut state = Vec::new();
            while !at.0.is_empty() {
                let kind = at.u32()?;
                let len = at.u32()? as usize;
                state.push((kind, at.bytes(len)?.to_vec()));
            }
            Some(state)
        }
    };
    Some(Listed { shaders, state })
}

/// The records of a file's bytes, and the length up to the last whole one
/// (0 for a file of another tag, or none).
fn parse(bytes: &[u8]) -> (Vec<Listed>, u64) {
    let mut records = Vec::new();
    if !bytes.starts_with(TAG) {
        return (records, 0);
    }
    let mut at = Reader(&bytes[TAG.len()..]);
    let mut whole = TAG.len();
    while let Some(record) = at.u32().and_then(|len| Some((len, at.bytes(len as usize)?))).and_then(|(len, body)| {
        listed(body).map(|l| (len, l))
    }) {
        whole += 4 + record.0 as usize;
        records.push(record.1);
    }
    (records, whole as u64)
}

/// Every creation the file holds; empty with no cache
/// folder or no file.
pub(crate) fn list() -> Vec<Listed> {
    let Some(dir) = super::blobs::dir() else { return Vec::new() };
    parse(&std::fs::read(dir.join(FILE)).unwrap_or_default()).0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn saving_indexes_the_same_complete_shaders_as_replay() {
        for (count, len) in [(2, 8), (256, 2048)] {
            let mut bytes = SHADERS_TAG.to_vec();
            for i in 0..count {
                bytes.extend_from_slice(&(len as u32).to_le_bytes());
                bytes.extend_from_slice(&vec![i as u8; len]);
            }
            let whole = bytes.len() as u64;
            bytes.extend_from_slice(&[255, 255, 255, 255, 1, 2]);
            let (keys, saved) = index_records(bytes.as_slice(), SHADERS_TAG, |body| {
                Some(blake3::hash(body).to_hex()[..16].to_owned())
            }).unwrap();
            let (replay, read) = parse_shaders(&bytes);
            assert_eq!((saved, read), (whole, whole));
            assert_eq!((keys.len(), replay.len()), (count, count));
            for i in 0..count {
                let body = vec![i as u8; len];
                let hash = blake3::hash(&body).to_hex();
                assert!(keys.contains(&hash[..16]));
                assert_eq!(replay[&hash[..16]], body);
            }
        }
    }

    /// The list that comes with the engine is whole, and has no record twice.
    #[test]
    fn the_list_that_comes_with_the_engine_reads_like_one_of_a_run() {
        let [list, quads, drawn] = known().unwrap();
        let (records, whole) = parse(&list);
        assert_eq!(whole, list.len() as u64);
        assert!(records.len() > 90_000, "{}", records.len());
        let keys: HashSet<String> = records.iter().map(Listed::key).collect();
        assert_eq!(keys.len(), records.len());
        let lines = |bytes: Vec<u8>| String::from_utf8(bytes).unwrap().lines().map(str::to_owned).collect::<Vec<_>>();
        // A quad mask variant has a key of its own: what is said to be drawn is in the list, or a variant of what is.
        let variants: HashSet<String> = keys.iter().map(|key| super::super::make::quad_key(key)).collect();
        assert!(lines(quads).iter().all(|key| keys.contains(key)));
        assert!(lines(drawn).iter().all(|key| keys.contains(key) || variants.contains(key)));
    }

    /// The whole map is a run's list and what it lacks, each once, and a start's own files are left as the run left them.
    #[test]
    fn the_whole_map_is_the_list_of_a_run_and_what_it_lacks() {
        let dir = std::env::temp_dir().join(format!("larp-whole-map-{}", std::process::id()));
        let [a, b, c] = ["a shader", "another one", "one the files have not"].map(|s| s.as_bytes().to_vec());
        // A record without a state: its shaders by stage and hash.
        let record = |shaders: &[(u8, &[u8])]| {
            let mut body = vec![shaders.len() as u8];
            for (stage, container) in shaders {
                body.push(*stage);
                let hash = u64::from_str_radix(&blake3::hash(container).to_hex()[..16], 16).unwrap();
                body.extend_from_slice(&hash.to_le_bytes());
            }
            body.push(0);
            body
        };
        let (theirs, both, other) = (record(&[(5, &a)]), record(&[(0, &a), (1, &b)]), record(&[(0, &a), (1, &c)]));
        let key = |body: &[u8]| listed(body).unwrap().key();
        let known = || {
            let mut list = TAG.to_vec();
            for body in [&theirs, &both, &other] {
                list.extend_from_slice(&(body.len() as u32).to_le_bytes());
                list.extend_from_slice(body);
            }
            [list, format!("{}\n", key(&both)).into_bytes(), format!("{}\n{}\n", key(&theirs), key(&both)).into_bytes()]
        };
        std::fs::create_dir_all(&dir).unwrap();
        append(&dir.join(SHADERS_FILE), 0, SHADERS_TAG, [a.as_slice()].into_iter()).unwrap();
        append(&dir.join(FILE), 0, TAG, [theirs.as_slice()].into_iter()).unwrap();
        append_keys(&dir.join(DRAWN_FILE), &[key(&theirs)]).unwrap();

        let size = |file: &str| std::fs::metadata(dir.join(file)).map_or(0, |m| m.len());
        let before = [FILE, QUADS_FILE, DRAWN_FILE].map(size);
        for _ in 0..2 {
            keep_in(&dir, &[a.clone(), b.clone()]).unwrap();
            assert_eq!(parse_shaders(&std::fs::read(dir.join(SHADERS_FILE)).unwrap()).0.len(), 2);
            let disk = load_disk(&dir).unwrap();
            let read = || parse(&std::fs::read(dir.join(FILE)).unwrap()).0;
            let (list, keys) = with_known(read(), [disk.quads, disk.drawn], Some(known()));
            assert_eq!(list.iter().map(Listed::key).collect::<Vec<_>>(), [&theirs, &both, &other].map(|r| key(r)));
            assert_eq!(keys, [HashSet::from([key(&both)]), HashSet::from([key(&theirs), key(&both)])]);
            assert_eq!(with_known(read(), Default::default(), None).0.len(), 1);
        }
        assert_eq!([FILE, QUADS_FILE, DRAWN_FILE].map(size), before);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn saving_stops_at_the_same_invalid_pipeline_as_replay() {
        let mut bytes = TAG.to_vec();
        for body in [Record::new(false).body(), vec![1, 255], Record::new(true).body()] {
            bytes.extend_from_slice(&(body.len() as u32).to_le_bytes());
            bytes.extend_from_slice(&body);
        }
        let (records, whole) = parse(&bytes);
        let (keys, saved) = index_records(bytes.as_slice(), TAG, |body| Some(listed(body)?.key())).unwrap();
        assert_eq!(records.len(), 1);
        assert_eq!(keys, HashSet::from([records[0].key()]));
        assert_eq!(saved, whole);
    }

    #[test]
    fn text_keys_append_once_per_line_and_read_as_a_set() -> io::Result<()> {
        let nonce = std::time::UNIX_EPOCH.elapsed().unwrap().as_nanos();
        let path = std::env::temp_dir().join(format!("larp-keys-{}-{nonce}", std::process::id()));
        append_keys(&path, &["one".to_owned(), "two".to_owned()])?;
        append_keys(&path, &["one".to_owned()])?;
        assert_eq!(std::fs::read(&path)?, b"one\ntwo\none\n");
        assert_eq!(read_keys(&path), HashSet::from(["one".to_owned(), "two".to_owned()]));
        std::fs::remove_file(path)
    }

    #[cfg(windows)]
    #[test]
    fn an_unreadable_cache_is_not_treated_as_empty() -> std::io::Result<()> {
        use std::os::windows::fs::OpenOptionsExt;

        let nonce = std::time::UNIX_EPOCH.elapsed().unwrap().as_nanos();
        let dir = std::env::temp_dir().join(format!("larp-locked-{}-{nonce}", std::process::id()));
        std::fs::create_dir(&dir)?;
        assert_eq!(load_disk(&dir)?.shaders_whole, 0);
        let shader = dir.join(SHADERS_FILE);
        let pipeline = dir.join(FILE);
        let shaders_whole = append(&shader, 0, SHADERS_TAG, [b"first".as_slice()].into_iter())?;
        let body = Record::new(false).body();
        let whole = append(&pipeline, 0, TAG, [body.as_slice()].into_iter())?;
        for path in [&pipeline, &shader] {
            let lock = std::fs::OpenOptions::new().read(true).share_mode(0).open(path)?;
            assert!(load_disk(&dir).is_err());
            drop(lock);
            let disk = load_disk(&dir)?;
            assert_eq!((disk.whole, disk.shaders_whole), (whole, shaders_whole));
            assert_eq!((disk.keys.len(), disk.shaders.len()), (1, 1));
        }
        std::fs::remove_file(shader)?;
        std::fs::remove_file(pipeline)?;
        std::fs::remove_dir(dir)
    }

    #[test]
    fn mapped_containers_do_not_stop_a_save() -> std::io::Result<()> {
        let nonce = std::time::UNIX_EPOCH.elapsed().unwrap().as_nanos();
        let dir = std::env::temp_dir().join(format!("larp-mapped-{}-{nonce}", std::process::id()));
        std::fs::create_dir(&dir)?;
        let path = dir.join(SHADERS_FILE);
        assert!(mapped_containers(&path).is_empty(), "no file");
        let hash = |bytes: &[u8]| blake3::hash(bytes).to_hex()[..16].to_owned();
        let large = vec![3; 300_000];
        let whole = append(&path, 0, SHADERS_TAG, [b"first".as_slice(), &large].into_iter())?;
        let held = mapped_containers(&path);
        let holds = |held: &HashMap<String, Stored>| {
            assert!(matches!(held[&hash(&large)], Stored::Mapped(_)));
            assert_eq!((&held[&hash(b"first")][..], &held[&hash(&large)][..]), (&b"first"[..], &large[..]));
        };
        assert_eq!(held.len(), 2);
        holds(&held);
        // Saves behind what is mapped.
        let end = append(&path, whole, SHADERS_TAG, [b"second".as_slice()].into_iter())?;
        assert_eq!(parse_shaders(&std::fs::read(&path)?).0.len(), 3);
        holds(&held);
        // One that broke off: the next is written over its end while the file is mapped.
        std::fs::OpenOptions::new().append(true).open(&path)?.write_all(&[20, 0, 0, 0, 1])?;
        assert_eq!(parse_shaders(&std::fs::read(&path)?).1, end);
        // A torn file is read, not mapped, or the next save could not cut its end off.
        let torn = mapped_containers(&path);
        assert!(torn.len() == 3 && torn.values().all(|c| matches!(c, Stored::Own(_))));
        assert_eq!(append(&path, end, SHADERS_TAG, [b"third".as_slice()].into_iter())?, end + 9);
        assert_eq!(parse_shaders(&std::fs::read(&path)?).0.len(), 4);
        holds(&held);
        // (The first container lies behind the file's tag and its own length.)
        let view = held[&hash(b"first")].as_ptr().wrapping_sub(SHADERS_TAG.len() + 4);
        drop(held);
        // SAFETY: the containers that were read there are gone.
        unsafe { unmap(view) };
        std::fs::remove_dir_all(dir)
    }

    #[test]
    fn append_replaces_an_incomplete_tail_and_writes_the_tag_once() -> std::io::Result<()> {
        let nonce = std::time::UNIX_EPOCH.elapsed().unwrap().as_nanos();
        let dir = std::env::temp_dir().join(format!("larp-created-{}-{nonce}", std::process::id()));
        std::fs::create_dir(&dir)?;
        let path = dir.join(SHADERS_FILE);
        let large = vec![3; 2 * 1024 * 1024];
        let whole = append(&path, 0, SHADERS_TAG, [large.as_slice()].into_iter())?;
        let mut expected = SHADERS_TAG.to_vec();
        expected.extend_from_slice(&(large.len() as u32).to_le_bytes());
        expected.extend_from_slice(&large);
        assert_eq!(whole, expected.len() as u64);
        std::fs::OpenOptions::new().append(true).open(&path)?.write_all(&[20, 0, 0, 0, 1, 2, 3, 4])?;
        let indexed = load_disk(&dir)?;
        assert_eq!(indexed.shaders_whole, whole);
        assert_eq!(indexed.shaders.len(), 1);
        let end = append(&path, indexed.shaders_whole, SHADERS_TAG, [b"ok".as_slice()].into_iter())?;
        expected.extend_from_slice(&[2, 0, 0, 0, b'o', b'k']);
        assert_eq!(end, expected.len() as u64);
        assert_eq!(std::fs::read(&path)?, expected);
        std::fs::remove_file(path)?;
        std::fs::remove_dir(dir)
    }
}
