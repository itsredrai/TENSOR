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
//!
//! **The window fills up while the game is played** ([`Share`]). The driver has buffers of its own in it,
//! 64 KiB each: 1,141 of them after an hour and a quarter on a GTX 1650, and more every minute. Windows gives a
//! buffer that was pushed out its place on the card back only together with free pages of the window
//! (`VIDMM_MEMORY_SEGMENT::ReserveResource`, `VIDMM_CPU_HOST_APERTURE::AcquireRange` in dxgmms2.sys), and
//! nobody is pushed out of the window for it. Where none are free the buffer stays outside, and as it is of the
//! highest class Windows tries again without end: every 0.05 to 5 seconds, stopping all of the game's work on
//! the card each time. On an RTX 3050 with 1.5 GB of the card free that was 31 to 115 stops a minute from the
//! eleventh minute on, until the game was started anew; without these buffers there were none.
//!
//! So [`look`] asks once a second whether such memory stays outside, and then these buffers give pages back, a
//! part at a time, until it does not; later they take a little more again. `LARP_TABLES_GIVE_WAY=0` (a live
//! switch) leaves them all they may have.

use std::ffi::c_void;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock};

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
/// Of them those that are never let go ([`table`]).
static STAY: AtomicU64 = AtomicU64::new(0);
/// The most bytes alive at once as [`look`] has it; [`most`] if that is less.
static LIMIT: AtomicU64 = AtomicU64::new(u64::MAX);
/// The driver made none, once: nobody waits for one then.
static REFUSED: AtomicBool = AtomicBool::new(false);

static GIVES_WAY: crate::live::Live = crate::live::Live::new("LARP_TABLES_GIVE_WAY", true);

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

/// The most bytes alive now.
fn limit() -> u64 {
    LIMIT.load(Relaxed).min(most())
}

/// Whether there are any.
pub(crate) fn any() -> bool {
    TAKEN.load(Relaxed) != 0
}

/// Whether they are over what they may have: one nobody holds goes.
pub(crate) fn over() -> bool {
    TAKEN.load(Relaxed) > limit()
}

/// Whether there is room for one of `size` bytes more, and the driver makes them.
pub(crate) fn has_room(size: u64) -> bool {
    any() && !REFUSED.load(Relaxed) && TAKEN.load(Relaxed) + whole(size) <= limit()
}

/// [`buffer`] for a table that is never let go.
pub(crate) fn table(host: &Host, pool: Pool, size: u64) -> Option<(ID3D12Resource, *mut u8)> {
    let made = buffer(host, pool, size)?;
    STAY.fetch_add(whole(size), Relaxed);
    Some(made)
}

/// What the buffers may take of the window, by whether memory of the highest class stays outside the card.
///
/// Whose it is the system does not say: a buffer of these, one of the driver's, a target the card has no room for. So it
/// is tried. They give back as much as lies outside and some to spare; if that comes in then, it was the window (or the
/// room these took of the card, which is as good). If it does not come in after [`Share::TRIES`], they have what they had
/// before, and nothing is tried for some minutes.
#[derive(Debug)]
struct Share {
    limit: u64,
    /// Looks in a row that found memory outside, and that found none.
    seen: u32,
    calm: u32,
    /// Looks to go before the next step.
    rest: u32,
    /// How many times they gave, how much lay outside then, and what they might take before.
    tries: u32,
    lay: u64,
    before: u64,
    /// Calm looks before they may take more again, and the looks since they last did.
    wait: u32,
    since: u32,
    /// Looks for which nothing is tried after it was not the window: this time, and the next.
    leave: u32,
    pause: u32,
}

/// What a look came to.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Step {
    /// They give way.
    Less,
    /// What lay outside is back.
    Back,
    /// It was not the window: they have what they had.
    Not,
    /// All was calm for long: they may take a little more.
    More,
}

impl Share {
    /// Looks in a row (one a second) that find memory outside before anything is given: what can come back does so at the
    /// system's first tries, six in 3 seconds.
    const SEEN: u32 = 3;
    /// The same on a small card, where room is made at the cost of textures first (`crate::room`).
    const SEEN_SMALL: u32 = 20;
    /// Given besides what lies outside.
    const SPARE: u64 = 8 << 20;
    /// The system tries every 5 seconds at the least.
    const REST: u32 = 8;
    const TRIES: u32 = 3;
    /// Taken back at a time, and the calm looks for it: at first, and at most after they were wrong.
    const MORE: u64 = 8 << 20;
    const WAIT: u32 = 120;
    const WAIT_MOST: u32 = 1800;
    /// Memory outside again so soon after they took more is because of that.
    const SOON: u32 = 90;
    const PAUSE: u32 = 300;
    const PAUSE_MOST: u32 = 3600;

