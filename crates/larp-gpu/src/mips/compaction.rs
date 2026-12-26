//! TENSOR: the textures the compaction moves: which they are, where each goes, and when its handles show it.
//!
//! A look walks every handle of the title's for the textures of the heaps that are to empty, has the driver
//! place up to 48 new ones, and shows them. All of it ran in the submission, under the handles' lock: 2 to 6 ms
//! of one frame in four for as long as textures stream on a card that is short of room (i5-10400F: 21 of the
//! 68 ms that `Host::texture_send` took of the seven longest frames of a burst), and for as long the title's
//! own threads stood wherever they asked for a handle.
//!
//! So a thread of its own looks and places ([`frame`], [`look`]): the walk in pieces of [`WALKED`] handles,
//! which give the lock up in between, the placements with no lock held. What it placed waits in [`READY`] with
//! nothing shown of it. The submission shows it, a few textures a frame ([`publish`]): it checks each group
//! again as the look did ([`still`]) under the lock it is changed under, so what the title did meanwhile (a
//! change opened, a handle released, an object made) leaves the texture where it was and lets the new one go.
//! It waits for no lock: a storage worker that holds the handles puts the rest off to the next frame.
//! The store's trim, once a frame as well, goes with the look.
//!
//! The thread has the ordinary priority, and one above it while it holds the handles' lock
//! ([`with_mips_above`]): stopped with the lock in its hands while all processors are busy, it would hold up
//! the title's threads that wait for it.
//!
//! After VODKA 0.8 (`mips/maintenance.rs`, from MrHumanRebel's #947, LarpCity #5698). `LARP_COMPACT_WORKER=0`:
//! the submission does it all, as before; what was placed by then it still shows.

use super::*;

static WORKER: crate::live::Live = crate::live::Live::new("LARP_COMPACT_WORKER", true);

/// The handles walked under one hold of the lock (about 0.1 ms), and the rest between two holds: long enough
/// for a thread that waits to have the lock, which a lock taken again at once would not give it.
const WALKED: usize = 1024;
const BETWEEN: std::time::Duration = std::time::Duration::from_micros(200);

/// The most textures, and bytes, shown anew in a submission's drain, and with streamed ones left waiting by
/// the frame's share: a texture moved looks the same, one that streams in is waited for. (These are their only
/// bounds: they are no exchanges of the share, of which 4 a frame in 24 were theirs.)
const SHOWN: usize = 12;
const SHOWN_BYTES: u64 = 16 << 20;
const SHOWN_BEHIND: usize = 4;

/// Placed, not shown yet, those of the emptiest heaps first.
static READY: Mutex<VecDeque<Placement>> = Mutex::new(VecDeque::new());

/// Since the start: textures placed that were not to be moved any more by the time they were to be shown.
static OUTDATED: AtomicU64 = AtomicU64::new(0);

pub(super) fn outdated() -> u64 {
    OUTDATED.load(Relaxed)
}

/// A texture to move: the place of its heap among those to empty, its name, and the handles that show it.
pub(super) struct Group {
    rank: usize,
    hosted: Arc<Hosted>,
    name: Option<Name>,
    handles: Vec<u64>,
}

/// A texture to move with the one placed for it elsewhere, and its subresources and bytes.
pub(super) struct Placement {
    group: Group,
    into: Arc<Hosted>,
    count: u32,
    bytes: u64,
}

/// The heaps to empty, by their number: the place of each among them.
pub(super) struct Ranks<'a> {
    heaps: &'a [u64],
    /// Built only where a scan of them costs more.
    by: HashMap<u64, usize>,
}

