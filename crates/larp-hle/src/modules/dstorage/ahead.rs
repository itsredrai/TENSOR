//! TENSOR: blocks that lie side by side in a file are read at once.
//!
//! A resource of the title's is up to two zlib streams, its whole pages and
//! the rest, with less than 16 bytes between them, and the title asks for each
//! on its own; of the streams in its largest file some four in ten follow
//! another so. Past sixteen reads at a time the disk's limit is their number
//! and not their bytes: 32 KB from all over a file came at 610 to 820 MB a
//! second and 256 KB at 840. So of a batch's reads those that are neighbours
//! ([`runs`]) share a [`Run`]: whichever is run first reads all of it, and
//! the others take their part.
//!
//! `LARP_DSTORAGE_NEIGHBOURS=0`: each is read alone. (It can be turned while
//! the title runs.)

use std::cell::RefCell;
use std::sync::{Arc, OnceLock};

use larp_gpu::live::Live;

use super::{BCPACK, HRESULT, MEMORY_SOURCE, QueuedRequest, Request, read_range};

static ON: Live = Live::new("LARP_DSTORAGE_NEIGHBOURS", true);

/// Bytes between two neighbours at most: a page of the disk's.
const GAP: u64 = 4096;
/// The most bytes read at once.
const MOST: u64 = 512 << 10;
/// So many places of the queue apart at most, for the bytes wait for the last
/// that takes its part.
const APART: usize = 32;

/// A range of a file several requests read together.
pub(super) struct Run {
    from: u64,
    len: usize,
    bytes: OnceLock<Result<Vec<u8>, HRESULT>>,
}

/// The requests of `batch`, just submitted and in the queue's order, that lie
/// side by side: each run of them by their places in it, with where it starts
/// and its length.
fn runs(batch: &[Option<Request>]) -> Vec<(Vec<usize>, u64, usize)> {
    let mut order: Vec<(usize, u64, u64, usize)> = batch
        .iter()
        .enumerate()
        .filter_map(|(place, request)| {
            let r = request.as_ref()?;
            let alone = r.file_source().is_none() || r.options & MEMORY_SOURCE != 0 || r.options == 0;
            // (Those of the decoded store are seldom read, so none with them.)
            let file = r.source as usize | usize::from(r.options & BCPACK != 0);
            (!alone && u64::from(r.source_size) < MOST).then_some((file, r.offset, u64::from(r.source_size), place))
        })
        .collect();
    order.sort_unstable();
    let mut runs = Vec::new();
    let mut rest = &order[..];
    while let [first, ..] = rest {
        let mut end = first.1 + first.2;
        let more = rest.windows(2).take_while(|two| {
            let (a, b) = (two[0], two[1]);
            let fits = a.0 == b.0
                && b.1 >= end
                && b.1 - end <= GAP
                && b.1 + b.2 - first.1 <= MOST
                && b.3.abs_diff(first.3) <= APART;
            if fits {
                end = b.1 + b.2;
            }
            fits
        });
        let (run, after) = rest.split_at(1 + more.count());
        if run.len() > 1 {
            runs.push((run.iter().map(|r| r.3).collect(), first.1, (end - first.1) as usize));
        }
        rest = after;
    }
    runs
}

/// Gives the neighbours among `batch`, the reads just submitted, their runs.
pub(super) fn link(batch: &mut [Option<&mut QueuedRequest>]) {
    if batch.len() < 2 || !ON.on() {
        return;
    }
    let plain: Vec<Option<Request>> = batch.iter().map(|r| r.as_ref().map(|r| r.request)).collect();
    for (places, from, len) in runs(&plain) {
        let run = Arc::new(Run { from, len, bytes: OnceLock::new() });
        for place in places {
            if let Some(request) = &mut batch[place] {
                request.run = Some(run.clone());
            }
        }
    }
}

thread_local! {
    /// The run of the request this reader runs.
    static HERE: RefCell<Option<Arc<Run>>> = const { RefCell::new(None) };
}

/// A reader is about to run a request of `run`.
pub(super) fn begin(run: Option<Arc<Run>>) {
    HERE.set(run);
}

