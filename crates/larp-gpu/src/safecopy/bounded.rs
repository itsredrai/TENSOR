//! TENSOR: `LARP_COPY_BOUNDED` (on by default, [`crate::live::Live`]): the copy of
//! title memory in place with whole loads and stores for its last bytes, and for all
//! of a short copy, where `rep movs` was.
//!
//! Every read of title memory passes here: what goes up to the fed heap, buffer
//! objects, taken buffers, pieces. In a trace of the town (GTX 1650, i5-10400F,
//! 56.6 ms a frame) the routines before took 12.9 ms of all threads' time a frame,
//! and 1.5 of them went to the last bytes: two `rep movs` for at most 31 bytes
//! behind every copy, and nothing but those two for a copy of less than 64. A short
//! `rep` costs this processor tens of cycles before its first byte, and as much when
//! there is none.
//!
//! * A copy of less than 64 bytes is two loads and two stores that meet or overlap
//!   in its middle (one to three bytes: three of one byte each).
//! * A longer one goes by 128, 64 and 32 bytes as before. Its last vector ends where
//!   the range ends and overlaps the one before it.
//!
//! No load or store reaches outside the range, and a fault at any of them ends as
//! before: the vectored handler ([`super::install`]) sends the thread to the
//! routine's failure return. The bytes copied are the same; a few of the last may be
//! read twice, as bytes the title writes meanwhile could always come out old or new.
//!
//! `copy_routine_speed` below, nanoseconds a copy into write-combined memory:
//!
//! | bytes | from memory, before | now | from the cache, before | now |
//! |---|---|---|---|---|
//! | 12 | 197 | 137 | 46 | 25 |
//! | 40 | 203 | 153 | 56 | 27 |
//! | 200 | 234 | 203 | 63 | 29 |
//! | 700 | 273 | 258 | 67 | 49 |
//! | 3,000 | 750 | 601 | 206 | 189 |
//!
//! Longer copies cost what they did: they wait for the source's lines, and no way of
//! copying was found that waits less. Measured beside this one, by one thread and by
//! ten at once: stores on 32-byte boundaries, lines asked for 256 to 2,048 bytes ahead
//! into any of the caches, whole blocks asked for before they are copied, `rep movs`
//! for everything. None was the faster by more than the looks at one and the same
//! routine differ, a tenth.
//!
//! (After VODKA 0.8.0, "AVX2 SafeCopy": the loads and stores that overlap, and only
//! volatile registers, so that nothing is saved. Its asking ahead is one of the ways
//! that gained nothing here.)

