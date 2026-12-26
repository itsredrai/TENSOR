//! Shows the pictures of TENSOR's frame generator ([`crate::lightfg`]): the generated one the moment the card has it, the
//! title's own half a frame later; or up to [`MOST`] generated ones (3x to 6x), at even steps, the title's own last.
//!
//! A card that is busy keeps a queue of work two frames deep. A picture sent to the window on the title's own queue goes
//! behind all of that: on a GTX 1650 it came through 70 to 140 ms after its time, one picture in 1 ms and the next in 45. So
//! while this generator is on the window's pictures leave by a small queue of ours, a direct one of high priority. What
//! DXGI allows decides how (each tried on the card; anything else ends with the device removed, ACCESS_DENIED):
//!
//! - a swap chain's buffer is written only on the queue that presents it, a direct one: no copy queue, no compute queue;
//! - and only while it is the next to be presented: the second picture of a pair goes in after the first one's `Present` call.
//!
//! And what the card does decides when: a list on a second direct queue waits until the packets of the first that are on
//! the card already are through, two or three of them, whatever the priority. For a list sent in the middle of the title's
//! frame that was 2.5 ms with packets of 1 ms and 16 ms with packets of 5. So nothing of ours runs there:
//!
//! 1. At the title's present its queue signals `made` behind the frame and waits for `written`. The title's next frame is
//!    behind that wait, so what the small queue does in between has the card to itself, and it reads the title's picture and
//!    its interface plane where they are, before the title draws into them again: no copies of them are kept.
//! 2. The small queue waits for `made`, generates, puts the generated picture into the window's buffer, with the interface
//!    and the layer's panel over it, presents it, puts the title's own into the next buffer the same way, keeps a copy of it
//!    without the interface for the next pair, and signals `written`. The hand-over costs 0.3 ms beside the work itself.
//! 3. What is left for its time is a `Present` that has no work for the card. A thread ([`pace`]) wakes on `written`, which
//!    is the pair's time zero, and calls it half a frame later: the middle one of the last eight distances between such
//!    moments ([`Forecast`]). The times of the title's calls say nothing here, the processor runs up to a frame ahead.
//! 4. If the title's next frame is done before that (`made` has its number), the picture is shown at once and the next pair
//!    follows: never a picture out of order, never more than one behind.
//!
//! A buffer of the window's that is on the screen, or waits for it, is written only once the screen has the next one: up to
//! a whole refresh later. So nothing the title waits for writes into one ([`ASIDE`]). All pictures of a pair are finished
//! into textures of ours ([`Side::waiting`]) before `written`, and each is copied into the window's buffer right after the
//! `Present` before its own: it has one step to come through beside the title's work. (On a screen of 60 Hz with four
//! pictures to a frame of the title's, all its refreshes taken, the title's queue stood empty for 22 ms of 68 in every
//! second frame while the first two went straight into the window, and for 10 to 12, the work itself, in the others.) What
//! the last list of a pair names is free with `through`. Until there are textures enough the first two pictures go straight
//! into the window as step 2 says, and only those from the third on wait. Of the title's own no more waits than the squares its
//! interface stands in: the rest comes from the copy kept for the next pair ([`OWN_LATE`]).
//!
//! What is asked for is what is made where a picture goes to the screen the moment it is presented: 6x is six to a frame
//! of the title's, also on a screen of 60 Hz that shows no more than parts of them, up to [`MOST_SHOWN`] a second. With
//! VSync, where the system lets no picture tear, and in a window that does not fill its screen (Windows puts it together
//! with the others once a refresh, and holds a buffer until then) there are never more pictures than the screen has refreshes for
//! ([`enough`]), as the title's next frame waits for each and one that is never seen is time taken from the title for
//! nothing.
//!
//! No texture is made on a thread of the title's ([`ahead`]). The set for a grid, a size and a format ([`Set`]) is asked for as
//! soon as the generator is chosen ([`ahead_of`]) or an upscaler dispatch of a new size comes, and until it is there the
//! title's frames are shown as they are. While too few pictures may wait, as many are generated as there is room for; those
//! no frame needed for [`UNNEEDED`] are given back.
//!
//! The title's depth and motion vectors are read where its upscaler has just read them: the first pass is recorded into the
//! title's own list there ([`first`]) and writes into the set. The card runs it behind the `written` of the pair before, so
//! nothing reads there any more what it writes over. By then nobody knows yet which frame will be the one before this on the
//! screen, so it goes by the one dispatched before ([`Chain`]), and where that turns out to be wrong ([`goes_on`]) the frame
//! is shown as it is and the next one begins anew. (`LARP_LIGHT_FIRST=0`: the two are copied, 8 MB a frame at 1120x624 for up
//! to six frames, and the first pass runs with the others.)
//!
//! A frame without inputs (a menu, a loading screen, the map) goes the same way with one picture, shown as soon as it is
//! ready; so does the first after a cut. All `Present` calls and all submissions to the small queue are the thread's, in the
//! title's order; the title's thread records the lists, puts the two fences' steps on its queue and goes on.
//!
//! The swap chain changes hands with `IDXGISwapChain3::ResizeBuffers1`, which names a queue for each buffer and takes 3 ms:
//! the small queue and [`BUFFERS`] buffers when this goes on ([`enter`]), the graphics queue and the count from before when
//! it goes off ([`leave`]). With it off nothing here has any part in a present.
//!
//! The title's queue waits for ours, so nothing may keep the thread from its work: it takes no lock that anybody holds
//! while waiting for the card, and if it ends for a reason it should not, `written` is signalled past every number there
//! will be ([`Open`]).

use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering::Relaxed};
use std::sync::{Arc, Condvar, Mutex, MutexGuard, OnceLock};
use std::time::{Duration, Instant};

use windows::Win32::Foundation::{CloseHandle, HANDLE, HWND, RECT};
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::DXGI_FORMAT;
use windows::Win32::Graphics::Dxgi::{DXGI_PRESENT_ALLOW_TEARING, DXGI_SWAP_CHAIN_FLAG, IDXGISwapChain3};
use windows::Win32::Graphics::Gdi::{
    DEVMODEW, ENUM_CURRENT_SETTINGS, EnumDisplaySettingsW, GetMonitorInfoW, MONITOR_DEFAULTTONEAREST, MONITORINFOEXW,
    MonitorFromWindow,
};
use windows::Win32::System::Threading::{
    CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, CreateEventW, CreateWaitableTimerExW, GetCurrentThread, ResetEvent, SetEvent,
    SetThreadPriority, SetWaitableTimer, THREAD_PRIORITY_HIGHEST, TIMER_ALL_ACCESS, WaitForMultipleObjects,
    WaitForSingleObject,
};
use windows::Win32::UI::WindowsAndMessaging::GetWindowRect;
use windows::core::{IUnknown, Interface, PCWSTR};

use crate::dlssfg::Over;
use crate::host::{Host, HostList, transition};
use crate::lightfg::{self, MADE_REST, PAST_REST, Textures, Told};
use crate::lightover::{self, Kept};

pub(crate) mod ahead;

use ahead::Order;

/// The window's buffers while this is on: one on the screen, and the two of a pair. (With two, the pair's second would go
/// into the one on the screen, and wait for a refresh with the title's queue behind it.)
const BUFFERS: u32 = 3;

/// The most pictures generated to one of the title's (6x).
pub(crate) const MOST: u32 = 5;

/// The lists of a pair: two before `written`, and one for each picture that waits, the title's own among them.
const LISTS: usize = 3 + MOST as usize;

/// Whether all pictures of a pair wait in textures of ours, so that the title never waits for the screen.
/// `LARP_LIGHT_ASIDE=0`: the first two go straight into the window.
static ASIDE: crate::live::Live = crate::live::Live::new("LARP_LIGHT_ASIDE", true);

/// `LARP_LIGHT_IN_PLACE=0`: a picture that waits is made in a texture of the passes' and copied to where it waits, as it was,
/// 8 MB to read and 8 to write on a screen of 1920x1080. It is made where it waits otherwise.
static IN_PLACE: crate::live::Live = crate::live::Live::new("LARP_LIGHT_IN_PLACE", true);

/// `LARP_LIGHT_OWN_LATE=0`: the title's own picture waits whole. It is copied a second time for the next pair, without its
/// interface: otherwise the window gets that copy, and only the squares the interface stands in wait finished and go over it.
/// That is a copy of the whole picture less, and it goes away from in front of the title's next frame.
static OWN_LATE: crate::live::Live = crate::live::Live::new("LARP_LIGHT_OWN_LATE", true);

/// How long anything here waits for the card or the thread before it is taken for dead. (Seconds go by for a frame on a card
/// whose memory is paged in; a removed device ends every wait at once.)
const PATIENCE: Duration = Duration::from_secs(10);

/// A distance between two pairs over this is a pause, not a frame's length.
const PAUSE: Duration = Duration::from_millis(250);

/// How often what was shown is said in the log.
const SAID_EVERY: Duration = Duration::from_secs(180);

/// How often Windows is asked for the screen's refresh rate: the window may go to another screen, or the player set another.
const SCREEN_EVERY: Duration = Duration::from_secs(2);

/// How long a picture that may wait is kept without a frame that needs it.
const UNNEEDED: Duration = Duration::from_secs(60);

/// After so many frames in a row whose first pass went by a frame that was not the one before on the screen, all go by copies.
/// (A title that dispatches its upscaler twice a frame: with copies the last one counts, whatever was before it.)
const MISSES: u32 = 60;

/// Such frames in a row.
static MISSED: AtomicU32 = AtomicU32::new(0);

/// Whether the first pass may run in the title's list.
pub(crate) fn first_fits() -> bool {
    MISSED.load(Relaxed) < MISSES
}

/// A number of `written` past every pair's.
const PAST_ALL: u64 = u64::MAX / 2;

fn held<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(|e| e.into_inner())
}

/// The length of the title's next frame, by the last ones: the middle one of [`Forecast::KEPT`]. A single long frame does
/// not move it. (Of the forecasts tried on 40 000 recorded frames it put the title's picture nearest to the middle
/// between two generated ones: 1.5 ms beside it on average where frames took 43 ms, and half the mean and the last
/// one 1.7.)
struct Forecast {
    lengths: VecDeque<Duration>,
}

impl Forecast {
    const KEPT: usize = 8;

    fn new() -> Forecast {
        Forecast { lengths: VecDeque::new() }
    }

    fn add(&mut self, length: Duration) {
        if length >= PAUSE {
            return;
        }
        if self.lengths.len() == Self::KEPT {
            self.lengths.pop_front();
        }
        self.lengths.push_back(length);
    }

    /// From a pair's first picture to the one `number` behind it, of `of` in all.
    fn part(&self, number: u32, of: u32) -> Duration {
        let mut sorted: Vec<_> = self.lengths.iter().copied().collect();
        sorted.sort_unstable();
        sorted.get(sorted.len() / 2).copied().unwrap_or(Duration::from_millis(32)) * number / of
    }
}

