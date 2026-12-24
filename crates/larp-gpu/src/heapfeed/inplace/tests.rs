use std::collections::VecDeque;

use super::*;
use crate::heapfeed::merge_in_seq;

/// The buffers of the tests' copies.
const SECTION: u8 = 1;
const UPLOAD: u8 = 2;
/// The heap's first byte in the section.
const SHOWN_AT: u64 = 160;

/// Numbers that a failing run repeats.
struct Random(u64);

impl Random {
    fn below(&mut self, n: usize) -> usize {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        (self.0 % n as u64) as usize
    }
}

/// A copy staged at its announcement, `upload` holding what it carries.
fn stage(queued: &mut Vec<Queued<u8>>, upload: &mut Vec<u32>, seq: u64, at: u64, bytes: &[u32]) {
    let (offset, len) = (upload.len() as u64, bytes.len() as u64);
    upload.extend_from_slice(bytes);
    queued.push(Queued { seq, buffer: UPLOAD, offset, arena: Some(0), data: 0, at, len, pieces: 1, room: len, in_place: false });
}

/// What `copy` carries at place `i` of it, read now.
fn carried(copy: &Queued<u8>, i: u64, memory: &[u32], upload: &[u32]) -> u32 {
    assert_eq!(copy.buffer, if copy.in_place { SECTION } else { UPLOAD });
    if copy.in_place { memory[(copy.offset - SHOWN_AT + i) as usize] } else { upload[(copy.offset + i) as usize] }
}

#[test]
fn a_range_has_its_offset_where_the_section_shows_all_of_it() {
    // The section's first pages lie before the heap's range, and it ends inside it.
    let shown = Stretch { from: 0x1_0000, to: 0x9_0000, offset: 0x2_0000 };
    let shows = shown.within(0x4_0000, 0x20_0000).unwrap();
    assert_eq!(shows, Stretch { from: 0x4_0000, to: 0x9_0000, offset: 0x5_0000 });
    assert_eq!(shows.offset_of(0x4_0000, 0x4_0001), Some(0x5_0000));
    assert_eq!(shows.offset_of(0x8_ffff, 0x9_0000), Some(0x9_ffff));
    assert_eq!(shows.offset_of(0x3_ffff, 0x5_0000), None);
    assert_eq!(shows.offset_of(0x8_0000, 0x9_0001), None);
    assert_eq!(shows.offset_of(0x5_0000, 0x5_0000), None);
    assert_eq!(shown.within(0x9_0000, 0x20_0000), None);
}

#[test]
fn only_a_mapping_inside_the_heap_ends_the_reads_in_place() {
    let (start, end) = (0x40_0000, 0x80_0000);
    for (at, len, met) in [
        (0x3f_0000, 0x1_0000, false),
        (0x3f_0000, 0x1_0001, true),
        (0x50_0000, 0, false),
        (0x7f_ffff, 1, true),
        (0x80_0000, 0x1_0000, false),
        (0, usize::MAX, true),
    ] {
        assert_eq!(meets(at, len, start, end), met, "{at:#x}+{len:#x}");
    }
}

#[test]
fn a_copy_in_place_joins_the_one_it_follows() {
    let mut queued = Vec::new();
    queue(&mut queued, 5, SECTION, 160, 0, 8);
    // Next to it in title memory and numbered right behind it.
    queue(&mut queued, 6, SECTION, 168, 8, 8);
    let parts = |queued: &[Queued<u8>]| queued.iter().map(|q| (q.seq, q.offset, q.at, q.len, q.pieces)).collect::<Vec<_>>();
    assert_eq!(parts(&queued), [(5, 160, 0, 16, 0)]);
    // A copy numbered in between, in whichever shard, keeps the two apart.
    queue(&mut queued, 8, SECTION, 176, 16, 8);
    // So do a gap, another buffer, and a staged copy.
    queue(&mut queued, 9, SECTION, 192, 32, 8);
    queue(&mut queued, 10, SECTION + 9, 200, 40, 8);
    stage(&mut queued, &mut Vec::new(), 11, 48, &[1; 8]);
    queue(&mut queued, 12, SECTION, 8, 56, 8);
    assert_eq!(
        parts(&queued),
        [(5, 160, 0, 16, 0), (8, 176, 16, 8, 0), (9, 192, 32, 8, 0), (10, 200, 40, 8, 0), (11, 0, 48, 8, 1), (12, 8, 56, 8, 0)]
    );
}

