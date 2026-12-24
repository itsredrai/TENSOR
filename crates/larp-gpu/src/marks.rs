//! TENSOR, the bench only: marks of the frame in Windows' own record of its threads
//! (`LARP_FRAME_MARKS=1`). At a mark the thread that reaches it wakes a thread of ours that
//! sleeps for nothing else (`larp-mark-N`): the record of thread switches shows who woke it and
//! when, which is where each frame ends.

use std::sync::OnceLock;

use windows::Win32::Foundation::HANDLE;
use windows::Win32::System::Threading::{CreateEventW, INFINITE, SetEvent, WaitForSingleObject};

/// The title's present begins.
pub(crate) const PRESENT: usize = 0;
/// The title takes the token of a new frame.
pub(crate) const BEGIN: usize = 1;
const MARKS: usize = 2;

#[derive(Clone, Copy)]
struct Event(HANDLE);
// SAFETY: an event's handle, used by the system's own calls.
unsafe impl Send for Event {}
// SAFETY: as above.
unsafe impl Sync for Event {}

fn events() -> Option<&'static [Event; MARKS]> {
    static EVENTS: OnceLock<Option<[Event; MARKS]>> = OnceLock::new();
    EVENTS
        .get_or_init(|| {
            if std::env::var("LARP_FRAME_MARKS").as_deref().map(str::trim) != Ok("1") {
                return None;
            }
            let mut events = [Event(HANDLE::default()); MARKS];
            for (n, event) in events.iter_mut().enumerate() {
                // SAFETY: a plain event that resets itself.
                *event = Event(unsafe { CreateEventW(None, false, false, None) }.ok()?);
                let event = *event;
                let sleeps = move || {
                    let event = event;
                    // SAFETY: the event lives as long as the process.
                    while unsafe { WaitForSingleObject(event.0, INFINITE) }.0 == 0 {}
                };
                std::thread::Builder::new().name(format!("larp-mark-{n}")).spawn(sleeps).ok()?;
            }
            Some(events)
        })
        .as_ref()
}

pub(crate) fn mark(which: usize) {
    if let Some(events) = events() {
        // SAFETY: an event of ours.
        let _ = unsafe { SetEvent(events[which].0) };
    }
}
