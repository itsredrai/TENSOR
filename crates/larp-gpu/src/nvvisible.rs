//! TENSOR: buffers the CPU writes and shaders read, in the card's own memory, on NVIDIA cards whose PC
//! has no resizable BAR (GTX 16: no GPU upload heaps, `Host::card_mapped_supported`).
//!
//! A translated shader begins every buffer read with the lists' scratch memory (which slots the draw
//! reads, its constants) and the tables by slot of the view heap (`crate::descriptor::host`). In the
//! PC's memory each is a trip over the bus and the next read waits for it. Measured on a GTX 1650: a
//! chain of dependent reads takes 1.06 us a step there and 0.31 in the card's memory; with 16,384
//! threads at once, 202 us and 13.
//!
//! NVAPI's `NvAPI_D3D12_CreateCommittedResource` makes an upload buffer in the part of the card's memory
//! the CPU sees. It is mapped, written and bound as any upload buffer. That part is 256 MB, shared
//! with the driver and the desktop: 176 MB of it were free beside the game, and past it the driver
//! quietly takes the PC's memory, so no more than [`most`] is asked for.

use std::ffi::c_void;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::DXGI_SAMPLE_DESC;
use windows::core::{GUID, Interface};

use crate::host::Host;
use crate::hostmem::Pool;

/// NVAPI's number of `NvAPI_D3D12_CreateCommittedResource` (nvapi_interface.h).
const CREATE_COMMITTED_RESOURCE: u32 = 0x027e_98ae;

/// `NV_RESOURCE_PARAMS_V1`.
#[repr(C)]
struct Params {
    version: u32,
    flags: u32,
}

/// `NV_D3D12_RESOURCE_FLAG_CPUVISIBLE_VIDMEM`, with the structure's version (its size, and 1).
const VISIBLE: Params = Params { version: size_of::<Params>() as u32 | (1 << 16), flags: 2 };

type Create = unsafe extern "C" fn(
    *mut c_void,
    *const D3D12_HEAP_PROPERTIES,
    D3D12_HEAP_FLAGS,
    *const D3D12_RESOURCE_DESC,
    D3D12_RESOURCE_STATES,
    *const D3D12_CLEAR_VALUE,
    *const Params,
    *const GUID,
    *mut *mut c_void,
    *mut i32,
) -> i32;

/// Bytes of the buffers alive.
static TAKEN: AtomicU64 = AtomicU64::new(0);

/// The most bytes of them alive at once (`LARP_TABLES_ON_CARD_MB`).
fn most() -> u64 {
    static MOST: OnceLock<u64> = OnceLock::new();
    *MOST.get_or_init(|| {
        std::env::var("LARP_TABLES_ON_CARD_MB").ok().and_then(|v| v.trim().parse::<u64>().ok()).unwrap_or(144) << 20
    })
}

/// NVAPI's function, where the card's driver has it (`LARP_TABLES_ON_CARD=0` turns all of this off).
fn create() -> Option<Create> {
    static FOUND: OnceLock<Option<Create>> = OnceLock::new();
    *FOUND.get_or_init(|| {
        static ON: OnceLock<bool> = OnceLock::new();
        if !crate::perf_flags::env_bool(&ON, "LARP_TABLES_ON_CARD", "what the CPU writes for every draw is in the card's memory it sees") {
            return None;
        }
        let query = crate::reflex::interface()
            .inspect_err(|why| tracing::info!(%why, "tables on the card: not without NVAPI"))
            .ok()?;
        // SAFETY: NVAPI's export, asked for a function by its number.
        let found = unsafe { query(CREATE_COMMITTED_RESOURCE) };
        if found.is_null() {
            tracing::info!("tables on the card: NVAPI has no NvAPI_D3D12_CreateCommittedResource");
            return None;
        }
        // SAFETY: the function of that number, with its signature from NVAPI's header.
        Some(unsafe { std::mem::transmute::<*mut c_void, Create>(found) })
    })
}

