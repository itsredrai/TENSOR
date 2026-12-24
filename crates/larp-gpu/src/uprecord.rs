//! TENSOR: what the title hands its upscaler, frame by frame, and what the upscaler makes of the last ones, written to a
//! file. The bench tries the layer's own upscaler ([`crate::light`]) on it outside of the game: the same frames each time,
//! in a second, beside the picture FSR made of them. The title's camera and its interface are for frame generation's
//! ([`crate::lightfg`]).
//!
//! `LARP_UPSCALER_RECORD=<folder>` allows it and `LARP_UPSCALER_RECORD_NOW` starts it: each time that switch goes on (a
//! lever of the bench, [`crate::live`]) one file is written, of `LARP_UPSCALER_RECORD_FRAMES` frames (32).
//!
//! The file: `UPR1`, the number of frames; for each frame the title's description as it is (0x1B0 bytes), the context's
//! flags, and for its seven textures in their order: whether it is there, its format, width, height, the bytes of a row
//! and the rows. Numbers are of 32 bits, the lowest byte first.
//!
//! Behind the last frame, where a reader that asks for no more stops: `MORE`, 1 for the kind of what follows, and once
//! more for each frame: whether its camera is known, the camera ([`crate::dlssfg::Camera`]: the rows right, up, back and
//! position of its matrix, near and far, the field of view from top to bottom in degrees, the aspect), the number of the
//! planes laid over the frame's picture when it was presented ([`crate::planes`]: the title's interface) and each of
//! them as a texture is written above. None where the frame was not presented or they had grown too many.

use std::io::Write;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock, PoisonError};

use windows::Win32::Graphics::Direct3D12::*;

use crate::dlssfg::{Camera, Over};
use crate::fsr::{DispatchUpscale, OUTPUT};
use crate::host::Host;
use crate::object::This;

static NOW: crate::live::Live = crate::live::Live::new("LARP_UPSCALER_RECORD_NOW", false);

/// The last frames whose upscaled picture is written too.
const PICTURES: usize = 4;
/// Dispatches after the last frame until its copies have surely run.
const SETTLES: usize = 40;
/// The most the planes of a tape may take of the computer's memory (one of 3840x2160 has 33 MB).
const MOST_PLANES: u64 = 1 << 30;

type Taken = (ID3D12Resource, D3D12_PLACED_SUBRESOURCE_FOOTPRINT);

/// How far a frame of the tape has come.
#[derive(Clone, Copy, PartialEq)]
enum Way {
    /// Its dispatch is in the list a submission will name so.
    Recorded(usize),
    /// The next present is its.
    Submitted,
    Presented,
}

struct Frame {
    title: DispatchUpscale,
    flags: u32,
    textures: [Option<Taken>; 7],
    camera: Option<Camera>,
    way: Way,
    planes: Vec<Taken>,
    /// The list that copies them.
    copies: Option<(ID3D12CommandAllocator, ID3D12GraphicsCommandList, ID3D12Fence)>,
}

// SAFETY: the description's pointers are written to the file as numbers and never followed; D3D12 objects are
// free-threaded.
unsafe impl Send for Frame {}

#[derive(Default)]
struct Tape {
    /// The switch as it was last seen.
    on: bool,
    /// Frames still to take, then dispatches still to wait.
    left: usize,
    settles: usize,
    frames: Vec<Frame>,
    /// The bytes of their planes.
    planes: u64,
    written: usize,
}

static TAPE: Mutex<Option<Tape>> = Mutex::new(None);
/// Whether the tape has frames, read without its lock.
static RUNS: AtomicBool = AtomicBool::new(false);

fn folder() -> Option<&'static PathBuf> {
    static FOLDER: OnceLock<Option<PathBuf>> = OnceLock::new();
    FOLDER.get_or_init(|| std::env::var_os("LARP_UPSCALER_RECORD").filter(|v| !v.is_empty()).map(PathBuf::from)).as_ref()
}

fn length() -> usize {
    std::env::var("LARP_UPSCALER_RECORD_FRAMES").ok().and_then(|v| v.trim().parse().ok()).filter(|n| (1..=256).contains(n)).unwrap_or(32)
}

