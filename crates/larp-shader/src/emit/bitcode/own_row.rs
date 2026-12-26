//! TENSOR: a row of a table by its number, in place of every row and a choice behind them. A pass over a finished
//! module ([`super`] before it, [`super::rooted`] behind it) for the programs of `by_hash::OWN_ROWS`, exact.
//!
//! The title's programs for people keep eight rows for each kind of a person's number, one for each part of the body
//! (skin, shirt, trousers ...), and a vertex says which part it is of. The console's code reads the eight rows, the
//! same for every vertex, with scalar reads, which a wave does once, and picks the numbers of the own part with seven
//! conditional moves each. The host's card has no such reads in a mesh program: it reads the 192 numbers for every
//! vertex anew, of which 24 are used.
//!
//! So a value that is a choice by one number, `x`, is looked at for each value `x` can have (it has a bound that the
//! program itself makes: `min(7, x)`), and is read as one if every one of them ends in a raw read
//!
//! - of the same view and the same lane, in a program that stores to no buffer, and
//! - at an address made in the same way of a number `base + k + x * step`: the reads for two values of `x` differ in
//!   that number and in nothing else ([`Module::apart`]).
//!
//! Then the read for `x` is the first one with that number in place of its own ([`Module::made_with`]): whatever is
//! done to it on the way to the address (the start of the view added, the clamps of the lowering), and also where a
//! sum goes past 2^32, the address is the same one bit for bit as that of the read that was chosen. A number past the
//! last row is one the bound has already taken down, here as on the console.
//!
//! What cannot be told so stays as it is. The reads nobody asks for any more are dropped by [`Module::drop_dead`].

use super::super::{Bin, Cast, Module, Op, V, for_each_operand, pred};
use super::{map_operands, mask, signed};

/// The most rows of a table: more are not looked at.
const MOST_ROWS: u64 = 16;

/// How deep conditions, choices and addresses are followed.
const DEPTH: u32 = 24;

/// Where two addresses are told apart, in the order of the operands from the outside in: a value of the first one,
/// and what stands there in the second if that is another.
type Trail = Vec<(V, Option<V>)>;

/// A value that is one lane of the row `x` names.
#[derive(Debug, Clone)]
struct OwnRow {
    x: V,
    /// The raw read of row 0, and the lane of it.
    read: u32,
    lane: u32,
    /// Where in that read's address the number stands that each row has another of: `base + k + x * step`.
    trail: Trail,
    base: Option<V>,
    k: u32,
    step: u32,
}

impl Module {
    /// Reads the own row alone wherever a program reads all and chooses one behind them. Says how many choices went.
    pub(crate) fn read_own_rows(&mut self) -> usize {
        #[cfg(test)]
        if tests::LEFT_OUT.get() {
            return 0;
        }
        // (A read moves down to the choice: nothing may be stored in between.)
        if self.blocks.is_empty() || self.stores_to_buffers() {
            return 0;
        }
        let order = self.dominator_tree().order;
        let mut now: Vec<Option<V>> = vec![None; self.insts.len()];
        let mut found = 0;
        for b in order {
            for i in std::mem::take(&mut self.blocks[b].body) {
                if let Some(row) = self.own_row(i) {
                    // All it is made of is made before the choice, being what that was made of.
                    let value = self.read_row(b, i, &row);
                    now[i as usize] = Some(value);
                    found += 1;
                }
                self.blocks[b].body.push(i);
            }
        }
        if found > 0 {
            now.resize(self.insts.len(), None);
            self.rewrite_values(&now);
            // The lanes of a row share its read and its address (and the program may have made them itself).
            self.merge(super::REUSE | super::FIXED);
            self.drop_dead();
        }
        found
    }