/// Counts `bytes` in unless that passes `most`.
fn take(taken: &AtomicU64, bytes: u64, most: u64) -> bool {
    if taken.fetch_add(bytes, Relaxed).saturating_add(bytes) <= most {
        return true;
    }
    taken.fetch_sub(bytes, Relaxed);
    false
}

/// The bytes a committed buffer of `size` takes.
fn whole(size: u64) -> u64 {
    size.max(1).next_multiple_of(1 << 16)
}

/// A buffer [`buffer`] made with `size` is let go.
pub(crate) fn freed(size: u64) {
    TAKEN.fetch_sub(whole(size), Relaxed);
}

/// A buffer of `size` bytes in the card's memory that the CPU maps (write-combined: to write, not to
/// read), in the generic read state as an upload buffer; `None` where the card has GPU upload heaps, is
/// not NVIDIA's, or the room for such buffers ([`most`]) is taken.
pub(crate) fn buffer(host: &Host, pool: Pool, size: u64) -> Option<(ID3D12Resource, *mut u8)> {
    if host.card_mapped_supported() {
        return None;
    }
    let create = create()?;
    if !take(&TAKEN, whole(size), most()) {
        static SAID: std::sync::Once = std::sync::Once::new();
        SAID.call_once(|| tracing::info!(most_mb = most() >> 20, "tables on the card: their room is taken, the rest is in the PC's memory"));
        return None;
    }
    let made = made(host, create, size);
    match &made {
        Ok((buffer, _)) => {
            crate::hostmem::on_card(pool, buffer, whole(size));
            let taken = TAKEN.load(Relaxed);
            if (taken >> 24) != ((taken - whole(size)) >> 24) {
                tracing::info!(taken_mb = taken >> 20, "tables on the card: buffers the CPU writes, in the card's memory");
            }
        }
        Err(why) => {
            freed(size);
            static SAID: std::sync::Once = std::sync::Once::new();
            SAID.call_once(|| tracing::warn!(%why, size, "tables on the card: no buffer in the memory the CPU sees (said once)"));
        }
    }
    made.ok()
}

fn made(host: &Host, create: Create, size: u64) -> Result<(ID3D12Resource, *mut u8), String> {
    let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_UPLOAD, ..Default::default() };
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
        Width: size.max(1),
        Height: 1,
        DepthOrArraySize: 1,
        MipLevels: 1,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
        ..Default::default()
    };
    let (mut raw, mut supported) = (std::ptr::null_mut(), 0);
    // SAFETY: NVAPI's function with a live device; the structures and out pointers are ours.
    let status = unsafe {
        create(
            host.device.as_raw(),
            &heap,
            D3D12_HEAP_FLAG_NONE,
            &desc,
            D3D12_RESOURCE_STATE_GENERIC_READ,
            std::ptr::null(),
            &VISIBLE,
            &ID3D12Resource::IID,
            &mut raw,
            &mut supported,
        )
    };
    if raw.is_null() {
        return Err(format!("NVAPI status {status}"));
    }
    // SAFETY: the interface asked for, with the one reference it was made with.
    let buffer = unsafe { ID3D12Resource::from_raw(raw) };
    if status != 0 || supported == 0 {
        return Err(format!("NVAPI status {status}, supported {supported}"));
    }
    let mut data = std::ptr::null_mut();
    // SAFETY: a live upload buffer, mapped whole; the CPU reads nothing of it.
    unsafe { buffer.Map(0, Some(&D3D12_RANGE::default()), Some(&mut data)) }.map_err(|e| e.to_string())?;
    Ok((buffer, data.cast()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_structure_is_nvapis() {
        assert_eq!(size_of::<Params>(), 8);
        assert_eq!((VISIBLE.version, VISIBLE.flags), (0x1_0008, 2));
    }

    #[test]
    fn no_more_than_the_most_is_taken() {
        let taken = AtomicU64::new(0);
        assert!(take(&taken, 60, 100));
        assert!(!take(&taken, 41, 100));
        assert!(take(&taken, 40, 100));
        assert_eq!(taken.load(Relaxed), 100);
        assert_eq!((whole(0), whole(1 << 16), whole((1 << 16) + 1)), (1 << 16, 1 << 16, 2 << 16));
    }
}