#[rustfmt::skip]
std::arch::global_asm!(
    ".section .text,\"xr\"",
    ".p2align 5",
    ".globl larp_copy_bounded",
    ".def larp_copy_bounded; .scl 2; .type 32; .endef",
    ".seh_proc larp_copy_bounded",
    "larp_copy_bounded:",
    ".seh_endprologue",
    ".globl larp_copy_bounded_at",
    "larp_copy_bounded_at:",
    "cmp r8, 64",
    "jb 5f",
    "sub r8, 128",
    "jb 4f",
    ".p2align 4",
    "2:",
    "vmovdqu ymm0, ymmword ptr [rdx]",
    "vmovdqu ymm1, ymmword ptr [rdx + 32]",
    "vmovdqu ymm2, ymmword ptr [rdx + 64]",
    "vmovdqu ymm3, ymmword ptr [rdx + 96]",
    "vmovdqu ymmword ptr [rcx], ymm0",
    "vmovdqu ymmword ptr [rcx + 32], ymm1",
    "vmovdqu ymmword ptr [rcx + 64], ymm2",
    "vmovdqu ymmword ptr [rcx + 96], ymm3",
    "add rdx, 128",
    "add rcx, 128",
    "sub r8, 128",
    "jae 2b",
    // Less than 128 bytes left: 128 less than that is in r8, with the same low bits.
    "4:",
    "test r8b, 64",
    "jz 6f",
    "vmovdqu ymm0, ymmword ptr [rdx]",
    "vmovdqu ymm1, ymmword ptr [rdx + 32]",
    "vmovdqu ymmword ptr [rcx], ymm0",
    "vmovdqu ymmword ptr [rcx + 32], ymm1",
    "add rdx, 64",
    "add rcx, 64",
    "6:",
    "test r8b, 32",
    "jz 7f",
    "vmovdqu ymm0, ymmword ptr [rdx]",
    "vmovdqu ymmword ptr [rcx], ymm0",
    "add rdx, 32",
    "add rcx, 32",
    "7:",
    "and r8d, 31",
    "jz 25f",
    // The range has 64 bytes or more: its last 32 are its own.
    "vmovdqu ymm0, ymmword ptr [rdx + r8 - 32]",
    "vmovdqu ymmword ptr [rcx + r8 - 32], ymm0",
    "25:",
    "vzeroupper",
    "xor eax, eax",
    "ret",
    "5:",
    "cmp r8, 32",
    "jb 8f",
    "vmovdqu ymm0, ymmword ptr [rdx]",
    "vmovdqu ymm1, ymmword ptr [rdx + r8 - 32]",
    "vmovdqu ymmword ptr [rcx], ymm0",
    "vmovdqu ymmword ptr [rcx + r8 - 32], ymm1",
    "vzeroupper",
    "xor eax, eax",
    "ret",
    "8:",
    "cmp r8, 16",
    "jb 9f",
    "vmovdqu xmm0, xmmword ptr [rdx]",
    "vmovdqu xmm1, xmmword ptr [rdx + r8 - 16]",
    "vmovdqu xmmword ptr [rcx], xmm0",
    "vmovdqu xmmword ptr [rcx + r8 - 16], xmm1",
    "xor eax, eax",
    "ret",
    "9:",
    "cmp r8, 8",
    "jb 22f",
    "mov rax, qword ptr [rdx]",
    "mov r9, qword ptr [rdx + r8 - 8]",
    "mov qword ptr [rcx], rax",
    "mov qword ptr [rcx + r8 - 8], r9",
    "xor eax, eax",
    "ret",
    "22:",
    "cmp r8, 4",
    "jb 23f",
    "mov eax, dword ptr [rdx]",
    "mov r9d, dword ptr [rdx + r8 - 4]",
    "mov dword ptr [rcx], eax",
    "mov dword ptr [rcx + r8 - 4], r9d",
    "xor eax, eax",
    "ret",
    "23:",
    "test r8, r8",
    "jz 24f",
    // The first, the middle and the last of one to three bytes.
    "mov r9, r8",
    "shr r9, 1",
    "movzx eax, byte ptr [rdx]",
    "movzx r10d, byte ptr [rdx + r9]",
    "movzx r11d, byte ptr [rdx + r8 - 1]",
    "mov byte ptr [rcx], al",
    "mov byte ptr [rcx + r9], r10b",
    "mov byte ptr [rcx + r8 - 1], r11b",
    "24:",
    "xor eax, eax",
    "ret",
    ".globl larp_copy_bounded_end",
    "larp_copy_bounded_end:",
    ".globl larp_copy_bounded_fault",
    "larp_copy_bounded_fault:",
    "vzeroupper",
    "mov eax, 1",
    "ret",
    ".seh_endproc",
);

unsafe extern "C" {
    fn larp_copy_bounded(dst: *mut u8, src: *const u8, len: usize) -> u32;
    static larp_copy_bounded_at: u8;
    static larp_copy_bounded_end: u8;
    static larp_copy_bounded_fault: u8;
}

static BOUNDED: crate::live::Live = crate::live::Live::new("LARP_COPY_BOUNDED", true);

/// Whether copies go this way. Any two may go different ways.
#[inline]
pub(super) fn on() -> bool {
    BOUNDED.on()
}

/// Copies `len` bytes from `src` to `dst`; 0 if done, 1 if a page faulted (part of
/// `dst` may be written).
///
/// # Safety
///
/// AVX2 is there, `dst` is writable for `len` bytes, and the handler is installed or
/// `src` is readable for `len` bytes.
#[inline]
pub(super) unsafe fn copy(dst: *mut u8, src: *const u8, len: usize) -> u32 {
    // SAFETY: the caller's.
    unsafe { larp_copy_bounded(dst, src, len) }
}

