//! TENSOR: the driver's own memory keeps its place on the card.
//!
//! What a card has no room for Windows moves to the PC's memory, where the card still reads it, over
//! the bus. The layer says which of its objects go first and which last ([`crate::hostmem`],
//! `ID3D12Device1::SetResidencyPriority`), but the driver has memory no D3D12 object stands for: the
//! code of the pipelines' shaders above all, in a few blocks of tens of megabytes. It asks for a
//! priority just over the middle for it (0x7810_0000 on NVIDIA's), so on a card that is short of
//! memory such a block goes while the title's targets and geometry stay: on a GTX 1650 one of 55 MB
//! was found in the PC's memory in a game whose frames had just become 15 to 20 ms longer at the same
//! draws. Every shader that block holds is then fetched over the bus, again and again: no memory of
//! that size is read as often.
//!
//! The D3D12 runtime makes the driver's memory through a few kernel calls it imports late (from the
//! private API set `ext-ms-win-dx-d3dkmt-dxcore`, by number). Functions of ours stand in their places in
//! the runtime's import table and raise the driver's own priority over everything the layer keeps on
//! the card ([`raised`]); what the runtime and the layer ask for passes unchanged.
//! `LARP_DRIVER_MEMORY_FIRST=0` leaves all as it was.

use std::ffi::{CStr, c_void};
use std::sync::OnceLock;
use std::sync::atomic::{AtomicU64, AtomicUsize, Ordering::Relaxed};

/// `D3DKMT_CREATEALLOCATION`.
#[repr(C)]
struct CreateAllocation {
    device: u32,
    resource: u32,
    global_share: u32,
    runtime_data: *const c_void,
    runtime_data_size: u32,
    driver_data: *const c_void,
    driver_data_size: u32,
    count: u32,
    infos: *mut AllocationInfo,
    flags: u32,
    runtime_resource: *mut c_void,
}

/// `D3DDDI_ALLOCATIONINFO2`.
#[repr(C)]
struct AllocationInfo {
    allocation: u32,
    system_memory: *const c_void,
    driver_data: *mut c_void,
    driver_data_size: u32,
    source: u32,
    flags: u32,
    address: u64,
    priority: u32,
    reserved: [usize; 5],
}

/// In [`AllocationInfo::flags`]: the priority field counts.
const OVERRIDE_PRIORITY: u32 = 4;
/// In [`CreateAllocation::flags`]: the allocation belongs to a resource made with it.
const CREATE_RESOURCE: u32 = 1;

/// `D3DKMT_SETALLOCATIONPRIORITY`.
#[repr(C)]
struct SetPriority {
    device: u32,
    resource: u32,
    allocations: *const u32,
    count: u32,
    priorities: *const u32,
}

/// `D3DDDI_MAKERESIDENT`.
#[repr(C)]
struct MakeResident {
    queue: u32,
    count: u32,
    allocations: *const u32,
    priorities: *const u32,
    flags: u32,
    fence: u64,
    trim: u64,
}

const _: () = {
    assert!(size_of::<CreateAllocation>() == 72 && size_of::<AllocationInfo>() == 96);
    assert!(size_of::<SetPriority>() == 32 && size_of::<MakeResident>() == 48);
    assert!(std::mem::offset_of!(CreateAllocation, infos) == 48 && std::mem::offset_of!(AllocationInfo, priority) == 48);
};

/// The calls stood in for: their names in gdi32.dll and numbers in the API set.
const CALLS: [(&CStr, u16); 3] =
    [(c"D3DKMTCreateAllocation2", 2), (c"D3DKMTSetAllocationPriority", 12), (c"D3DKMTMakeResident", 101)];
const CREATE: usize = 0;
const SET: usize = 1;
const RESIDENT: usize = 2;

/// The calls as they were.
static REAL: [AtomicUsize; 3] = [const { AtomicUsize::new(0) }; 3];

/// Since the start: allocations made, of them ones of no resource (the driver's own) and ones that came
/// with a priority; and priorities raised at making, at a change, at becoming resident and after making.
static COUNTS: [AtomicU64; 7] = [const { AtomicU64::new(0) }; 7];
const MADE: usize = 0;
const OWN: usize = 1;
const NAMED: usize = 2;
const RAISED: usize = 3;

/// The driver's own priority raised over what the layer keeps on the card (HIGH, 0xA001_0000 as D3D12
/// passes it on); `None` for any other.
fn raised(priority: u32) -> Option<u32> {
    (priority >> 16 == 0x7810).then_some(0xA010_0000 | (priority & 0xFFFF))
}

/// `priorities` with the driver's own raised, and how many were; `None` if none is.
fn raised_all(priorities: &[u32]) -> Option<(Vec<u32>, u64)> {
    let count = priorities.iter().filter(|&&p| raised(p).is_some()).count() as u64;
    (count != 0).then(|| (priorities.iter().map(|&p| raised(p).unwrap_or(p)).collect(), count))
}

