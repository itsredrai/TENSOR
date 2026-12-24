//! TENSOR: `LARP_COPY_BACK_BESIDE` (off by default: by the sea a frame took as long with it; [`crate::live::Live`]): the copies into textures' readback
//! buffers (`super::buffers`) leave the graphics queue.
//!
//! The title's CPU reads the water the card computed, so submissions end with copies of those textures into the PC's
//! memory (`super::behind`). On the graphics queue that took 0.64 to 0.89 ms of a frame (GTX 1650, PCIe 3.0): the
//! whole card stood while the bytes went over the bus. Here the graphics queue copies a texture into a ring on the
//! card ([`Ring`]), at the speed of the card's own memory, and a copy queue of this module's own takes the bytes over
//! the bus: behind the submission, and beside what the graphics queue runs next.
//!
//! For the title nothing changes. It reads a readback buffer two or three frames after the write, asks no fence and
//! waits for no copy (`super::buffers`).
//!
//! **Order.** The copy queue waits for the submission's fence before it reads the ring, and a place in the ring is
//! given again once the copy out of it has run. Two copies into one readback buffer run in the order they were sent:
//! both on the copy queue, or, where the second goes straight into the buffer (no room in the ring, a submission that
//! is waited for, the switch turned off), its lists behind the first ([`Aways::before`]). The layer's other copy queue
//! will not do here: every submission waits for what that one was sent last (`Host::behind_copies`).

use std::collections::VecDeque;
use std::sync::atomic::{
    AtomicU64,
    Ordering::{Acquire, Release},
};
use std::sync::{Arc, Mutex, OnceLock};

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::DXGI_SAMPLE_DESC;
use windows::core::Interface;

use crate::host::Host;

static BESIDE: crate::live::Live = crate::live::Live::new("LARP_COPY_BACK_BESIDE", false);

/// The bytes of the ring at first, and at most: what two frames' water asks for.
const RING: [u64; 2] = [2 << 20, 4 << 20];
/// Copies of textures into buffers begin at multiples of this.
const ALIGN: u64 = D3D12_TEXTURE_DATA_PLACEMENT_ALIGNMENT as u64;
/// Lists sent between two lines in the log.
const SAID_EVERY: u64 = 2048;

/// What the copies behind one submission leave to be done beside its queue.
#[derive(Default)]
pub(crate) struct Aways {
    /// Whether copies may go through the ring.
    may: bool,
    copies: Vec<Away>,
    /// The submission's lists go behind this value of [`Beside::fence`].
    wait: u64,
}

/// A copy out of the ring into a readback buffer.
struct Away {
    from: ID3D12Resource,
    at: u64,
    to: ID3D12Resource,
    bytes: u64,
    /// The readback buffer's own note of the last copy sent to it this way ([`Aways::place`]).
    last: Arc<AtomicU64>,
}

/// The copy queue, and the fence it signals behind each list.
struct Beside {
    queue: ID3D12CommandQueue,
    fence: ID3D12Fence,
    line: Mutex<Line>,
}

#[derive(Default)]
struct Line {
    /// The last value the queue signals.
    sent: u64,
    runs: Vec<Run>,
    ring: Option<Ring>,
    count: Count,
}

#[derive(Default)]
struct Count {
    copies: u64,
    bytes: u64,
    /// Copies the ring had no room for.
    straight: u64,
}

/// A list of the queue's.
struct Run {
    allocator: ID3D12CommandAllocator,
    list: ID3D12GraphicsCommandList,
    /// The value signalled behind it.
    until: u64,
    /// The copies in it: their buffers live until it has run.
    holds: Vec<Away>,
}

/// The buffer on the card. (A buffer may be written by one queue where another reads other bytes of it.)
struct Ring {
    buffer: ID3D12Resource,
    size: u64,
    /// Up to where bytes were given out, and up to where they are free again: both only grow, the place in the buffer
    /// is the rest by its size.
    head: u64,
    tail: u64,
    /// For each list sent the value behind it, and the head then.
    sent: VecDeque<(u64, u64)>,
}

static MADE: OnceLock<Option<Beside>> = OnceLock::new();

fn beside() -> Option<&'static Beside> {
    MADE.get_or_init(|| {
        let host = crate::host::host()?;
        let desc = D3D12_COMMAND_QUEUE_DESC { Type: D3D12_COMMAND_LIST_TYPE_COPY, ..Default::default() };
        // SAFETY: plain creations on a live device.
        let made = unsafe {
            host.device
                .CreateCommandQueue::<ID3D12CommandQueue>(&desc)
                .and_then(|queue| Ok((queue, host.device.CreateFence::<ID3D12Fence>(0, D3D12_FENCE_FLAG_NONE)?)))
        };
        match made {
            Ok((queue, fence)) => Some(Beside { queue, fence, line: Mutex::default() }),
            Err(error) => {
                tracing::warn!(%error, "copies back beside the graphics queue: no queue for them, they stay on it");
                None
            }
        }
    })
    .as_ref()
}

/// The copy queue, once there is one: for who needs the card at rest (`Host::at_rest`).
pub(crate) fn queue() -> Option<&'static ID3D12CommandQueue> {
    Some(&MADE.get()?.as_ref()?.queue)
}

