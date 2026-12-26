//! TENSOR: what the process's private memory is, in one line a minute (`LARP_MEMORY_LINE`: the seconds between two, 0
//! none; 60).
//!
//! On a PC with 16 GB the title and the layer come to 14 to 16 GB of private memory, near the most Windows hands out,
//! and a run's log named none of it but the card's pools. The line sums what is known without looking at the memory
//! itself, a few atomics and one query of the process: what our allocator holds, the buffers in the PC's memory, what is
//! on the card (Windows keeps room in the PC's memory for all of it, to move it there), the title's write-combined heap,
//! and what the pipelines keep. `rest` is what none of them is: the title's other memory, Windows' heaps, the driver.
//!
//! `LARP_MEMORY_MAP=1` adds a walk of the address space with each line, which says of whose memory every private region
//! is and lists the largest. A query of a region goes over all of its pages, so it is for the bench.

use std::collections::HashMap;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering::Relaxed};
use std::time::Instant;

/// What the process's allocator says of itself.
#[derive(Debug, Default, Clone)]
pub struct Figures {
    /// Bytes it has committed.
    pub committed: u64,
    /// By the size of a block: the pages it has for them, in bytes. Threads tell it late, so these are near the truth.
    pub blocks: Vec<(usize, i64)>,
}

static ALLOCATOR: OnceLock<fn() -> Option<Figures>> = OnceLock::new();

/// What the program's allocator holds is asked of `figures`.
pub fn allocator(figures: fn() -> Option<Figures>) {
    let _ = ALLOCATOR.set(figures);
}

/// The process's private bytes.
pub(crate) fn private() -> u64 {
    use windows_sys::Win32::System::ProcessStatus::{K32GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS};
    use windows_sys::Win32::System::Threading::GetCurrentProcess;
    let mut c = PROCESS_MEMORY_COUNTERS { cb: size_of::<PROCESS_MEMORY_COUNTERS>() as u32, ..Default::default() };
    // SAFETY: our own process and a sized structure.
    unsafe { K32GetProcessMemoryInfo(GetCurrentProcess(), &mut c, c.cb) };
    c.PagefileUsage as u64
}

fn seconds(asked: Option<&str>) -> u64 {
    asked.and_then(|v| v.trim().parse().ok()).unwrap_or(60)
}

fn every() -> u64 {
    static EVERY: OnceLock<u64> = OnceLock::new();
    *EVERY.get_or_init(|| seconds(std::env::var("LARP_MEMORY_LINE").ok().as_deref()))
}

fn mapped() -> bool {
    static MAP: OnceLock<bool> = OnceLock::new();
    *MAP.get_or_init(|| std::env::var("LARP_MEMORY_MAP").is_ok_and(|v| v.trim() == "1"))
}

/// Once a second: writes the line when it is time.
pub(crate) fn second() {
    static START: OnceLock<Instant> = OnceLock::new();
    static NEXT: AtomicU64 = AtomicU64::new(0);
    if every() == 0 {
        return;
    }
    let now = START.get_or_init(Instant::now).elapsed().as_secs();
    if now < NEXT.load(Relaxed) {
        return;
    }
    NEXT.store(now + every(), Relaxed);
    line();
    if mapped() {
        static WALKING: AtomicBool = AtomicBool::new(false);
        if !WALKING.swap(true, Relaxed) {
            let walk = std::thread::Builder::new().name("larp-memory-map".into()).spawn(|| {
                let at = Instant::now();
                let sums = walk();
                tracing::info!(ms = at.elapsed().as_millis() as u64, "memory map, MB: {}", sums.text());
                WALKING.store(false, Relaxed);
            });
            if walk.is_err() {
                WALKING.store(false, Relaxed);
            }
        }
    }
}

const MB: u64 = 1 << 20;

/// The largest classes of blocks, in MB of pages.
fn classes(blocks: &[(usize, i64)]) -> String {
    let mut all: Vec<_> = blocks.iter().filter(|b| b.1 >= 8 * MB as i64).collect();
    all.sort_by_key(|b| std::cmp::Reverse(b.1));
    let one = |&&(size, bytes): &&(usize, i64)| {
        let size = match size {
            0 => "larger".to_owned(),
            1..1024 => format!("{size} B"),
            _ => format!("{:.0} KB", size as f64 / 1024.0),
        };
        format!("{size} {}", bytes / MB as i64)
    };
    all.iter().take(12).map(one).collect::<Vec<_>>().join(", ")
}

