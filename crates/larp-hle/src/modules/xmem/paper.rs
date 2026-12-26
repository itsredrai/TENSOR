//! TENSOR: the alias pool's pages on paper.
//!
//! The title places its pool anew at every frame reset (the upscaler's mode changed): it reserves the
//! addresses and maps some 24,000 physical pages of 64 KiB into them, one call each. Mapped for real, each
//! call takes the view that grows there away, joins two placeholders and maps one longer view, and tells the
//! write watch twice: 0.53 to 0.70 s of a change in which the title does nothing else. All of that is for
//! memory nobody has: the pool's section is never committed, and neither the title nor the layer reads or
//! writes a byte of it (`super::alias_pool_pages`: no log has its warning). What is needed is which page the
//! title put where, for the pool's layout on the card (`larp_gpu::regions::pool_pages`). So it is noted here
//! and nothing is mapped. An access there all the same gets memory of its own at that page ([`touched`]),
//! and the pools after it are mapped as before.
//!
//! **Its addresses.** The title gives a pool back with `VirtualFree`, which fails while views lie in it, so
//! every reset left 1.5 GB of addresses behind and took new ones above: some 600 resets until none are left
//! below the 2^40 the title may be given. Its pools lie in one range of [`RANGE`] now, one after another and
//! from the start again at its end. (The `VirtualFree` fails there as it always did.) So a pool's addresses
//! are not those of the forty before it, for whatever still names one of them.
//!
//! `LARP_POOL_ON_PAPER=0`: mapped, and placed by Windows, as before; turned in the running game it counts
//! from the next reset on.

use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering::Relaxed};

use super::*;

static ON: larp_gpu::live::Live = larp_gpu::live::Live::new("LARP_POOL_ON_PAPER", true);

/// Addresses kept for the pools, no memory: some forty of them.
const RANGE: usize = 64 << 30;

/// Where the pool noted lies now, start and end, for [`holds`] in an exception handler.
static HELD: [AtomicUsize; 2] = [const { AtomicUsize::new(0) }; 2];

/// Whether a page of a pool on paper was read or written after all.
static TOUCHED: AtomicBool = AtomicBool::new(false);

/// The range kept, and where the next pool lies in it.
struct Range {
    base: usize,
    next: usize,
    /// Whether it began again: an earlier pool lay where the next one will.
    again: bool,
}
static KEPT: Mutex<Option<Range>> = Mutex::new(None);

impl Range {
    /// Room for a pool of `size`, and whether an earlier one may have lain there. Never the first page of the
    /// range: the title's `VirtualFree` of that address would give the whole range back.
    fn take(&mut self, size: usize) -> Option<(usize, bool)> {
        const FIRST: usize = 2 * MIB;
        let size = size.checked_next_multiple_of(2 * MIB)?;
        // (At least four, or a pool would lie where the one the card still reads lay.)
        if size > (RANGE - FIRST) / 4 {
            return None;
        }
        if self.next < FIRST {
            self.next = FIRST;
        }
        if self.next + size > RANGE {
            (self.next, self.again) = (FIRST, true);
        }
        let at = self.base + self.next;
        self.next += size;
        Some((at, self.again))
    }
}

/// The pool whose pages are noted: for each of its addresses the place of the page the title put there in the
/// pool's section, plus one, or 0.
pub(super) struct Paper {
    base: usize,
    places: Vec<u32>,
    section: Option<Arc<Section>>,
}

impl Paper {
    /// The pages noted for `[from, to)`, as `super::mapped_pages` tells them.
    pub(super) fn pages(&self, from: usize, to: usize, out: &mut Vec<(usize, [usize; 2])>) {
        let Some(section) = &self.section else { return };
        let name = Arc::as_ptr(section) as usize;
        let first = from.saturating_sub(self.base).div_ceil(PAGE);
        for (k, &place) in self.places.iter().enumerate().skip(first) {
            let at = self.base + k * PAGE;
            if at >= to {
                break;
            }
            if place != 0 {
                out.push((at, [name, place as usize - 1]));
            }
        }
    }
}