impl Aways {
    /// For a submission that `may` have copies done beside it: not one its sender waits for, whose copies are to have
    /// run with it.
    pub(crate) fn new(may: bool) -> Aways {
        Aways { may, ..Aways::default() }
    }

    /// Where the submission's list copies `bytes` for readback buffer `to`: into the ring, and the rest is noted here,
    /// or straight into `to`. `last` is the buffer's own.
    pub(super) fn place(&mut self, to: &ID3D12Resource, bytes: u64, last: &Arc<AtomicU64>) -> (ID3D12Resource, u64) {
        if self.may
            && BESIDE.on()
            && let Some(beside) = beside()
            && let Some((from, at)) = beside.line.lock().unwrap_or_else(|e| e.into_inner()).room(beside, bytes)
        {
            self.copies.push(Away { from: from.clone(), at, to: to.clone(), bytes, last: last.clone() });
            return (from, at);
        }
        let before = last.load(Acquire);
        if before != 0 && beside().is_some_and(|beside| beside.done() < before) {
            self.wait = self.wait.max(before);
        }
        (to.clone(), 0)
    }

    /// Ahead of the submission's lists on `queue`: they wait for the copies they must not overtake, if there are any.
    pub(crate) fn before(&self, queue: &ID3D12CommandQueue) {
        if self.wait == 0 {
            return;
        }
        let Some(beside) = beside() else { return };
        // SAFETY: our queue and fence, at a value whose signal is on the copy queue.
        if let Err(error) = unsafe { queue.Wait(&beside.fence, self.wait) } {
            static SAID: std::sync::Once = std::sync::Once::new();
            SAID.call_once(|| tracing::warn!(%error, "copies back beside the graphics queue: no wait for one (said once)"));
        }
    }

    /// Behind the submission, whose last list `fence` has `value` for: the copies out of the ring are sent.
    pub(crate) fn send(self, host: &Host, fence: &ID3D12Fence, value: u64) {
        if self.copies.is_empty() {
            return;
        }
        // (There is one where there are copies: [`Aways::place`].)
        let Some(beside) = beside() else { return };
        let mut line = beside.line.lock().unwrap_or_else(|e| e.into_inner());
        if let Err(error) = line.send(host, beside, fence, value, self.copies) {
            static SAID: std::sync::Once = std::sync::Once::new();
            SAID.call_once(|| tracing::warn!(%error, "copies back beside the graphics queue: a list could not be sent (said once)"));
        }
    }
}

impl Beside {
    /// The value the queue has got to (`u64::MAX` once the device is gone).
    fn done(&self) -> u64 {
        // SAFETY: a plain query.
        unsafe { self.fence.GetCompletedValue() }
    }
}

impl Line {
    /// Room for `bytes` in the ring, which grows to its most where there is none.
    fn room(&mut self, beside: &Beside, bytes: u64) -> Option<(ID3D12Resource, u64)> {
        loop {
            let size = match &mut self.ring {
                Some(ring) => {
                    ring.freed(beside.done());
                    if let Some(at) = ring.room(bytes) {
                        return Some((ring.buffer.clone(), at));
                    }
                    ring.size * 2
                }
                None => RING[0],
            };
            if size > RING[1] || bytes > RING[1] {
                self.count.straight += 1;
                return None;
            }
            // (The old one lives as long as copies out of it.)
            self.ring = Some(Ring::make(size)?);
        }
    }

    fn send(
        &mut self,
        host: &Host,
        beside: &Beside,
        fence: &ID3D12Fence,
        value: u64,
        aways: Vec<Away>,
    ) -> windows::core::Result<()> {
        let done = beside.done();
        self.runs.iter_mut().filter(|run| run.until <= done).for_each(|run| run.holds.clear());
        let i = match self.runs.iter().position(|run| run.until <= done) {
            Some(i) => i,
            None => {
                self.runs.push(Run::make(host)?);
                self.runs.len() - 1
            }
        };
        let until = self.sent + 1;
        let run = &mut self.runs[i];
        // SAFETY: the list has run (`until`), and what it names now lives until it has again (`holds`).
        unsafe {
            run.allocator.Reset()?;
            run.list.Reset(&run.allocator, None)?;
            for away in &aways {
                run.list.CopyBufferRegion(&away.to, 0, &away.from, away.at, away.bytes);
            }
            run.list.Close()?;
            beside.queue.Wait(fence, value)?;
            crate::residency::execute(&beside.queue, &[Some(run.list.cast()?)]);
            beside.queue.Signal(&beside.fence, until)?;
        }
        self.sent = until;
        self.count.copies += aways.len() as u64;
        self.count.bytes += aways.iter().map(|away| away.bytes).sum::<u64>();
        aways.iter().for_each(|away| away.last.store(until, Release));
        run.until = until;
        run.holds = aways;
        if let Some(ring) = &mut self.ring {
            ring.sent.push_back((until, ring.head));
        }
        if until.is_multiple_of(SAID_EVERY) {
            let Count { copies, bytes, straight } = self.count;
            tracing::info!(
                "copies back beside the graphics queue: {copies} of {} MB in {until} lists, {straight} straight for want of \
                 room in the ring of {} KB",
                bytes >> 20,
                self.ring.as_ref().map_or(0, |ring| ring.size) >> 10,
            );
        }
        Ok(())
    }
}