type Create = unsafe extern "system" fn(*mut CreateAllocation) -> i32;
type Set = unsafe extern "system" fn(*const SetPriority) -> i32;
type Resident = unsafe extern "system" fn(*mut MakeResident) -> i32;

unsafe extern "system" fn create(args: *mut CreateAllocation) -> i32 {
    // SAFETY: stored before the call's place was changed ([`install`]); of that signature.
    let real: Create = unsafe { std::mem::transmute(REAL[CREATE].load(Relaxed)) };
    if args.is_null() {
        // SAFETY: the caller's call.
        return unsafe { real(args) };
    }
    // SAFETY: the caller's arguments, valid for the call; `infos` holds `count` of them.
    let (own, infos) = unsafe {
        let a = &mut *args;
        let infos: &mut [AllocationInfo] =
            if a.infos.is_null() { &mut [] } else { std::slice::from_raw_parts_mut(a.infos, a.count as usize) };
        (a.resource == 0 && a.flags & CREATE_RESOURCE == 0, infos)
    };
    COUNTS[MADE].fetch_add(infos.len() as u64, Relaxed);
    if own {
        COUNTS[OWN].fetch_add(infos.len() as u64, Relaxed);
    }
    for info in infos.iter_mut().filter(|info| info.flags & OVERRIDE_PRIORITY != 0) {
        COUNTS[NAMED].fetch_add(1, Relaxed);
        if let Some(high) = raised(info.priority) {
            info.priority = high;
            COUNTS[RAISED].fetch_add(1, Relaxed);
        }
    }
    // SAFETY: the caller's call.
    let status = unsafe { real(args) };
    // The driver's kernel side may have picked the priority itself: then it is said after the making.
    if status >= 0 && own && infos.iter().all(|info| info.flags & OVERRIDE_PRIORITY == 0) {
        let allocations: Vec<u32> = infos.iter().map(|info| info.allocation).filter(|&a| a != 0).collect();
        let priorities = vec![0xA010_0000u32; allocations.len()];
        if !allocations.is_empty() {
            let set = SetPriority {
                // SAFETY: as above.
                device: unsafe { (*args).device },
                resource: 0,
                allocations: allocations.as_ptr(),
                count: allocations.len() as u32,
                priorities: priorities.as_ptr(),
            };
            // SAFETY: as `real`; allocations just made on that device, and a priority for each.
            let told = unsafe { std::mem::transmute::<usize, Set>(REAL[SET].load(Relaxed))(&set) };
            if told >= 0 {
                COUNTS[RAISED + 3].fetch_add(allocations.len() as u64, Relaxed);
            }
        }
    }
    status
}

unsafe extern "system" fn set(args: *const SetPriority) -> i32 {
    // SAFETY: as in `create`.
    let real: Set = unsafe { std::mem::transmute(REAL[SET].load(Relaxed)) };
    // SAFETY: the caller's arguments, valid for the call (with no list it is one priority, of a resource).
    let list = unsafe { args.as_ref() }.filter(|a| !a.priorities.is_null() && !a.allocations.is_null() && a.count != 0);
    let change = list.and_then(|a| {
        // SAFETY: a priority for each allocation of the list.
        raised_all(unsafe { std::slice::from_raw_parts(a.priorities, a.count as usize) }).map(|change| (a, change))
    });
    let Some((a, (priorities, count))) = change else {
        // SAFETY: the caller's call.
        return unsafe { real(args) };
    };
    COUNTS[RAISED + 1].fetch_add(count, Relaxed);
    // SAFETY: the caller's call with as many priorities, which live until it returns.
    unsafe { real(&SetPriority { priorities: priorities.as_ptr(), ..std::ptr::read(a) }) }
}

unsafe extern "system" fn resident(args: *mut MakeResident) -> i32 {
    // SAFETY: as in `create`.
    let real: Resident = unsafe { std::mem::transmute(REAL[RESIDENT].load(Relaxed)) };
    // SAFETY: the caller's arguments, valid for the call.
    let change = unsafe { args.as_ref() }.filter(|a| !a.priorities.is_null() && a.count != 0).and_then(|a| {
        // SAFETY: a priority for each allocation of the list.
        raised_all(unsafe { std::slice::from_raw_parts(a.priorities, a.count as usize) }).map(|change| (a.priorities, change))
    });
    let Some((before, (priorities, count))) = change else {
        // SAFETY: the caller's call.
        return unsafe { real(args) };
    };
    COUNTS[RAISED + 2].fetch_add(count, Relaxed);
    // SAFETY: the caller's call with as many priorities, which live until it returns; the structure, which
    // the kernel writes its answers to, gets its own list back.
    unsafe {
        (*args).priorities = priorities.as_ptr();
        let status = real(args);
        (*args).priorities = before;
        status
    }
}