/// Where a thread that faulted at `rip` goes on, if that is in the routine.
pub(super) fn caught(rip: usize) -> Option<usize> {
    let at = std::ptr::addr_of!(larp_copy_bounded_at) as usize;
    let end = std::ptr::addr_of!(larp_copy_bounded_end) as usize;
    (at..end).contains(&rip).then(|| std::ptr::addr_of!(larp_copy_bounded_fault) as usize)
}

#[cfg(test)]
mod tests {
    use windows_sys::Win32::System::Memory::{
        MEM_COMMIT, MEM_RESERVE, PAGE_NOACCESS, PAGE_READWRITE, PAGE_WRITECOMBINE, VirtualAlloc, VirtualProtect,
    };

    use super::*;

    const PAGE: usize = 4096;

    /// The routine, with the handler there. False where the processor has no AVX2.
    fn ready() -> bool {
        crate::safecopy::install();
        std::arch::is_x86_feature_detected!("avx2")
    }

    /// Two pages of our own with a page behind them that nothing may touch.
    fn two_pages() -> *mut u8 {
        let mut old = 0;
        // SAFETY: new memory of ours, kept to the end of the process.
        unsafe {
            let base = VirtualAlloc(std::ptr::null(), 3 * PAGE, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE).cast::<u8>();
            assert!(!base.is_null());
            assert_ne!(VirtualProtect(base.add(2 * PAGE).cast(), PAGE, PAGE_NOACCESS, &mut old), 0);
            base
        }
    }

    #[test]
    fn every_length_from_and_to_every_place_and_nothing_beside_it() {
        if !ready() {
            return;
        }
        let src: Vec<u8> = (0..2 * PAGE).map(|i| (i ^ (i >> 8) ^ (i >> 5)) as u8).collect();
        let mut dst = vec![0xccu8; 2 * PAGE];
        let mut check = |len: usize, from: usize, to: usize| {
            let span = to + len + 33;
            dst[..span].fill(0xcc);
            // SAFETY: both ranges are inside their buffers.
            assert_eq!(unsafe { copy(dst.as_mut_ptr().add(to), src.as_ptr().add(from), len) }, 0);
            assert!(dst[to..to + len] == src[from..from + len], "{len} bytes from {from} to {to}");
            assert!(dst[..to].iter().chain(&dst[to + len..span]).all(|&b| b == 0xcc), "beside {len} bytes from {from} to {to}");
        };
        for len in 0..=300 {
            for from in 0..32 {
                for to in 0..32 {
                    check(len, from, to);
                }
            }
        }
        for len in 301..=2500 {
            check(len, len % 31, len % 37);
            check(len, 0, 0);
            check(len, 16, 48);
        }
    }

    #[test]
    fn a_range_that_ends_where_memory_ends_is_copied_and_one_byte_more_is_not() {
        if !ready() {
            return;
        }
        let (src, dst) = (two_pages(), two_pages());
        for i in 0..2 * PAGE {
            // SAFETY: the two pages.
            unsafe { src.add(i).write((i ^ (i >> 7)) as u8) };
        }
        for len in 1..=PAGE + 100 {
            let at = 2 * PAGE - len;
            // SAFETY: both ranges end with the last byte before the third page; the
            // second copy's source has one byte more, whose fault the handler takes.
            unsafe {
                dst.add(at).write_bytes(0, len);
                assert_eq!(copy(dst.add(at), src.add(at), len), 0, "{len} bytes to the end");
                let (from, to) = (std::slice::from_raw_parts(src.add(at), len), std::slice::from_raw_parts(dst.add(at), len));
                assert!(from == to, "{len} bytes to the end");
                assert_eq!(copy(dst, src.add(at + 1), len), 1, "one byte past the end, of {len}");
            }
        }
        // The next copy after a fault, by the way the layer takes.
        let mut out = [0u8; 200];
        assert!(!crate::safecopy::copy_known(std::ptr::null(), out.as_mut_ptr(), out.len()));
        assert!(crate::safecopy::copy_known([7u8; 200].as_ptr(), out.as_mut_ptr(), out.len()) && out == [7; 200]);
    }

    type Routine = unsafe extern "C" fn(*mut u8, *const u8, usize) -> u32;