/// The time the title takes for a frame, by the distances between its presents: the mean of the last [`Pace::KEPT`] but the
/// longest and the shortest. (The processor runs up to a frame ahead, so one distance says little: 2 ms and then 140 are two
/// frames of 71. A pause is none of them.)
#[derive(Default)]
struct Pace {
    last: Option<Instant>,
    lengths: VecDeque<Duration>,
}

impl Pace {
    const KEPT: usize = 12;

    fn frame(&mut self, now: Instant) {
        let Some(length) = self.last.replace(now).map(|last| now - last).filter(|&length| length < PAUSE) else { return };
        if self.lengths.len() == Self::KEPT {
            self.lengths.pop_front();
        }
        self.lengths.push_back(length);
    }

    /// `None` until there are enough of them.
    fn length(&self) -> Option<Duration> {
        let count = self.lengths.len() as u32;
        let (least, most) = (self.lengths.iter().min()?, self.lengths.iter().max()?);
        (count >= 4).then(|| (self.lengths.iter().sum::<Duration>() - *least - *most) / (count - 2))
    }
}

/// Whether a picture stays until the screen's next refresh: with VSync, where none may tear, and where Windows puts the window
/// together with others.
fn waits_for_the_screen() -> bool {
    crate::host::vsync_requested()
        || crate::host::present_flags() != DXGI_PRESENT_ALLOW_TEARING
        || !COVERS.load(Relaxed)
}

/// The pictures a second that are enough where none waits for the screen: the highest cap there is to choose. The loading
/// and the menus run at the cap, and six pictures to each of 120 frames a second only heat the card.
const MOST_SHOWN: u32 = 240;

/// How many pictures to generate to a frame of the title's that takes `length`, where none of them waits for the screen: the
/// `most` asked for, as long as there are with the title's own no more than [`MOST_SHOWN`] a second, or than a faster screen
/// of `hz` refreshes shows. `now`: as in [`enough`].
fn enough_unheld(most: u32, length: Duration, hz: u32, now: u32) -> u32 {
    let room = length.as_secs_f64() * f64::from(hz.max(MOST_SHOWN));
    let to = |room: f64| ((room + 0.15) as u32).max(1) - 1;
    now.clamp(to(room - 0.1), to(room + 0.1)).min(most)
}

/// How many pictures to generate to a frame of the title's that takes `length` on a screen of `hz` refreshes a second,
/// `most` being asked for: with the title's own, one for each refresh, and none where the title's come as often as those. On
/// a GTX 1650 with 60 Hz a frame took 58 ms with five of them and 52 with two, and two are what the screen had room for.
/// `now`: the count in use, which a length that goes about a limit does not change.
fn enough(most: u32, length: Duration, hz: u32, now: u32) -> u32 {
    const SLACK: f64 = 0.15;
    if hz == 0 {
        return most;
    }
    let refreshes = length.as_secs_f64() * f64::from(hz);
    // (One more from seven tenths of a refresh on: to show one picture twice now and then looks as even as to miss one, and
    // costs nothing.)
    let to = |refreshes: f64| if refreshes < 1.2 { 0 } else { ((refreshes + 0.3) as u32).max(2) - 1 };
    now.clamp(to(refreshes - SLACK), to(refreshes + SLACK)).min(most)
}

/// The refreshes a second of the screen the window is on, as [`screen_hz`] had it last (0: not known).
static SCREEN_HZ: AtomicU32 = AtomicU32::new(0);

/// Whether the window fills the screen it is on, as [`screen_hz`] had it last.
static COVERS: AtomicBool = AtomicBool::new(true);

fn covers(window: RECT, screen: RECT) -> bool {
    window.left <= screen.left && window.top <= screen.top && window.right >= screen.right && window.bottom >= screen.bottom
}

/// The refreshes a second of the screen `window` is on; 0: not known. Tells [`COVERS`] too. (Not for the title's thread: Windows
/// may take its time.)
fn screen_hz(window: HWND) -> u32 {
    let mut screen = MONITORINFOEXW::default();
    screen.monitorInfo.cbSize = size_of::<MONITORINFOEXW>() as u32;
    let mut mode = DEVMODEW { dmSize: size_of::<DEVMODEW>() as u16, ..Default::default() };
    // SAFETY: plain queries, with structures of the sizes they name; the name is theirs and ends with a 0.
    let known = unsafe {
        GetMonitorInfoW(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), (&raw mut screen).cast()).as_bool()
            && EnumDisplaySettingsW(PCWSTR(screen.szDevice.as_ptr()), ENUM_CURRENT_SETTINGS, &mut mode).as_bool()
    };
    let mut at = RECT::default();
    // SAFETY: a plain query.
    if known && unsafe { GetWindowRect(window, &mut at) }.is_ok() {
        COVERS.store(covers(at, screen.monitorInfo.rcMonitor), Relaxed);
    }
    // (0 and 1 are "the screen's own".)
    if known && mode.dmDisplayFrequency > 1 { mode.dmDisplayFrequency } else { 0 }
}

/// Whether all that is asked for is generated, shown or not (`LARP_LIGHT_ALL=1`, to compare).
fn all_asked() -> bool {
    static ALL: OnceLock<bool> = OnceLock::new();
    *ALL.get_or_init(|| std::env::var_os("LARP_LIGHT_ALL").is_some_and(|v| v == "1"))
}

/// How many pictures of a pair with `each` generated ones wait in textures: all, the title's own too, or (not `aside`) those
/// from the third on.
fn that_wait(each: u32, aside: bool) -> usize {
    match each {
        0 => 0,
        _ if aside => each as usize + 1,
        _ => each as usize - 1,
    }
}

/// The pictures to generate where `each` are wanted and `have` textures are there to wait in, and whether all of the pair
/// wait: only where there are enough for all.
fn that_fit(each: u32, have: usize, aside: bool) -> (u32, bool) {
    let aside = aside && each > 0 && have >= that_wait(each, true);
    (if aside { each } else { each.min(have as u32 + 1) }, aside)
}

/// The pictures of a pair that wait as they will be shown, the title's own last, and when a frame last needed each. The first
/// of them are used first.
struct Waiting<T>(Vec<(T, Instant)>);

impl<T> Waiting<T> {
    /// A frame needs the first `count` now. Those given back, not needed for [`UNNEEDED`].
    fn need(&mut self, count: usize, now: Instant) -> Vec<T> {
        self.0.iter_mut().take(count).for_each(|one| one.1 = now);
        let kept = self.0.iter().rposition(|one| now - one.1 < UNNEEDED).map_or(0, |last| last + 1);
        self.0.drain(kept..).map(|one| one.0).collect()
    }
}

/// How the frames of a set go on from each other, as they were dispatched.
#[derive(Default)]
struct Chain {
    /// The number of the next frame.
    next: usize,
    /// The number of the last one that goes on from none.
    first: usize,
    /// What was told of the last one, if the next can go on from it.
    before: Option<Told>,
}

impl Chain {
    /// A frame's first pass is recorded where it is dispatched: its number, and the frame it goes on from. `cut`: from none.
    fn dispatched(&mut self, told: Told, cut: bool) -> (usize, Option<Told>) {
        let turn = self.next;
        self.next += 1;
        let was = self.before.replace(told).filter(|_| !cut);
        if was.is_none() {
            self.first = turn;
        }
        (turn, was)
    }

    /// The number of a frame whose first pass runs with the others, at its present.
    fn presented(&mut self) -> usize {
        let turn = self.next;
        self.next += 1;
        self.before = None;
        turn
    }

    /// The frame `turn` has not become one that others can go on from: the next to be dispatched begins anew, unless one that
    /// does is on its way.
    fn lost(&mut self, turn: usize) {
        if self.first <= turn {
            self.before = None;
        }
    }
}

/// Whether the frame `turn` goes on from `before`, the last one kept of its set. `recorded`: whether its first pass was
/// recorded as of one that goes on from the frame dispatched before; none if it was not recorded yet. `None`: it was recorded
/// for a frame before that is another, and cannot be used.
fn goes_on(before: Option<usize>, turn: usize, recorded: Option<bool>, reset: bool) -> Option<bool> {
    let behind = !reset && before.is_some_and(|before| before + 1 == turn);
    match recorded {
        None => Some(behind),
        Some(false) => Some(false),
        Some(true) => behind.then_some(true),
    }
}

/// What is to be done with the picture that waits.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Next {
    /// Its time has come.
    Show,
    /// The title's next frame is done, or everything has to be shown now.
    ShowAhead,
    Wait(Duration),
}

fn next(now: Instant, due: Instant, following: bool, hurry: bool) -> Next {
    if now >= due {
        Next::Show
    } else if following || hurry {
        Next::ShowAhead
    } else {
        Next::Wait(due - now)
    }
}

/// The window's buffers a pair goes into: the title's own picture's, behind those of the `generated` ones from `at` on, and
/// the one that is next behind it. Every present takes the next buffer in turn.
fn buffers_of(at: u32, generated: u32) -> (u32, u32) {
    let own = (at + generated) % BUFFERS;
    (own, (own + 1) % BUFFERS)
}

/// How far the generated picture `number` (0 the first shown) of `of` is on the way from the title's newer one to the older.
fn share_of(number: u32, of: u32) -> f32 {
    (of - number) as f32 / (of + 1) as f32
}

/// Of the distances between the pictures shown, in microseconds: under which 5 of 100 are, 50, and over which 5 are.
fn evenness(steps: &mut [u32]) -> [f64; 3] {
    steps.sort_unstable();
    [0.05, 0.5, 0.95].map(|share| {
        let at = (steps.len().saturating_sub(1) as f64 * share).round() as usize;
        steps.get(at).map_or(0.0, |&us| f64::from(us) / 1e3)
    })
}

/// An event of the system's, set by one side and waited for by the other.
struct Event(HANDLE);

// SAFETY: a kernel object's handle, used from any thread.
unsafe impl Send for Event {}
// SAFETY: as above.
unsafe impl Sync for Event {}

impl Event {
    fn new() -> windows::core::Result<Event> {
        // SAFETY: plain creation; the handle is closed on drop.
        unsafe { CreateEventW(None, false, false, None) }.map(Event)
    }

    fn set(&self) {
        // SAFETY: our event.
        let _ = unsafe { SetEvent(self.0) };
    }
}

impl Drop for Event {
    fn drop(&mut self) {
        // SAFETY: our handle, closed once.
        let _ = unsafe { CloseHandle(self.0) };
    }
}

/// Waits until `fence` has `value`; false after [`PATIENCE`]. (A removed device has every fence at its last value.)
fn reached(fence: &ID3D12Fence, value: u64, event: &Event) -> bool {
    let until = Instant::now() + PATIENCE;
    // SAFETY: our fence and event.
    unsafe {
        while fence.GetCompletedValue() < value {
            if Instant::now() >= until || fence.SetEventOnCompletion(value, event.0).is_err() {
                return false;
            }
            let _ = WaitForSingleObject(event.0, 100);
        }
    }
    true
}

