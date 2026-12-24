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
//! With more than one generated the window takes the third picture only behind the second one's `Present`, when the title
//! draws into its own again. So all from the third on are finished into textures of ours ([`Textures::waiting`]) before
//! `written`, and each is copied into the window's buffer right after the `Present` before its own: it has one step to come
//! through beside the title's work. What the last list of a pair names is free with `through`.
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
use std::sync::atomic::{AtomicBool, Ordering::Relaxed};
use std::sync::{Arc, Condvar, Mutex, MutexGuard};
use std::time::{Duration, Instant};

use windows::Win32::Foundation::{CloseHandle, HANDLE};
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::DXGI_FORMAT;
use windows::Win32::Graphics::Dxgi::{DXGI_SWAP_CHAIN_FLAG, IDXGISwapChain3};
use windows::Win32::System::Threading::{
    CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, CreateEventW, CreateWaitableTimerExW, GetCurrentThread, ResetEvent, SetEvent,
    SetThreadPriority, SetWaitableTimer, THREAD_PRIORITY_HIGHEST, TIMER_ALL_ACCESS, WaitForMultipleObjects,
    WaitForSingleObject,
};
use windows::core::{IUnknown, Interface};

use crate::dlssfg::Over;
use crate::host::{Host, transition};
use crate::lightfg::{self, MADE_REST, PAST_REST, Textures, Told};
use crate::lightover::{self, Kept};

/// The window's buffers while this is on: one on the screen, and the two of a pair. (With two, the pair's second would go
/// into the one on the screen, and wait for a refresh with the title's queue behind it.)
const BUFFERS: u32 = 3;

/// The most pictures generated to one of the title's (6x).
pub(crate) const MOST: u32 = 5;

/// The lists of a pair: two before `written`, and one for each picture that waits.
const LISTS: usize = 1 + MOST as usize;

/// How long anything here waits for the card or the thread before it is taken for dead. (Seconds go by for a frame on a card
/// whose memory is paged in; a removed device ends every wait at once.)
const PATIENCE: Duration = Duration::from_secs(10);

/// A distance between two pairs over this is a pause, not a frame's length.
const PAUSE: Duration = Duration::from_millis(250);