impl<'a> Ranks<'a> {
    pub(super) fn of(heaps: &'a [u64]) -> Ranks<'a> {
        let mut by = HashMap::new();
        if heaps.len() > 12 {
            by.reserve(heaps.len());
            for (index, &heap) in heaps.iter().enumerate() {
                by.entry(heap).or_insert(index);
            }
        }
        Ranks { heaps, by }
    }

    pub(super) fn at(&self, heap: u64) -> Option<usize> {
        if self.by.is_empty() { self.heaps.iter().position(|&h| h == heap) } else { self.by.get(&heap).copied() }
    }
}

/// Whether the texture `r` shows may be moved, as far as `r` goes: no change of the handle's is open (one
/// copies from the texture shown when it completes), its own copy is behind every list, and a loaded
/// handle's is on the card and no resource object's.
fn movable(r: &Record, hosted: &Hosted) -> bool {
    r.changes.is_empty()
        && hosted.settled()
        && r.loaded.as_ref().is_none_or(|l| l.objects == 0 && l.unsent.is_none() && l.sent)
}

/// Whether every user of the group's texture is a handle of the group: no open change took it.
fn all_show(store: &Store, g: &Group) -> bool {
    match g.name {
        Some(name) => {
            store.by_name.get(&name).is_some_and(|s| Arc::ptr_eq(&s.hosted, &g.hosted) && s.users as usize == g.handles.len())
        }
        None => g.handles.len() == 1,
    }
}

/// The kept textures of those heaps go first: nothing shows them. How many.
/// (In the PC's memory they cost the card nothing.)
pub(super) fn drop_kept(store: &mut Store, ranks: &Ranks, to: crate::texheap::MoveTo) -> u64 {
    if to == crate::texheap::MoveTo::Card {
        return 0;
    }
    let dropped = store.drop_where(crate::frame::current(), |s| ranks.at(s.hosted.heap()).is_some());
    COMPACTED[2].fetch_add(dropped, Relaxed);
    dropped
}

/// The shown textures a walk found that are to move, by texture, and those of them that must stay.
#[derive(Default)]
pub(super) struct Found {
    groups: HashMap<usize, Group>,
    blocked: HashSet<usize>,
}

impl Found {
    /// Walks `slots`, the first of them the title's number `first`; `rank`: the place of a texture among those that are
    /// to move, by its heap's or by its own.
    pub(super) fn walk(&mut self, slots: &[Slot], first: usize, mut rank: impl FnMut(&Hosted) -> Option<usize>) {
        for (index, slot) in slots.iter().enumerate() {
            let Some(r) = slot.record.as_ref() else { continue };
            let Some((_, _, hosted)) = r.shown.as_ref() else { continue };
            let Some(rank) = rank(hosted) else { continue };
            let key = Arc::as_ptr(hosted) as usize;
            if !movable(r, hosted) {
                self.blocked.insert(key);
                continue;
            }
            let group = self
                .groups
                .entry(key)
                .or_insert_with(|| Group { rank, hosted: hosted.clone(), name: r.shown_name, handles: Vec::new() });
            if group.name != r.shown_name {
                self.blocked.insert(key);
            }
            group.handles.push(handle_of((first + index) as u32, slot.generation));
        }
    }