/// The lists of one frame of the title's, on their way to the small queue.
struct Pair {
    number: u64,
    /// The passes, and, if the picture they make is shown, the first of those into the window's buffer.
    first: Option<ID3D12GraphicsCommandList>,
    /// The next picture into the window's buffer: the title's own, or the second generated one.
    second: ID3D12GraphicsCommandList,
    /// Those that waited: each into the window's buffer after the `Present` of the one before.
    behind: Vec<ID3D12GraphicsCommandList>,
    /// All of its pictures did: `first` and `second` write into no buffer of the window's.
    aside: bool,
    /// How many of its pictures are generated.
    generated: u32,
    /// The buffer the first picture was recorded into: it has to be the next one when the lists go.
    buffer: u32,
}

// SAFETY: closed lists, touched by one thread at a time.
unsafe impl Send for Pair {}

/// What was shown since the last word of it in the log.
#[derive(Default)]
struct Shown {
    since: Option<Instant>,
    pictures: u64,
    generated: u64,
    ahead: u64,
    dropped: u64,
    /// Between one picture and the next, within pairs that followed each other, in microseconds.
    steps: Vec<u32>,
    /// What the pairs took of the card, in microseconds, and how many were measured.
    card: (f64, u64),
}

/// What the title's thread and [`pace`] have between them.
#[derive(Default)]
struct Line {
    pairs: VecDeque<Pair>,
    /// The pair whose pictures are all presented.
    done: u64,
    /// Show what there is without waiting for its time.
    hurry: bool,
    closing: bool,
    /// Why nothing more can be shown this way.
    broken: Option<String>,
    shown: Shown,
}

struct Session {
    swap_chain: IDXGISwapChain3,
    queue: ID3D12CommandQueue,
    /// The title's frame of that number is finished on the card.
    made: ID3D12Fence,
    /// The title's textures are read, and the pictures of the pair of that number are made.
    written: ID3D12Fence,
    /// The card is through with all lists of the pair of that number.
    through: ID3D12Fence,
    line: Mutex<Line>,
    /// Told when a pair is added or `closing` is set, and when `done` moves.
    moved: Condvar,
    /// Set when `hurry` is.
    wake: Event,
}

// SAFETY: free-threaded host objects; the swap chain is presented by one thread and resized only while that one has
// nothing to do.
unsafe impl Send for Session {}
// SAFETY: as above.
unsafe impl Sync for Session {}

/// Lets the title's queue go when the thread ends, however it does.
struct Open<'a>(&'a Session);

impl Drop for Open<'_> {
    fn drop(&mut self) {
        self.0.let_go();
        let mut line = held(&self.0.line);
        if !line.closing {
            line.broken.get_or_insert_with(|| "the thread that shows its pictures has ended".to_owned());
        }
        drop(line);
        self.0.moved.notify_all();
    }
}

impl Session {
    /// Whatever waits for `written` waits no longer. (Behind what the small queue still has too, whose own signals would
    /// set the fence back.)
    fn let_go(&self) {
        // SAFETY: our queue and fence.
        unsafe {
            for fence in [&self.written, &self.through] {
                let _ = self.queue.Signal(fence, PAST_ALL);
                let _ = fence.Signal(PAST_ALL);
            }
        }
    }

    /// Shows the buffer that is next. `ahead`: before its time, the title's next frame being there. False: it was not shown.
    fn present(&self, generated: bool, ahead: bool) -> bool {
        let _zone = larp_tracy::zone!("frame generation: swap chain Present");
        let (interval, flags) = crate::host::present_params();
        // SAFETY: our swap chain, whose current buffer was written on the queue it presents on.
        let result = unsafe { self.swap_chain.Present(interval, flags) };
        crate::host::presented(result);
        crate::dlssfg::light_shown(generated, ahead);
        let mut line = held(&self.line);
        line.shown.ahead += u64::from(ahead);
        line.shown.pictures += 1;
        line.shown.generated += u64::from(generated);
        if result.is_err() {
            line.broken.get_or_insert_with(|| format!("a present failed ({})", result.message()));
        }
        result.is_ok()
    }

    /// Whether `buffer` is the next to be presented: only then it is written.
    fn is_next(&self, buffer: u32) -> bool {
        // SAFETY: a plain query of our swap chain.
        let is = unsafe { self.swap_chain.GetCurrentBackBufferIndex() } == buffer;
        if !is {
            let why = "the window's buffers are not in the order they were in";
            held(&self.line).broken.get_or_insert_with(|| why.to_owned());
        }
        is
    }

    /// # Safety
    /// A closed list of ours that the card is not running, for the buffer that is next.
    unsafe fn run(&self, list: &ID3D12GraphicsCommandList) {
        if let Ok(list) = list.cast() {
            // SAFETY: as the caller promises.
            unsafe { crate::residency::execute_awaited(&self.queue, &[Some(list)]) };
        }
    }

    fn let_pictures_go(&self, count: u64) {
        crate::dlssfg::light_dropped(count);
        held(&self.line).shown.dropped += count;
    }

    /// The picture behind number `number` of the pair, the one just presented, goes into the next buffer; `shown`: that one
    /// was. False: it did not, and none behind it will.
    fn send_waiting(&self, pair: &Pair, number: u32, shown: bool) -> bool {
        let at = number as usize + 1 - if pair.aside { 0 } else { 2 };
        let Some(list) = pair.behind.get(at) else { return shown };
        let sent = shown && self.is_next((pair.buffer + number + 1) % BUFFERS);
        // SAFETY: our queue, fence and closed list; the swap chain's current buffer is the one it was recorded for.
        unsafe {
            if sent {
                self.run(list);
            }
            if !sent || at + 1 == pair.behind.len() {
                let _ = self.queue.Signal(&self.through, pair.number);
            }
        }
        sent
    }

    /// Sends a pair's lists to the small queue, behind the title's frame, and presents what is to be shown at once. False:
    /// nothing can be shown this way any longer, and the pair was let go.
    fn send(&self, pair: &Pair) -> bool {
        let mut broken = held(&self.line).broken.is_some();
        // Pictures of the pair not presented yet.
        let mut left = 1 + u64::from(pair.generated);
        // SAFETY: our queue, fences and closed lists; the swap chain's current buffer is the one they were recorded for. The
        // title's queue waits for `written` with this pair's number.
        unsafe {
            broken = broken || !self.is_next(pair.buffer);
            let _ = self.queue.Wait(&self.made, pair.number);
            if !broken {
                if let Some(first) = &pair.first {
                    self.run(first);
                }
                if pair.generated > 0 && !pair.aside {
                    broken = !self.present(true, false) || !self.is_next((pair.buffer + 1) % BUFFERS);
                    left -= 1;
                }
                if !broken {
                    self.run(&pair.second);
                }
            }
            let _ = self.queue.Signal(&self.written, pair.number);
            if broken || pair.behind.is_empty() {
                let _ = self.queue.Signal(&self.through, pair.number);
            } else if pair.aside {
                self.run(&pair.behind[0]);
                let shown = self.present(true, false);
                left -= 1;
                broken = !self.send_waiting(pair, 0, shown);
            }
            if !broken && pair.generated == 0 {
                self.present(false, false);
            }
        }
        if broken {
            self.let_pictures_go(left);
        }
        !broken
    }
}

/// The thread: sends the pairs and shows the title's own pictures at their time.
fn pace(session: &Session) {
    crate::host::frame_thread();
    let _open = Open(session);
    // SAFETY: this thread; plain creation of a timer, closed with the event's wrapper.
    let timer = unsafe {
        let _ = SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST);
        CreateWaitableTimerExW(None, None, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS.0).map(Event)
    };
    let (Ok(timer), Ok(following), Ok(there)) = (timer, Event::new(), Event::new()) else { return };
    let mut forecast = Forecast::new();
    // The pair before, if it had two pictures: its number, its time zero and when its last picture was shown.
    let mut before: Option<(u64, Instant, Instant)> = None;
    loop {
        let pair = {
            let mut line = held(&session.line);
            loop {
                if let Some(pair) = line.pairs.pop_front() {
                    break pair;
                }
                if line.closing {
                    return;
                }
                line = session.moved.wait(line).unwrap_or_else(|e| e.into_inner());
            }
        };
        let sent = session.send(&pair);
        if sent && pair.generated > 0 {
            if !reached(&session.written, pair.number, &there) {
                held(&session.line).broken.get_or_insert_with(|| "the card did not come to its pictures".to_owned());
            }
            let zero = Instant::now();
            let last = before.filter(|b| b.0 + 1 == pair.number);
            if let Some((_, was, _)) = last {
                forecast.add(zero - was);
            }
            // SAFETY: our fence and event.
            let _ = unsafe {
                let _ = ResetEvent(following.0);
                session.made.SetEventOnCompletion(pair.number + 1, following.0)
            };
            let wait_until = |due: Instant| loop {
                // SAFETY: our fence.
                let there = unsafe { session.made.GetCompletedValue() } > pair.number;
                // (A statement of its own: in the `match` below the lock would be held until the picture is due, and the
                // title's present waits for it.)
                let hurry = held(&session.line).hurry;
                match next(Instant::now(), due, there, hurry) {
                    Next::Show => break false,
                    Next::ShowAhead => break true,
                    // SAFETY: our handles; a time from now is negative, in 100 ns.
                    Next::Wait(left) => unsafe {
                        let at = -i64::try_from(left.as_nanos() / 100).unwrap_or(i64::MAX);
                        let _ = SetWaitableTimer(timer.0, &at, 0, None, None, false);
                        let _ = WaitForMultipleObjects(&[timer.0, following.0, session.wake.0], false, 1000);
                    },
                }
            };
            if let Some((_, _, own)) = last {
                held(&session.line).shown.steps.push((zero - own).as_micros() as u32);
            }
            // The pictures behind the first, the title's own last.
            let mut at = zero;
            for number in 1..=pair.generated {
                let ahead = wait_until(zero + forecast.part(number, pair.generated + 1));
                let shown = Instant::now();
                let mut there = session.present(number < pair.generated, ahead);
                if number < pair.generated {
                    there = session.send_waiting(&pair, number, there);
                }
                held(&session.line).shown.steps.push((shown - at).as_micros() as u32);
                at = shown;
                if !there {
                    session.let_pictures_go(u64::from(pair.generated - number));
                    break;
                }
            }
            before = Some((pair.number, zero, at));
        } else {
            before = None;
        }
        held(&session.line).done = pair.number;
        session.moved.notify_all();
    }
}

/// A list of ours and its allocator.
struct OwnList {
    allocator: ID3D12CommandAllocator,
    list: ID3D12GraphicsCommandList,
}

impl OwnList {
    fn new(device: &ID3D12Device) -> windows::core::Result<OwnList> {
        // SAFETY: plain object creation.
        unsafe {
            let allocator: ID3D12CommandAllocator = device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT)?;
            let list: ID3D12GraphicsCommandList = device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &allocator, None)?;
            list.Close()?;
            Ok(OwnList { allocator, list })
        }
    }

    fn record(&self, record: impl FnOnce(&ID3D12GraphicsCommandList)) -> windows::core::Result<()> {
        // SAFETY: the caller has seen the list's last run finish.
        unsafe {
            self.allocator.Reset()?;
            self.list.Reset(&self.allocator, None)?;
            record(&self.list);
            self.list.Close()
        }
    }
}