/// Before the title's dispatch is recorded: its inputs are taken, if a tape runs. Whether one does, for [`after`].
pub(crate) fn before(title: &DispatchUpscale, flags: u32, title_list: This) -> bool {
    let Some(folder) = folder() else { return false };
    let mut tape = TAPE.lock().unwrap_or_else(PoisonError::into_inner);
    let tape = tape.get_or_insert_default();
    let on = NOW.on();
    if on && !tape.on && tape.left == 0 && tape.frames.is_empty() {
        tape.left = length();
        tracing::info!(frames = tape.left, "the upscaler's inputs are recorded");
    }
    tape.on = on;
    if tape.left == 0 {
        if !tape.frames.is_empty() {
            tape.settles = tape.settles.saturating_sub(1);
            if tape.settles == 0 {
                RUNS.store(false, Relaxed);
                let frames = std::mem::take(&mut tape.frames);
                tape.planes = 0;
                tape.written += 1;
                let file = folder.join(format!("up-{}.bin", tape.written));
                // (On a thread of its own: some hundred megabytes.)
                std::thread::spawn(move || match write(&file, &frames) {
                    Ok(bytes) => tracing::info!(file = %file.display(), mb = bytes >> 20, "the upscaler's inputs are written"),
                    Err(e) => tracing::warn!(file = %file.display(), "the upscaler's inputs were not written: {e}"),
                });
            }
        }
        return false;
    }
    let mut frame = Frame {
        title: *title,
        flags,
        textures: Default::default(),
        camera: crate::dlssfg::camera_now(),
        way: Way::Recorded(crate::list::submitted_as(title_list) as usize),
        planes: Vec::new(),
        copies: None,
    };
    take(title, title_list, 0..OUTPUT, &mut frame.textures);
    tape.frames.push(frame);
    RUNS.store(true, Relaxed);
    true
}

/// The title submits `lists`, on the thread that presents: the frame dispatched in one of them is presented next.
pub(crate) fn submitted(lists: &[This]) {
    if !RUNS.load(Relaxed) {
        return;
    }
    let mut tape = TAPE.lock().unwrap_or_else(PoisonError::into_inner);
    for frame in tape.iter_mut().flat_map(|tape| &mut tape.frames) {
        if matches!(frame.way, Way::Recorded(list) if lists.iter().any(|&named| named as usize == list)) {
            frame.way = Way::Submitted;
        }
    }
}

/// The title presents the frame submitted last, with the planes `over` its picture: they are taken, if it is on the tape.
pub(crate) fn presented(host: &Host, over: &[Over]) {
    if !RUNS.load(Relaxed) {
        return;
    }
    let mut tape = TAPE.lock().unwrap_or_else(PoisonError::into_inner);
    let Some(tape) = tape.as_mut() else { return };
    let mut last = None;
    for frame in tape.frames.iter_mut().filter(|frame| frame.way == Way::Submitted) {
        frame.way = Way::Presented;
        last = Some(frame);
    }
    let Some(frame) = last else { return };
    // SAFETY: plain queries of live textures.
    let sizes = over.iter().map(|plane| unsafe { plane.0.texture.GetDesc() });
    let bytes: u64 = sizes.map(|of| of.Width * u64::from(of.Height) * u64::from(texel(of.Format.0).unwrap_or(0))).sum();
    if tape.planes + bytes > MOST_PLANES {
        tracing::warn!(mb = tape.planes >> 20, "the upscaler's inputs: the planes over this picture and the next ones are left out");
        tape.planes = MOST_PLANES;
        return;
    }
    match copied(host, over) {
        Ok((planes, copies)) => {
            tape.planes += bytes;
            (frame.planes, frame.copies) = (planes, Some(copies));
        }
        Err(e) => tracing::warn!("the upscaler's inputs: the planes over a picture were not taken: {e}"),
    }
}