/// Ranges read in place and staged ones over the same bytes, announced
/// through several shards and taken by several submissions, leave the card
/// buffer as if each had been copied when it was announced.
#[test]
fn copies_reach_the_card_in_the_order_they_were_announced() {
    const HEAP: usize = 256;
    let mut random = Random(0x9e37_79b9_7f4a_7c15);
    // Title memory stands still here: what a copy in place carries is known by its place.
    let memory: Vec<u32> = (0..HEAP as u32).collect();
    let (mut announced, mut sent) = (0, 0);
    for _ in 0..300 {
        let (mut card, mut expected, mut upload) = (vec![0; HEAP], vec![0; HEAP], Vec::new());
        let mut shards: [Vec<Queued<u8>>; 3] = Default::default();
        let (mut seq, mut stamp, mut follow) = (0, 1000, 0);
        for _ in 0..1 + random.below(60) {
            // Half of them go on where the one before ended, so that they join.
            let at = if random.below(2) == 0 && follow < HEAP { follow } else { random.below(HEAP) };
            let len = 1 + random.below((HEAP - at).min(24));
            follow = at + len;
            let shard = &mut shards[random.below(3) / 2];
            if random.below(3) != 0 {
                queue(shard, seq, SECTION, SHOWN_AT + at as u64, at as u64, len as u64);
                expected[at..at + len].copy_from_slice(&memory[at..at + len]);
            } else {
                stamp += 1;
                stage(shard, &mut upload, seq, at as u64, &vec![stamp; len]);
                expected[at..at + len].fill(stamp);
            }
            seq += 1;
            announced += 1;
            if random.below(12) == 0 {
                sent += run(&mut shards, &memory, &upload, &mut card);
            }
        }
        sent += run(&mut shards, &memory, &upload, &mut card);
        assert_eq!(card, expected);
    }
    assert!(sent < announced, "{announced} announced, none joined");
}

/// One submission takes the shards' queues and the copies run in its order:
/// how many.
fn run(shards: &mut [Vec<Queued<u8>>; 3], memory: &[u32], upload: &[u32], card: &mut [u32]) -> usize {
    let mut all = Vec::new();
    merge_in_seq(&mut all, shards.iter_mut().map(std::mem::take), |q| q.seq);
    for copy in &all {
        for i in 0..copy.len {
            card[(copy.at + i) as usize] = carried(copy, i, memory, upload);
        }
    }
    all.len()
}

/// The life of a page (the module's notes), played with every part running
/// when it likes: two contexts of the title's on two of its queues, what they
/// post waiting for the submit thread, the copy queue one byte at a time, the
/// lists of the two host queues, the relay, and a title that writes over a
/// page the moment its fence allows it.
struct Life {
    random: Random,
    memory: Vec<u32>,
    card: Vec<u32>,
    upload: Vec<u32>,
    stamp: u32,
    shards: [Vec<Queued<u8>>; 3],
    /// What was announced, by number: where, and the bytes there then.
    told: Vec<(usize, Vec<u32>)>,
    contexts: [Context; 2],
    /// What each of the title's queues was given and not yet run.
    posted: [VecDeque<Posted>; 2],
    line: VecDeque<InLine>,
    /// Every copy sent, how many have run, and how far the next one has.
    copies: Vec<Queued<u8>>,
    copied: (usize, u64),
    fences: [u64; 2],
    signals: u64,
    free: Vec<usize>,
    /// Pages released: the queue and the value of its fence that frees each.
    released: Vec<(usize, u64, usize)>,
    /// Whether a fence is set when its flights have landed (the layer's
    /// rule), or as soon as they are sent.
    landed_first: bool,
    seen: Seen,
}

/// Bytes the lists read, those of them that were not what was written for the
/// list, and bytes the copy queue brought that were not what was announced.
#[derive(Clone, Copy, Debug, Default)]
struct Seen {
    read: usize,
    wrong: usize,
    newer: usize,
}