/// The lists of a pair, used again once the card is through with it.
struct Slot {
    lists: [OwnList; LISTS],
    sent: u64,
    /// Its passes were timed, and not read yet.
    timed: bool,
}

/// Slots whose time on the card is taken.
const TIMED: usize = 4;

/// The card's clock around a pair's work.
struct Clock {
    queries: ID3D12QueryHeap,
    read: ID3D12Resource,
    ticks: f64,
}

impl Clock {
    fn new(device: &ID3D12Device, queue: &ID3D12CommandQueue) -> Option<Clock> {
        // SAFETY: plain creation and a query of our queue.
        unsafe {
            let ticks = queue.GetTimestampFrequency().ok().filter(|&f| f > 0)? as f64;
            let mut queries: Option<ID3D12QueryHeap> = None;
            let desc = D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: 2 * TIMED as u32, NodeMask: 0 };
            device.CreateQueryHeap(&desc, &mut queries).ok()?;
            let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_READBACK, ..Default::default() };
            let desc = D3D12_RESOURCE_DESC {
                Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
                Width: 16 * TIMED as u64,
                Height: 1,
                DepthOrArraySize: 1,
                MipLevels: 1,
                SampleDesc: windows::Win32::Graphics::Dxgi::Common::DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
                ..Default::default()
            };
            let mut read: Option<ID3D12Resource> = None;
            device
                .CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &desc, D3D12_RESOURCE_STATE_COPY_DEST, None, &mut read)
                .ok()?;
            let read = read?;
            crate::hostmem::committed(crate::hostmem::Pool::FrameGen, &heap, &read);
            Some(Clock { queries: queries?, read, ticks })
        }
    }

    fn mark(&self, list: &ID3D12GraphicsCommandList, slot: usize, end: bool) {
        let at = 2 * slot as u32;
        // SAFETY: an open list; queries of ours for a slot no list in flight uses.
        unsafe {
            list.EndQuery(&self.queries, D3D12_QUERY_TYPE_TIMESTAMP, at + u32::from(end));
            if end {
                list.ResolveQueryData(&self.queries, D3D12_QUERY_TYPE_TIMESTAMP, at, 2, &self.read, 16 * slot as u64);
            }
        }
    }

    /// The microseconds between the two marks of a slot whose lists have run.
    fn took(&self, slot: usize) -> Option<f64> {
        let range = D3D12_RANGE { Begin: 16 * slot, End: 16 * slot + 16 };
        let mut data = std::ptr::null_mut();
        // SAFETY: our buffer, mapped for the range read; the card has written it.
        let [a, b] = unsafe {
            self.read.Map(0, Some(&range), Some(&mut data)).ok()?;
            let stamps = data.cast::<[u64; 2]>().add(slot).read();
            self.read.Unmap(0, Some(&D3D12_RANGE { Begin: 0, End: 0 }));
            stamps
        };
        Some(b.checked_sub(a)? as f64 / self.ticks * 1e6)
    }
}

/// The programs, the grid, the size and format of the pictures, and how many are made at once: what a set is made for.
type Key = (lightfg::Which, [u32; 2], [u32; 2], DXGI_FORMAT, usize);
/// A picture's size and format.
type Picture = ([u32; 2], DXGI_FORMAT);

/// The textures of the passes, and the frames that went through them.
struct Set {
    textures: Textures,
    chain: Mutex<Chain>,
}

impl Set {
    fn fits(&self, (which, grid, shown, format, at_once): Key) -> bool {
        self.textures.fit(which, grid, shown, format, at_once)
    }

    /// It makes such pictures as well, in more goes or by other programs: the one in use goes on until the one for `key` is there.
    fn serves(&self, (_, grid, shown, format, _): Key) -> bool {
        self.textures.serve(grid, shown, format)
    }
}

/// What the title's dispatches and its presents have between them.
struct Now {
    /// The title's picture as it was presented last; none while the generator is off.
    picture: Option<Picture>,
    /// The newest set.
    set: Option<Arc<Set>>,
}

/// Its lock is taken ahead of those of [`SETS`] and [`PICTURES`], behind that of [`SIDE`], and for a moment only.
static NOW: Mutex<Now> = Mutex::new(Now { picture: None, set: None });
/// The sets, and the pictures that may wait, as they are made.
static SETS: Mutex<Order<Key, Set>> = Mutex::new(Order::new());
static PICTURES: Mutex<Order<Picture, ID3D12Resource>> = Mutex::new(Order::new());

/// The pictures asked for to a frame of the title's.
static ASKED: AtomicU32 = AtomicU32::new(1);

/// What the set has to be for, of a title that draws at `drawn` and pictures such as `picture`.
fn key_of(drawn: [u32; 2], picture: Picture) -> Key {
    let which = lightfg::which();
    (which, lightfg::grid(which, drawn), picture.0, picture.1, which.at_once(ASKED.load(Relaxed)))
}

/// The set for `key`, if it is there; if not it is made, where it is the `newest` size that asks, and the one in use goes on
/// meanwhile where it can.
fn set_of(key: Key, newest: bool) -> Option<Arc<Set>> {
    let mut now = held(&NOW);
    // (Asked by one that came too late: the generator is off, or its pictures are others.)
    if now.picture != Some((key.2, key.3)) {
        return None;
    }
    let there = now.set.as_ref().filter(|set| set.fits(key)).cloned();
    if there.is_some() {
        if newest && let Some(other) = held(&SETS).only(key) {
            ahead::let_go(vec![Box::new(other)]);
        }
        return there;
    }
    let made = held(&SETS).take(key);
    if let Some(made) = made {
        let made = Arc::new(made);
        // (The last share of one no frame has gone through yet may be this: its 50 to 100 MB are not let go of here.)
        if let Some(old) = now.set.replace(made.clone()) {
            ahead::let_go(vec![Box::new(old)]);
        }
        return Some(made);
    }
    if newest {
        ahead::ask(&SETS, key, "its textures", move || make_set(key));
    }
    now.set.as_ref().filter(|set| set.serves(key)).cloned()
}

fn make_set((which, grid, shown, format, at_once): Key) -> Result<Set, String> {
    let host = crate::host::host().ok_or("there is no card")?;
    let began = Instant::now();
    let textures = Textures::new(&host.device, which, grid, shown, format, at_once).map_err(|e| e.to_string())?;
    let [small, pictures] = lightfg::bytes(which, grid, shown, format, at_once);
    tracing::info!(
        grid = format_args!("{}x{}", grid[0], grid[1]),
        shown = format_args!("{}x{} format {}", shown[0], shown[1], format.0),
        at_once,
        kb = small >> 10,
        pictures_kb = pictures >> 10,
        ms = began.elapsed().as_millis() as u64,
        "TENSOR frame generation: its textures are made"
    );
    Ok(Set { textures, chain: Mutex::default() })
}

/// The generator is chosen, and the title presents a `picture` in a `window`, its upscaler drawing at `drawn`, if that is
/// known: what will be needed is made, if it is not there. `planes`: something lies over the picture. `each`: the pictures asked
/// for to a frame.
pub(crate) fn ahead_of(drawn: Option<[u32; 2]>, picture: Picture, window: [u32; 2], planes: bool, each: u32) {
    // (A stretched picture is shown as it is.)
    if picture.0 != window {
        return;
    }
    ASKED.store(each.clamp(1, MOST), Relaxed);
    let first = held(&NOW).picture.replace(picture).is_none();
    if first && planes {
        lightover::ahead(window);
    }
    if let Some(drawn) = drawn {
        set_of(key_of(drawn, picture), true);
    }
}

/// The generator is off or not chosen any more: nothing is kept for it. What is being made then is thrown away.
pub(crate) fn forget() {
    let mut gone: Vec<Box<dyn std::any::Any + Send>> = Vec::new();
    {
        let mut now = held(&NOW);
        if now.picture.take().is_none() {
            return;
        }
        if let Some(set) = now.set.take() {
            gone.push(Box::new(set));
        }
        if let Some(set) = held(&SETS).forget() {
            gone.push(Box::new(set));
        }
        if let Some(picture) = held(&PICTURES).forget() {
            gone.push(Box::new(picture));
        }
    }
    lightover::forget();
    ahead::let_go(gone);
}

/// A frame whose first pass runs in the title's list.
pub(crate) struct First {
    set: Arc<Set>,
    turn: usize,
    /// It goes on from the frame dispatched before.
    follows: bool,
}

/// Records the first pass into `list`, a list of the title's for the graphics queue, where the title's `depth` and `vectors`
/// are readable by compute programs; it leaves another root signature, pipeline and descriptor heap set. `None`: nothing was
/// recorded, there is no set for this size yet, and the frame is shown as it is.
pub(crate) fn first(
    host: &Host,
    list: &HostList,
    depth: &ID3D12Resource,
    vectors: &ID3D12Resource,
    told: &Told,
    cut: bool,
) -> Option<First> {
    let picture = held(&NOW).picture;
    let set = set_of(key_of(told.drawn, picture?), true)?;
    let (turn, was) = held(&set.chain).dispatched(*told, cut);
    crate::cardzones::own(list, "layer: frame generation, its first pass");
    let title = Some((depth, vectors));
    let made = &set.textures.made;
    if !lightfg::record(&host.device, &list.list, &set.textures, title, None, told, was.as_ref(), &[0.0], turn, false, &[made]) {
        return None;
    }
    list.hold(Box::new(set.clone()));
    Some(First { set, turn, follows: was.is_some() })
}

/// The title's side: what its presenting thread has.
struct Side {
    session: Arc<Session>,
    thread: Option<std::thread::JoinHandle<()>>,
    /// The size and format of the window's buffers.
    window: ([u32; 2], DXGI_FORMAT),
    /// The number of the last pair handed over.
    number: u64,
    /// The buffer that is next when all pairs so far are shown.
    buffer: u32,
    slots: Vec<Slot>,
    clock: Option<Clock>,
    /// The set the last frame with inputs went through.
    set: Option<Arc<Set>>,
    /// The pictures that go into the window when the title has long drawn over its own, and their size and format.
    waiting: Waiting<ID3D12Resource>,
    waiting_of: Option<Picture>,
    pace: Pace,
    /// When the screen was asked for its refresh rate ([`SCREEN_HZ`]).
    screen_asked: Option<Instant>,
    /// The pictures generated to a frame now, and the most asked for.
    each: (u32, u32),
    /// The frame before and its number in `set`, if the older picture there is its.
    was: Option<(Told, usize)>,
    /// The interface of the frame before, for the pictures between.
    interface: Option<Kept>,
    /// Things the lists name, each until the card is through with the pair of that number.
    retiring: Vec<(u64, Box<dyn std::any::Any + Send>)>,
    /// Sets and pictures of ours given up, likewise; the generator's own thread lets go of them.
    replaced: Vec<(u64, Box<dyn std::any::Any + Send>)>,
    /// A fence of ours for "this queue has nothing left", and its last value.
    idle: (ID3D12Fence, u64),
    event: Event,
}

// SAFETY: host objects that are free-threaded, used under the lock of [`SIDE`].
unsafe impl Send for Side {}

static SIDE: Mutex<Option<Side>> = Mutex::new(None);
/// Whether [`SIDE`] is there, read without its lock.
static ON: AtomicBool = AtomicBool::new(false);