    /// Those to move, of the first heap to empty first.
    pub(super) fn order(self, store: &Store) -> Vec<Group> {
        let Found { groups, blocked } = self;
        let mut order: Vec<Group> =
            groups.into_iter().filter(|(key, g)| !blocked.contains(key) && all_show(store, g)).map(|(_, g)| g).collect();
        order.sort_unstable_by_key(|g| (g.rank, g.handles[0]));
        order
    }
}

/// What came of asking for a place for a texture.
pub(super) enum Place {
    At { into: Arc<Hosted>, count: u32, bytes: u64 },
    /// There is none for it.
    None,
    /// It is not one that is moved.
    Stays,
}

/// A place `to` for the texture of `hosted` (`crate::texheap::relocate`), and it made there.
pub(super) fn relocated_to(host: &crate::host::Host, hosted: &Hosted, to: crate::texheap::MoveTo) -> Place {
    let Some(old) = hosted.made() else { return Place::Stays };
    let Some(count) = single_plane_subresources(hosted.desc()) else { return Place::Stays };
    match crate::texheap::relocate(host, old, to) {
        // (A card with no place for it has the system put it into the PC's memory, where it would stay. Nothing names it yet:
        // it goes at once.)
        Some((texture, _)) if to == crate::texheap::MoveTo::Own && crate::pictures::landed_outside(host, &texture) => Place::None,
        Some((texture, bytes)) => Place::At { into: hosted.moved(texture, bytes), count, bytes },
        None => Place::None,
    }
}

/// Has the textures of `order` placed by `place`, as many as a look may, at most `most` bytes of them, and
/// none once `late`.
pub(super) fn place(
    order: Vec<Group>,
    most: u64,
    late: impl Fn() -> bool,
    mut place: impl FnMut(&Hosted) -> Place,
) -> Vec<Placement> {
    let (mut placed, mut taken, mut refused) = (Vec::new(), 0u64, 0u32);
    for group in order {
        if placed.len() >= COMPACT_MOST_TEXTURES || taken >= most || refused >= COMPACT_MOST_REFUSED || late() {
            break;
        }
        match place(&group.hosted) {
            Place::At { into, count, bytes } => {
                taken += bytes;
                placed.push(Placement { group, into, count, bytes });
            }
            Place::None => {
                refused += 1;
                COMPACTED[3].fetch_add(1, Relaxed);
            }
            Place::Stays => {}
        }
    }
    placed
}

/// Whether the group is still what the look found: every handle of it lives and shows its texture under the
/// same name, which may be moved and has no other user.
fn still(m: &mut Mips, g: &Group) -> bool {
    all_show(&m.store, g)
        && g.handles.iter().all(|&handle| {
            record(m, handle).is_ok_and(|r| {
                r.shown_name == g.name
                    && r.shown.as_ref().is_some_and(|(_, _, shown)| Arc::ptr_eq(shown, &g.hosted))
                    && movable(r, &g.hosted)
            })
        })
}

/// The group's handles show the texture placed for it from now on, by `show` ([`exchange_moved`]) with the one
/// copy of all its levels before the first of them.
pub(super) fn show_moved(
    m: &mut Mips,
    p: &Placement,
    mut show: impl FnMut(u64, &Record, u32, Arc<Shape>, Arc<Hosted>, Vec<Op>),
) {
    let (g, new) = (&p.group, &p.into);
    let mut ops = vec![Op::Copy {
        from: g.hosted.clone(),
        into: new.clone(),
        subresources: (0..p.count).map(|i| (i, i)).collect(),
        bytes: p.bytes,
    }];
    for &handle in &g.handles {
        let Ok(r) = record_in(&mut m.slots, handle) else { continue };
        let Some((first, shape, _)) = r.shown.clone() else { continue };
        show(handle, r, first, shape.clone(), new.clone(), std::mem::take(&mut ops));
        r.shown = Some((first, shape, new.clone()));
        // (Its levels are read from the old one until the copy is on the queue.)
        if let Some(l) = r.loaded.as_mut() {
            l.moved_from = Some(g.hosted.clone());
        }
    }
    if let Some(s) = g.name.and_then(|name| m.store.by_name.get_mut(&name))
        && Arc::ptr_eq(&s.hosted, &g.hosted)
    {
        s.hosted = new.clone();
    }
}

pub(super) fn count_moved<'a>(placed: impl Iterator<Item = &'a Placement>) {
    let (textures, bytes) = placed.fold((0, 0), |(n, bytes), p| (n + 1, bytes + p.bytes));
    COMPACTED[0].fetch_add(textures, Relaxed);
    COMPACTED[1].fetch_add(bytes, Relaxed);
}

/// Of `ready` the first `most` textures and [`SHOWN_BYTES`] that are still to be moved, and those before them
/// that are not any more.
fn turn(ready: &mut VecDeque<Placement>, most: usize, mut still: impl FnMut(&Group) -> bool) -> (Vec<Placement>, Vec<Placement>) {
    let (mut now, mut outdated, mut bytes) = (Vec::new(), Vec::new(), 0);
    while now.len() < most && bytes < SHOWN_BYTES {
        let Some(p) = ready.pop_front() else { break };
        if still(&p.group) {
            bytes += p.bytes;
            now.push(p);
        } else {
            outdated.push(p);
        }
    }
    (now, outdated)
}