/// The source of the request this reader runs, out of its run; `None` if it
/// has none, or the run could not be read (it is read alone then).
pub(super) fn source(request: &Request) -> Option<Vec<u8>> {
    let run = HERE.take()?;
    let read = || {
        let mut bytes = vec![0; run.len];
        read_range(request, run.from, &mut bytes).map(|()| bytes)
    };
    let bytes = run.bytes.get_or_init(read).as_ref().ok()?;
    let at = request.offset.checked_sub(run.from)? as usize;
    bytes.get(at..at + request.source_size as usize).map(<[u8]>::to_vec)
}

#[cfg(test)]
mod tests {
    use super::super::ZLIB;
    use super::*;

    fn read(file: usize, offset: u64, source_size: u32, options: u64) -> Option<Request> {
        Some(Request {
            options,
            destination: std::ptr::null_mut(),
            _page_offset: 0,
            destination_size: source_size,
            source: file as *const _,
            offset,
            source_size,
            intermediate_size: 0,
            tag: 0,
            name: std::ptr::null(),
        })
    }

    #[test]
    fn neighbours_in_a_file_are_read_together() {
        let (a, b) = (0x1000, 0x2000);
        let batch = [
            read(a, 50_000, 1000, ZLIB),
            // The second part of a resource before its first.
            read(a, 20_010, 500, ZLIB),
            None,
            read(a, 10_000, 10_000, ZLIB),
            // As far as may be, and too far.
            read(a, 20_510 + GAP, 10, ZLIB),
            read(a, 20_520 + 2 * GAP + 1, 10, ZLIB),
            // The same place of another file.
            read(b, 20_010, 500, ZLIB),
            // Behind the first of all, but read where it lies.
            read(a, 51_000, 100, 0),
            read(a, 51_000, 100, ZLIB | MEMORY_SOURCE),
            read(a, 51_000, 100, ZLIB | (7 << 1)),
        ];
        assert_eq!(runs(&batch), [(vec![3, 1, 4], 10_000, 10_520 + GAP as usize)]);
    }

    #[test]
    fn a_run_is_bounded_in_bytes_and_in_the_queue_and_overlaps_are_none() {
        let half = MOST as u32 / 2;
        let batch: Vec<_> = (0..5).map(|n| read(0x1000, n * u64::from(half), half, ZLIB)).collect();
        assert_eq!(runs(&batch), [(vec![0, 1], 0, MOST as usize), (vec![2, 3], MOST, MOST as usize)]);
        let mut batch: Vec<_> = (0..APART as u64 + 2).map(|n| read(0x1000, 1_000_000 * (n + 1), 100, ZLIB)).collect();
        batch[APART + 1] = read(0x1000, 1_000_100, 100, ZLIB);
        assert!(runs(&batch).is_empty());
        batch.swap(APART, APART + 1);
        assert_eq!(runs(&batch), [(vec![0, APART], 1_000_000, 200)]);
        assert!(runs(&[read(0x1000, 0, 100, ZLIB), read(0x1000, 50, 100, ZLIB)]).is_empty());
        assert!(runs(&[read(0x1000, 0, 100, ZLIB), read(0x1000, 0, 100, ZLIB)]).is_empty());
    }

    #[test]
    fn each_takes_its_part_of_what_the_first_read() {
        let run = Arc::new(Run { from: 100, len: 10, bytes: OnceLock::new() });
        assert!(run.bytes.set(Ok((0..10).collect())).is_ok());
        let part = |offset: u64, size: u32| {
            begin(Some(run.clone()));
            source(&read(0x1000, offset, size, ZLIB).unwrap())
        };
        assert_eq!(part(100, 4).unwrap(), [0, 1, 2, 3]);
        assert_eq!(part(106, 4).unwrap(), [6, 7, 8, 9]);
        assert!(part(107, 4).is_none() && part(99, 4).is_none());
        // It has been taken: what this thread reads next is its own.
        assert!(source(&read(0x1000, 100, 4, ZLIB).unwrap()).is_none());
        // One that could not be read leaves each to itself.
        let failed = Arc::new(Run { from: 100, len: 10, bytes: OnceLock::new() });
        assert!(failed.bytes.set(Err(-1)).is_ok());
        begin(Some(failed));
        assert!(source(&read(0x1000, 100, 4, ZLIB).unwrap()).is_none());
    }
}