/// Whether the window's pictures leave this way.
pub(crate) fn on() -> bool {
    ON.load(Relaxed)
}

/// The title's depth and motion vectors of a frame.
pub(crate) enum Source {
    /// Copies of them.
    Copies {
        depth: ID3D12Resource,
        vectors: ID3D12Resource,
        /// Whatever keeps the two until the card has read them.
        keep: Box<dyn std::any::Any + Send>,
    },
    /// What the first pass made of them.
    First(First),
}

/// What the upscaler's dispatch gave of the frame that is presented.
pub(crate) struct Inputs {
    pub from: Source,
    pub told: Told,
    /// A cut: nothing before this frame counts.
    pub reset: bool,
}

/// Takes the window's swap chain over. The caller holds the presenter and no buffer of it.
pub(crate) fn enter(host: &Host, swap_chain: &IDXGISwapChain3, window: ([u32; 2], DXGI_FORMAT)) -> Result<(), String> {
    let failed = |what: &'static str| move |e: windows::core::Error| format!("{what} ({e})");
    let device = &host.device;
    // SAFETY: plain object creation.
    let (queue, made, written, through, idle) = unsafe {
        let desc = D3D12_COMMAND_QUEUE_DESC {
            Type: D3D12_COMMAND_LIST_TYPE_DIRECT,
            Priority: D3D12_COMMAND_QUEUE_PRIORITY_HIGH.0,
            ..Default::default()
        };
        let queue: ID3D12CommandQueue = device.CreateCommandQueue(&desc).map_err(failed("no queue for its pictures"))?;
        let _ = queue.SetName(windows::core::w!("larp-light-present"));
        let fence = || device.CreateFence::<ID3D12Fence>(0, D3D12_FENCE_FLAG_NONE).map_err(failed("no fence"));
        (queue, fence()?, fence()?, fence()?, fence()?)
    };
    let session = Arc::new(Session {
        swap_chain: swap_chain.clone(),
        queue,
        made,
        written,
        through,
        line: Mutex::default(),
        moved: Condvar::new(),
        wake: Event::new().map_err(failed("no event"))?,
    });
    let mut side = Side {
        clock: Clock::new(device, &session.queue),
        session,
        thread: None,
        window,
        number: 0,
        buffer: 0,
        slots: Vec::new(),
        set: None,
        waiting: Waiting(Vec::new()),
        waiting_of: None,
        pace: Pace::default(),
        screen_asked: None,
        each: (1, 1),
        was: None,
        interface: None,
        retiring: Vec::new(),
        replaced: Vec::new(),
        idle: (idle, 0),
        event: Event::new().map_err(failed("no event"))?,
    };
    // Presents sent ahead hold the window's buffers until they have run.
    crate::host::settle_now(crate::host::WHY_SYNC);
    side.quiet(host)?;
    side.buffers(host, BUFFERS, window, true).map_err(failed("the window's buffers did not change their queue"))?;
    let session = side.session.clone();
    let thread = std::thread::Builder::new().name("larp-light-pacer".into()).spawn(move || pace(&session));
    match thread {
        Ok(thread) => side.thread = Some(thread),
        Err(e) => {
            let _ = side.buffers(host, crate::host::buffers(), window, false);
            return Err(format!("no thread for its pictures ({e})"));
        }
    }
    *held(&SIDE) = Some(side);
    ON.store(true, Relaxed);
    host.log_video_memory("right after TENSOR frame generation took the window's buffers");
    Ok(())
}

/// Gives the swap chain back to the graphics queue; every picture handed over is shown first. The caller holds the
/// presenter and no buffer of the swap chain.
pub(crate) fn leave(host: &Host) {
    let Some(mut side) = held(&SIDE).take() else { return };
    ON.store(false, Relaxed);
    forget();
    if let Err(why) = side.drain() {
        tracing::warn!("TENSOR frame generation: {why}, its last pictures are let go");
    }
    {
        let mut line = held(&side.session.line);
        line.closing = true;
        line.hurry = true;
    }
    side.session.moved.notify_all();
    side.session.wake.set();
    if let Some(thread) = side.thread.take() {
        let until = Instant::now() + PATIENCE;
        while !thread.is_finished() && Instant::now() < until {
            std::thread::sleep(Duration::from_micros(200));
        }
        side.session.let_go();
        if thread.is_finished() {
            let _ = thread.join();
        }
    }
    if let Err(why) = side.quiet(host) {
        tracing::warn!("TENSOR frame generation: {why}");
    }
    side.say("off");
    if let Err(e) = side.buffers(host, crate::host::buffers(), side.window, false) {
        tracing::error!(error = %e, "TENSOR frame generation: the window's buffers did not go back to the graphics queue");
    }
    // (The lists are through: the textures and what they read are let go with this, the large ones on a thread of their own.)
    let mut large: Vec<_> = side.replaced.drain(..).map(|(_, thing)| thing).collect();
    large.push(Box::new((side.set.take(), side.waiting.0.drain(..).collect::<Vec<_>>(), side.interface.take())));
    drop(side);
    ahead::let_go(large);
    host.log_video_memory("right after TENSOR frame generation gave the window's buffers back");
}

/// The swap chain's buffers are about to be made again: every picture is shown and nothing of ours names a buffer.
pub(crate) fn before_resize(host: &Host) {
    let mut side = held(&SIDE);
    let Some(side) = side.as_mut() else { return };
    let quiet = side.drain().and_then(|()| side.quiet(host));
    if let Err(why) = quiet {
        tracing::warn!("TENSOR frame generation: before the window's buffers are made again: {why}");
    }
    side.nothing_before();
}

/// Makes the buffers again for another size or format, on the queue they are on; `None` if they are not ours.
pub(crate) fn resize(host: &Host, width: u32, height: u32, format: DXGI_FORMAT) -> Option<windows::core::Result<()>> {
    let mut side = held(&SIDE);
    let side = side.as_mut()?;
    Some(side.buffers(host, BUFFERS, ([width, height], format), true))
}