/// Shows what the look placed, a frame's part of it, unless another thread has the handles now.
fn publish() {
    let Ok(mut ready) = READY.try_lock() else { return };
    if ready.is_empty() {
        return;
    }
    let Some(mut guard) = MIPS.try_lock() else { return };
    let Some(m) = guard.as_mut() else { return };
    let most = if some_left() { SHOWN_BEHIND } else { SHOWN };
    let (now, outdated) = turn(&mut ready, most, |g| still(m, g));
    for p in &now {
        show_moved(m, p, exchange_moved);
    }
    drop(guard);
    drop(ready);
    count_moved(now.iter());
    // (Their textures go with no lock held.)
    OUTDATED.fetch_add(outdated.len() as u64, Relaxed);
}

/// Once a frame, from the thread that submits it: shows what waits, and has the worker look. False where the
/// submission is to look itself.
pub(super) fn frame() -> bool {
    publish();
    if !WORKER.on() {
        return false;
    }
    static THREAD: OnceLock<Option<Ahead<()>>> = OnceLock::new();
    let thread = THREAD.get_or_init(|| Ahead::start("larp-mips-compact", 1, |()| look()));
    // (Full: it has not come to the last frame's yet, and takes this one with it.)
    thread.as_ref().is_some_and(|thread| thread.give(()) != Given::Stopped)
}

/// The worker's part of a frame.
fn look() {
    let _zone = larp_tracy::zone!("mips: the store's trim and the compaction's look");
    with_mips_above(|m| m.store.trim());
    if compact_enabled() && READY.lock().unwrap_or_else(|e| e.into_inner()).is_empty() {
        if crate::pictures::tells() {
            tell();
        }
        // (What the picture is drawn with first: with their copies waiting to be shown nothing else is looked for.)
        if crate::pictures::look().is_some_and(keep) {
            return;
        }
        check_compaction(crate::frame::current(), |heaps, to, most| Some(prepare(heaps, to, most)));
    }
}

/// Every handle walked in pieces, with the lock given up in between.
fn walk_all(mut rank: impl FnMut(&Hosted) -> Option<usize>) -> Found {
    let mut found = Found::default();
    let mut from = 0;
    while with_mips_above(|m| {
        let end = m.slots.len().min(from + WALKED);
        found.walk(m.slots.get(from..end).unwrap_or_default(), from, &mut rank);
        from = end;
        from < m.slots.len()
    }) {
        std::thread::sleep(BETWEEN);
    }
    found
}

/// The texture as the slots of the view heap know it.
fn address(hosted: &Hosted) -> Option<usize> {
    use windows::core::Interface;
    hosted.made().map(|texture| texture.as_raw() as usize)
}

/// For the bench: of what every heap holds, what was drawn with lately.
fn tell() {
    let named = crate::pictures::lately();
    let (mut seen, mut heaps) = (HashSet::new(), HashMap::new());
    walk_all(|hosted| {
        if let Some(texture) = address(hosted)
            && seen.insert(texture)
        {
            let bytes = hosted.bytes().unwrap_or(0);
            let [all, drawn, road]: &mut [u64; 3] = heaps.entry(hosted.heap()).or_default();
            *all += bytes;
            if let Some(by_road) = named.get(&texture) {
                *drawn += bytes;
                *road += if *by_road { bytes } else { 0 };
            }
        }
        None
    });
    crate::pictures::tell(heaps);
}

