//! TENSOR, the bench only: what holds the memory of the engine's own allocator
//! (`LARP_HEAP_PROFILE=<file>`; nothing but one load an allocation otherwise).
//!
//! One allocation in every [`EVERY`] bytes is kept with the stack that asked for it and stands
//! for that many bytes; one of [`EVERY`] or more is always kept, with its own size. What of them
//! is still alive is written to the file every 20 seconds, by stack: bytes alive, blocks alive,
//! bytes ever, and the frames as offsets in the executable (`-` outside of it).

use std::alloc::{GlobalAlloc, Layout};
use std::cell::Cell;
use std::collections::HashMap;
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, AtomicU8, AtomicU64, Ordering::Relaxed};

const EVERY: usize = 256 << 10;
const FRAMES: usize = 24;
const PLACES: usize = 1 << 20;

pub struct Sampled<A>(pub A);

static ON: AtomicBool = AtomicBool::new(false);
/// How many blocks kept lie at an address of this place: what a release asks first.
static MAYBE: [AtomicU8; PLACES] = [const { AtomicU8::new(0) }; PLACES];
static LOST: AtomicU64 = AtomicU64::new(0);

#[derive(Default)]
struct Sum {
    alive: u64,
    blocks: u64,
    ever: u64,
}

#[derive(Default)]
struct Live {
    blocks: HashMap<usize, ([usize; FRAMES], u64)>,
    stacks: HashMap<[usize; FRAMES], Sum>,
}

static LIVE: Mutex<Option<Live>> = Mutex::new(None);

thread_local! {
    static INSIDE: Cell<bool> = const { Cell::new(false) };
    static LEFT: Cell<i64> = const { Cell::new(EVERY as i64) };
}

unsafe extern "system" {
    fn RtlCaptureStackBackTrace(skip: u32, count: u32, frames: *mut *mut std::ffi::c_void, hash: *mut u32) -> u16;
    fn GetModuleHandleW(name: *const u16) -> *mut std::ffi::c_void;
}

fn place(at: usize) -> usize {
    (at >> 4).wrapping_mul(0x9E37_79B9_7F4A_7C15) >> (64 - 20)
}

fn made(at: *mut u8, size: usize) {
    if at.is_null() || !ON.load(Relaxed) {
        return;
    }
    let bytes = LEFT.with(|left| {
        let now = left.get() - size as i64;
        if now > 0 {
            left.set(now);
            return 0;
        }
        left.set(EVERY as i64);
        size.max(EVERY)
    });
    if bytes == 0 || INSIDE.replace(true) {
        return;
    }
    let mut frames = [0usize; FRAMES];
    // SAFETY: room for as many frames as asked for.
    unsafe { RtlCaptureStackBackTrace(2, FRAMES as u32, frames.as_mut_ptr().cast(), std::ptr::null_mut()) };
    if let Some(live) = LIVE.lock().unwrap_or_else(|e| e.into_inner()).as_mut() {
        let bytes = bytes as u64;
        let sum = live.stacks.entry(frames).or_default();
        sum.alive += bytes;
        sum.blocks += 1;
        sum.ever += bytes;
        if live.blocks.insert(at as usize, (frames, bytes)).is_some() {
            LOST.fetch_add(1, Relaxed);
        } else {
            MAYBE[place(at as usize)].fetch_add(1, Relaxed);
        }
    }
    INSIDE.set(false);
}

fn gone(at: *mut u8) {
    if !ON.load(Relaxed) || MAYBE[place(at as usize)].load(Relaxed) == 0 || INSIDE.replace(true) {
        return;
    }
    if let Some(live) = LIVE.lock().unwrap_or_else(|e| e.into_inner()).as_mut()
        && let Some((frames, bytes)) = live.blocks.remove(&(at as usize))
    {
        MAYBE[place(at as usize)].fetch_sub(1, Relaxed);
        if let Some(sum) = live.stacks.get_mut(&frames) {
            sum.alive -= bytes;
            sum.blocks -= 1;
        }
    }
    INSIDE.set(false);
}

// SAFETY: every call goes to the inner allocator unchanged; what is kept stands beside it.
unsafe impl<A: GlobalAlloc> GlobalAlloc for Sampled<A> {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        // SAFETY: the caller's contract, passed on.
        let at = unsafe { self.0.alloc(layout) };
        made(at, layout.size());
        at
    }

    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        // SAFETY: the caller's contract, passed on.
        let at = unsafe { self.0.alloc_zeroed(layout) };
        made(at, layout.size());
        at
    }

    unsafe fn dealloc(&self, at: *mut u8, layout: Layout) {
        gone(at);
        // SAFETY: the caller's contract, passed on.
        unsafe { self.0.dealloc(at, layout) };
    }

    unsafe fn realloc(&self, at: *mut u8, layout: Layout, size: usize) -> *mut u8 {
        if !ON.load(Relaxed) {
            // SAFETY: the caller's contract, passed on.
            return unsafe { self.0.realloc(at, layout, size) };
        }
        // (Forgotten first: once it has moved, another thread may get its address.)
        gone(at);
        // SAFETY: the caller's contract, passed on.
        let moved = unsafe { self.0.realloc(at, layout, size) };
        made(if moved.is_null() { at } else { moved }, if moved.is_null() { layout.size() } else { size });
        moved
    }
}

/// Begins the account if the launch asks for it.
pub fn start() {
    let Some(file) = std::env::var_os("LARP_HEAP_PROFILE").filter(|v| !v.is_empty()) else { return };
    *LIVE.lock().unwrap_or_else(|e| e.into_inner()) = Some(Live::default());
    ON.store(true, Relaxed);
    let write = move || {
        // (What this thread takes is not part of the account.)
        INSIDE.set(true);
        // SAFETY: the running executable's own base.
        let base = unsafe { GetModuleHandleW(std::ptr::null()) } as usize;
        loop {
            std::thread::sleep(std::time::Duration::from_secs(20));
            let mut rows: Vec<([usize; FRAMES], u64, u64, u64)> = {
                let live = LIVE.lock().unwrap_or_else(|e| e.into_inner());
                let Some(live) = live.as_ref() else { return };
                live.stacks.iter().map(|(f, s)| (*f, s.alive, s.blocks, s.ever)).collect()
            };
            rows.sort_unstable_by_key(|r| std::cmp::Reverse(r.1));
            let mut text = format!("lost {}\n", LOST.load(Relaxed));
            for (frames, alive, blocks, ever) in rows.iter().take(6000) {
                use std::fmt::Write;
                let _ = write!(text, "{alive} {blocks} {ever}");
                for &f in frames.iter().take_while(|&&f| f != 0) {
                    let _ = match f.checked_sub(base) {
                        Some(at) if at < 0x1000_0000 => write!(text, " {at:x}"),
                        _ => write!(text, " -"),
                    };
                }
                text.push('\n');
            }
            let _ = std::fs::write(&file, text);
        }
    };
    let _ = std::thread::Builder::new().name("larp-heap-profile".into()).spawn(write);
}
