//! TENSOR: what mimalloc says of itself, for the memory line (`larp_gpu::memsum`).
//!
//! The figures are mimalloc's own (`include/mimalloc-stats.h` of the v3 that `libmimalloc-sys` builds), kept in every
//! build. Its call copies them only into a structure of the size and version it was built with, so one laid out for
//! another mimalloc gets nothing.

use larp_gpu::memsum::Figures;

/// `MI_STAT_VERSION`, and `MI_BIN_HUGE` + 1: the classes of block sizes, the last for blocks with a page of their own.
const VERSION: usize = 5;
const BINS: usize = 74;

/// `mi_stat_count_t`: ever, at most, now.
type Count = [i64; 3];

/// `mi_stats_t`.
#[repr(C)]
struct Stats {
    size: usize,
    version: usize,
    pages: Count,
    reserved: Count,
    committed: Count,
    reset_purged: [i64; 2],
    page_committed_to_requested: [Count; 6],
    counters: [i64; 14],
    segments_to_theaps: [Count; 6],
    reclaims: [i64; 5],
    spare: [Count; 4],
    spare_counters: [i64; 4],
    malloc_bins: [Count; BINS],
    page_bins: [Count; BINS],
    chunk_bins: [Count; 6],
}

unsafe extern "C" {
    fn mi_stats_get(stats: *mut Stats) -> bool;
    fn mi_stats_get_bin_size(bin: usize) -> usize;
}

/// A page for blocks of `size`: 64 KiB, 512 KiB and 4 MiB (`MI_SMALL_MAX_OBJ_SIZE` and its like). Larger blocks have a
/// page each, and those over the last class one of a size that is not told.
fn page(size: usize) -> i64 {
    match size {
        0..=10240 => 64 << 10,
        10241..=86016 => 512 << 10,
        86017..=524_288 => 4 << 20,
        _ => size as i64,
    }
}

pub fn figures() -> Option<Figures> {
    // SAFETY: whole numbers, for which zero is a value.
    let mut stats: Box<Stats> = Box::new(unsafe { std::mem::zeroed() });
    (stats.size, stats.version) = (size_of::<Stats>(), VERSION);
    // SAFETY: a structure that says its size, which the call compares with its own before it writes.
    if !unsafe { mi_stats_get(&mut *stats) } {
        return None;
    }
    let blocks = (0..BINS - 1).map(|bin| {
        // SAFETY: a class that is there.
        let size = unsafe { mi_stats_get_bin_size(bin) };
        (size, stats.page_bins[bin][2] * page(size))
    });
    Some(Figures { committed: u64::try_from(stats.committed[2]).unwrap_or(0), blocks: blocks.collect() })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_allocator_tells_its_figures() {
        let before = figures().expect("laid out as mimalloc's");
        let block = vec![1u8; 96 << 20];
        let after = figures().unwrap();
        assert!(after.committed >= before.committed + (90 << 20), "{} then {}", before.committed, after.committed);
        assert_eq!(block.len(), 96 << 20);
        assert_eq!(after.blocks.iter().map(|b| b.0).max(), Some(4 << 20), "{:?}", after.blocks);
    }
}