/// What [`crate::pictures`] asks for: what the picture is drawn with comes onto the card, each into a heap of its own, what it
/// is drawn with no more goes back among the others or gives room. True: some wait to be shown.
fn keep(wish: crate::pictures::Wish) -> bool {
    use crate::pictures::{Came, Met, Walked};
    use crate::texheap::{MoveTo, OWN_HEAP};
    use windows::core::Interface;
    /// So many that find no place on the card, and no more is tried at this look: the next would find none either, and each
    /// costs the card's driver a heap made for nothing.
    const NO_PLACE: u32 = 3;
    let Some(host) = crate::host::host() else { return false };
    let began = std::time::Instant::now();
    let met = |hosted: &Hosted| {
        let (texture, heap) = (address(hosted)?, hosted.heap());
        let own = || hosted.made().and_then(crate::texheap::own_heap_of).map_or(0, |heap| heap.as_raw() as usize);
        Some(Met { texture, heap, own: (heap == OWN_HEAP).then(own), bytes: hosted.bytes().unwrap_or(0) })
    };
    let mut walked = Walked::default();
    let found = walk_all(|hosted| {
        let met = met(hosted)?;
        walked.meets(&wish, &met);
        wish.rank(&met)
    });
    let order = with_mips_above(|m| {
        // (Those nothing shows any more are found by no walk.)
        let own_too = wish.goes_back() || wish.most_off() != 0;
        let dropped = m.store.drop_where(crate::frame::current(), |s| {
            let heap = s.hosted.heap();
            own_too && heap == OWN_HEAP || wish.empties(heap)
        });
        COMPACTED[2].fetch_add(dropped, Relaxed);
        found.order(&m.store)
    });
    let mut came = Came::default();
    for met in order.iter().filter_map(|g| met(&g.hosted)) {
        came.left.insert(met.texture);
        came.short += if wish.wants_in(&met) { met.bytes } else { 0 };
    }
    let (mut on_card, mut off, mut refused, making) = (0, 0, 0, std::cell::Cell::new(false));
    let placed = place(order, u64::MAX, || making.get(), |hosted| {
        // (While room is made for the title's targets what is let go of is for those.)
        let Some(_none_made) = crate::room::none_made() else {
            making.set(true);
            return Place::Stays;
        };
        let Some((met, to)) = met(hosted).and_then(|met| Some((met, wish.goes(&met)?))) else { return Place::Stays };
        // (One there is no room for now is asked for again at the next look.)
        let (taken, most) = if to == MoveTo::Pc { (&mut off, wish.most_off()) } else { (&mut on_card, wish.most) };
        if *taken + met.bytes > most || to == MoveTo::Own && refused >= NO_PLACE {
            return Place::Stays;
        }
        came.left.remove(&met.texture);
        let place = relocated_to(host, hosted, to);
        match &place {
            Place::At { into, bytes, .. } => {
                *taken += bytes;
                came.short -= if wish.wants_in(&met) { met.bytes } else { 0 };
                came.moved.push((met.texture, address(into).unwrap_or(0), to, *bytes));
            }
            // (Of the others none is made a heap for: the next may well find room.)
            Place::None if to != MoveTo::Own => return Place::Stays,
            Place::None => refused += 1,
            Place::Stays => {}
        }
        place
    });
    crate::pictures::done(wish, &walked, &came, began.elapsed().as_millis() as u64);
    let some = !placed.is_empty();
    READY.lock().unwrap_or_else(|e| e.into_inner()).extend(placed);
    some
}

/// [`compact`] up to where textures are shown. True: nothing was placed and nothing dropped.
fn prepare(heaps: &[u64], to: crate::texheap::MoveTo, most: u64) -> bool {
    let Some(host) = crate::host::host() else { return false };
    let ranks = Ranks::of(heaps);
    let dropped = with_mips_above(|m| drop_kept(&mut m.store, &ranks, to));
    let found = walk_all(|hosted| ranks.at(hosted.heap()));
    let order = with_mips_above(|m| found.order(&m.store));
    let placed = place(order, most.min(COMPACT_MOST_BYTES), || false, |hosted| relocated_to(host, hosted, to));
    let stuck = placed.is_empty() && dropped == 0;
    READY.lock().unwrap_or_else(|e| e.into_inner()).extend(placed);
    stuck
}

#[cfg(test)]
mod tests {
    use super::*;

    fn name(path: u32) -> Name {
        Name { path, index: 0, first: 0 }
    }

