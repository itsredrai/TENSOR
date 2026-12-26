//! TENSOR: the reads of the title's graphics heap that are the same for a whole draw, through a
//! root view, in the programs that draw. The last pass over a finished module ([`super`] before
//! it), exact.
//!
//! A program finds a buffer by a word of its stage's lists (`shader::SLOT_TABLES`). With the word's
//! top bit set the bytes lie in the heap view (`shader::BYTES_IN_HEAP`), at the word's low 28 bits
//! times sixteen, and are read through the one raw view of it, a view of the descriptor heap. A
//! GeForce serves such a view by its texture units, for every lane of a pixel program anew: 6.3 us
//! of a GTX 1650 for each dword a program of the whole screen reads, also where all pixels of the
//! draw read the same record. (Compute programs do not pay it: there the driver takes the reads
//! at one address for all lanes out of the program. They keep the view: with a root view they were
//! slower.) A root view is an address: its reads are plain loads of the card's memory, for a
//! quarter of the time in mesh programs and less in others.
//!
//! So the reads of a block whose words and addresses are the same for the whole draw
//! ([`Module::draw_varying`]) are put together where the first of them stands, if they are
//! enough dwords ([`Records::least`]), and a branch by the top bits of their words leads to them:
//!
//! - where they are all set, the bytes are read through the root view `t<shader::SLOT_RECORDS>`,
//!   which the host puts over the buffer of the heap view;
//! - where one is not (that word is the slot of a view of its own), all are read as before.
//!
//! The buffers of a block share a branch: in the game every word has its bit set, and a branch of
//! its own for each took back a part of the gain. In a pixel program up to [`MOST_OF_PIXELS`]
//! dwords do: they are held in registers from there on to where they are used, and a branch of 193
//! of them made one half as slow again. In a mesh program all do: few groups of one run at a time,
//! and each waits for the reads of a branch before it comes to the next, so with the same bound one
//! was slower by 8 in 100. For the same reason a branch is made there for [`LEAST_OF_MESHES`]
//! dwords or more: one with thirty branches of fewer was slower with them than without.
//!
//! Both sides give the bytes the reads gave before the pass, whatever the program computes: a root
//! view has no end, so an address past the heap's bytes ([`Records::end`]) is taken down to the
//! zeros the host keeps behind them, and a read past the end of a view gives zeros. Which values are
//! the same for a draw decides only what the pass takes, not what it gives: a wrong guess costs
//! time.
//!
//! The clamp costs as much as a part of the load it guards, so reads that lie a few bytes behind one
//! place share one ([`Place`]), and neighbours among them one read of up to four dwords: the place is
//! taken down to the zeros, which reach far enough behind it for each of them. That holds unless the
//! offset is so large that adding to it could go past 2^32 and come out small: such an offset (its top
//! bit set: a record before the first) leads to the second side too, where nothing is taken together.
//!
//! What only the second side reads (the slot, the handle, the shift of the view's start) is made
//! there ([`Module::sink_into`]), so the first pays for nothing of it.
//!
//! In the programs that read the own row of a table ([`super::own_row`], [`Records::own`]) a read of the row a lane
//! asks for goes the same way, if the table is the same for the whole draw: the lanes of a mesh program pay for their
//! reads one by one in any case. The row's number of bytes is added behind the clamp ([`Place::row`]), so that the
//! branch is still by numbers all lanes share.

use std::collections::{HashMap, HashSet};

use super::super::{Attr, Bin, Module, Op, Term, V, for_each_operand, pred, successors};
use super::{Effect, Tree, map_operands};

/// The fewest dwords a branch of a pixel program is made for ([`Records::least`]): it costs a handful
/// of instructions.
pub(crate) const LEAST_OF_PIXELS: usize = 4;

/// The same for mesh and vertex programs.
pub(crate) const LEAST_OF_MESHES: usize = 12;

/// The most dwords read behind one branch of a pixel program ([`Records::most`]): what one brings
/// stands in registers until it is used.
pub(crate) const MOST_OF_PIXELS: usize = 32;

/// Of how many blocks a value may be made again in place of once above them
/// ([`Module::sink_into`]).
const COPIES: usize = 8;

/// The farthest a lane's own row may begin behind a table's first ([`Place::row`]), in bytes.
const FARTHEST_ROW: u64 = 1024;

/// What the pass knows of the host's root view.
#[derive(Debug, Clone, Copy)]
pub(crate) struct Records {
    /// The view-heap slot of the raw view of the heap (`shader::heap_view_slot`).
    pub view: u32,
    /// The byte of the root view behind the last one the heap view shows, a multiple of sixteen
    /// (`shader::RECORDS_END`): from it on the root view holds zeros.
    pub end: u32,
    /// The bytes of zeros there are at least (`shader::RECORDS_ZEROS`).
    pub zeros: u32,
    /// The fewest dwords a branch is made for, and the most one may bring.
    pub least: usize,
    pub most: usize,
    /// Whether the reads of a row each lane asks for itself are taken too.
    pub own: bool,
}

/// Reads of one block that one branch is made for.
#[derive(Debug)]
pub(crate) struct Group {
    block: usize,
    /// The place in the block's body of the first of them, where the branch goes.
    at: usize,
    reads: Vec<Read>,
    /// The places in the body, behind the first read, of what the addresses of the others are made
    /// of: made before the branch.
    makings: Vec<usize>,
}

#[derive(Debug)]
struct Read {
    inst: u32,
    /// Holds if the bytes of the buffer it reads lie in the heap view.
    inside: V,
    /// The instructions that take a dword out of the result, and which.
    lanes: Vec<(u32, u32)>,
}

/// Where a read lies while its word's bytes lie in the heap view: `k` bytes behind `by`, counted from
/// the byte `start` they begin at.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Place {
    start: V,
    /// An offset the program computes, the bytes of a record before the first among them (a number near
    /// 2^32); none: the read lies `k` bytes behind `start`.
    by: Option<V>,
    k: u32,
    /// With [`Records::own`]: the bytes of the rows before the lane's own, [`FARTHEST_ROW`] at the most, behind `by` too.
    row: Option<V>,
}

/// What reads that share a clamp and a row lie behind: `start`, `by` and `row` of a [`Place`].
type Behind = (V, Option<V>, Option<V>);

impl Place {
    fn behind(&self) -> Behind {
        (self.start, self.by, self.row)
    }
}

impl Group {
    fn dwords(&self) -> usize {
        self.reads.iter().map(|r| r.lanes.iter().map(|l| l.1).collect::<HashSet<_>>().len()).sum()
    }
}

/// Where a value is made: its block, and its place there (0: a join; else one past the place in the
/// body).
struct Places {
    block: Vec<usize>,
    at: Vec<usize>,
}

/// Whether a call of `name` gives lanes the same result for the same operands (a raw load only
/// through a view nothing writes, a view of the heap only by an index declared the same for all
/// lanes: [`Module::draw_varying`] looks at those itself). Every other call, inputs and wave
/// operations among them, is taken to differ.
fn alike(name: &str) -> bool {
    let name = name.strip_prefix("dx.op.").unwrap_or(name);
    let name = name.split('.').next().unwrap_or(name);
    matches!(
        name,
        "annotateHandle"
            | "binary"
            | "binaryWithCarryOrBorrow"
            | "cbufferLoadLegacy"
            | "createHandleFromBinding"
            | "createHandleFromHeap"
            | "dot2"
            | "dot3"
            | "dot4"
            | "getDimensions"
            | "isSpecialFloat"
            | "legacyF16ToF32"
            | "legacyF32ToF16"
            | "makeDouble"
            | "rawBufferLoad"
            | "splitDouble"
            | "tertiary"
            | "unary"
            | "unaryBits"
    )
}

impl Module {
    /// The block every way out of each block comes to first (its immediate post-dominator); the
    /// number of blocks where there is none but the program's end.
    fn meetings(&self, tree: &Tree) -> Vec<usize> {
        let n = self.blocks.len();
        let ends: Vec<usize> = tree.order.iter().copied().filter(|&b| successors(self.blocks[b].term).is_empty()).collect();
        let before = |b: usize| if b == n { &ends } else { &tree.preds[b] };
        let mut seen = vec![false; n + 1];
        let mut order = Vec::new();
        let mut stack = vec![(n, 0usize)];
        seen[n] = true;
        while let Some(top) = stack.last_mut() {
            let (b, k) = *top;
            top.1 += 1;
            match before(b).get(k) {
                Some(&p) if !seen[p] => {
                    seen[p] = true;
                    stack.push((p, 0));
                }
                Some(_) => {}
                None => {
                    order.push(b);
                    stack.pop();
                }
            }
        }
        order.reverse();
        let mut number = vec![usize::MAX; n + 1];
        for (k, &b) in order.iter().enumerate() {
            number[b] = k;
        }
        let mut next = vec![usize::MAX; n + 1];
        next[n] = n;
        let mut changed = true;
        while changed {
            changed = false;
            for &b in &order[1..] {
                let after = successors(self.blocks[b].term);
                let end = [n];
                let after: &[usize] = if after.is_empty() { &end } else { &after };
                let mut new = usize::MAX;
                for &s in after {
                    // (A way that never comes to the end meets nothing.)
                    if next[s] == usize::MAX {
                        continue;
                    }
                    if new == usize::MAX {
                        new = s;
                        continue;
                    }
                    let mut x = s;
                    while x != new {
                        while number[x] > number[new] {
                            x = next[x];
                        }
                        while number[new] > number[x] {
                            new = next[new];
                        }
                    }
                }
                if next[b] != new {
                    next[b] = new;
                    changed = true;
                }
            }
        }
        next.truncate(n);
        next.iter_mut().for_each(|b| *b = (*b).min(n));
        next
    }