/// The title presents `shown`, its picture of `size`, with the planes `over` it, in a window of `window` and `format`: it
/// is handed over, with `each` generated ones (1 to [`MOST`]) before it where `inputs` allow. `Err`: nothing was handed over, and nothing will.
#[allow(clippy::too_many_arguments)]
pub(crate) fn present(
    host: &Host,
    shown: &crate::resource::HostTexture,
    over: &[Over],
    size: [u32; 2],
    window: [u32; 2],
    format: DXGI_FORMAT,
    inputs: Option<Inputs>,
    each: u32,
) -> Result<(), String> {
    let mut side = held(&SIDE);
    let Some(side) = side.as_mut() else { return Err("it was not on".to_owned()) };
    if let Some(why) = held(&side.session.line).broken.clone() {
        return Err(why);
    }
    side.reap();
    side.window = (window, format);
    let each = side.count(each.clamp(1, MOST));
    // The passes write a picture of the window's size: a stretched one is shown as it is.
    let taken = inputs.and_then(|inputs| side.take_up(inputs, (size, format), size == window && each > 0));
    if taken.is_none() {
        side.nothing_before();
    }
    let was = taken.as_ref().and_then(|taken| taken.was);
    let (generated, aside) = side.room_for((size, format), if taken.is_some() { each } else { 0 }, was.is_some());
    // The first pictures of the pair, those that go straight into the window's buffers.
    let straight = if aside { 0 } else { 2 };
    if taken.is_some() && !over.is_empty() && side.interface.is_none() {
        lightover::ahead(window);
    }
    let number = side.number + 1;
    let (own_into, next) = buffers_of(side.buffer, generated);
    let back = |index: u32| {
        // SAFETY: our swap chain; the buffer is let go when the lists are recorded.
        unsafe { side.session.swap_chain.GetBuffer::<ID3D12Resource>(index) }.map_err(|e| format!("no buffer of the window's ({e})"))
    };
    // (Those that wait go in by a list of their own each.)
    let mut made_backs = Vec::new();
    for number in 0..generated.min(straight) {
        made_backs.push(back((side.buffer + number) % BUFFERS)?);
    }
    let own_back = back(own_into)?;
    let mut later_backs = Vec::new();
    for number in straight..=generated {
        later_backs.push(back((side.buffer + number) % BUFFERS)?);
    }
    let at = side.slot(&host.device)?;
    let slot = &side.slots[at];
    let clock = side.clock.as_ref().filter(|_| at < TIMED && generated > 0);
    let whole = size == window;
    let mut panels = Vec::new();
    let failed = |e: windows::core::Error| format!("a list of ours did not record ({e})");
    let access = |seen| if seen { crate::barriers::ACCESS_SHADER_RESOURCE } else { crate::barriers::ACCESS_COPY_SOURCE };
    let bracket = |picture: u32, planes: bool| {
        let (mut read, mut unread) = crate::barriers::bracket(shown, picture);
        for plane in over.iter().filter(|_| planes) {
            let (there, from) = crate::barriers::bracket(plane.0, crate::barriers::ACCESS_SHADER_RESOURCE);
            read.extend(there);
            unread.extend(from);
        }
        (read, unread)
    };
    // The picture made into a buffer of the window's, with the interface of its time.
    // SAFETY (of its calls): an open list of ours; the made picture in the state the passes leave it in, and left in it.
    let show_made = |list: &ID3D12GraphicsCommandList,
                     made: &ID3D12Resource,
                     back: &ID3D12Resource,
                     between: Option<(&Kept, Option<f32>)>,
                     panels: &mut Vec<_>| unsafe {
        list.ResourceBarrier(&[transition(made, MADE_REST, D3D12_RESOURCE_STATE_COPY_SOURCE)]);
        finish(host, list, (back, D3D12_RESOURCE_STATE_PRESENT), Some((made, format, true)), window, format, over, between, panels);
        list.ResourceBarrier(&[transition(made, D3D12_RESOURCE_STATE_COPY_SOURCE, MADE_REST)]);
    };
    // The pictures that wait, the title's own last.
    let waiting = &side.waiting.0[..that_wait(generated, aside)];
    let in_place = aside && IN_PLACE.on();
    // The second is made last: where they are not made in place it stays where it was made until the next list shows it.
    let order: Vec<u32> = std::iter::once(0).chain(2..generated).chain((generated > 1).then_some(1)).collect();
    let mut passes = true;
    if let (Some(Taken { from, told, turn, .. }), Some(set)) = (&taken, &side.set) {
        let (textures, title) = (&set.textures, match from {
            Source::Copies { depth, vectors, .. } => Some((depth, vectors)),
            Source::First(_) => None,
        });
        let recorded = slot.lists[0].record(|list| {
            if let Some(clock) = clock {
                clock.mark(list, at, false);
            }
            let (read, unread) = bracket(access(true), true);
            crate::barriers::record_textures(list, &read);
            lightover::keep(host, list, &mut side.interface, over, window, format, generated > 0);
            // (The title's textures are all read in this list: the other pictures are made here too, and shown later.)
            // (Several go at once only where each has a texture of its own to go into.)
            for (at, numbers) in order.chunks(if in_place { textures.at_once } else { 1 }).enumerate() {
                let shares: Vec<f32> = numbers.iter().map(|&number| share_of(number, generated.max(1))).collect();
                let into: Vec<Option<&ID3D12Resource>> = numbers
                    .iter()
                    .map(|&number| match number {
                        // (No older frame: only what the next one reads is written.)
                        _ if generated == 0 => None,
                        1 if !in_place => None,
                        _ if number < straight => made_backs.first(),
                        _ => waiting.get((number - straight) as usize).map(|one| &one.0),
                    })
                    .collect();
                let places: Vec<_> = into.iter().map(|into| into.filter(|_| in_place)).collect();
                for place in places.iter().flatten() {
                    // SAFETY: an open list of ours; the picture as the last list that named it left it.
                    unsafe { list.ResourceBarrier(&[transition(place, D3D12_RESOURCE_STATE_PRESENT, MADE_REST)]) };
                }
                let made: Vec<&ID3D12Resource> = places.iter().map(|place| place.unwrap_or(&textures.made)).collect();
                passes &= lightfg::record(
                    &host.device,
                    list,
                    textures,
                    title,
                    Some(&shown.texture),
                    told,
                    was.as_ref(),
                    &shares,
                    *turn,
                    at != 0,
                    &made,
                );
                for (((place, into), made), share) in places.iter().zip(&into).zip(&made).zip(&shares) {
                    let between = side.interface.as_ref().map(|kept| (kept, Some(*share)));
                    match (*place, *into) {
                        // SAFETY: an open list of ours; the picture in the state the passes leave it in.
                        (Some(place), _) => unsafe {
                            finish(host, list, (place, MADE_REST), None, window, format, over, between, &mut panels);
                        },
                        (None, Some(into)) => show_made(list, made, into, between, &mut panels),
                        (None, None) => {}
                    }
                }
            }
            crate::barriers::record_textures(list, &unread);
        });
        recorded.map_err(failed)?;
        if !passes {
            return Err("its programs are not there".to_owned());
        }
    }
    // (What is kept is of this very frame only if the list before was recorded.)
    let kept = side.interface.as_ref().filter(|_| taken.is_some());
    let past = side.set.as_ref().filter(|_| taken.is_some()).map(|set| &set.textures.past);
    // The title's own where it waits in squares: what they are, and the picture the rest of it comes from.
    let squares = kept.filter(|_| OWN_LATE.on() && aside && whole && !waiting.is_empty());
    let squares = squares.and_then(|kept| lightover::squares(host, kept, over, window, format)).zip(past);
    let recorded = slot.lists[1].record(|list| {
        let (read, unread) = bracket(access(!whole), true);
        crate::barriers::record_textures(list, &read);
        // SAFETY: an open list of ours; the title's picture readable as `finish` reads it; our own older picture in its
        // state of rest, and left in it.
        unsafe {
            let second = if aside { waiting.get(1).filter(|_| generated > 1).map(|one| &one.0) } else { made_backs.get(1) };
            let second = second.filter(|_| !in_place);
            if let (Some(back), Some(set)) = (second, &side.set) {
                let between = side.interface.as_ref().map(|kept| (kept, Some(share_of(1, generated))));
                show_made(list, &set.textures.made, back, between, &mut panels);
            }
            let own = waiting.last().map_or(&own_back, |one| &one.0);
            let kept = kept.map(|kept| (kept, None));
            if squares.is_none() {
                let source = Some((&shown.texture, format, whole));
                finish(host, list, (own, D3D12_RESOURCE_STATE_PRESENT), source, window, format, over, kept, &mut panels);
            }
            if let Some(past) = past {
                list.ResourceBarrier(&[transition(past, PAST_REST, D3D12_RESOURCE_STATE_COPY_DEST)]);
                list.CopyResource(past, &shown.texture);
                list.ResourceBarrier(&[transition(past, D3D12_RESOURCE_STATE_COPY_DEST, PAST_REST)]);
            }
            if let Some((squares, past)) = &squares {
                let (rest, read, to) = (D3D12_RESOURCE_STATE_PRESENT, D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE, D3D12_RESOURCE_STATE_RENDER_TARGET);
                list.ResourceBarrier(&[transition(past, PAST_REST, read), transition(own, rest, to)]);
                squares.record(host, list, own, (past, format));
                lay(host, list, own, window, format, over, kept);
                list.ResourceBarrier(&[transition(past, read, PAST_REST), transition(own, to, rest)]);
            }
        }
        crate::barriers::record_textures(list, &unread);
        if let Some(clock) = clock {
            clock.mark(list, at, true);
        }
    });
    recorded.map_err(failed)?;
    let of_all = waiting.len();
    for (number, (((waiting, _), back), own)) in waiting.iter().zip(&later_backs).zip(&slot.lists[2..]).enumerate() {
        let squares = squares.as_ref().filter(|_| number + 1 == of_all);
        // (Where not all of it waits the rest is in the picture kept for the next pair.)
        let (whole, whole_rest) = squares.map_or((waiting, D3D12_RESOURCE_STATE_PRESENT), |(_, past)| (*past, PAST_REST));
        let recorded = own.record(|list| {
            let (rest, from, to) = (D3D12_RESOURCE_STATE_PRESENT, D3D12_RESOURCE_STATE_COPY_SOURCE, D3D12_RESOURCE_STATE_COPY_DEST);
            // SAFETY: an open list of ours; all of the window's size and format, in the state `finish` or a present leaves them
            // in, and left in it. The next pair, which writes over what is read here, goes to the same queue behind this list.
            unsafe {
                list.ResourceBarrier(&[transition(whole, whole_rest, from), transition(back, rest, to)]);
                list.CopyResource(back, whole);
                let Some((squares, _)) = squares else {
                    list.ResourceBarrier(&[transition(whole, from, whole_rest), transition(back, to, rest)]);
                    return;
                };
                let (read, target) = (D3D12_RESOURCE_STATE_PIXEL_SHADER_RESOURCE, D3D12_RESOURCE_STATE_RENDER_TARGET);
                list.ResourceBarrier(&[
                    transition(whole, from, whole_rest),
                    transition(waiting, rest, read),
                    transition(back, to, target),
                ]);
                squares.record(host, list, back, (waiting, format));
                list.ResourceBarrier(&[transition(waiting, read, rest)]);
                // (The layer's panel stands where it likes, and goes over it here.)
                finish(host, list, (back, target), None, window, format, &[], None, &mut panels);
            }
        });
        recorded.map_err(failed)?;
    }
    let pair = Pair {
        number,
        first: taken.is_some().then(|| slot.lists[0].list.clone()),
        second: slot.lists[1].list.clone(),
        behind: slot.lists[2..].iter().take(waiting.len()).map(|own| own.list.clone()).collect(),
        aside,
        generated,
        buffer: side.buffer,
    };
    // From here on the title's queue waits for the pair: it has to come.
    host.hand_over(&side.session.made, &side.session.written, number).map_err(|e| format!("the graphics queue took no fence ({e})"))?;
    held(&side.session.line).pairs.push_back(pair);
    side.session.moved.notify_all();
    for plane in over {
        crate::resource::interface_read(plane.0);
    }
    let timed = clock.is_some();
    let slot = &mut side.slots[at];
    (slot.sent, slot.timed) = (number, timed);
    side.number = number;
    side.buffer = next;
    // What the lists name: the title may let its textures go before the small queue has read them.
    let named: Vec<ID3D12Resource> = std::iter::once(&shown.texture).chain(over.iter().map(|p| &p.0.texture)).cloned().collect();
    side.retiring.push((number, Box::new((named, panels, side.set.clone(), side.interface.clone()))));
    if let Some(taken) = taken {
        side.was = Some((taken.told, taken.turn));
        if let Source::Copies { keep, .. } = taken.from {
            side.retiring.push((number, keep));
        }
    }
    side.say_now_and_then();
    Ok(())
}

/// Puts `source` (the picture, the format it is read in, whether it has the window's size; none: it is in `back` already) into
/// `back`, a buffer of the window's or one like it and the state it is in, with the planes and the layer's panel over it, and
/// leaves `back` as a present wants it. `between`: the interface as it was kept of this pair, and how far the picture is on
/// the way to the older frame, if it is not the title's own.
///
/// # Safety
/// An open list; `source` readable by a copy where it has the window's size and by a pixel shader where not, the planes by
/// a pixel shader.
#[allow(clippy::too_many_arguments)]
unsafe fn finish(
    host: &Host,
    list: &ID3D12GraphicsCommandList,
    (back, mut state): (&ID3D12Resource, D3D12_RESOURCE_STATES),
    source: Option<(&ID3D12Resource, DXGI_FORMAT, bool)>,
    window: [u32; 2],
    format: DXGI_FORMAT,
    over: &[Over],
    between: Option<(&Kept, Option<f32>)>,
    panels: &mut Vec<ID3D12Resource>,
) {
    let mut to = |next: D3D12_RESOURCE_STATES| {
        if state != next {
            // SAFETY: the caller's open list; the buffer in the state this list left it in.
            unsafe { list.ResourceBarrier(&[transition(back, state, next)]) };
            state = next;
        }
    };
    if let Some((picture, _, true)) = source {
        to(D3D12_RESOURCE_STATE_COPY_DEST);
        // SAFETY: as the caller promises: the same size and family of formats.
        unsafe { list.CopyResource(back, picture) };
    }
    let stretched = source.filter(|source| !source.2);
    if stretched.is_some() || !over.is_empty() {
        to(D3D12_RESOURCE_STATE_RENDER_TARGET);
        if let Some((picture, viewed, _)) = stretched {
            crate::planes::record(host, list, back, window, format, picture, viewed, false);
        }
        lay(host, list, back, window, format, over, between);
    }
    if crate::overlay::shown() {
        to(D3D12_RESOURCE_STATE_COPY_DEST);
        // (All that is recorded here goes to the small queue.)
        let lane = crate::overlay::Lane::Pictures;
        panels.extend(crate::overlay::record(host, list, back, format, window[0], window[1], lane).into_iter().flatten());
    }
    to(D3D12_RESOURCE_STATE_PRESENT);
}

/// Draws the planes over `back`, a render target in `list`, with the rest as [`finish`] has it.
fn lay(
    host: &Host,
    list: &ID3D12GraphicsCommandList,
    back: &ID3D12Resource,
    window: [u32; 2],
    format: DXGI_FORMAT,
    over: &[Over],
    between: Option<(&Kept, Option<f32>)>,
) {
    for (number, (plane, viewed)) in over.iter().enumerate() {
        let between = between.filter(|_| number == 0);
        if !lightover::record(host, list, back, window, format, &plane.texture, *viewed, between) {
            crate::planes::record(host, list, back, window, format, &plane.texture, *viewed, true);
        }
    }
}

/// The inputs of the frame that is presented, which go through the passes.
struct Taken {
    from: Source,
    told: Told,
    /// Its number in the side's set.
    turn: usize,
    /// The frame before, if there are to be pictures between the two.
    was: Option<Told>,
}