    const fn new() -> Share {
        Share {
            limit: u64::MAX,
            seen: 0,
            calm: 0,
            rest: 0,
            tries: 0,
            lay: 0,
            before: u64::MAX,
            wait: Self::WAIT,
            since: u32::MAX,
            leave: 0,
            pause: Self::PAUSE,
        }
    }

    /// `high` bytes of the highest class lie outside; `taken` are alive, `stay` of them for good; `most` at once at the
    /// most; `small`: the card is.
    fn look(&mut self, high: u64, taken: u64, stay: u64, most: u64, small: bool) -> Option<Step> {
        self.since = self.since.saturating_add(1);
        self.leave = self.leave.saturating_sub(1);
        if high == 0 {
            (self.seen, self.rest) = (0, 0);
            self.calm += 1;
            if self.tries != 0 {
                self.tries = 0;
                return Some(Step::Back);
            }
            if self.limit < most && self.calm >= self.wait {
                (self.calm, self.since) = (0, 0);
                self.limit += Self::MORE;
                if self.limit >= most {
                    self.limit = u64::MAX;
                }
                return Some(Step::More);
            }
            return None;
        }
        self.calm = 0;
        if self.leave != 0 {
            return None;
        }
        if self.rest != 0 {
            self.rest -= 1;
            return None;
        }
        self.seen += 1;
        if self.seen < if small { Self::SEEN_SMALL } else { Self::SEEN } {
            return None;
        }
        let can = taken.saturating_sub(stay);
        if self.tries == Self::TRIES && can != 0 && high <= self.lay / 3 {
            // It helps: on from here.
            self.tries = 0;
        }
        if self.tries == Self::TRIES || can == 0 {
            let tried = std::mem::take(&mut self.tries) != 0;
            self.leave = self.pause;
            // (With all given on a card that has room, taking it back would help nobody while something lies outside.)
            if !tried || (can == 0 && !small) {
                return None;
            }
            self.limit = self.before;
            self.pause = (self.pause * 2).min(Self::PAUSE_MOST);
            return Some(Step::Not);
        }
        if self.tries == 0 {
            (self.lay, self.before) = (high, self.limit);
            if self.since < Self::SOON {
                self.wait = (self.wait * 2).min(Self::WAIT_MOST);
            }
        }
        self.tries += 1;
        self.rest = Self::REST;
        self.limit = taken - (high + Self::SPARE).min(can);
        Some(Step::Less)
    }
}

/// Once a second (`crate::room`): `high` bytes of what the process wants on the card before all else lie outside it.
pub(crate) fn look(high: u64, small: bool) {
    static SHARE: Mutex<Share> = Mutex::new(Share::new());
    let mut share = SHARE.lock().unwrap_or_else(|e| e.into_inner());
    let taken = TAKEN.load(Relaxed);
    if taken == 0 || !GIVES_WAY.on() {
        *share = Share::new();
        LIMIT.store(share.limit, Relaxed);
        return;
    }
    let step = share.look(high, taken, STAY.load(Relaxed), most(), small);
    let (limit, tries) = (share.limit.min(most()), share.tries);
    drop(share);
    LIMIT.store(limit, Relaxed);
    if over() {
        crate::host::shed_chunks();
    }
    let what = match step {
        None => return,
        Some(Step::Less) => "memory every frame needs stays outside the card: these buffers give way in the window",
        Some(Step::Back) => "what lay outside the card is back",
        Some(Step::Not) => "what lies outside the card did not come back for it: these buffers have their room again",
        Some(Step::More) => "all was calm: these buffers may take a little more",
    };
    tracing::info!(
        outside_kb = high >> 10,
        taken_before_mb = taken >> 20,
        taken_mb = TAKEN.load(Relaxed) >> 20,
        most_mb = limit >> 20,
        tries,
        "tables on the card: {what}"
    );
}