/// Addresses for the title's alias pool of `size` bytes, its pages to be noted; `None`: it is to be reserved as any
/// other.
pub(super) fn reserve(size: usize, requirements: &MEM_ADDRESS_REQUIREMENTS) -> Option<usize> {
    let size = size.checked_next_multiple_of(PAGE).filter(|&size| size != 0)?;
    if !ON.on() || TOUCHED.load(Relaxed) {
        forget();
        return None;
    }
    let (at, again) = {
        let mut kept = KEPT.lock().unwrap_or_else(|e| e.into_inner());
        if kept.is_none() {
            let base = placeholder(RANGE, *requirements)?;
            tracing::info!(at = format_args!("{base:#x}"), gb = RANGE >> 30, "alias pool: a range of addresses kept for it, its pages noted and not mapped (LARP_POOL_ON_PAPER)");
            *kept = Some(Range { base, next: 0, again: false });
        }
        kept.as_mut()?.take(size)?
    };
    if again {
        // What was told of the pool that lay here is over (once a range: some forty resets ago).
        told_remapped(at, size);
    }
    let mut physical = physical();
    // (One pool at a time: `larp_gpu::regions`.)
    let end = at + size;
    let over: Vec<usize> = physical.reservations.range(..end).filter(|&(&b, &len)| b + len > at).map(|(&b, _)| b).collect();
    for base in over {
        physical.reservations.remove(&base);
    }
    physical.reservations.insert(at, size);
    physical.paper = Some(Paper { base: at, places: vec![0; size / PAGE], section: None });
    HELD[0].store(0, Relaxed);
    HELD[1].store(end, Relaxed);
    HELD[0].store(at, Relaxed);
    Some(at)
}

/// The next pool is mapped: nothing is noted any more.
fn forget() {
    physical().paper = None;
    HELD[0].store(0, Relaxed);
}

/// A placeholder of `size` bytes where `requirements` say.
fn placeholder(size: usize, mut requirements: MEM_ADDRESS_REQUIREMENTS) -> Option<usize> {
    requirements.Alignment = 2 * MIB;
    let mut parameter = MEM_EXTENDED_PARAMETER::default();
    parameter.Anonymous1._bitfield = MemExtendedParameterAddressRequirements as u64;
    parameter.Anonymous2.Pointer = (&raw mut requirements).cast();
    // SAFETY: a reservation of our own; the parameter and what it points at outlive the call.
    let at = unsafe {
        VirtualAlloc2(
            GetCurrentProcess(),
            std::ptr::null(),
            size,
            MEM_RESERVE | MEM_RESERVE_PLACEHOLDER,
            PAGE_NOACCESS,
            &mut parameter,
            1,
        )
    };
    (!at.is_null()).then_some(at as usize)
}

/// The title maps `pages` at `base`, or with none takes away what `n` pages of addresses show there. Whether that is
/// done: the addresses are the noted pool's, no view lies there, and the pages are the pool's.
pub(super) fn noted(physical: &mut Physical, base: usize, n: usize, pages: Option<&[usize]>) -> bool {
    let Some(paper) = &physical.paper else { return false };
    if n == 0 || base < paper.base || !(base - paper.base).is_multiple_of(PAGE) {
        return false;
    }
    let first = (base - paper.base) / PAGE;
    if first + n > paper.places.len() {
        return false;
    }
    // Views there (a pool mapped here before the switch was turned): taken away and mapped as ever.
    let end = base + n * PAGE;
    let views = physical.views.range(..end).next_back().is_some_and(|(&at, &(len, _))| at + len > base);
    let pool = |page: &usize| physical.pages.get(page).is_some_and(|p| p.section.4);
    let ours = !views && pages.is_none_or(|pages| pages.iter().all(pool));
    let mut places = Vec::new();
    let mut section = None;
    if ours && let Some(pages) = pages {
        for (k, &page) in pages.iter().enumerate() {
            let Some(slice) = physical.slice(page, Some(first + k)) else { return false };
            places.push(slice.index as u32 + 1);
            section = Some(slice.section);
        }
    }
    let Some(paper) = &mut physical.paper else { return false };
    let shown = &mut paper.places[first..first + n];
    if places.is_empty() {
        shown.fill(0);
    } else {
        shown.copy_from_slice(&places);
        paper.section = section;
    }
    ours
}

