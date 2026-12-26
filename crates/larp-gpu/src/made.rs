//! Host objects made, counted by who asked: one line beside the frame line,
//! in every build.
//!
//! On Microsoft's runtime a committed buffer, a heap, a command allocator
//! or a command list made on its own is an allocation of the graphics
//! kernel's: mapped into the card's address space when made and taken out
//! when freed, each with paging work on the card, and NVIDIA's driver then
//! has every queue of the device wait on one fence at a later submission
//! (kernel traces of two runs: 230 allocations a second, 580
//! paging operations, each queue told to wait eight times a frame). Under
//! vkd3d-proton they are pieces of larger Vulkan allocations and cost
//! nothing there. So what a frame makes is said by its maker, to be kept
//! and used again instead.

use std::collections::HashMap;
use std::panic::Location;
use std::sync::Mutex;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};

type Site = (&'static str, &'static Location<'static>);

static MADE: Mutex<Option<HashMap<Site, (u64, u64)>>> = Mutex::new(None);

/// TENSOR: the presents so far, and how many each site made since which of them.
static PRESENTS: AtomicU64 = AtomicU64::new(0);
static LATELY: Mutex<Option<HashMap<Site, (u64, u64)>>> = Mutex::new(None);

/// One host object of kind `what`, `bytes` long, was made for the caller of
/// the function this is called in (which is `#[track_caller]`).
#[track_caller]
pub(crate) fn at(what: &'static str, bytes: u64) {
    let site = (what, Location::caller());
    let mut made = MADE.lock().unwrap_or_else(|e| e.into_inner());
    let entry = made.get_or_insert_with(HashMap::new).entry(site).or_default();
    entry.0 += 1;
    entry.1 += bytes;
    drop(made);
    note(&mut LATELY.lock().unwrap_or_else(|e| e.into_inner()), site, PRESENTS.load(Relaxed));
}

fn note(lately: &mut Option<HashMap<Site, (u64, u64)>>, site: Site, frame: u64) {
    let entry = lately.get_or_insert_with(HashMap::new).entry(site).or_default();
    *entry = (frame, if entry.0 == frame { entry.1 + 1 } else { 1 });
}

/// TENSOR: a frame was presented: its number, for [`most`].
pub(crate) fn presented() -> u64 {
    PRESENTS.fetch_add(1, Relaxed)
}

/// TENSOR: what was made most in the frame of that number, where, and how many: for the line of a long frame.
pub(crate) fn most(frame: u64) -> String {
    most_of(LATELY.lock().unwrap_or_else(|e| e.into_inner()).as_ref(), frame)
}

fn most_of(lately: Option<&HashMap<Site, (u64, u64)>>, frame: u64) -> String {
    let sites = lately.into_iter().flatten().filter(|(_, n)| n.0 == frame);
    sites.max_by_key(|(_, n)| n.1).map_or_else(String::new, |((what, at), (_, n))| format!("{n} {what} at {}", short(at)))
}

fn short(l: &Location) -> String {
    let file = l.file().rsplit(['/', '\\']).next().unwrap_or("?").to_owned();
    format!("{file}:{}", l.line())
}

/// Says what was made since the last line, per frame, most made first.
pub(crate) fn log(frames: f64) {
    let made = MADE.lock().unwrap_or_else(|e| e.into_inner()).take().unwrap_or_default();
    let mut sites: Vec<(Site, (u64, u64))> = made.into_iter().collect();
    sites.sort_by_key(|&(_, (n, _))| std::cmp::Reverse(n));
    let all: u64 = sites.iter().map(|s| s.1.0).sum();
    let bytes: u64 = sites.iter().map(|s| s.1.1).sum();
    let said: Vec<String> = sites
        .iter()
        .take(16)
        .map(|((what, at), (n, b))| {
            format!("{what} at {} {:.2} ({:.0} KiB each)", short(at), *n as f64 / frames, *b as f64 / (*n).max(1) as f64 / 1024.0)
        })
        .collect();
    let [placed, given, lost, heaps, released] = crate::heaps::counts();
    let [paged, refused, views_waited, queue_waits] = crate::residency::async_counts();
    tracing::debug!(
        "host objects made a frame: {:.1} ({:.2} MB) at {} places: {}; buffers placed in heaps of ours since the start: \
         {placed} ({given} given back, {lost} whose piece is lost), in {heaps} heaps ({released} released since the start); \
         textures made resident by the paging queue: {paged} ({refused} refused, {views_waited} views waited, \
         {queue_waits} queue waits)",
        all as f64 / frames,
        bytes as f64 / frames / 1e6,
        sites.len(),
        said.join(", ")
    );
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_site_that_made_most_in_a_frame_is_told() {
        let mut lately = None;
        assert_eq!(most_of(lately.as_ref(), 0), "");
        let (one, other) = (Location::caller(), Location::caller());
        (0..3).for_each(|_| note(&mut lately, ("heap", one), 7));
        (0..2).for_each(|_| note(&mut lately, ("card buffer", other), 7));
        assert_eq!(most_of(lately.as_ref(), 7), format!("3 heap at made.rs:{}", one.line()));
        assert_eq!(most_of(lately.as_ref(), 6), "");
        // The next frame counts anew.
        note(&mut lately, ("card buffer", other), 8);
        assert_eq!(most_of(lately.as_ref(), 8), format!("1 card buffer at made.rs:{}", other.line()));
    }
}