/// Whether the driver's memory goes first (`LARP_DRIVER_MEMORY_FIRST`, default on).
fn on() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    crate::perf_flags::env_bool(&ON, "LARP_DRIVER_MEMORY_FIRST", "the driver's own memory kept on the card before all else")
}

/// Puts the functions above in the places of the calls in the D3D12 runtime, once a device is made (the
/// runtime is loaded then, and the pipelines, whose code is most of the memory meant, are still to come).
pub(crate) fn install() {
    use windows_sys::Win32::System::LibraryLoader::{GetModuleHandleW, GetProcAddress, LoadLibraryW};
    if !on() {
        return;
    }
    static ONCE: std::sync::Once = std::sync::Once::new();
    ONCE.call_once(|| {
        let wide = |name: &str| name.encode_utf16().chain([0]).collect::<Vec<u16>>();
        // SAFETY: plain loads of system libraries and look-ups of their functions.
        let (gdi, set_host) = unsafe { (LoadLibraryW(wide("gdi32.dll").as_ptr()), LoadLibraryW(wide("dxcore.dll").as_ptr())) };
        if gdi.is_null() || set_host.is_null() {
            tracing::warn!("driver memory: the kernel calls' libraries are not there; its priority stays as the driver asks");
            return;
        }
        // The numbers mean what they are taken for if the API set's library has the same function under
        // them that gdi32.dll has under the name.
        let mut numbers = [None; 3];
        for (k, (name, number)) in CALLS.iter().enumerate() {
            // SAFETY: loaded libraries; a name, and a number in a name's place.
            let (named, numbered) =
                unsafe { (GetProcAddress(gdi, name.as_ptr().cast()), GetProcAddress(set_host, *number as usize as *const u8)) };
            let Some(named) = named else {
                tracing::warn!("driver memory: gdi32.dll has no {name:?}; its priority stays as the driver asks");
                return;
            };
            REAL[k].store(named as usize, Relaxed);
            numbers[k] = (numbered.map(|f| f as usize) == Some(named as usize)).then_some(*number);
        }
        // SAFETY: a look-up of a loaded module, which stays: the device is of it.
        let core = unsafe { GetModuleHandleW(wide("D3D12Core.dll").as_ptr()) };
        let put = if core.is_null() {
            [0; 3]
        } else {
            // SAFETY: a loaded library.
            unsafe { stand_in(core as usize, &numbers, [create as *const () as usize, set as *const () as usize, resident as *const () as usize]) }
        };
        tracing::info!(
            making = put[CREATE],
            changing = put[SET],
            residency = put[RESIDENT],
            known_by_number = numbers.iter().flatten().count(),
            "driver memory: the D3D12 runtime's kernel calls stood in for (places in its import table)"
        );
    });
}

/// Writes `ours` over the late imports of [`CALLS`] in the library loaded at `base`: by name, or by the
/// `numbers` found to mean them in the API set of kernel calls. Returns how many places of each.
///
/// # Safety
/// `base` is a loaded library of 64-bit code; `ours` are functions of the calls' signatures.
unsafe fn stand_in(base: usize, numbers: &[Option<u16>; 3], ours: [usize; 3]) -> [usize; 3] {
    use windows_sys::Win32::System::Memory::{PAGE_READWRITE, VirtualProtect};
    /// The directory of late imports, and the size of one library's entry in it.
    const LATE_IMPORTS: usize = 13;
    const ENTRY: usize = 32;
    let mut put = [0; 3];
    // SAFETY: the headers and tables of a loaded library, laid out by the PE format: the directories start
    // 112 bytes into the optional header, which is 24 after the signature the word at 0x3C leads to.
    unsafe {
        let word = |at: usize| (at as *const u32).read_unaligned();
        let optional = base + word(base + 0x3C) as usize + 24;
        if (optional as *const u16).read_unaligned() != 0x20B || word(optional + 108) as usize <= LATE_IMPORTS {
            return put;
        }
        let table = word(optional + 112 + LATE_IMPORTS * 8) as usize;
        if table == 0 {
            return put;
        }
        for entry in (0..).map(|k| base + table + k * ENTRY) {
            let [name, places, names] = [4, 12, 16].map(|at| word(entry + at) as usize);
            if name == 0 {
                return put;
            }
            let library = CStr::from_ptr((base + name) as *const _).to_bytes();
            let kernel_calls = library.starts_with(b"ext-ms-win-dx-d3dkmt-dxcore");
            for k in 0.. {
                let import = ((base + names + k * 8) as *const u64).read_unaligned();
                if import == 0 {
                    break;
                }
                let which = if import >> 63 != 0 {
                    let number = import as u16;
                    if kernel_calls { numbers.iter().position(|&n| n == Some(number)) } else { None }
                } else {
                    let named = CStr::from_ptr((base + import as usize + 2) as *const _);
                    CALLS.iter().position(|(name, _)| *name == named)
                };
                let Some(which) = which else { continue };
                let place = (base + places + k * 8) as *mut usize;
                let mut before = 0;
                if VirtualProtect(place.cast(), 8, PAGE_READWRITE, &mut before) == 0 {
                    continue;
                }
                (*place.cast::<AtomicUsize>()).store(ours[which], std::sync::atomic::Ordering::Release);
                VirtualProtect(place.cast(), 8, before, &mut before);
                put[which] += 1;
            }
        }
        put
    }
}