impl Side {
    /// Takes up `inputs`, those of the frame that is presented as `picture`, and the set they go through. `None`: it is shown
    /// as it is; so is every one that is not `wanted`.
    fn take_up(&mut self, inputs: Inputs, picture: Picture, wanted: bool) -> Option<Taken> {
        let key = key_of(inputs.told.drawn, picture);
        let (set, turn, recorded) = match &inputs.from {
            Source::First(first) => (first.set.clone(), first.turn, Some(first.follows)),
            Source::Copies { .. } if !wanted => return None,
            Source::Copies { .. } => {
                let ours = self.set.as_ref().filter(|set| set.fits(key)).cloned();
                let set = ours.or_else(|| set_of(key, false))?;
                let turn = held(&set.chain).presented();
                (set, turn, None)
            }
        };
        let same = self.set.as_ref().is_some_and(|ours| Arc::ptr_eq(ours, &set));
        let before = self.was.as_ref().filter(|_| same);
        let goes = if wanted && set.serves(key) { goes_on(before.map(|b| b.1), turn, recorded, inputs.reset) } else { None };
        if recorded == Some(true) && wanted && !inputs.reset && first_fits() {
            let missed = if goes.is_some() { 0 } else { MISSED.load(Relaxed) + 1 };
            MISSED.store(missed, Relaxed);
            if missed == MISSES {
                tracing::warn!(
                    "TENSOR frame generation: {MISSES} frames in a row do not go on from the one dispatched before; the title's \
                     depth and motion vectors are copied from here on"
                );
            }
        }
        let Some(follows) = goes else {
            held(&set.chain).lost(turn);
            return None;
        };
        let was = before.filter(|_| follows).map(|b| b.0);
        if !same && let Some(old) = self.set.replace(set) {
            self.replaced.push((self.number, Box::new(old)));
        }
        Some(Taken { from: inputs.from, told: inputs.told, turn, was })
    }

    /// The frame that is presented is none the next can go on from.
    fn nothing_before(&mut self) {
        if let (Some((_, turn)), Some(set)) = (self.was.take(), &self.set) {
            held(&set.chain).lost(turn);
        }
    }

    /// The pictures to generate to a frame presented as `picture`, `each` being wanted (0: it has no inputs) and `follows`
    /// saying whether there is one before it; and whether all pictures of the pair wait ([`ASIDE`]). The textures they wait
    /// in that are missing are made meanwhile.
    fn room_for(&mut self, picture: Picture, each: u32, follows: bool) -> (u32, bool) {
        let (now, aside) = (Instant::now(), ASIDE.on());
        let mut back = Vec::new();
        if self.waiting_of != Some(picture) {
            self.waiting_of = Some(picture);
            back.extend(self.waiting.0.drain(..).map(|one| one.0));
        }
        let (other, made) = {
            let mut order = held(&PICTURES);
            (order.only(picture), order.take(picture))
        };
        if let Some(made) = made {
            // (A view of a target is kept by the texture's address, which this one may have from another.)
            crate::host::invalidate_target_views();
            self.waiting.0.push((made, now));
        }
        if self.waiting.0.len() < that_wait(each, aside) {
            ahead::ask(&PICTURES, picture, "the pictures that wait", move || {
                let host = crate::host::host().ok_or("there is no card")?;
                lightfg::waiting(&host.device, picture.0, picture.1).map_err(|e| e.to_string())
            });
        }
        let (generated, aside) = that_fit(if follows { each } else { 0 }, self.waiting.0.len(), aside);
        back.extend(self.waiting.need(that_wait(generated, aside), now));
        if !back.is_empty() {
            crate::host::invalidate_target_views();
            self.replaced.push((self.number, Box::new(back)));
        }
        if let Some(other) = other {
            ahead::let_go(vec![Box::new(other)]);
        }
        (generated, aside)
    }

    /// The pictures to generate to the frame that is presented now, `most` being asked for.
    fn count(&mut self, most: u32) -> u32 {
        let now = Instant::now();
        self.pace.frame(now);
        if self.screen_asked.is_none_or(|asked| now - asked >= SCREEN_EVERY) {
            self.screen_asked = Some(now);
            // SAFETY: a plain query of our swap chain.
            if let Ok(window) = unsafe { self.session.swap_chain.GetHwnd() } {
                let window = window.0 as usize;
                ahead::run(Box::new(move || SCREEN_HZ.store(screen_hz(HWND(window as *mut std::ffi::c_void)), Relaxed)));
            }
        }
        let each = match self.pace.length() {
            _ if all_asked() => most,
            Some(length) => {
                let count = if waits_for_the_screen() { enough } else { enough_unheld };
                count(most, length, SCREEN_HZ.load(Relaxed), self.each.0)
            }
            None => self.each.0.clamp(1, most),
        };
        self.each = (each, most);
        each
    }

    /// Lets go of what the card is through with.
    fn reap(&mut self) {
        // SAFETY: our fence.
        let through = unsafe { self.session.through.GetCompletedValue() };
        self.retiring.retain(|(number, _)| *number > through);
        if self.replaced.iter().any(|(number, _)| *number <= through) {
            let (kept, gone): (Vec<_>, Vec<_>) = self.replaced.drain(..).partition(|(number, _)| *number > through);
            self.replaced = kept;
            ahead::let_go(gone.into_iter().map(|(_, thing)| thing).collect());
        }
        for (at, slot) in self.slots.iter_mut().enumerate() {
            if slot.timed && slot.sent <= through {
                slot.timed = false;
                if let Some(us) = self.clock.as_ref().and_then(|clock| clock.took(at)) {
                    let mut line = held(&self.session.line);
                    line.shown.card.0 += us;
                    line.shown.card.1 += 1;
                }
            }
        }
    }

    /// A pair of lists the card is through with, or a new one.
    fn slot(&mut self, device: &ID3D12Device) -> Result<usize, String> {
        // SAFETY: our fence.
        let through = unsafe { self.session.through.GetCompletedValue() };
        if let Some(at) = self.slots.iter().position(|slot| slot.sent <= through) {
            return Ok(at);
        }
        let lists: windows::core::Result<Vec<_>> = (0..LISTS).map(|_| OwnList::new(device)).collect();
        let lists = lists.map_err(|e| format!("no list ({e})"))?;
        let lists = lists.try_into().map_err(|_| "no list".to_owned())?;
        self.slots.push(Slot { lists, sent: 0, timed: false });
        Ok(self.slots.len() - 1)
    }

    /// Has every pair handed over shown, now.
    fn drain(&mut self) -> Result<(), String> {
        let until = Instant::now() + PATIENCE;
        let mut line = held(&self.session.line);
        line.hurry = true;
        self.session.wake.set();
        while line.done < self.number {
            let left = until.saturating_duration_since(Instant::now());
            if left.is_zero() || line.broken.is_some() {
                break;
            }
            // (The event counts one: it is set again in case it was taken before the pair it is for was waited with.)
            self.session.wake.set();
            line = self.session.moved.wait_timeout(line, left.min(Duration::from_millis(20))).unwrap_or_else(|e| e.into_inner()).0;
        }
        line.hurry = false;
        let (done, broken) = (line.done >= self.number, line.broken.clone());
        drop(line);
        if done {
            return Ok(());
        }
        // The title's queue goes on without the pictures.
        self.session.let_go();
        Err(broken.unwrap_or_else(|| "its pictures were not shown in time".to_owned()))
    }

    /// Waits until the graphics queue and the small one have run all they were given, the presents too.
    fn quiet(&mut self, host: &Host) -> Result<(), String> {
        for small in [false, true] {
            self.idle.1 += 1;
            let (fence, value) = (&self.idle.0, self.idle.1);
            let sent = if small {
                // SAFETY: our queue and fence.
                unsafe { self.session.queue.Signal(fence, value) }
            } else {
                host.signal_graphics(fence, value)
            };
            sent.map_err(|e| format!("a queue took no signal ({e})"))?;
            if !reached(fence, value, &self.event) {
                return Err("a queue did not come to its end".to_owned());
            }
        }
        self.reap();
        Ok(())
    }

    /// Makes the window's buffers again, `count` of them, presented on the small queue or the graphics one.
    fn buffers(&mut self, host: &Host, count: u32, window: ([u32; 2], DXGI_FORMAT), small: bool) -> windows::core::Result<()> {
        crate::host::invalidate_target_views();
        let queue: IUnknown = if small { self.session.queue.cast()? } else { host.graphics_queue().cast()? };
        let queues = vec![Some(queue); count as usize];
        let nodes = vec![1u32; count as usize];
        let ([width, height], format) = window;
        let flags: DXGI_SWAP_CHAIN_FLAG = crate::host::swap_chain_flags();
        // SAFETY: no buffer is held and nothing on a queue names one; an entry of both arrays for each buffer.
        unsafe {
            self.session.swap_chain.ResizeBuffers1(count, width, height, format, flags, nodes.as_ptr(), queues.as_ptr())?;
            self.buffer = self.session.swap_chain.GetCurrentBackBufferIndex();
        }
        self.window = window;
        crate::hdr::apply_swap_chain(&self.session.swap_chain, format);
        Ok(())
    }

    fn say_now_and_then(&mut self) {
        let due = {
            let mut line = held(&self.session.line);
            let since = *line.shown.since.get_or_insert_with(Instant::now);
            since.elapsed() >= SAID_EVERY
        };
        if due {
            self.say("on");
        }
    }

    /// Says what was shown since the last time.
    fn say(&mut self, state: &str) {
        let mut shown = {
            let mut line = held(&self.session.line);
            std::mem::replace(&mut line.shown, Shown { since: Some(Instant::now()), ..Default::default() })
        };
        let seconds = shown.since.map_or(0.0, |since| since.elapsed().as_secs_f64());
        let [low, middle, high] = evenness(&mut shown.steps);
        let card = if shown.card.1 > 0 { shown.card.0 / shown.card.1 as f64 / 1e3 } else { 0.0 };
        tracing::info!(
            "TENSOR frame generation: {state}; in {seconds:.0} s {} pictures shown, {} of them generated, {} ahead of their \
             time (the title's next frame was there), {} let go; from one to the next {middle:.1} ms in the middle, 5 of 100 \
             under {low:.1} and 5 over {high:.1}; {card:.2} ms of the card for a pair; {}; {} to a frame now of \
             {} asked for, on a screen of {} Hz",
            shown.pictures,
            shown.generated,
            shown.ahead,
            shown.dropped,
            crate::cuts::taken(),
            self.each.0,
            self.each.1,
            SCREEN_HZ.load(Relaxed),
        );
    }
}

#[cfg(test)]
mod hardware;

#[cfg(test)]
mod tests {
    use super::*;

    const fn ms(n: u64) -> Duration {
        Duration::from_millis(n)
    }

    #[test]
    fn a_long_frame_or_a_pause_does_not_move_the_forecast() {
        let mut forecast = Forecast::new();
        assert_eq!(forecast.part(1, 2), ms(16));
        for length in [40, 42, 41, 120, 40, 43, 41] {
            forecast.add(ms(length));
        }
        forecast.add(ms(3000));
        assert_eq!(forecast.lengths.len(), 7);
        assert_eq!(forecast.part(1, 2), ms(41) / 2);
        assert_eq!(forecast.part(2, 3), ms(82) / 3);
        // Another pace is taken up once more than half of the last ones have it.
        for _ in 0..Forecast::KEPT {
            forecast.add(ms(20));
        }
        assert_eq!(forecast.part(1, 2), ms(10));
    }