    /// As [`crate::safecopy::read_in_place`] with the switch off.
    unsafe extern "C" fn before(dst: *mut u8, src: *const u8, len: usize) -> u32 {
        use crate::safecopy::{larp_read_in_place, larp_read_in_place_avx2};
        // SAFETY: the caller's.
        unsafe { if len >= 64 { larp_read_in_place_avx2(dst, src, len) } else { larp_read_in_place(dst, src, len) } }
    }

    fn next(seed: &mut u64) -> usize {
        *seed = seed.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1_442_695_040_888_963_407);
        (*seed >> 33) as usize
    }

    /// Nanoseconds a copy of `len` bytes takes a thread, `threads` of them at it, each
    /// from any 4 bytes of the first `within` of its own part of `source` to the next
    /// 16 bytes of its ring.
    fn time(routine: Routine, source: &[u8], within: usize, len: usize, rings: &[usize], ring: usize, seed: u64) -> f64 {
        let (threads, part) = (rings.len(), source.len() / rings.len());
        let copies = (4 << 20) / len.max(400);
        let start = std::sync::Barrier::new(threads);
        let total: f64 = std::thread::scope(|scope| {
            let runs: Vec<_> = rings
                .iter()
                .enumerate()
                .map(|(t, &to)| {
                    let (start, mut seed) = (&start, seed ^ ((t as u64) << 40));
                    scope.spawn(move || {
                        let mine = &source[t * part..(t + 1) * part];
                        let room = within.clamp(2 * len, part) - len;
                        let from: Vec<usize> = (0..copies).map(|_| next(&mut seed) % room & !3).collect();
                        if within < part {
                            std::hint::black_box(mine[..room + len].iter().step_by(64).map(|&b| usize::from(b)).sum::<usize>());
                        }
                        let mut at = 0;
                        start.wait();
                        let began = std::time::Instant::now();
                        for &from in &from {
                            if at + len > ring {
                                at = 0;
                            }
                            // SAFETY: inside this thread's part and its ring.
                            unsafe { routine((to + at) as *mut u8, mine.as_ptr().add(from), len) };
                            at += len.next_multiple_of(16);
                        }
                        began.elapsed().as_secs_f64() * 1e9 / copies as f64
                    })
                })
                .collect();
            runs.into_iter().map(|run| run.join().expect("a thread that copies")).sum()
        });
        total / threads as f64
    }

    /// `cargo test -p larp-gpu copy_routine_speed -- --ignored --nocapture`: the routine
    /// and the two before it, into write-combined memory, by one thread and by ten at
    /// once. (The routines are the same in a debug build.)
    #[test]
    #[ignore = "a measurement"]
    fn copy_routine_speed() {
        const RING: usize = 4 << 20;
        if !ready() {
            return;
        }
        let ways: [(&str, Routine); 2] = [("before", before), ("now", larp_copy_bounded)];
        let source = vec![1u8; 200 << 20];
        let combined = PAGE_READWRITE | PAGE_WRITECOMBINE;
        // SAFETY: new memory of ours, kept to the end of the process.
        let ring = || unsafe { VirtualAlloc(std::ptr::null(), RING, MEM_COMMIT | MEM_RESERVE, combined) } as usize;
        let rings: Vec<usize> = (0..10).map(|_| ring()).collect();
        assert!(rings.iter().all(|&ring| ring != 0));
        println!("nanoseconds a copy, the middle one of seven looks:");
        println!("threads  source      bytes {}", ways.iter().map(|(name, _)| format!("{name:>11}")).collect::<String>());
        let mut seed = 1;
        for threads in [1, 10] {
            for (state, within) in [("memory", usize::MAX), ("near", 128 << 10)] {
                for len in [12, 40, 200, 700, 3000, 16 << 10, 256 << 10] {
                    let mut looks = vec![Vec::new(); ways.len()];
                    for _ in 0..7 {
                        for (way, (_, routine)) in ways.iter().enumerate() {
                            seed += 1;
                            looks[way].push(time(*routine, &source, within, len, &rings[..threads], RING, seed));
                        }
                    }
                    let row: String = looks
                        .iter_mut()
                        .map(|looks| {
                            looks.sort_by(f64::total_cmp);
                            format!("{:>11.0}", looks[looks.len() / 2])
                        })
                        .collect();
                    println!("{threads:>7}  {state:<7} {len:>9} {row}");
                }
            }
        }
    }
}
