//! libdeflate's whole-buffer zlib decompression (libdeflate 1.27, Eric Biggers, MIT), built from its source folder
//! by `build.rs`, behind a small safe type: one decompressor per thread.

use std::ffi::c_void;

unsafe extern "C" {
    fn libdeflate_alloc_decompressor() -> *mut c_void;
    fn libdeflate_free_decompressor(d: *mut c_void);
    fn libdeflate_zlib_decompress_ex(
        d: *mut c_void,
        input: *const c_void,
        in_nbytes: usize,
        out: *mut c_void,
        out_nbytes_avail: usize,
        actual_in_nbytes_ret: *mut usize,
        actual_out_nbytes_ret: *mut usize,
    ) -> i32;
    fn libdeflate_deflate_decompress_ex(
        d: *mut c_void,
        input: *const c_void,
        in_nbytes: usize,
        out: *mut c_void,
        out_nbytes_avail: usize,
        actual_in_nbytes_ret: *mut usize,
        actual_out_nbytes_ret: *mut usize,
    ) -> i32;
    fn libdeflate_adler32(adler: u32, buffer: *const c_void, len: usize) -> u32;
}

/// What a decompression ended with (`enum libdeflate_result`): 1 bad data, 2 short output (not given when the
/// actual size is asked for), 3 insufficient space.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Error(pub i32);

const BAD_DATA: Error = Error(1);

/// A decompressor (a few KB of tables); not shared between threads.
pub struct Decompressor(*mut c_void);

impl Decompressor {
    pub fn new() -> Option<Decompressor> {
        // SAFETY: a plain call; null when out of memory.
        let d = unsafe { libdeflate_alloc_decompressor() };
        (!d.is_null()).then_some(Decompressor(d))
    }

    /// Decompresses the zlib stream at the start of `input` into `out`: the bytes written (the stream may be
    /// shorter than `out`; bytes after the stream in `input` are left alone). Its Adler-32 is checked.
    pub fn zlib(&mut self, input: &[u8], out: &mut [u8]) -> Result<usize, Error> {
        let (mut used, mut written) = (0usize, 0usize);
        // SAFETY: a live decompressor; the input and output hold what is passed.
        let r = unsafe {
            libdeflate_zlib_decompress_ex(
                self.0,
                input.as_ptr().cast(),
                input.len(),
                out.as_mut_ptr().cast(),
                out.len(),
                &mut used,
                &mut written,
            )
        };
        if r == 0 { Ok(written) } else { Err(Error(r)) }
    }

    /// TENSOR: as [`Self::zlib`], but the Adler-32 is checked only when the stream does not fill `out` to the byte.
    /// One that does has passed deflate's own checks (its codes, its distances, its end) and has the length asked
    /// for; from a source that is trusted, a sum over every byte written tells little more.
    pub fn zlib_unsummed(&mut self, input: &[u8], out: &mut [u8]) -> Result<usize, Error> {
        let data = deflate_data(input).ok_or(BAD_DATA)?;
        let (mut used, mut written) = (0usize, 0usize);
        // SAFETY: a live decompressor; the input and output hold what is passed.
        let r = unsafe {
            libdeflate_deflate_decompress_ex(
                self.0,
                data.as_ptr().cast(),
                data.len(),
                out.as_mut_ptr().cast(),
                out.len(),
                &mut used,
                &mut written,
            )
        };
        if r != 0 {
            return Err(Error(r));
        }
        if written != out.len() {
            // SAFETY: the bytes just written.
            let sum = unsafe { libdeflate_adler32(1, out.as_ptr().cast(), written) };
            // (`used` is within `data`, which ends a sum's length before `input`.)
            if input[HEADER + used..][..SUM] != sum.to_be_bytes() {
                return Err(BAD_DATA);
            }
        }
        Ok(written)
    }
}

/// What a zlib stream has before its deflate data, and the Adler-32 after it.
const HEADER: usize = 2;
const SUM: usize = 4;

/// The deflate data at the start of a zlib stream's `input`, with all that follows but the last four bytes (the sum's,
/// if nothing follows the stream). None for a header libdeflate's zlib entry refuses: its check fails, another method,
/// a window over 32 KiB, a preset dictionary.
fn deflate_data(input: &[u8]) -> Option<&[u8]> {
    let data = input.get(HEADER..input.len().checked_sub(SUM)?)?;
    let header = u16::from_be_bytes([input[0], input[1]]);
    let taken = header % 31 == 0 && (header >> 8) & 0xF == 8 && header >> 12 <= 7 && (header >> 5) & 1 == 0;
    taken.then_some(data)
}

impl Drop for Decompressor {
    fn drop(&mut self) {
        // SAFETY: the decompressor this owns.
        unsafe { libdeflate_free_decompressor(self.0) };
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 4096 times `A`.
    const STREAM: [u8; 28] = [
        120, 156, 237, 193, 1, 13, 0, 0, 0, 194, 160, 108, 239, 95, 202, 30, 14, 40, 0, 0, 0, 160, 115, 3, 255, 173, 16,
        61,
    ];

    /// What `input` inflates to in `room` bytes: with its sum checked, and without.
    fn both(input: &[u8], room: usize) -> [Result<Vec<u8>, Error>; 2] {
        let mut d = Decompressor::new().unwrap();
        [false, true].map(|unsummed| {
            let mut out = vec![0; room];
            let n = if unsummed { d.zlib_unsummed(input, &mut out) } else { d.zlib(input, &mut out) };
            out.truncate(n?);
            Ok(out)
        })
    }

    #[test]
    fn without_the_sum_the_bytes_and_the_failures_are_the_same() {
        let whole = Ok(vec![0x41; 4096]);
        // To the byte, short of the room, and with other bytes after it.
        assert_eq!(both(&STREAM, 4096), [whole.clone(), whole.clone()]);
        assert_eq!(both(&STREAM, 5000), [whole.clone(), whole.clone()]);
        let more = [&STREAM[..], &[7; 9]].concat();
        assert_eq!(both(&more, 4096), [whole.clone(), whole.clone()]);
        assert_eq!(both(&more, 5000), [whole.clone(), whole]);
        // Too little room, a stream cut off, one too short to be one.
        assert_eq!(both(&STREAM, 4095), [Err(Error(3)), Err(Error(3))]);
        assert_eq!(both(&STREAM[..20], 4096), [Err(BAD_DATA), Err(BAD_DATA)]);
        assert_eq!(both(&STREAM[..5], 4096), [Err(BAD_DATA), Err(BAD_DATA)]);
        // Headers that are refused: the check, the method, the window, a dictionary.
        for header in [[120, 157], [121, 24], [136, 28], [120, 32]] {
            let mut stream = STREAM;
            stream[..2].copy_from_slice(&header);
            assert_eq!(both(&stream, 4096), [Err(BAD_DATA), Err(BAD_DATA)], "{header:?}");
        }
    }

    #[test]
    fn a_wrong_sum_fails_only_where_it_is_checked() {
        let mut stream = STREAM;
        stream[27] ^= 1;
        assert_eq!(both(&stream, 4096), [Err(BAD_DATA), Ok(vec![0x41; 4096])]);
        assert_eq!(both(&stream, 5000), [Err(BAD_DATA), Err(BAD_DATA)]);
    }
}