    /// What instruction `i` reads, if it is a choice between the rows of a table.
    fn own_row(&self, i: u32) -> Option<OwnRow> {
        let choice = V::Inst(i);
        let &Op::Select(c, ..) = self.op_of(choice)? else { return None };
        let x = self.asked_of(c, DEPTH)?;
        let last = self.unsigned_max(x, 32, 8);
        if !(2..MOST_ROWS).contains(&last) {
            return None;
        }
        let (read, lane) = self.chosen(choice, x, 0, DEPTH)?;
        let (func, first, _) = self.raw_srv_load(read)?;
        let mut row: Option<OwnRow> = None;
        for n in 1..=last as u32 {
            let (other, its_lane) = self.chosen(choice, x, n, DEPTH)?;
            let (its_func, its, _) = self.raw_srv_load(other)?;
            if (its_func, its[1], its_lane) != (func, first[1], lane) {
                return None;
            }
            let mut trail = Trail::new();
            if !self.apart(first[2], its[2], &mut trail, DEPTH) {
                return None;
            }
            // One number, in one or more places.
            let (at, to) = trail.iter().find_map(|&(a, b)| Some((a, b?)))?;
            if trail.iter().any(|&(a, b)| b.is_some_and(|b| (a, b) != (at, to))) {
                return None;
            }
            let ((base, k), (_, its_k)) = (self.behind(at), self.behind(to));
            let far = its_k.wrapping_sub(k);
            match &row {
                None => row = Some(OwnRow { x, read, lane, trail, base, k, step: far }),
                Some(row) => {
                    // (The same places in the address each time.)
                    let same = |a: &(V, Option<V>), b: &(V, Option<V>)| (a.0, a.1.is_some()) == (b.0, b.1.is_some());
                    let alike = row.trail.len() == trail.len() && row.trail.iter().zip(&trail).all(|(a, b)| same(a, b));
                    if !alike || far != row.step.wrapping_mul(n) {
                        return None;
                    }
                }
            }
        }
        row
    }

    /// Reads `row` at the end of `block`, for the choice `i`.
    fn read_row(&mut self, block: usize, i: u32, row: &OwnRow) -> V {
        let by = if row.step.is_power_of_two() {
            let places = self.i32(row.step.trailing_zeros());
            self.bin(block, Bin::Shl, row.x, places)
        } else {
            let step = self.i32(row.step);
            self.bin(block, Bin::Mul, row.x, step)
        };
        let from = match row.base {
            Some(base) => self.bin(block, Bin::Add, by, base),
            None => by,
        };
        let k = self.i32(row.k);
        let number = self.bin(block, Bin::Add, from, k);
        let Op::Call(func, mut args) = self.insts[row.read as usize].op.clone() else {
            unreachable!("a raw read is a call")
        };
        args[2] = self.made_with(block, args[2], &mut row.trail.iter(), number);
        let read = self.call(block, V::Func(func), args);
        let value = self.extract(block, read, row.lane);
        let ty = self.type_of(V::Inst(i));
        if self.type_of(value) == ty { value } else { self.cast(block, Cast::Bitcast, value, ty) }
    }

    /// The number a condition compares with a constant.
    fn asked_of(&self, c: V, depth: u32) -> Option<V> {
        let depth = depth.checked_sub(1)?;
        match *self.op_of(c)? {
            Op::Cmp(pred::EQ..=pred::SLE, a, b) => {
                let with = |a: V, b: V| (matches!(a, V::Inst(_)) && self.int_k(b).is_some_and(|k| k.0 == 32)).then_some(a);
                with(a, b).or_else(|| with(b, a))
            }
            Op::Bin(Bin::And | Bin::Or | Bin::Xor, a, b) => self.asked_of(a, depth).or_else(|| self.asked_of(b, depth)),
            _ => None,
        }
    }

    /// The raw read, and the lane of it, that `v` is where `x` is `n`. (Every value on the way has 32 bits: a lane of a
    /// raw read of dwords does, and a cast between kinds keeps them.)
    fn chosen(&self, v: V, x: V, n: u32, depth: u32) -> Option<(u32, u32)> {
        let depth = depth.checked_sub(1)?;
        match *self.op_of(v)? {
            Op::Select(c, yes, no) => {
                let way = if self.with(c, x, n, depth)? != 0 { yes } else { no };
                self.chosen(way, x, n, depth)
            }
            Op::Cast(Cast::Bitcast, y) => self.chosen(y, x, n, depth),
            Op::Extract(V::Inst(read), lane) => {
                let (_, _, width) = self.raw_read_args(V::Inst(read))?;
                (lane < width).then_some((read, lane))
            }
            _ => None,
        }
    }

