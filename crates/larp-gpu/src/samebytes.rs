//! TENSOR: a 64-bit hash of texture memory, and with it whether an upload brings what the one before it brought
//! ([`Bytes`], [`Carried`]).

const P1: u64 = 0x9E37_79B1_85EB_CA87;
const P2: u64 = 0xC2B2_AE3D_27D4_EB4F;
const P3: u64 = 0x1656_67B1_9E37_79F9;
const P4: u64 = 0x85EB_CA77_C2B2_AE63;
const P5: u64 = 0x27D4_EB2F_1656_67C5;

#[inline(always)]
fn round(lane: u64, word: u64) -> u64 {
    lane.wrapping_add(word.wrapping_mul(P2)).rotate_left(31).wrapping_mul(P1)
}

/// XXH64: every word of `bytes` changes the lane it goes into, so one that differs is never lost before the end.
pub(crate) fn hash(bytes: &[u8], seed: u64) -> u64 {
    let (stripes, rest) = bytes.as_chunks::<32>();
    let mut h = if stripes.is_empty() {
        seed.wrapping_add(P5)
    } else {
        let mut lanes = [seed.wrapping_add(P1).wrapping_add(P2), seed.wrapping_add(P2), seed, seed.wrapping_sub(P1)];
        for stripe in stripes {
            let (words, _) = stripe.as_chunks::<8>();
            for (lane, word) in lanes.iter_mut().zip(words) {
                *lane = round(*lane, u64::from_le_bytes(*word));
            }
        }
        let h = [1, 7, 12, 18].iter().zip(lanes).fold(0u64, |h, (&by, lane)| h.wrapping_add(lane.rotate_left(by)));
        lanes.iter().fold(h, |h, &lane| (h ^ round(0, lane)).wrapping_mul(P1).wrapping_add(P4))
    };
    h = h.wrapping_add(bytes.len() as u64);
    let (words, rest) = rest.as_chunks::<8>();
    for word in words {
        h = (h ^ round(0, u64::from_le_bytes(*word))).rotate_left(27).wrapping_mul(P1).wrapping_add(P4);
    }
    let (halves, rest) = rest.as_chunks::<4>();
    for half in halves {
        h = (h ^ u64::from(u32::from_le_bytes(*half)).wrapping_mul(P1)).rotate_left(23).wrapping_mul(P2).wrapping_add(P3);
    }
    for &byte in rest {
        h = (h ^ u64::from(byte).wrapping_mul(P5)).rotate_left(11).wrapping_mul(P1);
    }
    h = (h ^ h >> 33).wrapping_mul(P2);
    h = (h ^ h >> 29).wrapping_mul(P3);
    h ^ h >> 32
}

/// The hash of the pieces `runs` (offset, length) of `bytes`, and of where they lie. What is between them is not
/// looked at.
pub(crate) fn hash_runs(bytes: &[u8], runs: &[(u64, u64)]) -> u64 {
    runs.iter().fold(0, |h, &(at, len)| hash(&bytes[at as usize..(at + len) as usize], h ^ at.wrapping_mul(P3)))
}

/// As [`hash_runs`], of [`PLACES`] places of [`PLACE`] bytes in each run only.
fn few_of(bytes: &[u8], runs: &[(u64, u64)]) -> u64 {
    const PLACES: usize = 64;
    const PLACE: usize = 64;
    runs.iter().fold(0, |h, &(at, len)| {
        let run = &bytes[at as usize..(at + len) as usize];
        if run.len() <= PLACES * PLACE {
            return hash(run, h ^ at);
        }
        (0..PLACES).fold(h ^ at, |h, n| {
            let from = (run.len() - PLACE) / (PLACES - 1) * n;
            hash(&run[from..from + PLACE], h)
        })
    })
}

/// What an event of the title's read of a texture's memory, hashed as far as somebody asks.
pub(crate) struct Bytes<'a> {
    bytes: &'a [u8],
    runs: &'a [(u64, u64)],
    few: std::cell::OnceCell<u64>,
    all: std::cell::OnceCell<u64>,
}

impl<'a> Bytes<'a> {
    pub(crate) fn new(bytes: &'a [u8], runs: &'a [(u64, u64)]) -> Bytes<'a> {
        Bytes { bytes, runs, few: Default::default(), all: Default::default() }
    }
}