    /// Which values may differ between the lanes of one draw: what a lane is given (inputs, thread
    /// and group numbers), what it reads of textures, of its group's memory and of buffers that can
    /// be written, what depends on the lanes it runs with; whatever is made of such a value; and the
    /// joins where lanes meet that a branch by such a value has parted.
    fn draw_varying(&self, effects: &[Effect], tree: &Tree) -> Vec<bool> {
        let n = self.blocks.len();
        let alike: Vec<bool> = self.funcs.iter().map(|f| alike(&f.name)).collect();
        let meetings = self.meetings(tree);
        let mut varying = vec![false; self.insts.len()];
        // Per block: whether lanes come into it that went different ways, and whether the ways from
        // its branch were followed.
        let (mut joins, mut parted) = (vec![false; n], vec![false; n]);
        loop {
            let mut changed = false;
            for &b in &tree.order {
                let blk = &self.blocks[b];
                for &i in blk.phis.iter().chain(&blk.body) {
                    if varying[i as usize] {
                        continue;
                    }
                    let op = &self.insts[i as usize].op;
                    let mut differs = match op {
                        Op::Phi(_) => joins[b],
                        Op::Call(f, args) => {
                            let name = self.funcs[*f as usize].name.as_str();
                            !alike[*f as usize]
                                || name.starts_with("dx.op.rawBufferLoad.") && self.raw_srv_load(i).is_none()
                                || name == "dx.op.createHandleFromHeap" && args.get(3).and_then(|&v| self.int_k(v)) != Some((1, 0))
                        }
                        Op::Load(_) => self.class(effects, i) != Effect::Pure,
                        Op::Store(..) | Op::AtomicRmw(..) | Op::CmpXchg(..) => true,
                        _ => false,
                    };
                    for_each_operand(op, |v| {
                        if let V::Inst(v) = v {
                            differs |= varying[v as usize];
                        }
                    });
                    if differs {
                        varying[i as usize] = true;
                        changed = true;
                    }
                }
                if let Some(Term::CondBr(V::Inst(c), yes, no)) = blk.term
                    && yes != no
                    && varying[c as usize]
                    && !parted[b]
                {
                    parted[b] = true;
                    changed = true;
                    let mut seen = vec![false; n];
                    let mut stack = vec![yes, no];
                    while let Some(x) = stack.pop() {
                        if std::mem::replace(&mut seen[x], true) {
                            continue;
                        }
                        joins[x] = true;
                        if x != meetings[b] {
                            stack.extend_from_slice(&successors(self.blocks[x].term));
                        }
                    }
                }
            }
            if !changed {
                return varying;
            }
        }
    }

    /// The condition under which raw load `i` reads the heap view, the view at heap slot `view`: its
    /// handle is of that slot then and of the one its word names else.
    fn reads_heap_view(&self, i: u32, view: u32) -> Option<V> {
        self.raw_read_args(V::Inst(i))?;
        let (_, _, source) = self.raw_srv_load(i)?;
        let &[_, slot, sampler, apart] = self.call_args(source, "dx.op.createHandleFromHeap")? else {
            return None;
        };
        if self.int_k(sampler) != Some((1, 0)) || self.int_k(apart) != Some((1, 0)) {
            return None;
        }
        // (The lowering keeps every slot below the view heap's end.)
        let slot = match self.umin_limit(self.op_of(slot)?) {
            Some((slot, last)) if last >= u64::from(view) => slot,
            Some(_) => return None,
            None => slot,
        };
        let &Op::Select(inside, heap, _) = self.op_of(slot)? else {
            return None;
        };
        (self.int_k(heap) == Some((32, u64::from(view)))).then_some(inside)
    }

    /// Whether what `values` are made of can be made at place `from` of block `b` (its number in
    /// [`Places`]), above which part of it does not stand: `found` gets the places in the body of that
    /// part. A read of memory stays where it is.
    fn can_make(&self, effects: &[Effect], places: &Places, b: usize, from: usize, values: [V; 2], found: &mut Vec<usize>) -> bool {
        let mut stack = values.to_vec();
        let mut seen = HashSet::new();
        while let Some(v) = stack.pop() {
            let V::Inst(i) = v else { continue };
            let at = places.at[i as usize];
            if places.block[i as usize] != b || at < from || !seen.insert(i) {
                continue;
            }
            if self.class(effects, i) != Effect::Pure {
                return false;
            }
            found.push(at - 1);
            for_each_operand(&self.insts[i as usize].op, |v| stack.push(v));
        }
        true
    }

    /// Whether instruction `i` may change what a raw load behind it gives: stores, atomics and
    /// barriers. A program's outputs, a pixel's discard and a store to the group's memory do not.
    fn changes_buffers(&self, effects: &[Effect], i: u32) -> bool {
        let Op::Call(f, _) = &self.insts[i as usize].op else {
            return false;
        };
        let name = self.funcs[*f as usize].name.strip_prefix("dx.op.").unwrap_or_default();
        effects[*f as usize] == Effect::Writes
            && !matches!(
                name.split('.').next().unwrap_or_default(),
                "discard" | "emitIndices" | "setMeshOutputCounts" | "storeOutput" | "storePrimitiveOutput" | "storeVertexOutput"
            )
    }

    /// Whether the raw read with these `args` differs between lanes (`differs`) in the row it reads alone.
    fn reads_own_row(&self, inside: V, args: &[V], records: Records, differs: &impl Fn(V) -> bool) -> bool {
        let of_a_row = |p: &Place| p.row.is_some() && !differs(p.start) && p.by.is_some_and(|by| !differs(by));
        !differs(inside) && !differs(args[1]) && self.place(inside, args[2], records).as_ref().is_some_and(of_a_row)
    }

    /// The groups of reads there are for the root view, in no order; none: the program stays as it is.
    pub(crate) fn plan_records(&self, records: Records) -> Vec<Group> {
        if self.blocks.is_empty() {
            return Vec::new();
        }
        let effects = self.effects();
        let tree = self.dominator_tree();
        // The reads, each with the condition of its word.
        let mut reads: HashMap<u32, (V, Vec<(u32, u32)>)> = HashMap::new();
        for &b in &tree.order {
            for &i in &self.blocks[b].body {
                if let Some(inside) = self.reads_heap_view(i, records.view) {
                    reads.insert(i, (inside, Vec::new()));
                }
            }
        }
        if reads.is_empty() {
            return Vec::new();
        }
        let varying = self.draw_varying(&effects, &tree);
        let differs = |v: V| matches!(v, V::Inst(v) if varying[v as usize]);
        reads.retain(|&i, (inside, _)| {
            let Op::Call(_, args) = &self.insts[i as usize].op else { return false };
            args.iter().all(|&v| !differs(v)) || records.own && self.reads_own_row(*inside, args, records, &differs)
        });
        // Who takes their dwords. A read whose status is asked for, or that is used whole, stays.
        let mut places = Places { block: vec![usize::MAX; self.insts.len()], at: vec![0; self.insts.len()] };
        for &b in &tree.order {
            let blk = &self.blocks[b];
            for &i in &blk.phis {
                places.block[i as usize] = b;
            }
            for (k, &i) in blk.body.iter().enumerate() {
                (places.block[i as usize], places.at[i as usize]) = (b, k + 1);
            }
            for &i in blk.phis.iter().chain(&blk.body) {
                let op = &self.insts[i as usize].op;
                if let Op::Extract(V::Inst(load), lane @ 0..=3) = *op {
                    if let Some((_, lanes)) = reads.get_mut(&load) {
                        lanes.push((i, lane));
                    }
                    continue;
                }
                for_each_operand(op, |v| {
                    if let V::Inst(v) = v {
                        reads.remove(&v);
                    }
                });
            }
        }
        let mut groups = Vec::new();
        for &b in &tree.order {
            let mut open: Vec<Group> = Vec::new();
            for (at, &i) in self.blocks[b].body.iter().enumerate() {
                if self.changes_buffers(&effects, i) {
                    groups.append(&mut open);
                    continue;
                }
                let Some((inside, lanes)) = reads.remove(&i) else { continue };
                let Op::Call(_, args) = &self.insts[i as usize].op else { continue };
                let read = Read { inst: i, inside, lanes };
                let known = self.word_of(inside).is_some();
                let mut makings = Vec::new();
                let group = open.iter_mut().find(|g| {
                    makings.clear();
                    let one = g.reads[0].inside;
                    g.dwords() + read.lanes.len() <= records.most
                        && (one == inside || known && self.word_of(one).is_some())
                        && self.can_make(&effects, &places, b, g.at + 1, [args[1], args[2]], &mut makings)
                });
                match group {
                    Some(group) => {
                        group.reads.push(read);
                        group.makings.append(&mut makings);
                    }
                    None => open.push(Group { block: b, at, reads: vec![read], makings: Vec::new() }),
                }
            }
            groups.append(&mut open);
        }
        groups.retain(|g| g.dwords() >= records.least);
        groups
    }

