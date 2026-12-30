//! `d3d12_xs.dll`: virtual memory setup, device creation, root signature
//! serialization. The device and everything it creates live in
//! `larp-gpu`.

use std::ffi::c_void;

use larp_gpu::device;
use larp_gpu::object::{HRESULT, Iid, Object};

use crate::{HleExport, HleModule};

/// Device creation; first hands the device the title's general allocator
/// (`XMemAlloc`, which honours the title's hooks) for resource memory.
extern "system" fn create_device(
    adapter: *const c_void,
    parameters: *const u32,
    iid: *const Iid,
    out: *mut *const Object,
) -> HRESULT {
    larp_gpu::resource::use_allocator(super::xmem::XMemAlloc, super::xmem::XMemFree);
    larp_gpu::on_failure(host_gpu_failed);
    if let Some(why) = larp_gpu::card_lacks() {
        card_refused(&why);
    }
    device::create(adapter, parameters, iid, out)
}

/// A host GPU failure ends the run like a crash: reported to the crash log,
/// then the process ends as the console ends a title.
fn host_gpu_failed(what: &str) -> ! {
    use windows_sys::Win32::System::Threading::{GetCurrentProcess, TerminateProcess};
    larp_loader::log_crash(&format!("larp: host GPU failure: {what}"));
    super::gameinput::shutdown();
    const DXGI_ERROR_DEVICE_REMOVED: u32 = 0x887A_0005;
    // SAFETY: ends our own process.
    unsafe { TerminateProcess(GetCurrentProcess(), DXGI_ERROR_DEVICE_REMOVED) };
    unreachable!("the process has ended")
}

/// TENSOR: the card cannot draw the game: said in the crash log and the output, from which the launcher takes it, and the
/// process ends with 78, the code the launcher knows for a card that is not supported.
fn card_refused(why: &str) -> ! {
    use windows_sys::Win32::System::Threading::{GetCurrentProcess, TerminateProcess};
    tracing::error!("the graphics card cannot run this game: {why}");
    larp_loader::log_crash(&format!("larp: the graphics card cannot run this game: {why}"));
    super::gameinput::shutdown();
    // SAFETY: ends our own process.
    unsafe { TerminateProcess(GetCurrentProcess(), 78) };
    unreachable!("the process has ended")
}

/// Keeps the host's translations of the title's shaders in `dir` (a
/// folder of the cache) across runs, and its compiled pipelines beside it
/// (`pipelines`).
pub fn use_shader_cache(dir: std::path::PathBuf) {
    larp_gpu::pipeline::use_pipeline_cache(dir.with_file_name("pipelines"));
    larp_gpu::shader_cache::use_shader_cache(dir);
}

pub use larp_gpu::pipeline::{
    Prepared, has_host, has_shaders, keep_shaders, lacking_shaders, make_listed, save_pipeline_cache, stacks_at_stall,
    wait_until_all_made,
};
/// Offline shader cache warming helpers (`larp prepare-shaders`).
pub use larp_gpu::shader_cache::{
    prepare_host_for_cache, stats as shader_cache_stats, taken_over as shader_cache_taken_over, warm_container,
};
/// Our own compiled shaders in place of translations, for the run's start and the offline
/// translator.
pub use larp_gpu::shader_replace;

/// The title's watchdog heartbeat is at `at`: it is fed while the title's
/// threads wait for pipelines.
pub fn feed_watchdog_at(at: usize) {
    larp_gpu::pipeline::feed_watchdog_at(at);
}

pub(crate) fn module() -> HleModule {
    HleModule {
        name: "d3d12x",
        dlls: &["d3d12_xs.dll"],
        exports: vec![
            HleExport {
                name: "D3D12ConfigureVirtualMemoryX",
                address: device::configure_virtual_memory as *const () as usize,
            },
            HleExport {
                name: "D3D12XboxCreateDevice",
                address: create_device as *const () as usize,
            },
            HleExport {
                name: "D3D12SerializeRootSignature",
                address: larp_gpu::root::serialize as *const () as usize,
            },
            HleExport {
                name: "D3D12SerializeVersionedRootSignature",
                address: larp_gpu::root::serialize_versioned as *const () as usize,
            },
            // The AMD upscaler's (Series S).
            HleExport {
                name: "D3D12CreateRootSignatureDeserializer",
                address: larp_gpu::root::create_deserializer as *const () as usize,
            },
            // A data import: the title reads the id at this address.
            HleExport {
                name: "IID_ID3D12Device",
                address: (&raw const device::IID) as usize,
            },
        ],
    }
}