/// What the last upload into a host copy at the title's events brought: from which level on, and the hashes of the
/// bytes. The hash of all of them is known only where the upload before it had the same few: a video's next picture
/// is told by those, a texture that stays the same is hashed whole from its second upload on and left out from the
/// third.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) struct Carried {
    few: Option<(u32, u64)>,
    all: Option<u64>,
}

impl Carried {
    /// What a host copy that has this holds once `bytes`, the levels from `from` on, went up behind it. Equal to
    /// this, with [`Carried::known`]: it holds them already.
    pub(crate) fn then(self, from: u32, bytes: &Bytes) -> Carried {
        let few = Some((from, *bytes.few.get_or_init(|| few_of(bytes.bytes, bytes.runs))));
        let all = (few == self.few).then(|| *bytes.all.get_or_init(|| hash_runs(bytes.bytes, bytes.runs)));
        Carried { few, all }
    }

    /// Whether all of its bytes were hashed.
    pub(crate) fn known(self) -> bool {
        self.all.is_some()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Uploads one after the other into one host copy: whether each goes up.
    fn go(uploads: &[(u32, &[u8])]) -> Vec<bool> {
        let mut held = Carried::default();
        uploads
            .iter()
            .map(|&(from, bytes)| {
                let runs = [(0, bytes.len() as u64)];
                let new = held.then(from, &Bytes::new(bytes, &runs));
                let goes = !(new.known() && new == held);
                if goes {
                    held = new;
                }
                goes
            })
            .collect()
    }

    #[test]
    fn only_the_same_bytes_of_the_same_levels_are_left_out() {
        let still = vec![5u8; 100_000];
        // A byte that is in none of the few places.
        let mut hidden = still.clone();
        hidden[70] = 6;
        assert_eq!(few_of(&still, &[(0, 100_000)]), few_of(&hidden, &[(0, 100_000)]));
        let mut seen = still.clone();
        seen[3] = 6;
        let (a, b, c) = (&still[..], &hidden[..], &seen[..]);
        assert_eq!(go(&[(0, a), (0, a), (0, a), (0, a)]), [true, true, false, false]);
        assert_eq!(go(&[(0, a), (0, a), (0, b), (0, b), (0, a), (0, a)]), [true, true, true, false, true, false]);
        assert_eq!(go(&[(0, a), (0, a), (0, c), (0, a), (0, a), (0, a)]), [true, true, true, true, true, false]);
        assert_eq!(go(&[(0, a), (0, a), (1, a), (0, a)]), [true, true, true, true]);
        assert_eq!(go(&[(0, b""), (0, b""), (0, b"")]), [true, true, false]);
    }

    #[test]
    fn a_picture_that_changes_is_not_hashed_whole() {
        let (a, b) = (vec![1u8; 50_000], vec![2u8; 50_000]);
        let runs = [(0, 50_000)];
        let held = Carried::default().then(0, &Bytes::new(&a, &runs));
        let bytes = Bytes::new(&b, &runs);
        assert!(!held.known() && !held.then(0, &bytes).known());
        assert!(bytes.all.get().is_none());
    }

    #[test]
    fn it_is_xxh64() {
        assert_eq!(hash(b"", 0), 0xEF46_DB37_51D8_E999);
        assert_eq!(hash(b"abc", 0), 0x44BC_2CF5_AD77_0999);
    }

    #[test]
    fn every_byte_and_every_place_counts() {
        let bytes: Vec<u8> = (0..32 * 5 + 15).map(|i| (i * 7) as u8).collect();
        let whole = [(0, bytes.len() as u64)];
        let was = hash_runs(&bytes, &whole);
        for i in 0..bytes.len() {
            let mut other = bytes.clone();
            other[i] ^= 1;
            assert_ne!(hash_runs(&other, &whole), was, "byte {i}");
        }
        assert_ne!(hash_runs(&[0; 128], &[(0, 32)]), hash_runs(&[0; 128], &[(64, 32)]));
        // Between the runs nothing counts.
        let mut other = bytes.clone();
        other[40] ^= 1;
        let runs = [(0, 32), (64, 32)];
        assert_eq!(hash_runs(&other, &runs), hash_runs(&bytes, &runs));
        other[64] ^= 1;
        assert_ne!(hash_runs(&other, &runs), hash_runs(&bytes, &runs));
    }
}