fn line() {
    use crate::hostmem::Place;
    let mb = |b: u64| b / MB;
    let private = private();
    let ours = ALLOCATOR.get().and_then(|figures| figures()).unwrap_or_default();
    let held = crate::hostmem::now();
    let in_pc = held.total(Place::Pc);
    let pools = held.largest(Place::Pc).iter().map(|(p, b)| format!("{p:?} {}", mb(*b))).collect::<Vec<_>>().join(", ");
    let card = crate::host::host().and_then(|h| h.video_memory_groups()).map_or(0, |[own, _]| own[1]);
    let combined = crate::wcdemand::committed();
    let known = ours.committed + in_pc + card + combined;
    let [listed, states] = crate::pipeline::states_given();
    let kept = crate::pipeline::kept();
    let from_file = crate::pipeline::containers_mapped();
    tracing::info!(
        private_mb = mb(private),
        commit_left_mb = crate::host::available_commit_headroom().map_or(0, mb),
        ours_mb = mb(ours.committed),
        pc_buffers_mb = mb(in_pc),
        card_mb = mb(card),
        title_combined_mb = mb(combined),
        rest_mb = (private as i64 - known as i64) / MB as i64,
        pc_buffers = %pools,
        pc_buffers_free_mb = mb(held.free[Place::Pc as usize]),
        upload_heaps = %crate::heaps::upload_line(),
        our_blocks = %classes(&ours.blocks),
        pipelines_listed = listed,
        states,
        containers_mb = mb(kept[1].saturating_sub(from_file)),
        containers_from_file_mb = mb(from_file.min(kept[1])),
        translations_mb = mb(kept[3]),
        "memory by owner"
    );
}

/// Private memory by owner, from a walk.
#[derive(Default)]
struct Sums {
    regions: usize,
    /// Committed bytes, by [`KINDS`].
    kinds: [u64; KINDS.len()],
    /// By kind and whole size of an allocation: how many, and their committed bytes.
    groups: HashMap<(usize, u64), [u64; 2]>,
    /// The title's own reservations, with what each has committed.
    title: Vec<(usize, u64)>,
}

const KINDS: [&str; 5] = [
    "the title's, at console addresses",
    "our allocator's",
    "the card's, in the PC and room for what is on it",
    "Windows' heaps",
    "other",
];

/// Console addresses lie below this.
const CONSOLE: usize = 1 << 40;
/// What our allocator takes from Windows at a time, and what a heap of Windows' does.
const ARENA: u64 = 1 << 30;
const HEAP_SEGMENT: u64 = 0xfd_0000;

fn kind(base: usize, whole: u64, combined: bool) -> usize {
    match () {
        () if base < CONSOLE => 0,
        () if combined => 2,
        () if whole == ARENA => 1,
        () if whole == HEAP_SEGMENT => 3,
        () => 4,
    }
}

impl Sums {
    fn add(&mut self, base: usize, whole: u64, committed: u64, combined: bool) {
        if committed == 0 {
            return;
        }
        let kind = kind(base, whole, combined);
        self.kinds[kind] += committed;
        if kind == 0 {
            self.title.push((base, committed));
        } else {
            let group = self.groups.entry((kind, whole)).or_default();
            group[0] += 1;
            group[1] += committed;
        }
    }

    fn text(&self) -> String {
        let kinds = KINDS.iter().zip(self.kinds).map(|(kind, bytes)| format!("{kind} {}", bytes / MB));
        let mut title = self.title.clone();
        title.sort_by_key(|t| std::cmp::Reverse(t.1));
        let title = title.iter().take(6).map(|(at, bytes)| format!("{at:#x} {}", bytes / MB)).collect::<Vec<_>>();
        let mut groups: Vec<_> = self.groups.iter().collect();
        groups.sort_by_key(|g| std::cmp::Reverse(g.1[1]));
        let one = |group: &(&(usize, u64), &[u64; 2])| {
            let (&(kind, whole), &[n, bytes]) = *group;
            format!("{n} x {:.1} of kind {kind}: {}", whole as f64 / MB as f64, bytes / MB)
        };
        let groups = groups.iter().take(16).map(one).collect::<Vec<_>>();
        format!(
            "{}; the title's largest: {}; the others by size: {}; {} regions",
            kinds.collect::<Vec<_>>().join(", "),
            title.join(", "),
            groups.join(", "),
            self.regions
        )
    }
}