    /// Handles that show `hosted`, each under `name`, with the store's word that they are its users.
    fn shown_by(m: &mut Mips, hosted: &Arc<Hosted>, name: Option<Name>, handles: usize) -> Vec<u64> {
        let shape = Shape::for_test();
        if let Some(name) = name {
            let s = Stored { hosted: hosted.clone(), key: [0; 14], users: handles as u32, since: 0, bytes: 0, hashes: None };
            m.store.by_name.insert(name, s);
        }
        (0..handles)
            .map(|_| {
                let mut r = Record::for_test();
                r.shown = Some((0, shape.clone(), hosted.clone()));
                r.shown_name = name;
                insert(m, r)
            })
            .collect()
    }

    fn walked(m: &Mips, heaps: &[u64], piece: usize) -> Vec<Group> {
        let ranks = Ranks::of(heaps);
        let mut found = Found::default();
        for (i, slots) in m.slots.chunks(piece).enumerate() {
            found.walk(slots, i * piece, |hosted| ranks.at(hosted.heap()));
        }
        found.order(&m.store)
    }

    fn placed(order: Vec<Group>) -> Vec<Placement> {
        place(order, u64::MAX, || false, |_| Place::At { into: Hosted::for_test(99), count: 3, bytes: 4096 })
    }

    #[test]
    fn a_walk_in_pieces_finds_what_one_finds_the_emptiest_heap_first() {
        let mut m = Mips::default();
        let (a, b, c) = (Hosted::settled_for_test(1), Hosted::settled_for_test(2), Hosted::settled_for_test(3));
        let of_a = shown_by(&mut m, &a, Some(name(1)), 5);
        shown_by(&mut m, &c, None, 1);
        let of_b = shown_by(&mut m, &b, None, 1);
        for piece in [1, 2, 3, 100] {
            let order = walked(&m, &[2, 1], piece);
            let seen: Vec<_> = order.iter().map(|g| (g.hosted.heap(), g.handles.clone())).collect();
            assert_eq!(seen, [(2, of_b.clone()), (1, of_a.clone())], "{piece}");
        }
    }

    #[test]
    fn a_texture_stays_while_a_change_waits_or_another_took_it() {
        let mut m = Mips::default();
        let a = Hosted::settled_for_test(1);
        let handles = shown_by(&mut m, &a, Some(name(1)), 2);
        assert_eq!(walked(&m, &[1], 1).len(), 1);
        // A change of another handle took it from the store.
        m.store.by_name.get_mut(&name(1)).unwrap().users = 3;
        assert!(walked(&m, &[1], 1).is_empty());
        m.store.by_name.get_mut(&name(1)).unwrap().users = 2;
        // One of its own handles has a change open.
        let change = Change::for_test(None);
        record(&mut m, handles[1]).unwrap().changes.push_back(change);
        assert!(walked(&m, &[1], 1).is_empty());
        // One not drained yet.
        let young = Hosted::for_test(1);
        shown_by(&mut m, &young, None, 1);
        assert!(walked(&m, &[1], 1).is_empty());
    }

    #[test]
    fn what_changed_since_the_look_is_not_shown_and_what_did_not_is() {
        let mut m = Mips::default();
        let all: Vec<_> = (1..=4).map(Hosted::settled_for_test).collect();
        let handles: Vec<_> = all.iter().enumerate().map(|(i, h)| shown_by(&mut m, h, Some(name(i as u32)), 1)[0]).collect();
        let mut ready: VecDeque<_> = placed(walked(&m, &[1, 2, 3, 4], 2)).into();
        assert_eq!(ready.len(), 4);
        // The first was released, the second shows another texture, the third waits for a change.
        free(&mut m, handles[0]);
        record(&mut m, handles[1]).unwrap().shown.as_mut().unwrap().2 = Hosted::settled_for_test(9);
        let change = Change::for_test(None);
        record(&mut m, handles[2]).unwrap().changes.push_back(change);
        let (now, outdated) = turn(&mut ready, SHOWN, |g| still(&mut m, g));
        assert_eq!((now.len(), outdated.len(), ready.len()), (1, 3, 0));
        let mut ops = Vec::new();
        show_moved(&mut m, &now[0], |handle, _, _, _, hosted, with| ops.push((handle, hosted, with.len())));
        assert_eq!(ops.len(), 1);
        assert_eq!((ops[0].0, ops[0].1.heap(), ops[0].2), (handles[3], 99, 1));
        assert!(Arc::ptr_eq(&record(&mut m, handles[3]).unwrap().shown.as_ref().unwrap().2, &now[0].into));
        assert!(Arc::ptr_eq(&m.store.by_name[&name(3)].hosted, &now[0].into));
        // The same one again is not what the look found any more.
        assert!(!still(&mut m, &now[0].group));
    }