    /// `v` in a block only `inside` holding leads to: the same value, with every choice by `inside`
    /// made. What does not depend on it stays the value it is.
    fn holding(&mut self, block: usize, inside: V, v: V, depth: u32, known: &mut HashMap<V, V>) -> V {
        if v == inside {
            return self.bool(true);
        }
        let V::Inst(i) = v else { return v };
        if let Some(&made) = known.get(&v) {
            return made;
        }
        if depth == 0 {
            return v;
        }
        let op = self.insts[i as usize].op.clone();
        let made = match op {
            Op::Select(c, yes, _) if c == inside => self.holding(block, inside, yes, depth - 1, known),
            Op::Bin(..) | Op::Cast(..) | Op::Cmp(..) | Op::Select(..) | Op::Call(..) => {
                if let Op::Call(f, _) = &op
                    && self.funcs[*f as usize].name != "dx.op.binary.i32"
                {
                    v
                } else {
                    let mut operands = Vec::new();
                    for_each_operand(&op, |v| operands.push(v));
                    let new: Vec<V> = operands.iter().map(|&v| self.holding(block, inside, v, depth - 1, known)).collect();
                    if new == operands {
                        v
                    } else {
                        let mut next = new.into_iter();
                        let mut op = op;
                        map_operands(&mut op, |v| next.next().unwrap_or(v));
                        let ty = self.insts[i as usize].ty;
                        self.push(block, ty, op)
                    }
                }
            }
            _ => v,
        };
        known.insert(v, made);
        made
    }

    /// Byte address `at` without the clamp to the farthest byte an address may name: the zeros behind the
    /// heap lie before that one, and every read is taken down to them.
    fn unclamped(&self, at: V, records: Records) -> V {
        match self.op_of(at).and_then(|op| self.umin_limit(op)) {
            Some((x, last)) if last >= u64::from(records.end) => x,
            _ => at,
        }
    }

    /// Byte address `at` of the heap view taken apart as `inside` holds; `None`: it is something else.
    fn place(&self, inside: V, at: V, records: Records) -> Option<Place> {
        let at = self.unclamped(at, records);
        let start = |v: V| {
            let v = match self.op_of(v) {
                Some(&Op::Select(c, yes, _)) if c == inside => yes,
                _ => v,
            };
            self.is_heap_view_offset(inside, v).then_some(v)
        };
        // The start, and what is added to it.
        let sum = |v: V| {
            let &Op::Bin(Bin::Add, a, b) = self.op_of(v)? else { return None };
            [(a, b), (b, a)].into_iter().find_map(|(a, b)| Some((start(a)?, b)))
        };
        let near = |v: V| self.int_k(v).filter(|(_, k)| k + 32 <= u64::from(records.zeros)).map(|(_, k)| k as u32);
        if let Some(start) = start(at) {
            return Some(Place { start, by: None, k: 0, row: None });
        }
        let (start, by) = match sum(at) {
            Some(sum) => sum,
            // (A sum that goes past 2^32 stays the offset it was made of.)
            None => {
                let (a, b) = self.binary_i32_operands(self.op_of(at)?, 39)?;
                [(a, b), (b, a)].into_iter().find_map(|(by, v)| sum(v).filter(|s| s.1 == by))?
            }
        };
        if let Some(k) = near(by) {
            return Some(Place { start, by: None, k, row: None });
        }
        let (by, k) = match self.op_of(by) {
            Some(&Op::Bin(Bin::Add, a, b)) => {
                [(a, b), (b, a)].into_iter().find_map(|(a, b)| Some((a, near(b)?))).unwrap_or((by, 0))
            }
            Some(&Op::Bin(Bin::Or, a, b)) => [(a, b), (b, a)]
                .into_iter()
                .find_map(|(a, b)| near(b).filter(|k| self.low_bits_zero(a, 32 - k.leading_zeros(), 8)).map(|k| (a, k)))
                .unwrap_or((by, 0)),
            _ => (by, 0),
        };
        // (The zeros behind the heap reach over the row as well.)
        if records.own
            && u64::from(k) + FARTHEST_ROW + 32 <= u64::from(records.zeros)
            && let Some(&Op::Bin(Bin::Add, a, b)) = self.op_of(by)
            && let Some((by, row)) = [(a, b), (b, a)].into_iter().find(|&(_, row)| self.unsigned_max(row, 32, 8) <= FARTHEST_ROW)
        {
            return Some(Place { start, by: Some(by), k, row: Some(row) });
        }
        Some(Place { start, by: Some(by), k, row: None })
    }

    /// The bytes of a lane of what raw load `f` gives.
    fn lane_bytes(&self, f: u32) -> u32 {
        match self.funcs[f as usize].name.rsplit('.').next() {
            Some("i16" | "f16") => 2,
            Some("i64" | "f64") => 8,
            _ => 4,
        }
    }

    /// `at` in `block`, taken down to the zeros behind the heap's bytes.
    fn within(&mut self, block: usize, at: V, records: Records) -> V {
        let end = self.i32(records.end);
        let i32t = self.int(32);
        self.emit_dx_op(block, "binary.i32", Attr::ReadNone, i32t, 40, &[at, end])
    }

    /// The word whose top bit is `inside`, in the two forms `is_heap_view_offset` knows.
    fn word_of(&self, inside: V) -> Option<V> {
        match *self.op_of(inside)? {
            Op::Cmp(pred::SLT, word, zero) if self.int_k(zero) == Some((32, 0)) => Some(word),
            Op::Cmp(pred::NE, tag, zero) if self.int_k(zero) == Some((32, 0)) => match *self.op_of(tag)? {
                Op::Bin(Bin::LShr, word, top) if self.int_k(top) == Some((32, 31)) => Some(word),
                _ => None,
            },
            _ => None,
        }
    }

    /// The condition in `block` under which all of `insides` hold and no offset of `bases` has its top
    /// bit set.
    fn all_inside(&mut self, block: usize, insides: &[V], bases: &[V]) -> V {
        if let ([inside], []) = (insides, bases) {
            return *inside;
        }
        let words: Vec<V> = insides.iter().map(|&c| self.word_of(c).expect("told by its word")).collect();
        let mut all = words[0];
        for &word in &words[1..] {
            all = self.bin(block, Bin::And, all, word);
        }
        if let Some((&first, others)) = bases.split_first() {
            let mut any = first;
            for &by in others {
                any = self.bin(block, Bin::Or, any, by);
            }
            let ones = self.i32(u32::MAX);
            let none = self.bin(block, Bin::Xor, any, ones);
            all = self.bin(block, Bin::And, all, none);
        }
        let zero = self.i32(0);
        self.cmp(block, pred::SLT, all, zero)
    }