/// Lives while the title maps so many pages, for the line of a change of the upscaler's mode.
pub(super) struct Timed(usize, std::time::Instant);

impl Timed {
    pub(super) fn new(pages: usize) -> Timed {
        Timed(pages, std::time::Instant::now())
    }
}

impl Drop for Timed {
    fn drop(&mut self) {
        larp_gpu::changeline::pages_mapped(self.0, self.1);
    }
}

/// Whether address `at` lies in the pool noted now.
pub(super) fn holds(at: usize) -> bool {
    let base = HELD[0].load(Relaxed);
    base != 0 && (base..HELD[1].load(Relaxed)).contains(&at)
}

/// An access of `at`, in the pool noted and with nothing mapped: its page gets memory of its own in the placeholder's
/// place. Whether the access can go on. Called in an exception handler: takes no lock.
pub(super) fn touched(at: usize) -> bool {
    let page = (at & !(PAGE - 1)) as *mut c_void;
    // SAFETY: splits a placeholder of ours around one page (or fails, where it is one already) and puts memory in its
    // place; both fail and change nothing where the page has memory.
    let made = unsafe {
        VirtualFree(page, PAGE, MEM_RELEASE | MEM_PRESERVE_PLACEHOLDER);
        !VirtualAlloc2(
            GetCurrentProcess(),
            page,
            PAGE,
            MEM_RESERVE | MEM_COMMIT | MEM_REPLACE_PLACEHOLDER,
            PAGE_READWRITE,
            std::ptr::null_mut(),
            0,
        )
        .is_null()
    };
    if made {
        TOUCHED.store(true, Relaxed);
        tracing::warn!(at = format_args!("{at:#x}"), "alias pool: its memory was accessed, the page has some now; the next pools are mapped");
        return true;
    }
    // Another thread was first, or there is no memory.
    let mut info = MEMORY_BASIC_INFORMATION::default();
    // SAFETY: a plain query into `info`.
    let known = unsafe { VirtualQueryEx(GetCurrentProcess(), page, &mut info, size_of::<MEMORY_BASIC_INFORMATION>()) } != 0;
    known && info.State == MEM_COMMIT && info.Protect == PAGE_READWRITE
}

#[cfg(test)]
mod tests {
    use super::*;

    /// (The page count the pool is known by is the process's: the tests that set it take turns.)
    static TURN: Mutex<()> = Mutex::new(());

    const POOL: (u32, u64, u32) = (0x2040_2000, 0x23, 0x2404);

    fn reserve_as_title(size: usize) -> usize {
        XMemVirtualAlloc(std::ptr::null_mut(), size, POOL.0, POOL.1, POOL.2) as usize
    }

    fn pool_pages(n: usize) -> Vec<usize> {
        alias_pool_pages(n);
        let (mut count, mut pages) = (n, vec![0; n]);
        assert_eq!(XMemAllocatePhysicalPages(0, &mut count, pages.as_mut_ptr()), 1);
        pages
    }

    fn told(from: usize, to: usize) -> Vec<(usize, usize)> {
        let mut out = Vec::new();
        while !mapped_pages(from, to, &mut out) {}
        out.iter().map(|&(at, [_, place])| ((at - from) / PAGE, place)).collect()
    }