/// How often what was shown is said in the log.
const SAID_EVERY: Duration = Duration::from_secs(180);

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
    /// Those behind it, which waited: each into the window's buffer after the `Present` of the one before.
    behind: Vec<ID3D12GraphicsCommandList>,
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
    /// The title's textures are read, and the first two pictures of the pair of that number are in the window's buffers.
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
        let Some(list) = pair.behind.get(number as usize - 1) else { return shown };
        let sent = shown && self.is_next((pair.buffer + number + 1) % BUFFERS);
        // SAFETY: our queue, fence and closed list; the swap chain's current buffer is the one it was recorded for.
        unsafe {
            if sent {
                self.run(list);
            }
            if !sent || number as usize == pair.behind.len() {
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
                if pair.generated > 0 {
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
    textures: Option<Arc<Textures>>,
    /// The frame before, if `textures.past` is its picture.
    was: Option<Told>,
    /// Pairs whose passes were recorded.
    turn: usize,
    /// The interface of the frame before, for the pictures between.
    interface: Option<Kept>,
    /// Things the lists name, each until the card is through with the pair of that number.
    retiring: Vec<(u64, Box<dyn std::any::Any + Send>)>,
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

/// What the upscaler's dispatch gave of the frame that is presented.
pub(crate) struct Inputs {
    pub depth: ID3D12Resource,
    pub vectors: ID3D12Resource,
    /// Whatever keeps the two until the card has read them.
    pub keep: Box<dyn std::any::Any + Send>,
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
        textures: None,
        was: None,
        turn: 0,
        interface: None,
        retiring: Vec::new(),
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
    // (The lists are through: the textures and what they read are let go with this.)
    drop(side);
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
    side.was = None;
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
    let each = each.clamp(1, MOST);
    let waits = each - 1;
    // The passes write a picture of the window's size: a stretched one is shown as it is.
    let inputs = inputs.filter(|_| size == window);
    if let Some((inputs, grid)) = inputs.as_ref().map(|inputs| (inputs, lightfg::grid(inputs.told.drawn)))
        && !side.textures.as_ref().is_some_and(|t| t.fit(grid, size, format, waits))
    {
        // (A view of a target is kept by the texture's address, which a new one may have again.)
        crate::host::invalidate_target_views();
        let made = Textures::new(&host.device, grid, size, format, waits).map_err(|e| format!("its textures were not made ({e})"))?;
        let [small, pictures] = lightfg::bytes(grid, size, format);
        tracing::info!(
            drawn = format_args!("{}x{}", inputs.told.drawn[0], inputs.told.drawn[1]),
            grid = format_args!("{}x{}", grid[0], grid[1]),
            shown = format_args!("{}x{} format {}", size[0], size[1], format.0),
            kb = small >> 10,
            pictures_kb = (pictures + pictures / 2 * u64::from(waits)) >> 10,
            "TENSOR frame generation: its textures are made"
        );
        side.was = None;
        if let Some(old) = side.textures.replace(Arc::new(made)) {
            side.retiring.push((side.number, Box::new(old)));
        }
    }
    let was = side.was.take().filter(|_| inputs.as_ref().is_some_and(|i| !i.reset));
    let generated = if was.is_some() { each } else { 0 };
    let number = side.number + 1;
    let (own_into, next) = buffers_of(side.buffer, generated);
    let back = |index: u32| {
        // SAFETY: our swap chain; the buffer is let go when the lists are recorded.
        unsafe { side.session.swap_chain.GetBuffer::<ID3D12Resource>(index) }.map_err(|e| format!("no buffer of the window's ({e})"))
    };
    // (Those of the first two pictures; the ones behind go in by a list of their own each.)
    let mut made_backs = Vec::new();
    for number in 0..generated.min(2) {
        made_backs.push(back((side.buffer + number) % BUFFERS)?);
    }
    let own_back = back(own_into)?;
    let mut later_backs = Vec::new();
    for number in 2..=generated {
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
                     between: Option<(&Kept, f32)>,
                     panels: &mut Vec<_>| unsafe {
        list.ResourceBarrier(&[transition(made, MADE_REST, D3D12_RESOURCE_STATE_COPY_SOURCE)]);
        finish(host, list, back, (made, format, true), window, format, over, between, panels);
        list.ResourceBarrier(&[transition(made, D3D12_RESOURCE_STATE_COPY_SOURCE, MADE_REST)]);
    };
    // The pictures from the third on, the title's own last.
    let waiting = side.textures.as_ref().filter(|_| generated > 1).map_or(&[][..], |t| &t.waiting[..]);
    // The second is made last: it stays where it was made until the next list shows it.
    let order = std::iter::once(0).chain(2..generated).chain((generated > 1).then_some(1));
    let mut passes = true;
    if let (Some(inputs), Some(textures)) = (&inputs, &side.textures) {
        let recorded = slot.lists[0].record(|list| {
            if let Some(clock) = clock {
                clock.mark(list, at, false);
            }
            let (read, unread) = bracket(access(true), true);
            crate::barriers::record_textures(list, &read);
            lightover::keep(host, list, &mut side.interface, over, window, format, generated > 0);
            // (The title's textures are all read in this list: the other pictures are made here too, and shown later.)
            for number in order {
                let (depth, vectors) = (&inputs.depth, &inputs.vectors);
                let share = share_of(number, generated.max(1));
                passes &= lightfg::record(
                    &host.device,
                    list,
                    textures,
                    depth,
                    vectors,
                    &shown.texture,
                    &inputs.told,
                    was.as_ref(),
                    share,
                    side.turn,
                    number != 0,
                );
                let into = match number {
                    0 => made_backs.first(),
                    1 => None,
                    _ => waiting.get(number as usize - 2),
                };
                if let Some(into) = into {
                    show_made(list, &textures.made, into, side.interface.as_ref().map(|kept| (kept, share)), &mut panels);
                }
            }
            crate::barriers::record_textures(list, &unread);
        });
        recorded.map_err(failed)?;
        if !passes {
            return Err("its programs are not there".to_owned());
        }
    }
    let recorded = slot.lists[1].record(|list| {
        let (read, unread) = bracket(access(!whole), true);
        crate::barriers::record_textures(list, &read);
        // SAFETY: an open list of ours; the title's picture readable as `finish` reads it; our own older picture in its
        // state of rest, and left in it.
        unsafe {
            if let (Some(back), Some(textures)) = (made_backs.get(1), &side.textures) {
                let between = side.interface.as_ref().map(|kept| (kept, share_of(1, generated)));
                show_made(list, &textures.made, back, between, &mut panels);
            }
            let own = waiting.last().unwrap_or(&own_back);
            finish(host, list, own, (&shown.texture, format, whole), window, format, over, None, &mut panels);
            if let (Some(_), Some(textures)) = (&inputs, &side.textures) {
                let past = &textures.past;
                list.ResourceBarrier(&[transition(past, PAST_REST, D3D12_RESOURCE_STATE_COPY_DEST)]);
                list.CopyResource(past, &shown.texture);
                list.ResourceBarrier(&[transition(past, D3D12_RESOURCE_STATE_COPY_DEST, PAST_REST)]);
            }
        }
        crate::barriers::record_textures(list, &unread);
        if let Some(clock) = clock {
            clock.mark(list, at, true);
        }
    });
    recorded.map_err(failed)?;
    for ((waiting, back), own) in waiting.iter().zip(&later_backs).zip(&slot.lists[2..]) {
        let recorded = own.record(|list| {
            let (rest, from, to) = (D3D12_RESOURCE_STATE_PRESENT, D3D12_RESOURCE_STATE_COPY_SOURCE, D3D12_RESOURCE_STATE_COPY_DEST);
            // SAFETY: an open list of ours; both of the window's size and format, in the state `finish` or a present leaves
            // them in, and left in it.
            unsafe {
                list.ResourceBarrier(&[transition(waiting, rest, from), transition(back, rest, to)]);
                list.CopyResource(back, waiting);
                list.ResourceBarrier(&[transition(waiting, from, rest), transition(back, to, rest)]);
            }
        });
        recorded.map_err(failed)?;
    }
    let pair = Pair {
        number,
        first: inputs.is_some().then(|| slot.lists[0].list.clone()),
        second: slot.lists[1].list.clone(),
        behind: slot.lists[2..].iter().take(waiting.len()).map(|own| own.list.clone()).collect(),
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
    side.retiring.push((number, Box::new((named, panels, side.textures.clone(), side.interface.clone()))));
    if let Some(inputs) = inputs {
        side.turn += 1;
        side.was = Some(inputs.told);
        side.retiring.push((number, inputs.keep));
    }
    side.say_now_and_then();
    Ok(())
}

/// Puts `source` (the picture, the format it is read in, whether it has the window's size) into `back`, a buffer of the
/// window's, with the planes and the layer's panel over it, and leaves `back` as a present wants it. `between`: the
/// interface as it was kept of this pair, and how far the picture is on the way to the older frame.
///
/// # Safety
/// An open list; `source` readable by a copy where it has the window's size and by a pixel shader where not, the planes by
/// a pixel shader.
#[allow(clippy::too_many_arguments)]
unsafe fn finish(
    host: &Host,
    list: &ID3D12GraphicsCommandList,
    back: &ID3D12Resource,
    source: (&ID3D12Resource, DXGI_FORMAT, bool),
    window: [u32; 2],
    format: DXGI_FORMAT,
    over: &[Over],
    between: Option<(&Kept, f32)>,
    panels: &mut Vec<ID3D12Resource>,
) {
    let mut state = D3D12_RESOURCE_STATE_PRESENT;
    let mut to = |next: D3D12_RESOURCE_STATES| {
        if state != next {
            // SAFETY: the caller's open list; the buffer in the state this list left it in.
            unsafe { list.ResourceBarrier(&[transition(back, state, next)]) };
            state = next;
        }
    };
    let (picture, viewed, whole) = source;
    if whole {
        to(D3D12_RESOURCE_STATE_COPY_DEST);
        // SAFETY: as the caller promises: the same size and family of formats.
        unsafe { list.CopyResource(back, picture) };
    }
    if !whole || !over.is_empty() {
        to(D3D12_RESOURCE_STATE_RENDER_TARGET);
        if !whole {
            crate::planes::record(host, list, back, window, format, picture, viewed, false);
        }
        for (number, (plane, viewed)) in over.iter().enumerate() {
            let between = between.filter(|_| number == 0);
            if !lightover::record(host, list, back, window, format, &plane.texture, *viewed, between) {
                crate::planes::record(host, list, back, window, format, &plane.texture, *viewed, true);
            }
        }
    }
    if crate::overlay::shown() {
        to(D3D12_RESOURCE_STATE_COPY_DEST);
        panels.extend(crate::overlay::record(host, list, back, format, window[0], window[1]).into_iter().flatten());
    }
    to(D3D12_RESOURCE_STATE_PRESENT);
}

impl Side {
    /// Lets go of what the card is through with.
    fn reap(&mut self) {
        // SAFETY: our fence.
        let through = unsafe { self.session.through.GetCompletedValue() };
        self.retiring.retain(|(number, _)| *number > through);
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
             under {low:.1} and 5 over {high:.1}; {card:.2} ms of the card for a pair",
            shown.pictures,
            shown.generated,
            shown.ahead,
            shown.dropped,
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