    /// Puts the branches for `groups` ([`Self::plan_records`], of this module as it was then) in the
    /// program. `root` is the handle of the root view, whose two instructions the entry block has got
    /// at its end since: they go before everything there.
    pub(crate) fn make_records(&mut self, groups: Vec<Group>, root: V, records: Records) {
        let entry = &mut self.blocks[0].body;
        let handle = entry.split_off(entry.len() - 2);
        let mut by_block: Vec<Vec<Group>> = Vec::new();
        by_block.resize_with(self.blocks.len(), Vec::new);
        for group in groups {
            by_block[group.block].push(group);
        }
        // What the dwords taken out of the reads are now.
        let mut now: Vec<Option<V>> = vec![None; self.insts.len()];
        let mut others = Vec::new();
        for (b, mut groups) in by_block.into_iter().enumerate() {
            if groups.is_empty() {
                continue;
            }
            groups.sort_by_key(|g| g.at);
            let body = std::mem::take(&mut self.blocks[b].body);
            let end = self.blocks[b].term;
            // Per place in the body: whether it leaves it, for the group's blocks or for the place
            // above a branch, and the first branch it must stand above.
            let mut leaves = vec![false; body.len()];
            let mut above: Vec<Option<usize>> = vec![None; body.len()];
            for g in &groups {
                for &k in &g.makings {
                    leaves[k] = true;
                    above[k].get_or_insert(g.at);
                }
            }
            let taken: HashSet<u32> = groups.iter().flat_map(|g| g.reads.iter().map(|r| r.inst)).collect();
            for (k, i) in body.iter().enumerate() {
                leaves[k] |= taken.contains(i);
            }
            let whole_quad = self.whole_quad.contains(&b);
            let mut groups = groups.into_iter().peekable();
            let mut cur = b;
            for (k, &i) in body.iter().enumerate() {
                if let Some(group) = groups.next_if(|g| g.at == k) {
                    for (m, &i) in body.iter().enumerate().skip(k) {
                        if above[m] == Some(k) {
                            self.blocks[cur].body.push(i);
                        }
                    }
                    let (inside, outside, join) = (self.new_block(), self.new_block(), self.new_block());
                    let mut insides: Vec<V> = Vec::new();
                    for read in &group.reads {
                        if !insides.contains(&read.inside) {
                            insides.push(read.inside);
                        }
                    }
                    // The places reads share a clamp behind, and of their offsets the ones that may
                    // have their top bit set (where only one read lies behind such an offset, the clamp
                    // it has costs no more than asking would).
                    let places: Vec<Option<Place>> = group
                        .reads
                        .iter()
                        .map(|r| match &self.insts[r.inst as usize].op {
                            Op::Call(_, args) => self.place(r.inside, args[2], records),
                            _ => None,
                        })
                        .collect();
                    let mut bases: Vec<(V, V, usize)> = Vec::new();
                    for (start, by) in places.iter().flatten().filter_map(|p| Some((p.start, p.by?))) {
                        match bases.iter_mut().find(|b| (b.0, b.1) == (start, by)) {
                            Some(base) => base.2 += 1,
                            None => bases.push((start, by, 1)),
                        }
                    }
                    let mut asked: Vec<V> = Vec::new();
                    bases.retain(|&(_, by, reads)| {
                        let small = self.unsigned_max(by, 32, 8) < 1 << 31;
                        if !small && reads > 1 && !asked.contains(&by) {
                            asked.push(by);
                        }
                        small || reads > 1
                    });
                    let condition = self.all_inside(cur, &insides, &asked);
                    self.terminate(cur, Term::CondBr(condition, inside, outside));
                    self.terminate(inside, Term::Br(join));
                    self.terminate(outside, Term::Br(join));
                    if whole_quad {
                        self.whole_quad.extend([inside, outside, join]);
                    }
                    others.push(outside);
                    // The dwords behind each place, by the kind of number they are read as and in the
                    // order of their bytes: neighbours are read together below.
                    let shared = |p: &Place| p.by.is_none_or(|by| bases.iter().any(|b| (b.0, b.1) == (p.start, by)));
                    let places: Vec<Option<Place>> = places.into_iter().map(|p| p.filter(shared)).collect();
                    let mut behind: Vec<(Behind, u32, Vec<V>, Vec<u32>)> = Vec::new();
                    for (read, place) in group.reads.iter().zip(&places) {
                        let (Some(place), Op::Call(f, args)) = (place, &self.insts[read.inst as usize].op) else { continue };
                        let bytes = read.lanes.iter().map(|l| place.k + l.1 * self.lane_bytes(*f));
                        match behind.iter_mut().find(|b| (b.0, b.1, b.2[5]) == (place.behind(), *f, args[5])) {
                            Some(b) => b.3.extend(bytes),
                            None => behind.push((place.behind(), *f, args.clone(), bytes.collect())),
                        }
                    }
                    let mut got: HashMap<(Behind, u32, u32), V> = HashMap::new();
                    let mut within: Vec<((V, Option<V>), V)> = Vec::new();
                    for (place, f, args, mut bytes) in behind {
                        bytes.sort_unstable();
                        bytes.dedup();
                        let (start, by, row) = place;
                        let base = match within.iter().find(|w| w.0 == (start, by)) {
                            Some(w) => w.1,
                            None => {
                                let at = by.map_or(start, |by| self.bin(inside, Bin::Add, start, by));
                                let base = self.within(inside, at, records);
                                within.push(((start, by), base));
                                base
                            }
                        };
                        let base = row.map_or(base, |row| self.bin(inside, Bin::Add, base, row));
                        let wide = self.lane_bytes(f);
                        let mut bytes = bytes.as_slice();
                        while let [first, ..] = *bytes {
                            // (The bytes of a row that nobody asked for cost less than a read of their own for
                            // those behind them.)
                            let row = bytes.iter().take_while(|&&k| k < first + 4 * wide && (k - first) % wide == 0).count();
                            let last = (bytes[row - 1] - first) / wide;
                            let at = if first == 0 {
                                base
                            } else {
                                let k = self.i32(first);
                                self.bin(inside, Bin::Add, base, k)
                            };
                            let mut args = args.clone();
                            (args[1], args[2], args[4]) = (root, at, self.i8((1 << (last + 1)) - 1));
                            let here = self.call(inside, V::Func(f), args);
                            for &k in &bytes[..row] {
                                got.insert((place, f, k), self.extract(inside, here, (k - first) / wide));
                            }
                            bytes = &bytes[row..];
                        }
                    }
                    let mut known: HashMap<V, HashMap<V, V>> = HashMap::new();
                    for (read, place) in group.reads.iter().zip(places) {
                        let Op::Call(f, mut args) = self.insts[read.inst as usize].op.clone() else {
                            unreachable!("a read is a call")
                        };
                        let here = place.is_none().then(|| {
                            let at = self.unclamped(args[2], records);
                            let at = self.holding(inside, read.inside, at, 64, known.entry(read.inside).or_default());
                            (args[1], args[2]) = (root, self.within(inside, at, records));
                            self.call(inside, V::Func(f), args)
                        });
                        self.blocks[outside].body.push(read.inst);
                        let mut made: [Option<V>; 4] = [None; 4];
                        for &(extract, lane) in &read.lanes {
                            let slot = &mut made[lane as usize];
                            let value = match *slot {
                                Some(value) => value,
                                None => {
                                    let yes = match (here, place) {
                                        (None, Some(p)) => got[&(p.behind(), f, p.k + lane * self.lane_bytes(f))],
                                        (Some(here), _) => self.extract(inside, here, lane),
                                        (None, None) => unreachable!("read in one way or the other"),
                                    };
                                    let no = self.extract(outside, V::Inst(read.inst), lane);
                                    let ty = self.type_of(yes);
                                    let value = self.phi(join, ty);
                                    self.set_phi(value, vec![(yes, inside), (no, outside)]);
                                    *slot = Some(value);
                                    value
                                }
                            };
                            now[extract as usize] = Some(value);
                        }
                    }
                    cur = join;
                }
                if !leaves[k] {
                    self.blocks[cur].body.push(i);
                }
            }
            self.blocks[cur].term = end;
            // The block's ways out leave from its last part.
            for &s in successors(end).iter() {
                for p in self.blocks[s].phis.clone() {
                    if let Op::Phi(incoming) = &mut self.insts[p as usize].op {
                        incoming.iter_mut().filter(|x| x.1 == b).for_each(|x| x.1 = cur);
                    }
                }
            }
        }
        self.blocks[0].body.splice(0..0, handle);
        now.resize(self.insts.len(), None);
        self.rewrite_values(&now);
        let effects = self.effects();
        self.drop_dead_insts(&effects);
        self.sink_into(&others);
        self.drop_dead();
    }

    /// Values without an effect that only blocks of `sides` read are made there, in each of them
    /// ([`COPIES`] at most), in place of above.
    fn sink_into(&mut self, sides: &[usize]) {
        let effects = self.effects();
        let mut side = vec![false; self.blocks.len()];
        sides.iter().for_each(|&b| side[b] = true);
        let order = self.dominator_tree().order;
        // Who reads each value, and in which block (a join reads at the end of the block a value
        // comes from; `None`: a branch).
        let mut readers: Vec<Vec<(Option<u32>, usize)>> = vec![Vec::new(); self.insts.len()];
        for &b in &order {
            let blk = &self.blocks[b];
            for &i in &blk.phis {
                if let Op::Phi(incoming) = &self.insts[i as usize].op {
                    for &(v, from) in incoming {
                        if let V::Inst(v) = v {
                            readers[v as usize].push((Some(i), from));
                        }
                    }
                }
            }
            for &i in &blk.body {
                for_each_operand(&self.insts[i as usize].op, |v| {
                    if let V::Inst(v) = v {
                        readers[v as usize].push((Some(i), b));
                    }
                });
            }
            if let Some(Term::CondBr(V::Inst(c), ..)) = blk.term {
                readers[c as usize].push((None, b));
            }
        }
        // From the last to the first, so what a value is made of comes after it.
        for &b in order.iter().rev().filter(|&&b| !side[b]) {
            for k in (0..self.blocks[b].body.len()).rev() {
                let i = self.blocks[b].body[k];
                if self.class(&effects, i) != Effect::Pure {
                    continue;
                }
                let mut into: Vec<usize> = readers[i as usize].iter().map(|r| r.1).collect();
                into.sort_unstable();
                into.dedup();
                if into.is_empty() || into.len() > COPIES || !into.iter().all(|&b| side[b]) {
                    continue;
                }
                self.blocks[b].body.remove(k);
                let mut operands = Vec::new();
                for_each_operand(&self.insts[i as usize].op, |v| {
                    if let V::Inst(v) = v {
                        operands.push(v);
                    }
                });
                for &v in &operands {
                    readers[v as usize].retain(|r| r.0 != Some(i));
                }
                let from = std::mem::take(&mut readers[i as usize]);
                for (n, &to) in into.iter().enumerate() {
                    let copy = if n == 0 {
                        i
                    } else {
                        let inst = self.insts[i as usize].clone();
                        self.insts.push(inst);
                        readers.push(Vec::new());
                        self.insts.len() as u32 - 1
                    };
                    self.blocks[to].body.insert(0, copy);
                    for &(reader, _) in from.iter().filter(|r| r.1 == to) {
                        let Some(reader) = reader else { continue };
                        map_operands(&mut self.insts[reader as usize].op, |v| if v == V::Inst(i) { V::Inst(copy) } else { v });
                        readers[copy as usize].push((Some(reader), to));
                    }
                    for &v in &operands {
                        readers[v as usize].push((Some(copy), to));
                    }
                }
            }
        }
    }
}