/// A context's page: the bytes from `cursor` on are written, those from
/// `mark` on announced; the full pages it still holds; and what its lists
/// read since its last batch.
#[derive(Default)]
struct Context {
    page: Option<(usize, usize, usize)>,
    retired: Vec<usize>,
    reads: Vec<(usize, u32)>,
}

enum Posted {
    /// A batch by what its lists read: nothing where they do nothing.
    Batch(Vec<(usize, u32)>),
    Signal(u64),
}

enum InLine {
    /// A flight: its queue, the copies it waits for, what is left to read.
    Flight(usize, usize, Vec<(usize, u32)>),
    Signal(usize, u64),
}

const PAGES: usize = 10;
const PAGE: usize = 8;

impl Life {
    fn new(seed: u64, landed_first: bool) -> Life {
        Life {
            random: Random(seed),
            memory: vec![0; PAGES * PAGE],
            card: vec![0; PAGES * PAGE],
            upload: Vec::new(),
            stamp: 0,
            shards: Default::default(),
            told: Vec::new(),
            contexts: Default::default(),
            posted: Default::default(),
            line: VecDeque::new(),
            copies: Vec::new(),
            copied: (0, 0),
            fences: [0; 2],
            signals: 0,
            free: (0..PAGES).collect(),
            released: Vec::new(),
            landed_first,
            seen: Seen::default(),
        }
    }

    fn write(&mut self, at: usize) -> u32 {
        self.stamp += 1;
        self.memory[at] = self.stamp;
        self.stamp
    }

    /// A context writes a few bytes of its page, top down, for its lists; a
    /// full one it retires and holds.
    fn records(&mut self, c: usize) {
        if let Some((page, 0, _)) = self.contexts[c].page {
            self.contexts[c].page = None;
            self.contexts[c].retired.push(page);
        }
        let (page, cursor, mark) = match self.contexts[c].page {
            Some(page) => page,
            None if self.free.is_empty() => return,
            None => {
                let i = self.random.below(self.free.len());
                (self.free.swap_remove(i), PAGE, PAGE)
            }
        };
        let to = cursor - self.random.below(cursor + 1);
        for i in to..cursor {
            let stamp = self.write(page * PAGE + i);
            self.contexts[c].reads.push((page * PAGE + i, stamp));
        }
        self.contexts[c].page = Some((page, to, mark));
    }

    /// `[from, to)` announced, through any shard: read in place, or staged
    /// as with the switch off, which turns whenever it likes.
    fn announces(&mut self, from: usize, to: usize) {
        if from == to {
            return;
        }
        let (shard, seq) = (self.random.below(3), self.told.len() as u64);
        if self.random.below(5) != 0 {
            queue(&mut self.shards[shard], seq, SECTION, SHOWN_AT + from as u64, from as u64, (to - from) as u64);
        } else {
            stage(&mut self.shards[shard], &mut self.upload, seq, from as u64, &self.memory[from..to]);
        }
        self.told.push((from, self.memory[from..to].to_vec()));
    }

    /// A context's batch. The pages it retired are read once more, told
    /// whole, and held on or released; its own page it keeps, as at a kick,
    /// or releases. One batch in six does nothing on the card.
    fn enqueues(&mut self, c: usize) {
        let Context { page, retired, mut reads } = std::mem::take(&mut self.contexts[c]);
        if page.is_none() && retired.is_empty() {
            return;
        }
        let mut released = Vec::new();
        for page in retired {
            let at = page * PAGE + self.random.below(PAGE);
            reads.push((at, self.memory[at]));
            self.announces(page * PAGE, (page + 1) * PAGE);
            if self.random.below(3) == 0 {
                released.push(page);
            } else {
                self.contexts[c].retired.push(page);
            }
        }
        if let Some((page, cursor, mark)) = page {
            if self.random.below(3) == 0 {
                self.announces(page * PAGE + cursor, page * PAGE + mark);
                self.contexts[c].page = Some((page, cursor, cursor));
            } else {
                self.announces(page * PAGE, page * PAGE + mark);
                released.push(page);
            }
        }
        if self.random.below(6) == 0 {
            reads.clear();
        }
        self.signals += 1;
        self.posted[c].extend([Posted::Batch(reads), Posted::Signal(self.signals)]);
        self.released.extend(released.into_iter().map(|page| (c, self.signals, page)));
    }