/// With the card's memory summary: what passed since the start, when it changed.
pub(crate) fn line() {
    if REAL[CREATE].load(Relaxed) == 0 {
        return;
    }
    let counts = COUNTS.each_ref().map(|c| c.load(Relaxed));
    static SAID: std::sync::Mutex<[u64; 7]> = std::sync::Mutex::new([0; 7]);
    let before = std::mem::replace(&mut *SAID.lock().unwrap_or_else(|e| e.into_inner()), counts);
    if before == counts {
        return;
    }
    let [made, own, named, at_making, at_change, at_residency, after] = counts;
    tracing::info!(
        made,
        own,
        named,
        at_making,
        at_change,
        at_residency,
        after,
        "driver memory: allocations since the start (own: of no resource; named: with a priority), and the driver's \
         priorities raised"
    );
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_the_drivers_own_priority_is_raised() {
        assert_eq!(raised(0x7810_0000), Some(0xA010_0000));
        assert_eq!(raised(0x7810_0003), Some(0xA010_0003));
        for other in [0x2800_0000, 0x5000_0000, 0x7800_0000, 0x7801_0000, 0xA000_0000, 0xA001_0000, 0xC800_0000] {
            assert_eq!(raised(other), None, "{other:#x}");
        }
        assert_eq!(raised_all(&[0x5000_0000, 0x7800_0000]), None);
        assert_eq!(raised_all(&[0x5000_0000, 0x7810_0000]), Some((vec![0x5000_0000, 0xA010_0000], 1)));
        // Over what the layer keeps on the card.
        assert!(raised(0x7810_0000).unwrap() > 0xA001_0000);
    }

    /// Calls made through a table laid out as a library's reach the functions put in their places.
    #[test]
    fn late_imports_are_found_by_name_and_by_number() {
        let mut image = vec![0u8; 0x1000];
        let mut word = |at: usize, value: u32| image[at..at + 4].copy_from_slice(&value.to_le_bytes());
        word(0x3C, 0x80);
        let optional = 0x80 + 24;
        word(optional, 0x20B);
        word(optional + 108, 16);
        word(optional + 112 + 13 * 8, 0x400);
        // Two libraries: the API set by numbers, another with one of the calls by name.
        for (k, (name, places, names)) in [(0x600, 0x700, 0x780), (0x640, 0x800, 0x880)].into_iter().enumerate() {
            let entry = 0x400 + k * 32;
            word(entry, 1);
            word(entry + 4, name);
            word(entry + 12, places);
            word(entry + 16, names);
        }
        let mut long = |at: usize, value: u64| image[at..at + 8].copy_from_slice(&value.to_le_bytes());
        for (k, number) in [185u64, 2, 101, 12].into_iter().enumerate() {
            long(0x780 + k * 8, number | 1 << 63);
        }
        long(0x880, 0x900);
        long(0x888, 2 | 1 << 63);
        image[0x600..0x600 + 38].copy_from_slice(b"ext-ms-win-dx-d3dkmt-dxcore-l1-1-0.dll");
        image[0x640..0x640 + 9].copy_from_slice(b"gdi32.dll");
        image[0x902..0x902 + 23].copy_from_slice(b"D3DKMTCreateAllocation2");
        let at = |image: &[u8], at: usize| u64::from_le_bytes(image[at..at + 8].try_into().unwrap());
        // SAFETY: an image laid out as `stand_in` reads one; the places are only compared.
        let put = unsafe { stand_in(image.as_mut_ptr() as usize, &[Some(2), Some(12), Some(101)], [11, 22, 33]) };
        assert_eq!(put, [2, 1, 1]);
        assert_eq!([0x700, 0x708, 0x710, 0x718].map(|a| at(&image, a)), [0, 11, 33, 22]);
        // By name in another library; its numbers mean something else.
        assert_eq!([0x800, 0x808].map(|a| at(&image, a)), [11, 0]);
    }
}