#[cfg(test)]
pub(crate) mod tests {
    use super::super::super::{Cast, Const, TypeDef};
    use super::*;
    use crate::emit::shader::{SLOT_RECORDS, SLOT_SHIFTS, SLOT_TABLES, Shader};

    // ---- what a program does on made-up memory ----

    fn mix(parts: &[u64]) -> u64 {
        parts.iter().fold(0x9e37_79b9_7f4a_7c15, |h, &x| {
            let h = (h ^ x).wrapping_mul(0xbf58_476d_1ce4_e5b9);
            h ^ (h >> 29)
        })
    }

    fn text(name: &str) -> u64 {
        name.bytes().fold(7, |h, b| mix(&[h, u64::from(b)]))
    }

    /// A number as programs meet them: small ones, places in memory, floats, the last ones before 2^32
    /// and any.
    fn number(h: u64) -> u32 {
        let x = (h >> 8) as u32;
        match h % 16 {
            0..=1 => 0,
            2..=5 => x & 63,
            6..=8 => (x & 0x3fff) * 4,
            9 => RECORDS.end - 64 + (x & 127),
            10 => (x & 1023).wrapping_neg(),
            11 => 0x8000_0000u32.wrapping_add(x & 255).wrapping_sub(128),
            12..=13 => 0x3f80_0000 | x >> 9,
            _ => x,
        }
    }

    pub(crate) const RECORDS: Records =
        Records { view: 606_783, end: 0x0ae0_0000, zeros: 1 << 16, least: LEAST_OF_PIXELS, most: MOST_OF_PIXELS, own: false };

    #[derive(Debug, Clone, Copy, PartialEq)]
    enum Val {
        N(u64),
        /// What a handle names: a register, or a slot of the view heap.
        Register(u64),
        Slot(u64),
        /// A raw read not yet taken apart: its handle, its first byte, the bytes of a lane, and how many
        /// stores went before.
        Read(bool, u64, u32, u32, u64),
    }

    impl Val {
        fn bits(self) -> u64 {
            match self {
                Val::N(x) => x,
                Val::Register(r) => mix(&[1, r]),
                Val::Slot(s) => mix(&[2, s]),
                Val::Read(..) => panic!("a read used whole"),
            }
        }
    }

    pub(crate) struct Run {
        /// The stores and outputs, in order.
        pub trace: Vec<(String, Vec<u64>)>,
        pub ended: bool,
        /// The reads through the root view.
        pub rooted: usize,
    }

    /// Runs `m` for one lane. Arithmetic on whole numbers is what it is; everything else gives a number
    /// made of its name and operands (the same for the same ones); the memory, the lane's inputs and the
    /// lists' words are made of `seed`. The title's heap has `heap` bytes, and the root view shows them
    /// with zeros behind.
    pub(crate) fn run(m: &Module, seed: u64, heap: u32) -> Run {
        let effects = m.effects();
        let mut vals: Vec<Option<Val>> = vec![None; m.insts.len()];
        let mut group: HashMap<u64, u64> = HashMap::new();
        let mut out = Run { trace: Vec::new(), ended: false, rooted: 0 };
        let mut stores = 0u64;
        fn constant(m: &Module, c: u32) -> u64 {
            let (ty, c) = &m.consts[c as usize];
            match c {
                Const::Int(x) => m.int_bits(*ty).map_or(*x as u64, |bits| if bits >= 64 { *x as u64 } else { *x as u64 & ((1 << bits) - 1) }),
                Const::Float(bits) => u64::from(*bits),
                Const::Undef => 0,
                Const::Aggregate(parts) => mix(&parts.iter().map(|&p| constant(m, p)).collect::<Vec<_>>()),
            }
        }
        let eval = |vals: &[Option<Val>], v: V| match v {
            V::Inst(i) => vals[i as usize].expect("a value made before it is read"),
            V::Const(c) => Val::N(constant(m, c)),
            V::Global(g) => Val::N(mix(&[3, g.into()])),
            V::Func(f) => Val::N(f.into()),
        };
        let register = |v: V| match v {
            V::Const(c) => match &m.consts[c as usize].1 {
                Const::Aggregate(parts) => constant(m, parts[0]) | constant(m, parts[3]) << 32,
                _ => 0,
            },
            _ => 0,
        };
        let shape = |ty| match m.int_bits(ty) {
            Some(bits) if bits < 64 => (1u64 << bits) - 1,
            _ => u64::MAX,
        };
        let (mut b, mut from) = (0usize, usize::MAX);
        for _ in 0..3000 {
            let blk = &m.blocks[b];
            let joined: Vec<(u32, Val)> = blk
                .phis
                .iter()
                .map(|&p| {
                    let Op::Phi(incoming) = &m.insts[p as usize].op else { panic!("a join") };
                    let v = incoming.iter().find(|x| x.1 == from).expect("a value for the way taken").0;
                    (p, eval(&vals, v))
                })
                .collect();
            for (p, x) in joined {
                vals[p as usize] = Some(x);
            }
            for &i in &blk.body {
                let inst = &m.insts[i as usize];
                let n = |v: V| eval(&vals, v).bits();
                let all = shape(inst.ty);
                let r = match &inst.op {
                    &Op::Bin(op, x, y) => {
                        let (x, y) = (n(x), n(y));
                        let Some(bits) = m.int_bits(inst.ty) else {
                            vals[i as usize] = Some(Val::N(number(mix(&[op as u64, x, y])).into()));
                            continue;
                        };
                        let by = y & u64::from(bits - 1);
                        let signed = |x: u64| if bits >= 64 { x as i64 } else { ((x << (64 - bits)) as i64) >> (64 - bits) };
                        Val::N(match op {
                            Bin::Add => x.wrapping_add(y),
                            Bin::Sub => x.wrapping_sub(y),
                            Bin::Mul => x.wrapping_mul(y),
                            Bin::And => x & y,
                            Bin::Or => x | y,
                            Bin::Xor => x ^ y,
                            Bin::Shl => x << by,
                            Bin::LShr => x >> by,
                            Bin::AShr => (signed(x) >> by) as u64,
                            Bin::UDiv => x.checked_div(y).unwrap_or(0),
                            Bin::URem => x.checked_rem(y).unwrap_or(0),
                            Bin::SDiv => signed(x).checked_div(signed(y)).unwrap_or(0) as u64,
                        } & all)
                    }
                    &Op::Cmp(p, x, y) => {
                        let bits = m.int_bits(m.type_of(x));
                        let (x, y) = (n(x), n(y));
                        let signed = |x: u64| bits.map_or(0, |bits| ((x << (64 - bits)) as i64) >> (64 - bits));
                        let (sx, sy) = (signed(x), signed(y));
                        Val::N(u64::from(match p {
                            pred::EQ => x == y,
                            pred::NE => x != y,
                            pred::IUGT => x > y,
                            pred::IUGE => x >= y,
                            pred::IULT => x < y,
                            pred::IULE => x <= y,
                            pred::SGT => sx > sy,
                            pred::SGE => sx >= sy,
                            pred::SLT => sx < sy,
                            _ if p >= 32 => sx <= sy,
                            _ => mix(&[p.into(), x, y]) % 3 == 0,
                        }))
                    }
                    &Op::Select(c, yes, no) => eval(&vals, if n(c) & 1 != 0 { yes } else { no }),
                    &Op::Cast(op, x) => {
                        let bits = m.int_bits(m.type_of(x)).unwrap_or(64);
                        let v = n(x);
                        Val::N(match op {
                            Cast::Bitcast | Cast::ZExt | Cast::Trunc => v,
                            Cast::SExt => (((v << (64 - bits)) as i64) >> (64 - bits)) as u64,
                            _ => number(mix(&[4, op as u64, v])).into(),
                        } & all)
                    }
                    &Op::Extract(x, lane) => match eval(&vals, x) {
                        Val::Read(slot, handle, at, wide, before) => {
                            let at = at.wrapping_add(lane * wide) & !(wide.min(4) - 1);
                            let there = |end: u32| at.checked_add(wide).is_some_and(|to| to <= end);
                            let bytes = |what: u64| mix(&[seed, what, at.into(), before]);
                            let x = if lane > 3 {
                                0
                            } else if slot && handle == RECORDS.view.into() {
                                if there(heap) { number(bytes(5)) } else { 0 }
                            } else if !slot && handle == SLOT_RECORDS.into() {
                                assert!(there(RECORDS.end + RECORDS.zeros), "a read behind the root view's zeros: {at:#x}");
                                out.rooted += 1;
                                if there(heap) { number(bytes(5)) } else { 0 }
                            } else if !slot && handle == SLOT_TABLES.into() {
                                let h = mix(&[seed, 6, at.into()]);
                                let start = match h % 8 {
                                    0..=4 => (h >> 8) & 0xfff,
                                    5 => u64::from(heap / 16) - 1 - ((h >> 8) & 7),
                                    _ => (h >> 8) % u64::from(heap / 16),
                                };
                                if h >> 63 != 0 { 1 << 31 | start as u32 } else { (h >> 8) as u32 % RECORDS.view }
                            } else if !slot && handle == SLOT_SHIFTS.into() {
                                match mix(&[seed, 7, at.into()]) % 8 {
                                    0..=1 => 0,
                                    2 => crate::emit::shader::TWIN_MARK,
                                    x => x as u32 * 4,
                                }
                            } else if there(1 << 20) {
                                number(mix(&[handle, bytes(8)]))
                            } else {
                                0
                            };
                            Val::N(u64::from(x) & all)
                        }
                        x => Val::N(u64::from(number(mix(&[9, x.bits(), lane.into()]))) & all),
                    },
                    Op::Gep(_, base, at) => {
                        let mut h = vec![10, n(*base)];
                        h.extend(at.iter().map(|&v| n(v)));
                        Val::N(mix(&h))
                    }
                    &Op::Load(p) => {
                        let p = n(p);
                        Val::N(group.get(&p).copied().unwrap_or_else(|| number(mix(&[seed, 11, p])).into()) & all)
                    }
                    &Op::Store(p, x) => {
                        group.insert(n(p), n(x));
                        continue;
                    }
                    &Op::AtomicRmw(op, p, x) => {
                        let (p, x) = (n(p), n(x));
                        let was = group.get(&p).copied().unwrap_or(0);
                        group.insert(p, number(mix(&[op as u64, was, x])).into());
                        Val::N(was & all)
                    }
                    &Op::CmpXchg(p, x, y) => {
                        let (p, x, y) = (n(p), n(x), n(y));
                        let was = group.get(&p).copied().unwrap_or(0);
                        if was == x {
                            group.insert(p, y);
                        }
                        Val::N(mix(&[was, x]))
                    }
                    Op::Call(f, args) => {
                        let name = m.funcs[*f as usize].name.strip_prefix("dx.op.").unwrap_or(&m.funcs[*f as usize].name);
                        let effect = effects[*f as usize];
                        match name {
                            "createHandleFromBinding" => Val::Register(register(args[1])),
                            "createHandleFromHeap" => Val::Slot(n(args[1]) | (n(args[2]) & 1) << 40),
                            "annotateHandle" => eval(&vals, args[1]),
                            _ if name.starts_with("rawBufferLoad.") => {
                                let wide = match name.rsplit('.').next() {
                                    Some("i16" | "f16") => 2,
                                    Some("i64" | "f64") => 8,
                                    _ => 4,
                                };
                                let at = n(args[2]).wrapping_add(n(args[3])) as u32;
                                match eval(&vals, args[1]) {
                                    Val::Register(r) => Val::Read(false, r, at, wide, stores),
                                    Val::Slot(s) => Val::Read(true, s, at, wide, stores),
                                    _ => panic!("a read of no view"),
                                }
                            }
                            "binary.i32" if (37..=40).contains(&n(args[0])) => {
                                let (x, y) = (n(args[1]) as u32, n(args[2]) as u32);
                                Val::N(u64::from(match n(args[0]) {
                                    37 => (x as i32).max(y as i32) as u32,
                                    38 => (x as i32).min(y as i32) as u32,
                                    39 => x.max(y),
                                    _ => x.min(y),
                                }))
                            }
                            _ => {
                                let mut a: Vec<u64> = args.iter().map(|&v| n(v)).collect();
                                let h = mix(&[seed, text(name), mix(&a), if effect == Effect::Pure { 0 } else { stores }]);
                                if effect == Effect::Writes {
                                    a.push(stores);
                                    out.trace.push((name.to_owned(), a));
                                    stores += u64::from(m.changes_buffers(&effects, i));
                                }
                                match m.types[inst.ty.0 as usize] {
                                    TypeDef::Struct(..) => Val::N(h),
                                    _ => Val::N(u64::from(number(h)) & all),
                                }
                            }
                        }
                    }
                    Op::Phi(_) => panic!("a join in a body"),
                };
                vals[i as usize] = Some(r);
            }
            from = b;
            b = match blk.term.expect("a block with an end") {
                Term::Ret => {
                    out.ended = true;
                    return out;
                }
                Term::Br(to) => to,
                Term::CondBr(c, yes, no) => {
                    if eval(&vals, c).bits() & 1 != 0 {
                        yes
                    } else {
                        no
                    }
                }
            };
        }
        out
    }

