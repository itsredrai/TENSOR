//! TENSOR: what the title hands its upscaler, frame by frame, and what the upscaler makes of the last ones, written to a
//! file. The bench tries the layer's own upscaler ([`crate::light`]) on it outside of the game: the same frames each time,
//! in a second, beside the picture FSR made of them.
//!
//! `LARP_UPSCALER_RECORD=<folder>` allows it and `LARP_UPSCALER_RECORD_NOW` starts it: each time that switch goes on (a
//! lever of the bench, [`crate::live`]) one file is written, of `LARP_UPSCALER_RECORD_FRAMES` frames (32).
//!
//! The file: `UPR1`, the number of frames; for each frame the title's description as it is (0x1B0 bytes), the context's
//! flags, and for its seven textures in their order: whether it is there, its format, width, height, the bytes of a row
//! and the rows. Numbers are of 32 bits, the lowest byte first.

use std::io::Write;
use std::path::PathBuf;
use std::sync::{Mutex, OnceLock, PoisonError};

use windows::Win32::Graphics::Direct3D12::*;

use crate::fsr::{DispatchUpscale, OUTPUT};
use crate::object::This;

static NOW: crate::live::Live = crate::live::Live::new("LARP_UPSCALER_RECORD_NOW", false);

/// The last frames whose upscaled picture is written too.
const PICTURES: usize = 4;
/// Dispatches after the last frame until its copies have surely run.
const SETTLES: usize = 40;

type Taken = (ID3D12Resource, D3D12_PLACED_SUBRESOURCE_FOOTPRINT);

struct Frame {
    title: DispatchUpscale,
    flags: u32,
    textures: [Option<Taken>; 7],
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
    written: usize,
}

static TAPE: Mutex<Option<Tape>> = Mutex::new(None);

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
                let frames = std::mem::take(&mut tape.frames);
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
    let mut frame = Frame { title: *title, flags, textures: Default::default() };
    take(title, title_list, 0..OUTPUT, &mut frame.textures);
    tape.frames.push(frame);
    true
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
            let read = taken.as_ref().and_then(|taken| Some((taken.1.Footprint.Format.0 as u32, rows(taken, size)?)));
            let Some((format, (width, height, row, data))) = read else {
                if let Some(taken) = taken {
                    let format = taken.1.Footprint.Format.0;
                    tracing::warn!(texture = i, format, "the upscaler's inputs: a texture was left out");
                }
                out.write_all(&[0; 20])?;
                continue;
            };
            for value in [1, format, width, height, row] {
                out.write_all(&value.to_le_bytes())?;
            }
            out.write_all(&data)?;
            bytes += data.len() as u64;
        }
    }
    out.flush()?;
    Ok(bytes)
}