impl Run {
    fn make(host: &Host) -> windows::core::Result<Run> {
        // SAFETY: plain creations; the list is closed at once, as [`Line::send`] opens it.
        unsafe {
            let allocator: ID3D12CommandAllocator = host.device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_COPY)?;
            let list: ID3D12GraphicsCommandList =
                host.device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_COPY, &allocator, None)?;
            list.Close()?;
            Ok(Run { allocator, list, until: 0, holds: Vec::new() })
        }
    }
}

impl Ring {
    fn make(size: u64) -> Option<Ring> {
        let host = crate::host::host()?;
        let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
        let desc = D3D12_RESOURCE_DESC {
            Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
            Width: size,
            Height: 1,
            DepthOrArraySize: 1,
            MipLevels: 1,
            SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
            Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
            ..Default::default()
        };
        let mut buffer: Option<ID3D12Resource> = None;
        // (Common: each queue's first copy takes it as it needs, and it falls back once the lists have run.)
        // SAFETY: a plain creation of a buffer.
        let made = unsafe {
            host.device.CreateCommittedResource(
                &heap,
                D3D12_HEAP_FLAG_NONE,
                &desc,
                D3D12_RESOURCE_STATE_COMMON,
                None,
                &mut buffer,
            )
        };
        if let Err(error) = made {
            static SAID: std::sync::Once = std::sync::Once::new();
            SAID.call_once(|| tracing::warn!(%error, size, "copies back beside the graphics queue: no ring (said once)"));
            return None;
        }
        let buffer = buffer?;
        crate::hostmem::committed(crate::hostmem::Pool::ReadBack, &heap, &buffer);
        // In the PC's memory it would take the bytes over the bus twice.
        crate::hostmem::keep_on_card(&buffer, size);
        tracing::info!("copies back beside the graphics queue: a ring of {} KB on the card", size >> 10);
        Some(Ring { buffer, size, head: 0, tail: 0, sent: VecDeque::new() })
    }

    /// The copy queue's fence is at `done`: what those lists read is free.
    fn freed(&mut self, done: u64) {
        while let Some(&(until, head)) = self.sent.front()
            && until <= done
        {
            self.tail = head;
            self.sent.pop_front();
        }
        if self.tail == self.head {
            (self.head, self.tail) = (0, 0);
        }
    }

    fn room(&mut self, bytes: u64) -> Option<u64> {
        let (at, head) = placed(self.head, self.tail, self.size, bytes)?;
        self.head = head;
        Some(at)
    }
}

/// Where `bytes` in one piece go in a ring of `size` bytes, and its head behind them.
fn placed(head: u64, tail: u64, size: u64, bytes: u64) -> Option<(u64, u64)> {
    let mut start = head.next_multiple_of(ALIGN);
    if start % size + bytes > size {
        start = start.next_multiple_of(size);
    }
    (start + bytes - tail <= size).then_some((start % size, start + bytes))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_ring_gives_only_what_is_free() {
        let size = 2 << 20;
        // One behind the other, at the alignment of a copy.
        assert_eq!(placed(0, 0, size, 100), Some((0, 100)));
        assert_eq!(placed(100, 0, size, 100), Some((ALIGN, ALIGN + 100)));
        // All of it, and no more while that is wanted.
        assert_eq!(placed(0, 0, size, size), Some((0, size)));
        assert_eq!(placed(size, 0, size, 1), None);
        assert_eq!(placed(size, 512, size, 512), Some((0, size + 512)));
        assert_eq!(placed(size, 512, size, 513), None);
        // A copy lies in one piece: what is left before the end is passed over, and counts as given.
        assert_eq!(placed(size - 512, size - 512, size, 1024), Some((0, size + 1024)));
        assert_eq!(placed(size - 512, 1024, size, 1024), Some((0, size + 1024)));
        assert_eq!(placed(size - 512, 512, size, 1024), None);
        assert_eq!(placed(0, 0, size, size + 1), None);
    }

    #[test]
    fn a_ring_never_gives_bytes_twice() {
        let size = 1 << 20;
        let (mut head, mut tail) = (0, 0);
        let mut live: VecDeque<(u64, u64, u64)> = VecDeque::new();
        for i in 0..10_000u64 {
            let bytes = 1 + (i * 7919) % (300 << 10);
            while let Some((at, next)) = placed(head, tail, size, bytes).or_else(|| {
                let (_, _, end) = live.pop_front()?;
                tail = end;
                placed(head, tail, size, bytes).or(Some((u64::MAX, 0)))
            }) {
                if at == u64::MAX {
                    continue;
                }
                assert!(at + bytes <= size && at % ALIGN == 0);
                assert!(live.iter().all(|&(a, b, _)| at + bytes <= a || a + b <= at));
                head = next;
                live.push_back((at, bytes, next));
                break;
            }
        }
        assert!(head > 100 * size);
    }
}