    /// Whether the two programs do the same on `seeds` made-up memories: the same stores and outputs in
    /// the same order. How many reads went through the root view in them.
    pub(crate) fn same(before: &Module, after: &Module, seeds: std::ops::Range<u64>, what: &str) -> usize {
        let mut rooted = 0;
        for seed in seeds {
            let heap = if seed % 2 == 0 { RECORDS.end } else { RECORDS.end - 0x5_0000 };
            let (a, b) = (run(before, seed, heap), run(after, seed, heap));
            assert_eq!(a.rooted, 0, "{what}");
            rooted += b.rooted;
            if a.ended && b.ended {
                assert_eq!(a.trace.len(), b.trace.len(), "{what}, memory {seed}");
            }
            for (k, (a, b)) in a.trace.iter().zip(&b.trace).enumerate() {
                assert_eq!(a, b, "{what}, memory {seed}: store {k}");
            }
        }
        rooted
    }

    // ---- programs that read as translated ones do ----

    /// A buffer of a table: the condition that its bytes lie in the heap view, its handle, and the byte it
    /// begins at in the view the handle names.
    #[derive(Clone, Copy)]
    pub(crate) struct Buffer {
        inside: V,
        handle: V,
        shift: V,
    }

    pub(crate) struct Kit {
        pub s: Shader,
        pub b: usize,
        tables: V,
        shifts: V,
    }

    impl Kit {
        pub(crate) fn new() -> Kit {
            let mut s = Shader::new(true);
            let tables = s.root_srv_handle(SLOT_TABLES);
            let shifts = s.root_srv_handle(SLOT_SHIFTS);
            Kit { b: s.entry, s, tables, shifts }
        }

        pub(crate) fn i32(&mut self, x: u32) -> V {
            self.s.m.i32(x)
        }

        fn raw(&mut self, handle: V, at: V, mask: u8) -> V {
            let i32t = self.s.t.i32;
            let ret = self.s.m.ty(TypeDef::Struct(Some("dx.types.ResRet.i32".into()), vec![i32t; 5]));
            let args = [handle, at, self.s.m.undef(i32t), self.s.m.i8(mask), self.s.m.i32(4)];
            self.s.op(self.b, "rawBufferLoad.i32", Attr::ReadOnly, ret, 139, &args)
        }

        fn dword(&mut self, handle: V, at: V) -> V {
            let read = self.raw(handle, at, 1);
            self.s.m.extract(self.b, read, 0)
        }

        pub(crate) fn min(&mut self, a: V, last: u32) -> V {
            let last = self.i32(last);
            let i32t = self.s.t.i32;
            self.s.op(self.b, "binary.i32", Attr::ReadNone, i32t, 40, &[a, last])
        }

        /// The buffer the list's entry at byte `at` names.
        pub(crate) fn buffer(&mut self, at: u32) -> Buffer {
            let at = self.i32(at);
            let word = self.dword(self.tables, at);
            let (zero, two, four, view) = (self.i32(0), self.i32(2), self.i32(4), self.i32(RECORDS.view));
            let inside = self.s.m.cmp(self.b, pred::SLT, word, zero);
            let start = self.s.m.bin(self.b, Bin::Shl, word, four);
            let slot = self.s.m.select(self.b, inside, view, word);
            let slot = self.min(slot, 999_999);
            let handle = self.s.heap_handle(self.b, slot, false, false, (11, 0));
            let entry = self.min(word, 2_097_151);
            let entry = self.s.m.bin(self.b, Bin::Shl, entry, two);
            let shift = self.dword(self.shifts, entry);
            let shift = self.s.m.select(self.b, inside, start, shift);
            Buffer { inside, handle, shift }
        }

        /// Where the byte `by + k` of `buffer` lies, for an offset nothing is known of.
        fn at(&mut self, buffer: Buffer, by: V, k: u32) -> V {
            let k = self.i32(k);
            let by = self.s.m.bin(self.b, Bin::Add, by, k);
            let sum = self.s.m.bin(self.b, Bin::Add, by, buffer.shift);
            let i32t = self.s.t.i32;
            self.s.op(self.b, "binary.i32", Attr::ReadNone, i32t, 39, &[by, sum])
        }

        pub(crate) fn read(&mut self, buffer: Buffer, by: V, k: u32) -> V {
            let at = self.at(buffer, by, k);
            self.dword(buffer.handle, at)
        }

        /// A number that is the same for every lane.
        pub(crate) fn uniform(&mut self, row: u32) -> V {
            let at = self.i32(row);
            self.dword(self.tables, at)
        }

        pub(crate) fn varying(&mut self, n: u32) -> V {
            let n = self.i32(n);
            let i32t = self.s.t.i32;
            self.s.op(self.b, "loadInput.i32", Attr::ReadNone, i32t, 4, &[n])
        }

        pub(crate) fn output(&mut self, x: V) {
            let void = self.s.t.void;
            self.s.op(self.b, "storeOutput.i32", Attr::NoUnwind, void, 5, &[x]);
        }

        pub(crate) fn store(&mut self, x: V) {
            let void = self.s.t.void;
            self.s.op(self.b, "rawBufferStore.i32", Attr::NoUnwind, void, 140, &[x]);
        }