    #[test]
    fn no_more_pictures_are_made_than_the_screen_shows() {
        let us = Duration::from_micros;
        // On 60 Hz: the title's own at 14, 20 and 30 frames a second.
        assert_eq!(enough(5, us(71_400), 60, 5), 3);
        assert_eq!(enough(5, us(50_000), 60, 5), 2);
        assert_eq!(enough(5, us(33_300), 60, 5), 1);
        // One at least while the screen has room for it, none where the title comes as often as the refreshes.
        assert_eq!(enough(5, us(22_000), 60, 5), 1);
        assert_eq!(enough(5, us(16_600), 60, 5), 0);
        assert_eq!(enough(5, us(8_300), 60, 1), 0);
        // On 144 Hz there is room for all at 20 frames a second, for two at 45.
        assert_eq!(enough(5, us(50_000), 144, 1), 5);
        assert_eq!(enough(5, us(22_200), 144, 5), 2);
        // Never more than asked for; what is not known holds nothing back.
        assert_eq!(enough(1, us(71_400), 60, 1), 1);
        assert_eq!(enough(5, us(71_400), 0, 1), 5);
    }

    #[test]
    fn without_a_wait_for_the_screen_there_are_as_many_as_asked_for_up_to_the_highest_cap() {
        let us = Duration::from_micros;
        // 6x at 20 and at 40 frames a second: all of them, whatever the count was before.
        for now in 0..6 {
            assert_eq!([enough_unheld(5, us(50_000), 60, now), enough_unheld(5, us(25_000), 60, now)], [5, 5]);
        }
        // At the caps from 60 on what is missing to 240 a second: 3 at 60, 1 at 90 and 120, none at 144, 165 and 240.
        let at = |cap: f64, now| enough_unheld(5, Duration::from_secs_f64(1.0 / cap), 60, now);
        for now in [0, 5] {
            assert_eq!([at(60.0, now), at(90.0, now), at(120.0, now)], [3, 1, 1]);
            assert_eq!([at(144.0, now), at(165.0, now), at(240.0, now)], [0, 0, 0]);
        }
        // A length about a limit does not change the count.
        assert_eq!([at(41.0, 4), at(41.0, 5), at(43.0, 5), at(39.0, 4)], [4, 5, 4, 5]);
        // Never more than asked for; a faster screen has room for all it shows.
        assert_eq!([enough_unheld(1, us(50_000), 60, 5), enough_unheld(5, us(8_300), 360, 5)], [1, 2]);
    }

    #[test]
    fn a_window_fills_its_screen_or_not() {
        let rect = |left, top, right, bottom| RECT { left, top, right, bottom };
        let screen = rect(1920, 0, 3840, 1080);
        assert!(covers(screen, screen) && covers(rect(1912, -8, 3848, 1088), screen));
        assert!(!covers(rect(1920, 0, 3840, 1040), screen) && !covers(rect(2000, 100, 3280, 820), screen));
    }

    #[test]
    fn a_length_about_a_limit_does_not_change_the_count() {
        let at = |refreshes: f64, now| enough(5, Duration::from_secs_f64(refreshes / 60.0), 60, now);
        assert_eq!([at(3.6, 2), at(3.6, 3), at(3.8, 2), at(3.8, 3)], [2, 3, 2, 3]);
        assert_eq!([at(3.9, 2), at(3.5, 3)], [3, 2]);
        assert_eq!([at(1.1, 1), at(1.2, 0), at(1.4, 0), at(0.9, 1)], [1, 0, 1, 0]);
    }

    #[test]
    fn the_pace_is_the_mean_whatever_the_processor_does() {
        let mut pace = Pace::default();
        let mut now = Instant::now();
        pace.frame(now);
        assert_eq!(pace.length(), None);
        for length in [2, 140, 2, 140, 71, 71, 2, 140] {
            now += ms(length);
            pace.frame(now);
        }
        assert_eq!(pace.length(), Some(ms(2 + 140 + 2 + 140 + 71 + 71) / 6));
        // A pause is no frame.
        now += ms(4000);
        pace.frame(now);
        assert_eq!(pace.lengths.len(), 8);
    }

    #[test]
    fn all_pictures_of_a_pair_wait_once_there_is_room_for_all() {
        // (Wanted, textures there: generated, all wait.)
        for (each, have, is) in [
            (0, 5, (0, false)),
            (1, 0, (1, false)),
            (1, 1, (1, false)),
            (1, 2, (1, true)),
            (4, 0, (1, false)),
            (4, 3, (4, false)),
            (4, 4, (4, false)),
            (4, 5, (4, true)),
            (MOST, MOST as usize + 1, (MOST, true)),
        ] {
            assert_eq!(that_fit(each, have, true), is, "{each} wanted with {have}");
            // (As many wait as there are textures for, and as there are lists.)
            assert!(that_wait(is.0, is.1) <= have && that_wait(is.0, is.1) + 2 <= LISTS);
            assert_eq!(that_fit(each, have, false), (each.min(have as u32 + 1), false));
        }
        assert_eq!([that_wait(0, true), that_wait(1, false), that_wait(3, false), that_wait(3, true)], [0, 0, 2, 4]);
    }

    #[test]
    fn pictures_no_frame_needs_are_given_back() {
        let now = Instant::now();
        let mut waiting = Waiting(vec![("a", now), ("b", now), ("c", now)]);
        assert_eq!(waiting.need(1, now + UNNEEDED / 2), Vec::<&str>::new());
        // The last two were needed when they came and not since.
        assert_eq!(waiting.need(1, now + UNNEEDED), ["b", "c"]);
        // One that has just come keeps those before it.
        waiting.0.push(("d", now + UNNEEDED * 2));
        assert_eq!(waiting.need(0, now + UNNEEDED * 2), Vec::<&str>::new());
        assert_eq!(waiting.need(0, now + UNNEEDED * 3), ["a", "d"]);
        assert_eq!(waiting.need(0, now + UNNEEDED * 4), Vec::<&str>::new());
    }

    fn told(jitter: f32) -> Told {
        Told {
            drawn: [1120, 624],
            shown: [1920, 1080],
            vectors_size: [1120, 624],
            vectors_scale: [1.0; 2],
            jitter: [jitter, 0.0],
            planes: [10000.0, 0.05],
            inverted: true,
            view: None,
        }
    }

    /// A set's frames from their dispatch to their present: which of them go on from the one before.
    #[test]
    fn a_frame_goes_on_from_the_one_dispatched_before_it() {
        let mut chain = Chain::default();
        let (a, none) = chain.dispatched(told(0.1), false);
        let (b, was) = chain.dispatched(told(0.2), false);
        assert_eq!((none, was), (None, Some(told(0.1))));
        assert_eq!(goes_on(None, a, Some(false), false), Some(false));
        assert_eq!(goes_on(Some(a), b, Some(true), false), Some(true));
        // One that begins anew uses nothing of what was, whatever was shown.
        let (c, none) = chain.dispatched(told(0.3), true);
        assert_eq!((none, goes_on(Some(b), c, Some(false), true)), (None, Some(false)));
        // One whose list was thrown away: the one behind it goes on from what was never shown.
        let (_, d) = (chain.dispatched(told(0.4), false), chain.dispatched(told(0.5), false).0);
        assert_eq!(goes_on(Some(c), d, Some(true), false), None);
        // (With copies it goes on from the last that was shown.)
        assert_eq!((goes_on(Some(c), c + 1, None, false), goes_on(None, d, None, false)), (Some(true), Some(false)));
        assert_eq!(goes_on(Some(c), c + 1, None, true), Some(false));
    }

    /// A frame was shown without inputs while the next two were dispatched already: those are shown as they are, and the
    /// third begins anew, once.
    #[test]
    fn a_broken_chain_begins_anew_once() {
        let mut chain = Chain::default();
        let turns = [0.1, 0.2, 0.3].map(|jitter| chain.dispatched(told(jitter), false).0);
        // The first was shown; then a menu.
        chain.lost(turns[0]);
        let (anew, was) = chain.dispatched(told(0.4), false);
        assert_eq!(was, None);
        // The two come to their present, behind a frame that was shown as it is.
        for turn in &turns[1..] {
            assert_eq!(goes_on(None, *turn, Some(true), false), None);
            chain.lost(*turn);
        }
        let (behind, was) = chain.dispatched(told(0.5), false);
        assert_eq!(was, Some(told(0.4)));
        assert_eq!(goes_on(Some(anew), behind, Some(true), false), Some(true));
        // One with copies between them: the next to be dispatched does not go on from what was dispatched before.
        assert_eq!(chain.presented(), behind + 1);
        assert_eq!(chain.dispatched(told(0.6), false).1, None);
    }

    #[test]
    fn a_picture_is_shown_at_its_time_or_when_the_next_frame_is_there() {
        let zero = Instant::now();
        let due = zero + ms(20);
        assert_eq!(next(zero, due, false, false), Next::Wait(ms(20)));
        assert_eq!(next(zero + ms(5), due, false, false), Next::Wait(ms(15)));
        assert_eq!(next(zero + ms(5), due, true, false), Next::ShowAhead);
        assert_eq!(next(zero + ms(5), due, false, true), Next::ShowAhead);
        // At its time it is in time, whatever else is there.
        assert_eq!(next(due, due, true, false), Next::Show);
        assert_eq!(next(due + ms(30), due, false, false), Next::Show);
    }

    /// The buffers the lists are recorded for are the ones the presents come to, in any mixture of pairs and single ones.
    #[test]
    fn every_present_takes_the_next_buffer() {
        let (mut at, mut current) = (0, 0);
        for generated in [0, 1, 1, 0, 2, 2, 0, 0, 1, 2, 1, 2, 3, 5, 4, 0, 5, 5, 3, 1] {
            let (own, next) = buffers_of(at, generated);
            for number in 0..generated {
                assert_eq!((at + number) % BUFFERS, current);
                current = (current + 1) % BUFFERS;
            }
            assert_eq!(own, current);
            current = (current + 1) % BUFFERS;
            assert_eq!(next, current);
            at = next;
        }
    }

    #[test]
    fn the_generated_pictures_go_from_the_older_to_the_newer() {
        assert_eq!(share_of(0, 1), 0.5);
        assert_eq!([share_of(0, 2), share_of(1, 2)], [2.0 / 3.0, 1.0 / 3.0]);
        for of in 1..=MOST {
            let shares: Vec<_> = (0..of).map(|number| share_of(number, of)).collect();
            assert!(shares.windows(2).all(|w| w[0] > w[1]) && shares.iter().all(|s| (0.1..0.9).contains(s)), "{shares:?}");
        }
    }

    #[test]
    fn the_evenness_is_of_the_steps() {
        assert_eq!(evenness(&mut []), [0.0; 3]);
        let mut steps: Vec<u32> = (1..=101).rev().map(|n| n * 1000).collect();
        assert_eq!(evenness(&mut steps), [6.0, 51.0, 96.0]);
    }
}