    /// The pool's pages are told where the title put them, one physical page at two addresses as well, though nothing
    /// is mapped; taken away they are told no more; and an access gets memory.
    #[test]
    fn the_pools_pages_are_noted_and_an_access_gets_memory() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        let pages = pool_pages(41);
        let at = reserve_as_title(64 * PAGE);
        assert_ne!(at, 0);
        for k in 0..41 {
            let to = (at + k * PAGE) as *mut c_void;
            assert_eq!(XMemMapPhysicalPages(to, 1, &pages[k]), to);
        }
        let to = (at + 50 * PAGE) as *mut c_void;
        assert_eq!(XMemMapPhysicalPages(to, 3, pages[7..].as_ptr()), to);
        assert!(!physical().views.range(at..at + 64 * PAGE).any(|_| true));
        let mut expected: Vec<(usize, usize)> = (0..41).map(|k| (k, k)).chain((0..3).map(|k| (50 + k, 7 + k))).collect();
        assert_eq!(told(at, at + 64 * PAGE), expected);
        // From inside, and up to an end inside.
        assert_eq!(told(at + 39 * PAGE, at + 51 * PAGE), [(0, 39), (1, 40), (11, 7)]);
        XMemMapPhysicalPages((at + 2 * PAGE) as *mut c_void, 2, std::ptr::null());
        expected.drain(2..4);
        assert_eq!(told(at, at + 64 * PAGE), expected);
        // SAFETY: a page of the pool: the handler gives it memory.
        unsafe {
            let byte = (at + 5 * PAGE + 9) as *mut u8;
            assert_eq!(byte.read_volatile(), 0);
            byte.write_volatile(7);
            assert_eq!(byte.read_volatile(), 7);
            assert_eq!((byte.add(PAGE)).read_volatile(), 0);
        }
        assert!(TOUCHED.swap(false, Relaxed));
        XMemFreePhysicalPages(pages.len(), pages.as_ptr());
    }

    /// Pools lie one after another in the range kept and begin again at its end; none has the range's own address, and
    /// one too large for it is reserved by itself.
    #[test]
    fn pools_take_turns_in_the_range_kept() {
        let mut range = Range { base: 1 << 40, next: 0, again: false };
        let size = 3 << 29; // 1.5 GB
        let took: Vec<(usize, bool)> = (0..100).filter_map(|_| range.take(size)).collect();
        assert_eq!(took.len(), 100);
        let round = (RANGE - 2 * MIB) / size;
        assert_eq!(round, 42);
        for (k, &(at, again)) in took.iter().enumerate() {
            assert_eq!(at, (1 << 40) + 2 * MIB + k % round * size, "{k}");
            assert_eq!(again, k >= round, "{k}");
        }
        assert_eq!(range.take(RANGE / 3), None);
    }

    /// What placing the pool costs as the title does it, page by page; run alone:
    /// `cargo test --release -p larp-hle --lib time_the_pools_pages -- --ignored --nocapture`.
    #[test]
    #[ignore = "a measurement"]
    fn time_the_pools_pages() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        // The pool of a change to 960x544, and some 4,750 pages under it.
        const N: usize = 23_923;
        let pages = pool_pages(4752);
        for on in [false, true, false, true, false, true] {
            TOUCHED.store(!on, Relaxed);
            let at = reserve_as_title(N * PAGE);
            assert_ne!(at, 0);
            let started = std::time::Instant::now();
            for k in 0..N {
                let to = (at + k * PAGE) as *mut c_void;
                // (The first page free, from the lowest on: runs, as the title's.)
                assert_eq!(XMemMapPhysicalPages(to, 1, &pages[k % pages.len()]), to);
            }
            let mapped = started.elapsed();
            let asked = std::time::Instant::now();
            let n = told(at, at + N * PAGE).len();
            println!(
                "{}: {:.1} ms for {N} pages, told in {:.2} ms ({n})",
                if on { "noted" } else { "mapped" },
                mapped.as_secs_f64() * 1e3,
                asked.elapsed().as_secs_f64() * 1e3
            );
            assert_eq!(n, N);
        }
        TOUCHED.store(false, Relaxed);
    }
}