        pub(crate) fn end(mut self) -> Shader {
            self.s.m.terminate(self.b, Term::Ret);
            self.s
        }
    }

    /// The program `build` makes, before the pass and behind it, with the dwords of each group it found.
    fn passed(build: impl Fn() -> Shader) -> (Module, Module, Vec<usize>) {
        let before = build();
        let mut after = build();
        let groups = after.m.plan_records(RECORDS);
        let mut found: Vec<usize> = groups.iter().map(Group::dwords).collect();
        found.sort_unstable();
        if !groups.is_empty() {
            let root = after.root_srv_handle(SLOT_RECORDS);
            after.m.make_records(groups, root, RECORDS);
        }
        after.m.write();
        (before.m, after.m, found)
    }

    pub(crate) fn count(m: &Module, name: &str) -> usize {
        let of = |i: &u32| matches!(&m.insts[*i as usize].op, Op::Call(f, _) if m.funcs[*f as usize].name == name);
        m.dominator_tree().order.iter().map(|&b| m.blocks[b].body.iter().filter(|i| of(i)).count()).sum()
    }

    #[test]
    fn reads_that_are_the_same_for_a_draw_go_through_the_root_view_in_a_branch() {
        for (reads, taken) in [(3, false), (4, true), (7, true)] {
            let build = || {
                let mut k = Kit::new();
                let (by, buffer) = (k.uniform(64), k.buffer(16));
                for n in 0..reads {
                    let x = k.read(buffer, by, n * 8);
                    k.output(x);
                }
                k.end()
            };
            let (before, after, found) = passed(build);
            assert_eq!(found, if taken { vec![reads as usize] } else { vec![] });
            let rooted = same(&before, &after, 0..200, "a record");
            assert_eq!(rooted > 0, taken);
            assert_eq!(after.blocks.len(), if taken { 4 } else { 1 });
            // One clamp for all of them: the slot's, the shift's, the root view's and those of the other side.
            let (was, now) = (count(&before, "dx.op.binary.i32"), count(&after, "dx.op.binary.i32"));
            assert_eq!(now, was + usize::from(taken));
        }
    }

    #[test]
    fn what_only_the_other_side_reads_is_made_there() {
        let (_, after, found) = passed(|| {
            let mut k = Kit::new();
            let (by, buffer) = (k.uniform(64), k.buffer(16));
            for n in 0..6 {
                let x = k.read(buffer, by, n * 4);
                k.output(x);
            }
            k.end()
        });
        assert_eq!(found, [6]);
        let Some(Term::CondBr(_, inside, outside)) = after.blocks[0].term else { panic!("a branch") };
        let names = |b: usize| -> Vec<&str> {
            let call = |i: &u32| match &after.insts[*i as usize].op {
                Op::Call(f, _) => Some(after.funcs[*f as usize].name.as_str()),
                _ => None,
            };
            after.blocks[b].body.iter().filter_map(call).collect()
        };
        assert!(!names(0).contains(&"dx.op.createHandleFromHeap"));
        assert!(names(outside).contains(&"dx.op.createHandleFromHeap"));
        assert!(!names(inside).contains(&"dx.op.createHandleFromHeap"));
        // Neighbours are read together.
        assert_eq!(names(inside).iter().filter(|n| **n == "dx.op.rawBufferLoad.i32").count(), 2);
        // (The slot's shift too, the reads of the list and of the offset not.)
        assert_eq!(names(outside).iter().filter(|n| **n == "dx.op.rawBufferLoad.i32").count(), 7);
    }

    #[test]
    fn reads_that_differ_between_lanes_stay() {
        // The address, or what it is made of.
        let (_, _, found) = passed(|| {
            let mut k = Kit::new();
            let (by, buffer) = (k.varying(1), k.buffer(16));
            for n in 0..6 {
                let x = k.read(buffer, by, n * 4);
                k.output(x);
            }
            k.end()
        });
        assert_eq!(found, []);
        // A join behind a branch the lanes take different ways, and one they take together.
        for (varying, taken) in [(true, vec![]), (false, vec![6])] {
            let (before, after, found) = passed(|| {
                let mut k = Kit::new();
                let (buffer, one, other) = (k.buffer(16), k.uniform(64), k.uniform(68));
                let by = if varying { k.varying(1) } else { k.uniform(72) };
                let zero = k.i32(0);
                let c = k.s.m.cmp(k.b, pred::EQ, by, zero);
                let (yes, no, join) = (k.s.m.new_block(), k.s.m.new_block(), k.s.m.new_block());
                k.s.m.terminate(k.b, Term::CondBr(c, yes, no));
                k.s.m.terminate(yes, Term::Br(join));
                k.s.m.terminate(no, Term::Br(join));
                let i32t = k.s.t.i32;
                let by = k.s.m.phi(join, i32t);
                k.s.m.set_phi(by, vec![(one, yes), (other, no)]);
                k.b = join;
                for n in 0..6 {
                    let x = k.read(buffer, by, n * 4);
                    k.output(x);
                }
                k.end()
            });
            assert_eq!(found, taken);
            same(&before, &after, 0..100, "a join");
        }
    }

    /// A branch lanes take different ways parts them, but those that come into its block read the same.
    #[test]
    fn a_block_only_some_lanes_run_has_groups_of_its_own() {
        let (before, after, found) = passed(|| {
            let mut k = Kit::new();
            let (buffer, by, lane) = (k.buffer(16), k.uniform(64), k.varying(1));
            let zero = k.i32(0);
            let c = k.s.m.cmp(k.b, pred::EQ, lane, zero);
            let (yes, join) = (k.s.m.new_block(), k.s.m.new_block());
            let entry = k.b;
            k.s.m.terminate(entry, Term::CondBr(c, yes, join));
            k.b = yes;
            let mut sum = k.i32(0);
            for n in 0..5 {
                let x = k.read(buffer, by, n * 12);
                sum = k.s.m.bin(k.b, Bin::Add, sum, x);
            }
            k.s.m.terminate(yes, Term::Br(join));
            let i32t = k.s.t.i32;
            let x = k.s.m.phi(join, i32t);
            k.s.m.set_phi(x, vec![(sum, yes), (lane, entry)]);
            k.b = join;
            k.output(x);
            // What the lanes bring from there differs: no group behind it.
            for n in 0..5 {
                let y = k.read(buffer, x, n * 12);
                k.output(y);
            }
            k.end()
        });
        assert_eq!(found, [5]);
        assert!(same(&before, &after, 0..200, "a block of some lanes") > 0);
    }

    #[test]
    fn a_store_to_a_buffer_parts_the_reads_and_an_output_does_not() {
        for (store, wanted) in [(true, vec![4, 5]), (false, vec![9])] {
            let (before, after, found) = passed(|| {
                let mut k = Kit::new();
                let (by, buffer) = (k.uniform(64), k.buffer(16));
                for n in 0..9 {
                    let x = k.read(buffer, by, n * 4);
                    if n == 3 && store {
                        k.store(x);
                    } else {
                        k.output(x);
                    }
                }
                k.end()
            });
            assert_eq!(found, wanted);
            assert!(same(&before, &after, 0..200, "a store") > 0);
        }
    }

    /// Two buffers read in turns, an offset read through one of them in between.
    #[test]
    fn buffers_read_in_turns_share_a_branch() {
        let (before, after, found) = passed(|| {
            let mut k = Kit::new();
            let (by, one, other) = (k.uniform(64), k.buffer(16), k.buffer(20));
            let mut last = by;
            for n in 0..5 {
                let x = k.read(one, by, n * 4);
                last = k.read(other, by, 256 + n * 16);
                k.output(x);
                k.output(last);
            }
            // (Made of a read of the second buffer: it cannot be read before that.)
            for n in 0..4 {
                let x = k.read(one, last, n * 4);
                k.output(x);
            }
            k.end()
        });
        assert_eq!(found, [4, 10]);
        assert!(same(&before, &after, 0..300, "two buffers") > 0);
    }

    /// What is read behind one branch stands in registers from there on: there is an end to it.
    #[test]
    fn a_branch_brings_so_many_dwords_and_no_more() {
        let (before, after, found) = passed(|| {
            let mut k = Kit::new();
            let (by, buffer) = (k.uniform(64), k.buffer(16));
            for n in 0..2 * RECORDS.most as u32 + 5 {
                let x = k.read(buffer, by, n * 4);
                k.output(x);
            }
            k.end()
        });
        assert_eq!(found, [5, RECORDS.most, RECORDS.most]);
        assert!(same(&before, &after, 0..100, "many dwords") > 0);
    }

    #[test]
    fn a_read_of_several_dwords_and_a_dword_read_twice_come_back_as_they_were() {
        let (before, after, found) = passed(|| {
            let mut k = Kit::new();
            let (by, buffer) = (k.uniform(64), k.buffer(16));
            let at = k.at(buffer, by, 12);
            let row = k.raw(buffer.handle, at, 15);
            for lane in [2, 0, 3, 2] {
                let x = k.s.m.extract(k.b, row, lane);
                k.output(x);
            }
            let x = k.read(buffer, by, 40);
            k.output(x);
            k.end()
        });
        assert_eq!(found, [4]);
        assert!(same(&before, &after, 0..200, "a row") > 0);
    }