/// Copies the planes into memory we read, on a list of its own behind what the graphics queue has.
#[allow(clippy::type_complexity)]
fn copied(
    host: &Host,
    over: &[Over],
) -> windows::core::Result<(Vec<Taken>, (ID3D12CommandAllocator, ID3D12GraphicsCommandList, ID3D12Fence))> {
    let mut planes = Vec::new();
    // SAFETY: plain creation; an open list of ours, closed before it is sent and kept with the tape until long after it
    // has run; live textures, each taken from the layout it was presented in and back.
    unsafe {
        let allocator: ID3D12CommandAllocator = host.device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT)?;
        let list: ID3D12GraphicsCommandList = host.device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &allocator, None)?;
        let fence: ID3D12Fence = host.device.CreateFence(0, D3D12_FENCE_FLAG_NONE)?;
        for (plane, _) in over {
            let (there, back) = crate::barriers::bracket(plane, crate::barriers::ACCESS_COPY_SOURCE);
            crate::barriers::record_textures(&list, &there);
            planes.extend(crate::capture::read_back(&host.device, &list, &plane.texture));
            crate::barriers::record_textures(&list, &back);
        }
        list.Close()?;
        host.run_own(&list, &fence, 1)?;
        Ok((planes, (allocator, list, fence)))
    }
}

/// After it: the upscaled picture, of the last frames.
pub(crate) fn after(title: &DispatchUpscale, title_list: This) {
    let mut tape = TAPE.lock().unwrap_or_else(PoisonError::into_inner);
    let Some(tape) = tape.as_mut() else { return };
    if tape.left <= PICTURES
        && let Some(frame) = tape.frames.last_mut()
    {
        take(title, title_list, OUTPUT..OUTPUT + 1, &mut frame.textures);
    }
    tape.left = tape.left.saturating_sub(1);
    if tape.left == 0 {
        tape.settles = SETTLES;
    }
}

/// Copies the title's textures `which` into memory we read, each from the state the title says it is in and back.
fn take(title: &DispatchUpscale, title_list: This, which: std::ops::Range<usize>, into: &mut [Option<Taken>; 7]) {
    const COPY_SOURCE: u32 = 0x800;
    let Some(host) = crate::host::host() else { return };
    crate::list::with_state(title_list, |list, _| {
        for i in which {
            let named = title.resources[i].resource as This;
            let texture = if i == OUTPUT { crate::dlss::output_resource(list, named) } else { crate::dlss::input_resource(list, named) };
            let Some(texture) = texture else { continue };
            // (What the title says can be read can be copied as it is: `crate::barriers`.)
            let from = title.resources[i].state;
            let state = (from & crate::ffx::STATE_COMPUTE_READ == 0).then(|| crate::fsr::legacy_state(from));
            if let Some(state) = state {
                crate::barriers::title_transition(list, named as usize, u32::MAX, state, COPY_SOURCE);
            }
            into[i] = crate::capture::read_back(&host.device, &list.list, texture);
            if let Some(state) = state {
                crate::barriers::title_transition(list, named as usize, u32::MAX, COPY_SOURCE, state);
            }
        }
    });
}

/// The rows of `size` of a texture read back, without the bytes that fill them up.
fn rows(taken: &Taken, size: [u32; 2]) -> Option<(u32, u32, u32, Vec<u8>)> {
    let f = taken.1.Footprint;
    let (width, height) = (size[0].min(f.Width), size[1].min(f.Height));
    // (The formats handed to an upscaler have no blocks; a texel's bytes follow from the row's pitch only by the format.)
    let texel = texel(f.Format.0)?;
    let row = (width * texel) as usize;
    let mut data = std::ptr::null_mut();
    // SAFETY: the copy has run long since; the mapping spans the footprint's rows.
    unsafe {
        taken.0.Map(0, None, Some(&mut data)).ok()?;
        let all = std::slice::from_raw_parts(data.cast::<u8>(), f.RowPitch as usize * f.Height as usize);
        let mut out = Vec::with_capacity(row * height as usize);
        for y in 0..height as usize {
            out.extend_from_slice(&all[y * f.RowPitch as usize..][..row]);
        }
        taken.0.Unmap(0, None);
        Some((width, height, row as u32, out))
    }
}

/// The bytes of a texel of a format, for those an upscaler is handed.
fn texel(format: i32) -> Option<u32> {
    Some(match format {
        9..=22 => 8,
        1..=4 => 16,
        23..=47 | 67 | 87..=93 => 4,
        48..=59 => 2,
        60..=65 => 1,
        _ => return None,
    })
}