/// A buffer of `size` bytes in the card's memory that the CPU maps (write-combined: to write, not to
/// read), in the generic read state as an upload buffer; `None` where the card has GPU upload heaps, is
/// not NVIDIA's, or the room for such buffers ([`most`]) is taken.
pub(crate) fn buffer(host: &Host, pool: Pool, size: u64) -> Option<(ID3D12Resource, *mut u8)> {
    if host.card_mapped_supported() {
        return None;
    }
    let create = create()?;
    if !take(&TAKEN, whole(size), limit()) {
        static SAID: std::sync::Once = std::sync::Once::new();
        SAID.call_once(|| tracing::info!(most_mb = limit() >> 20, "tables on the card: their room is taken, the rest is in the PC's memory"));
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
            REFUSED.store(true, Relaxed);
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

    const MB: u64 = 1 << 20;
    const MOST: u64 = 144 * MB;
    const STAY: u64 = 16 * MB;

    /// The looks until one comes to something, with the same figures at each.
    fn until(share: &mut Share, high: u64, taken: u64, small: bool) -> (u32, Step) {
        (1..10_000).find_map(|n| share.look(high, taken, STAY, MOST, small).map(|step| (n, step))).expect("a step")
    }

    #[test]
    fn a_full_window_gets_its_pages_back() {
        let mut share = Share::new();
        for _ in 0..1000 {
            assert_eq!(share.look(0, 102 * MB, STAY, MOST, false), None, "nothing outside: they may take all they may");
        }
        // It lies outside for a moment and comes in by itself.
        for _ in 0..Share::SEEN - 1 {
            assert_eq!(share.look(6 * MB, 102 * MB, STAY, MOST, false), None);
        }
        assert_eq!(share.look(0, 102 * MB, STAY, MOST, false), None);
        // It stays.
        assert_eq!(until(&mut share, 22 * MB, 102 * MB, false), (Share::SEEN, Step::Less));
        assert_eq!(share.limit, 72 * MB, "what lies outside and some to spare");
        assert_eq!(share.look(22 * MB, 72 * MB, STAY, MOST, false), None, "the system is given time");
        assert_eq!(share.look(0, 72 * MB, STAY, MOST, false), Some(Step::Back));
        // They take a little again after a while; it lies outside again, so they give way and wait for longer.
        assert_eq!(until(&mut share, 0, 72 * MB, false), (Share::WAIT - 1, Step::More));
        assert_eq!(share.limit, 80 * MB);
        assert_eq!(until(&mut share, 4 * MB, 80 * MB, false), (Share::SEEN, Step::Less));
        assert_eq!(share.limit, 68 * MB);
        assert_eq!(share.look(0, 68 * MB, STAY, MOST, false), Some(Step::Back));
        assert_eq!(until(&mut share, 0, 68 * MB, false), (2 * Share::WAIT - 1, Step::More));
    }

    #[test]
    fn what_the_window_is_not_to_blame_for_costs_little() {
        let mut share = Share::new();
        let mut taken = 140 * MB;
        for tries in 1..=Share::TRIES {
            let (looks, step) = until(&mut share, 20 * MB, taken, true);
            assert_eq!((looks, step), (if tries == 1 { Share::SEEN_SMALL } else { Share::REST + 1 }, Step::Less));
            assert_eq!(share.limit, taken - 28 * MB);
            taken = share.limit;
        }
        assert_eq!(until(&mut share, 20 * MB, taken, true), (Share::REST + 1, Step::Not));
        assert_eq!(share.limit, u64::MAX, "as before");
        // Nothing for minutes, and for longer the next time.
        for _ in 0..Share::PAUSE - 1 {
            assert_eq!(share.look(20 * MB, 90 * MB, STAY, MOST, true), None);
        }
        assert_eq!(share.pause, 2 * Share::PAUSE);
        assert_eq!(until(&mut share, 20 * MB, 90 * MB, true).1, Step::Less);
        // All given, on a small card that is over its budget anyway: they have it again.
        let mut share = Share::new();
        assert_eq!(until(&mut share, 100 * MB, 60 * MB, true).1, Step::Less);
        assert_eq!(share.limit, STAY);
        assert_eq!(until(&mut share, 100 * MB, STAY, true).1, Step::Not);
        assert_eq!(share.limit, u64::MAX);
    }

    #[test]
    fn while_it_helps_more_is_given() {
        let mut share = Share::new();
        let mut taken = 120 * MB;
        for high in [30, 20, 14, 9] {
            assert_eq!(until(&mut share, high * MB, taken, false).1, Step::Less, "{high} MB outside");
            taken = share.limit;
        }
        assert_eq!(share.look(0, taken, STAY, MOST, false), Some(Step::Back));
    }

    #[test]
    fn with_nothing_left_to_give_nothing_is_said() {
        let mut share = Share::new();
        assert_eq!(until(&mut share, 100 * MB, 60 * MB, false), (Share::SEEN, Step::Less));
        assert_eq!(share.limit, STAY);
        for _ in 0..Share::PAUSE {
            assert_eq!(share.look(100 * MB, STAY, STAY, MOST, false), None);
        }
        assert_eq!(share.limit, STAY, "what helps nobody is not taken back while it lies outside");
        // Calm again: a little at a time, up to all.
        for _ in 0..Share::WAIT * 20 {
            share.look(0, STAY, STAY, MOST, false);
        }
        assert_eq!(share.limit, u64::MAX);
    }
}