    /// The submit thread takes the next thing a queue was given.
    fn submits(&mut self, c: usize) {
        match self.posted[c].pop_front() {
            Some(Posted::Batch(reads)) if !reads.is_empty() => {
                let mut all = Vec::new();
                merge_in_seq(&mut all, self.shards.iter_mut().map(std::mem::take), |q| q.seq);
                self.copies.extend(all);
                self.line.push_back(InLine::Flight(c, self.copies.len(), reads));
            }
            Some(Posted::Signal(value)) => {
                if self.line.is_empty() || !self.landed_first {
                    self.fences[c] = value;
                } else {
                    self.line.push_back(InLine::Signal(c, value));
                }
            }
            _ => {}
        }
    }

    /// The copy queue carries one more byte.
    fn copies(&mut self) {
        let (n, i) = self.copied;
        let Some(copy) = self.copies.get(n) else { return };
        let (at, brought) = ((copy.at + i) as usize, carried(copy, i, &self.memory, &self.upload));
        // (A copy joined is numbered as its first range; the others follow.)
        let mut told = self.told[copy.seq as usize..].iter();
        let (from, bytes) = told.find(|(from, bytes)| (*from..from + bytes.len()).contains(&at)).unwrap();
        self.seen.newer += usize::from(brought != bytes[at - from]);
        self.card[at] = brought;
        self.copied = if i + 1 == copy.len { (n + 1, 0) } else { (n, i + 1) };
    }

    /// A list of host queue `c` reads one more byte, once the copies it waits
    /// for have run.
    fn draws(&mut self, c: usize) {
        let next = self.line.iter_mut().find_map(|l| match l {
            InLine::Flight(queue, behind, reads) if *queue == c && !reads.is_empty() => Some((*behind, reads)),
            _ => None,
        });
        if let Some((behind, reads)) = next
            && self.copied.0 >= behind
        {
            let i = self.random.below(reads.len());
            let (at, stamp) = reads.swap_remove(i);
            self.seen.read += 1;
            self.seen.wrong += usize::from(self.card[at] != stamp);
        }
    }

    /// The relay lands what has run, from the front of the line.
    fn lands(&mut self) {
        while let Some(front) = self.line.front() {
            match front {
                InLine::Flight(_, _, reads) if !reads.is_empty() => return,
                InLine::Flight(..) => {}
                InLine::Signal(c, value) => {
                    let (c, value) = (*c, *value);
                    if self.landed_first {
                        self.fences[c] = value;
                    }
                }
            }
            self.line.pop_front();
        }
    }

    /// The title finds pages free again and writes over them at once.
    fn frees(&mut self) {
        let fences = self.fences;
        let (free, held): (Vec<_>, Vec<_>) =
            std::mem::take(&mut self.released).into_iter().partition(|&(c, value, _)| fences[c] >= value);
        self.released = held;
        for (_, _, page) in free {
            for i in 0..PAGE {
                self.write(page * PAGE + i);
            }
            self.free.push(page);
        }
    }

    fn play(mut self) -> Seen {
        for _ in 0..20_000 {
            let c = self.random.below(2);
            match self.random.below(24) {
                0..3 => self.records(c),
                3 => self.enqueues(c),
                4..6 => self.submits(c),
                6..14 => self.copies(),
                14..20 => self.draws(c),
                20..22 => self.lands(),
                _ => self.frees(),
            }
        }
        self.seen
    }
}

#[test]
fn a_page_is_read_before_the_title_can_write_it_again() {
    let play = |landed_first| {
        (1..=60).map(|seed| Life::new(seed * 0x1234_5678_9abd, landed_first).play()).fold(Seen::default(), |all, one| Seen {
            read: all.read + one.read,
            wrong: all.wrong + one.wrong,
            newer: all.newer + one.newer,
        })
    };
    // Copies of batches with nothing for the card do bring newer bytes, and no list reads them.
    let seen = play(true);
    println!("the layer's rule: {seen:?}");
    assert!(seen.read > 50_000 && seen.newer > 0 && seen.wrong == 0, "{seen:?}");
    // The model sees a page lost: with fences set as soon as a submission is sent, some are.
    let seen = play(false);
    println!("fences set at the submission: {seen:?}");
    assert!(seen.wrong > 0, "{seen:?}");
}