    /// The whole number `v` is where `x` is `n`, if that alone says it.
    fn with(&self, v: V, x: V, n: u32, depth: u32) -> Option<u64> {
        if v == x {
            return Some(n.into());
        }
        if let Some((_, k)) = self.int_k(v) {
            return Some(k);
        }
        let depth = depth.checked_sub(1)?;
        let of = |v: V| self.with(v, x, n, depth);
        let bits = |v: V| self.int_bits(self.type_of(v));
        match *self.op_of(v)? {
            Op::Cmp(p, a, b) => {
                let bits = bits(a)?;
                let (a, b) = (of(a)?, of(b)?);
                let (sa, sb) = (signed(bits, a), signed(bits, b));
                Some(u64::from(match p {
                    pred::EQ => a == b,
                    pred::NE => a != b,
                    pred::IUGT => a > b,
                    pred::IUGE => a >= b,
                    pred::IULT => a < b,
                    pred::IULE => a <= b,
                    pred::SGT => sa > sb,
                    pred::SGE => sa >= sb,
                    pred::SLT => sa < sb,
                    pred::SLE => sa <= sb,
                    _ => return None,
                }))
            }
            Op::Bin(op, a, b) => {
                let all = mask(bits(v)?);
                let (a, b) = (of(a)?, of(b)?);
                Some(match op {
                    Bin::And => a & b,
                    Bin::Or => a | b,
                    Bin::Xor => a ^ b,
                    Bin::Add => a.wrapping_add(b) & all,
                    Bin::Sub => a.wrapping_sub(b) & all,
                    _ => return None,
                })
            }
            Op::Select(c, yes, no) => of(if of(c)? != 0 { yes } else { no }),
            Op::Cast(Cast::ZExt, a) => of(a),
            _ => None,
        }
    }

    /// `v` as a number and a constant added to it.
    fn behind(&self, v: V) -> (Option<V>, u32) {
        if let Some((32, k)) = self.int_k(v) {
            return (None, k as u32);
        }
        if let Some(&Op::Bin(Bin::Add, a, b)) = self.op_of(v) {
            for (a, b) in [(a, b), (b, a)] {
                if let Some((32, k)) = self.int_k(b) {
                    return (Some(a), k as u32);
                }
            }
        }
        (Some(v), 0)
    }

    /// Whether `a` and `b` are made in the same way but for numbers that lie a constant apart: each place where that
    /// was settled goes into `trail`, the way they were made between them does not.
    fn apart(&self, a: V, b: V, trail: &mut Trail, depth: u32) -> bool {
        if a == b {
            trail.push((a, None));
            return true;
        }
        let ((base, k), (its, its_k)) = (self.behind(a), self.behind(b));
        if base == its && k != its_k {
            trail.push((a, Some(b)));
            return true;
        }
        let (Some(depth), Some(one), Some(other)) = (depth.checked_sub(1), self.op_of(a), self.op_of(b)) else {
            return false;
        };
        let same = match (one, other) {
            (Op::Bin(o, ..), Op::Bin(p, ..)) => o == p,
            (Op::Cmp(o, ..), Op::Cmp(p, ..)) => o == p,
            (Op::Cast(o, x), Op::Cast(p, y)) => o == p && self.type_of(*x) == self.type_of(*y),
            (Op::Select(..), Op::Select(..)) => true,
            // (What the call does is its first operand.)
            (Op::Call(f, x), Op::Call(g, y)) => (f, x.len(), x.first()) == (g, y.len(), y.first()) && self.is_whole_number_call(*f),
            _ => false,
        };
        if !same || self.type_of(a) != self.type_of(b) {
            return false;
        }
        let (mut ones, mut others) = (Vec::new(), Vec::new());
        for_each_operand(one, |v| ones.push(v));
        for_each_operand(other, |v| others.push(v));
        ones.into_iter().zip(others).all(|(a, b)| self.apart(a, b, trail, depth))
    }

    /// Whether a call of function `f` gives a whole number made of its operands alone.
    fn is_whole_number_call(&self, f: u32) -> bool {
        self.funcs[f as usize].name == "dx.op.binary.i32"
    }