fn walk() -> Sums {
    use windows_sys::Win32::System::Memory::{
        MEM_COMMIT, MEM_FREE, MEM_PRIVATE, MEMORY_BASIC_INFORMATION, PAGE_WRITECOMBINE, VirtualQuery,
    };
    let mut sums = Sums::default();
    // The allocation being gone through: its base, its bytes, those committed, and whether any are write-combined.
    let mut now = (0usize, 0u64, 0u64, false);
    let mut at = 0usize;
    loop {
        // SAFETY: plain data the query fills in.
        let mut m: MEMORY_BASIC_INFORMATION = unsafe { std::mem::zeroed() };
        // SAFETY: a valid out pointer of the right size.
        if unsafe { VirtualQuery(at as *const _, &mut m, size_of_val(&m)) } == 0 {
            break;
        }
        if m.State != MEM_FREE && m.Type == MEM_PRIVATE {
            sums.regions += 1;
            if m.AllocationBase as usize != now.0 {
                sums.add(now.0, now.1, now.2, now.3);
                now = (m.AllocationBase as usize, 0, 0, false);
            }
            now.1 += m.RegionSize as u64;
            if m.State == MEM_COMMIT {
                now.2 += m.RegionSize as u64;
                now.3 |= m.Protect & PAGE_WRITECOMBINE != 0;
            }
        }
        let next = (m.BaseAddress as usize).saturating_add(m.RegionSize);
        if next <= at {
            break;
        }
        at = next;
        // (Other threads' calls for memory wait while one of these runs.)
        if sums.regions.is_multiple_of(512) {
            std::thread::yield_now();
        }
    }
    sums.add(now.0, now.1, now.2, now.3);
    sums
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_line_a_minute_unless_asked() {
        assert_eq!([None, Some("5"), Some("0"), Some("x")].map(seconds), [60, 5, 0, 60]);
    }

    #[test]
    fn a_region_is_told_by_where_it_lies_and_how_large_it_is() {
        assert_eq!(kind(0x1_0020_0000, ARENA, true), 0);
        assert_eq!(kind(0x1d0_f457_0000, ARENA, false), 1);
        assert_eq!(kind(0x1d0_f457_0000, 32 * MB, true), 2);
        assert_eq!(kind(0x1d0_f457_0000, HEAP_SEGMENT, false), 3);
        assert_eq!(kind(0x1d0_f457_0000, 2 * MB, false), 4);
    }

    #[test]
    fn the_largest_classes_come_first() {
        let mb = MB as i64;
        let blocks = [(48, 9 * mb), (4096, 700 * mb), (0, 60 * mb), (64, mb), (128, -3 * mb)];
        assert_eq!(classes(&blocks), "4 KB 700, larger 60, 48 B 9");
    }

    #[test]
    fn a_walk_finds_what_was_committed() {
        use windows_sys::Win32::System::Memory::{
            MEM_COMMIT, MEM_RELEASE, MEM_RESERVE, PAGE_NOACCESS, PAGE_READWRITE, VirtualAlloc, VirtualFree,
        };
        // A size nothing else has: 40 MB and a page, of which 3 MB and 1 MB are committed.
        let whole = 40 * MB as usize + 0x1000;
        // SAFETY: a reservation of our own, let go at the end.
        unsafe {
            let at = VirtualAlloc(std::ptr::null(), whole, MEM_RESERVE, PAGE_NOACCESS);
            assert!(!at.is_null());
            for (from, len) in [(0, 3 * MB as usize), (8 * MB as usize, MB as usize)] {
                assert!(!VirtualAlloc(at.byte_add(from), len, MEM_COMMIT, PAGE_READWRITE).is_null());
            }
            let sums = walk();
            VirtualFree(at, 0, MEM_RELEASE);
            assert_eq!(sums.groups.get(&(4, whole as u64)), Some(&[1, 4 * MB]));
            assert!(sums.kinds.iter().sum::<u64>() <= private() + 64 * MB);
        }
    }
}