    /// The places a program can name: fixed ones, behind an offset, with none of the lowering's guards.
    #[test]
    fn every_byte_a_program_can_ask_for_is_the_one_it_got() {
        for form in 0..6 {
            let (before, after, found) = passed(|| {
                let mut k = Kit::new();
                let (by, buffer) = (k.uniform(64), k.buffer(16));
                let mask = k.i32(0xffff_fff0);
                let low = k.s.m.bin(k.b, Bin::And, by, mask);
                let few = k.min(by, 0x7fff_0000);
                for n in 0..5u32 {
                    let c = k.i32(n * 4);
                    let at = match form {
                        // Fixed.
                        0 => k.s.m.bin(k.b, Bin::Add, c, buffer.shift),
                        // The guard, and behind it the clamp to the farthest byte.
                        1 => {
                            let at = k.at(buffer, by, n * 4);
                            k.min(at, 2_147_483_584)
                        }
                        // An offset whose low bits hold the place.
                        2 => {
                            let by = k.s.m.bin(k.b, Bin::Or, low, c);
                            let sum = k.s.m.bin(k.b, Bin::Add, buffer.shift, by);
                            let i32t = k.s.t.i32;
                            k.s.op(k.b, "binary.i32", Attr::ReadNone, i32t, 39, &[sum, by])
                        }
                        // The sum alone: it goes past 2^32 and comes out small.
                        3 => {
                            let by = k.s.m.bin(k.b, Bin::Add, by, c);
                            k.s.m.bin(k.b, Bin::Add, by, buffer.shift)
                        }
                        // An offset that has no top bit.
                        4 => k.at(buffer, few, n * 4),
                        // Places too far behind the offset for the zeros.
                        _ => k.at(buffer, by, (n + 1) * 40_000),
                    };
                    let x = k.dword(buffer.handle, at);
                    k.output(x);
                }
                k.end()
            });
            assert_eq!(found, [5], "form {form}");
            assert!(same(&before, &after, 0..2000, &format!("form {form}")) > 0);
        }
    }

    /// Random programs of a few numbers, tables, branches and loops: the same stores with the pass.
    #[test]
    fn random_programs_do_the_same_with_the_root_view() {
        let mut rooted = 0;
        for program in 0..400u64 {
            let build = || {
                let mut k = Kit::new();
                let mut rng = mix(&[program, 77]);
                let mut next = |n: u64| {
                    rng = mix(&[rng, 1]);
                    (rng >> 20) % n
                };
                let mut numbers: Vec<V> = (0..3).map(|n| k.uniform(64 + n * 4)).collect();
                numbers.push(k.varying(3));
                let buffers: Vec<Buffer> = (0..3).map(|n| k.buffer(n * 4)).collect();
                // Open branches: where they meet, and what the numbers were on the first way (none: on it).
                let mut open: Vec<(usize, usize, Option<(usize, Vec<V>)>)> = Vec::new();
                for _ in 0..60 {
                    let n = next(4) as usize;
                    let (a, c) = (numbers[next(4) as usize], numbers[next(4) as usize]);
                    match next(12) {
                        0..=5 => {
                            let (buffer, places) = (buffers[next(3) as usize], next(6) + 1);
                            let mut x = a;
                            for _ in 0..places {
                                let y = k.read(buffer, a, next(40) as u32 * 4);
                                x = k.s.m.bin(k.b, Bin::Xor, x, y);
                            }
                            numbers[n] = x;
                        }
                        6 => numbers[n] = k.s.m.bin(k.b, Bin::Add, a, c),
                        7 => {
                            let mask = k.i32(0xffc);
                            numbers[n] = k.s.m.bin(k.b, Bin::And, a, mask);
                        }
                        8 => k.output(a),
                        9 => k.store(a),
                        10 if open.len() < 4 => {
                            let zero = k.i32(0);
                            let c = k.s.m.cmp(k.b, pred::SLT, a, zero);
                            let (yes, no, join) = (k.s.m.new_block(), k.s.m.new_block(), k.s.m.new_block());
                            k.s.m.terminate(k.b, Term::CondBr(c, yes, no));
                            open.push((no, join, None));
                            k.b = yes;
                        }
                        _ => {
                            let Some((no, join, first)) = open.pop() else { continue };
                            match first {
                                None => {
                                    // The second way begins with what the first began with or made: both are joined, so
                                    // it takes fixed numbers for what it cannot see.
                                    let was = (k.b, numbers.clone());
                                    k.s.m.terminate(k.b, Term::Br(join));
                                    k.b = no;
                                    numbers = (0..3).map(|n| k.uniform(128 + n * 4)).collect();
                                    numbers.push(k.varying(9));
                                    open.push((no, join, Some(was)));
                                }
                                Some((from, was)) => {
                                    k.s.m.terminate(k.b, Term::Br(join));
                                    let i32t = k.s.t.i32;
                                    for (now, was) in numbers.iter_mut().zip(was) {
                                        let x = k.s.m.phi(join, i32t);
                                        k.s.m.set_phi(x, vec![(*now, k.b), (was, from)]);
                                        *now = x;
                                    }
                                    k.b = join;
                                }
                            }
                        }
                    }
                }
                while let Some((no, join, first)) = open.pop() {
                    k.s.m.terminate(k.b, Term::Br(join));
                    if first.is_none() {
                        k.s.m.terminate(no, Term::Br(join));
                    }
                    k.b = join;
                    numbers = (0..4).map(|n| k.uniform(160 + n * 4)).collect();
                }
                for &x in &numbers {
                    k.output(x);
                }
                k.end()
            };
            let (before, after, _) = passed(build);
            rooted += same(&before, &after, 0..12, &format!("random program {program}"));
        }
        assert!(rooted > 10_000, "{rooted}");
    }

    // ---- the title's programs ----

    thread_local! {
        /// The last module finished on this thread ([`keep`]).
        static LAST: std::cell::RefCell<Option<Module>> = const { std::cell::RefCell::new(None) };
    }

    pub(crate) fn last() -> Module {
        LAST.take().expect("a finished module")
    }

    /// Called with every finished module: for [`the_local_list_does_the_same_with_the_root_view`].
    pub(crate) fn keep(m: Module) {
        LAST.set(Some(m));
    }

    /// The title's programs as a run listed them (the folder `LARP_KNOWN_PIPELINES` names), each run with the
    /// root view and without on made-up memories: the same stores and outputs. `LARP_KNOWN_PART=<k>/<n>`
    /// takes every n-th program from the k-th on.
    #[test]
    #[ignore = "reads a local list of the title's programs (LARP_KNOWN_PIPELINES=<its folder>)"]
    fn the_local_list_does_the_same_with_the_root_view() {
        use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
        let dir = std::path::PathBuf::from(std::env::var_os("LARP_KNOWN_PIPELINES").expect("LARP_KNOWN_PIPELINES names the folder"));
        let part = std::env::var("LARP_KNOWN_PART").unwrap_or_else(|_| "0/1".into());
        let (k, n) = part.split_once('/').map(|(k, n)| (k.parse::<usize>().unwrap(), n.parse::<usize>().unwrap())).unwrap();
        crate::emit::set_view_heap_limit(999_999);
        crate::emit::set_view_title_limit(606_782);
        crate::emit::set_host_nvidia(true);
        crate::emit::set_host_max_wave(32);
        let b = std::fs::read(dir.join("created-shaders.bin")).unwrap();
        let (mut at, mut all) = (8, Vec::new());
        while at + 4 <= b.len() {
            let len = u32::from_le_bytes(b[at..at + 4].try_into().unwrap()) as usize;
            if at + 4 + len > b.len() {
                break;
            }
            all.push(&b[at + 4..at + 4 + len]);
            at += 4 + len;
        }
        let known = all.len();
        let all: Vec<&[u8]> = all.into_iter().skip(k).step_by(n).collect();
        let (next, with, reads) = (AtomicUsize::new(0), AtomicUsize::new(0), AtomicUsize::new(0));
        std::thread::scope(|s| {
            for _ in 0..std::thread::available_parallelism().map_or(4, |n| n.get().saturating_sub(2).max(1)) {
                s.spawn(|| {
                    while let Some(c) = all.get(next.fetch_add(1, Relaxed)) {
                        let Ok(made) = crate::emit::translate(c) else { continue };
                        if !made.root_srvs.contains(&SLOT_RECORDS) {
                            continue;
                        }
                        assert!(made.stage != crate::HwStage::Cs, "a compute program with the root view");
                        let after = LAST.take().unwrap();
                        crate::emit::without_root_records(|| crate::emit::translate(c)).unwrap();
                        let before = LAST.take().unwrap();
                        let name = format!("{:02x?} ({:?})", &blake(c), made.stage);
                        with.fetch_add(1, Relaxed);
                        reads.fetch_add(same(&before, &after, 0..24, &name), Relaxed);
                    }
                });
            }
        });
        println!("{known} programs, {} looked at, {} with the root view: the same with it, {} reads through it", all.len(), with.into_inner(), reads.into_inner());
    }

    /// Enough of a container to know it by.
    pub(crate) fn blake(c: &[u8]) -> u64 {
        crate::Container::parse(c).map_or(0, |c| crate::emit::by_hash::hash(&c))
    }
}