    /// `v` made again at the end of `block` with `number` in the places of `trail` ([`Self::apart`], which walked `v` in
    /// this order) that were not the same there.
    fn made_with(&mut self, block: usize, v: V, trail: &mut std::slice::Iter<'_, (V, Option<V>)>, number: V) -> V {
        // (A value whose operands were looked at is not among them: the next place is behind it.)
        if let Some(&(at, other)) = trail.as_slice().first()
            && at == v
        {
            trail.next();
            return if other.is_some() { number } else { v };
        }
        let V::Inst(i) = v else { unreachable!("a value that was taken apart") };
        let (ty, mut op) = (self.insts[i as usize].ty, self.insts[i as usize].op.clone());
        let mut operands = Vec::new();
        for_each_operand(&op, |v| operands.push(v));
        let mut new = Vec::with_capacity(operands.len());
        for v in operands {
            new.push(self.made_with(block, v, trail, number));
        }
        let mut new = new.into_iter();
        map_operands(&mut op, |v| new.next().unwrap_or(v));
        self.push(block, ty, op)
    }
}

#[cfg(test)]
mod tests {
    use super::super::rooted::Records;
    use super::super::rooted::tests::{Kit, RECORDS, blake, count, last, same};
    use super::*;
    use crate::emit::ReadOutput;
    use crate::emit::shader::{SLOT_RECORDS, Shader};

    thread_local! {
        /// Set: the pass does nothing on this thread.
        pub(super) static LEFT_OUT: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
    }

    const LOAD: &str = "dx.op.rawBufferLoad.i32";

    /// What a made-up program does otherwise than the title's.
    #[derive(Debug, Clone, Copy, PartialEq)]
    enum But {
        Nothing,
        /// One row lies a dword further than the others say.
        ARowOutOfStep,
        /// Row 3 is never asked for: row 2 is read for it.
        ARowLeftOut,
        /// Row 5 is read of another buffer.
        ARowElsewhere,
        /// The number is any.
        NoLastRow,
        /// The choice hangs on something else too.
        AnotherCondition,
        StoresToABuffer,
    }

    /// Eight rows of three dwords of each of three tables in a record, all read; the own one's numbers go out, and so do
    /// those of a row the program itself reads by its number.
    fn people(but: But) -> Shader {
        let mut k = Kit::new();
        let (any, lane) = (k.uniform(64), k.varying(1));
        // (Now and then a place just before byte 0, which the tables' words never name.)
        let (few, half, zero) = (k.i32(2047), k.i32(1024), k.i32(0));
        let near = k.s.m.bin(k.b, Bin::And, any, few);
        let close = k.s.m.cmp(k.b, pred::IUGT, near, half);
        let before = k.s.m.bin(k.b, Bin::Sub, zero, near);
        let record = k.s.m.select(k.b, close, before, any);
        let (own, other) = (k.buffer(16), k.buffer(20));
        let part = if but == But::NoLastRow { lane } else { k.min(lane, 7) };
        let four = k.i32(4);
        let by = k.s.m.bin(k.b, Bin::Shl, part, four);
        let by = k.s.m.bin(k.b, Bin::Add, by, record);
        for n in 0..3 {
            let x = k.read(own, by, 528 + n * 4);
            k.output(x);
        }
        if but == But::StoresToABuffer {
            k.store(lane);
        }
        for table in 0..3u32 {
            for n in 0..3u32 {
                let at = |row: u32| 784 + table * 128 + row * 16 + n * 4 + 4 * u32::from(but == But::ARowOutOfStep && row == 4);
                let mut x = k.read(own, record, at(0));
                for row in 1..8 {
                    let from = if but == But::ARowElsewhere && row == 5 { other } else { own };
                    let y = k.read(from, record, at(if but == But::ARowLeftOut && row == 3 { 2 } else { row }));
                    let number = k.i32(row);
                    let mut c = k.s.m.cmp(k.b, pred::EQ, number, part);
                    if but == But::AnotherCondition {
                        let d = k.s.m.cmp(k.b, pred::SGE, lane, zero);
                        c = k.s.m.bin(k.b, Bin::And, c, d);
                    }
                    x = k.s.m.select(k.b, c, y, x);
                }
                k.output(x);
            }
        }
        k.end()
    }