    #[test]
    fn a_frame_shows_its_part_and_the_copy_goes_once_for_all_handles() {
        let mut m = Mips::default();
        let all: Vec<_> = (0..20).map(|_| Hosted::settled_for_test(1)).collect();
        for (i, h) in all.iter().enumerate() {
            shown_by(&mut m, h, Some(name(i as u32)), 1 + i % 3);
        }
        let mut ready: VecDeque<_> = placed(walked(&m, &[1], 7)).into();
        let mut frames = 0;
        while !ready.is_empty() {
            let (now, outdated) = turn(&mut ready, SHOWN, |g| still(&mut m, g));
            assert!(outdated.is_empty() && now.len() <= SHOWN);
            for p in &now {
                let mut with = Vec::new();
                show_moved(&mut m, p, |_, _, _, _, _, ops| with.push(ops.len()));
                assert_eq!(with.len(), p.group.handles.len());
                assert_eq!((with[0], with.iter().sum::<usize>()), (1, 1));
            }
            frames += 1;
        }
        assert_eq!(frames, 2);
        // (Those moved have not had their copy yet: they are not moved again before.)
        assert!(walked(&m, &[1, 99], 7).is_empty());
    }

    #[test]
    fn a_loaded_handles_texture_moves_with_the_next_drain_whatever_waits() {
        let mut m = Mips::default();
        let (loaded, streamed) = (Hosted::settled_for_test(1), Hosted::settled_for_test(1));
        let handle = shown_by(&mut m, &loaded, None, 1)[0];
        record(&mut m, handle).unwrap().loaded = Some(Box::new(Loading {
            field: true,
            told: true,
            objects: 0,
            row_prefix: None,
            row_epoch: 0,
            unsent: None,
            sent: true,
            moved_from: None,
            landing: None,
        }));
        shown_by(&mut m, &streamed, None, 1);
        let mut parts = Vec::new();
        for p in &placed(walked(&m, &[1], 7)) {
            show_moved(&mut m, p, |handle, r, _, _, hosted, mut ops| {
                ops.push(Op::shows(handle, hosted, at_once(r), true));
                parts.extend(ops.iter().map(|op| op.part().0));
            });
        }
        // An object asked for at the loaded one is the new texture already: its copy waits for no share.
        assert_eq!(missed(&parts), [true, true, false, false]);
        let l = record(&mut m, handle).unwrap().loaded.as_ref().unwrap();
        assert!(l.moved_from.as_ref().is_some_and(|from| Arc::ptr_eq(from, &loaded)));
    }

    #[test]
    fn a_look_ends_at_its_bytes_its_refusals_and_its_time() {
        let order = |n: usize| -> Vec<Group> {
            (0..n).map(|i| Group { rank: i, hosted: Hosted::settled_for_test(1), name: None, handles: vec![i as u64] }).collect()
        };
        let at = |bytes| move |_: &Hosted| Place::At { into: Hosted::for_test(2), count: 1, bytes };
        assert_eq!(place(order(100), u64::MAX, || false, at(1)).len(), COMPACT_MOST_TEXTURES);
        assert_eq!(place(order(100), 10, || false, at(4)).len(), 3);
        assert!(place(order(100), u64::MAX, || true, at(1)).is_empty());
        let mut asked = 0;
        let none = |_: &Hosted| {
            asked += 1;
            Place::None
        };
        assert!(place(order(100), u64::MAX, || false, none).is_empty());
        assert_eq!(asked, COMPACT_MOST_REFUSED as usize);
    }
}