fn write(file: &std::path::Path, frames: &[Frame]) -> std::io::Result<u64> {
    if let Some(folder) = file.parent() {
        std::fs::create_dir_all(folder)?;
    }
    let mut out = std::io::BufWriter::with_capacity(1 << 20, std::fs::File::create(file)?);
    let mut bytes = 8u64;
    out.write_all(b"UPR1")?;
    out.write_all(&(frames.len() as u32).to_le_bytes())?;
    for frame in frames {
        // SAFETY: plain values of 0x1B0 bytes (the padding between them is of no meaning to the reader).
        out.write_all(unsafe { std::slice::from_raw_parts((&raw const frame.title).cast::<u8>(), size_of::<DispatchUpscale>()) })?;
        out.write_all(&frame.flags.to_le_bytes())?;
        for (i, taken) in frame.textures.iter().enumerate() {
            let size = if i == OUTPUT { frame.title.upscale } else { frame.title.render };
            bytes += write_texture(&mut out, taken.as_ref(), size)?;
        }
    }
    out.write_all(b"MORE")?;
    out.write_all(&1u32.to_le_bytes())?;
    for frame in frames {
        out.write_all(&u32::from(frame.camera.is_some()).to_le_bytes())?;
        let lens = frame.camera.map_or([0.0; 4], |camera| [camera.near, camera.far, camera.fov_degrees, camera.aspect]);
        let matrix = frame.camera.map_or([[0.0; 4]; 4], |camera| camera.matrix);
        for value in matrix.iter().flatten().chain(&lens) {
            out.write_all(&value.to_le_bytes())?;
        }
        out.write_all(&(frame.planes.len() as u32).to_le_bytes())?;
        for plane in &frame.planes {
            bytes += write_texture(&mut out, Some(plane), [u32::MAX; 2])?;
        }
    }
    out.flush()?;
    Ok(bytes)
}

/// The part of `size` of a texture as the file has it, and the bytes of its rows.
fn write_texture(out: &mut impl Write, taken: Option<&Taken>, size: [u32; 2]) -> std::io::Result<u64> {
    let read = taken.and_then(|taken| Some((taken.1.Footprint.Format.0 as u32, rows(taken, size)?)));
    let Some((format, (width, height, row, data))) = read else {
        if let Some(taken) = taken {
            tracing::warn!(format = taken.1.Footprint.Format.0, "the upscaler's inputs: a texture was left out");
        }
        out.write_all(&[0; 20])?;
        return Ok(0);
    };
    for value in [1, format, width, height, row] {
        out.write_all(&value.to_le_bytes())?;
    }
    out.write_all(&data)?;
    Ok(data.len() as u64)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// What a reader of the file as it was finds where it was, and behind it each frame's camera.
    #[test]
    fn the_cameras_stand_behind_the_frames() {
        let matrix = [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0], [5.0, 6.0, 7.0, 1.0]];
        let camera = Camera { matrix, near: 0.05, far: 10000.0, fov_degrees: 49.5, aspect: 1.75 };
        let frame = |camera, flags| Frame {
            // SAFETY: numbers and null pointers.
            title: unsafe { std::mem::zeroed() },
            flags,
            textures: Default::default(),
            camera,
            way: Way::Presented,
            planes: Vec::new(),
            copies: None,
        };
        let file = std::env::temp_dir().join(format!("larp-uprecord-{}.bin", std::process::id()));
        write(&file, &[frame(None, 0x28), frame(Some(camera), 0x29)]).unwrap();
        let all = std::fs::read(&file).unwrap();
        std::fs::remove_file(&file).unwrap();
        let number = |at: usize| u32::from_le_bytes(all[at..at + 4].try_into().unwrap());
        let real = |at: usize| f32::from_bits(number(at));
        const FRAME: usize = 0x1B0 + 4 + 7 * 20;
        assert_eq!((&all[..4], number(4)), (&b"UPR1"[..], 2));
        assert_eq!((number(8 + 0x1B0), number(8 + FRAME + 0x1B0)), (0x28, 0x29));
        let more = 8 + 2 * FRAME;
        assert_eq!((&all[more..more + 4], number(more + 4)), (&b"MORE"[..], 1));
        const MORE: usize = 4 + 20 * 4 + 4;
        let (first, second) = (more + 8, more + 8 + MORE);
        assert!(all[first..second].iter().all(|&byte| byte == 0));
        assert_eq!(number(second), 1);
        assert_eq!([12, 13, 14, 16, 17, 18, 19].map(|n| real(second + 4 + 4 * n)), [5.0, 6.0, 7.0, 0.05, 10000.0, 49.5, 1.75]);
        assert_eq!(all.len(), second + MORE);
    }
}