    /// The part is any number here, the last ones before 2^32 among them, and so is the place of the record, so that its
    /// rows go past 2^32.
    #[test]
    fn the_own_row_is_read_alone_and_is_the_same() {
        let (before, mut after) = (people(But::Nothing), people(But::Nothing));
        assert_eq!(after.m.read_own_rows(), 9);
        same(&before.m, &after.m, 0..4000, "the own row");
        after.m.write();
        // The list's word and the shift of the buffer that is read, the record's place, and three dwords of four rows.
        // (The two of the buffer nobody reads are gone.)
        assert_eq!(count(&after.m, LOAD), 3 + 12);
        assert_eq!(count(&before.m, LOAD), 5 + 3 + 9 * 8);
    }

    #[test]
    fn what_is_no_table_stays() {
        for but in [
            But::ARowOutOfStep,
            But::ARowLeftOut,
            But::ARowElsewhere,
            But::NoLastRow,
            But::AnotherCondition,
            But::StoresToABuffer,
        ] {
            let (before, mut after) = (people(but), people(but));
            let (blocks, insts) = (after.m.block_count(), after.m.inst_count());
            assert_eq!(after.m.read_own_rows(), 0, "{but:?}");
            assert_eq!((after.m.block_count(), after.m.inst_count()), (blocks, insts), "{but:?}");
            assert_eq!(before.m.write(), after.m.write(), "{but:?}");
        }
    }

    /// The own rows go through the root view with the reads that are the same for the draw, and the branch they share is
    /// by numbers that are the same for it.
    #[test]
    fn the_own_row_goes_through_the_root_view() {
        let (before, mut after) = (people(But::Nothing), people(But::Nothing));
        after.m.read_own_rows();
        let records = Records { own: true, ..RECORDS };
        assert_eq!(after.m.plan_records(RECORDS).len(), 0);
        let groups = after.m.plan_records(records);
        assert_eq!(groups.len(), 1);
        let root = after.root_srv_handle(SLOT_RECORDS);
        after.m.make_records(groups, root, records);
        after.m.write();
        assert!(same(&before.m, &after.m, 0..4000, "the own row through the root view") > 0);
        // Four rows, each one read, on the one side; on the other every dword as it was.
        assert_eq!(count(&after.m, LOAD), 3 + 4 + 12);
    }

    /// The programs of `by_hash::OWN_ROWS` as a run listed them (the folder `LARP_KNOWN_PIPELINES` names), with the pass
    /// and without on made-up memories, also handing on by a plan to the pixel programs that have one: the same outputs.
    #[test]
    #[ignore = "reads a local list of the title's programs (LARP_KNOWN_PIPELINES=<its folder>)"]
    fn the_listed_programs_do_the_same_with_their_own_rows() {
        let dir = std::path::PathBuf::from(std::env::var_os("LARP_KNOWN_PIPELINES").expect("LARP_KNOWN_PIPELINES names the folder"));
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
        let loads = |m: &Module| count(m, LOAD) + count(m, "dx.op.rawBufferLoad.f32");
        let mut looked = 0;
        for &mesh in all.iter().filter(|c| crate::emit::by_hash::has_own_rows(blake(c))) {
            let name = format!("{:016x}", blake(mesh));
            let plans = all.iter().filter_map(|pixel| crate::emit::meaning(mesh, pixel));
            for plan in std::iter::once(None).chain(plans.map(Some)) {
                // (Every output is read, and the words go behind all of the program's own.)
                let mut read: Vec<ReadOutput> = Vec::new();
                if let Some(plan) = plan {
                    read.extend((0..32).map(|index| ReadOutput { name: "TEXCOORD".into(), index, mask: 15 }));
                    read.extend((0..4).map(|index| ReadOutput { name: "COLOR".into(), index, mask: 15 }));
                    read.push(ReadOutput::meant(24, plan).unwrap());
                }
                let made = || if plan.is_some() { crate::emit::translate_read_by(mesh, &read) } else { crate::emit::translate(mesh) };
                made().unwrap();
                let after = last();
                LEFT_OUT.set(true);
                crate::emit::without_root_records(made).unwrap();
                LEFT_OUT.set(false);
                let before = last();
                let rooted = same(&before, &after, 0..200, &name);
                let packed = if plan.is_some() { "by a plan" } else { "alone" };
                println!("{name} {packed}: {} raw reads written, {} before, {rooted} through the root view", loads(&after), loads(&before));
                assert!(loads(&after) < loads(&before), "{name}");
                looked += 1;
            }
        }
        assert!(looked > 0, "none of the programs in this list");
    }
}
