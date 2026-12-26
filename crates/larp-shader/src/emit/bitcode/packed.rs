//! TENSOR: two halves in one word between a mesh program and its pixel program, exact. The last pass
//! over the two finished modules of a pipeline ([`super`] before it).
//!
//! A GeForce keeps what mesh programs give out in a memory of its own: 48 KB on a GTX 1650, of which
//! a group takes four bytes for each of its 128 vertices and each component stored, from its start to
//! its last triangle. A group of 48 components or more takes over half of it and so runs alone, one of
//! 32 to 47 with one more. The title's compiler leaves many a component as 16 bits: the
//! translation makes a 32-bit float of the half as it stores it, for the host to interpolate.
//!
//! Where a few components fewer let one more group run, as many as that takes are stored two in a word
//! ([`Module::pack_stores`]), and the pixel program interpolates them itself ([`Module::unpack_loads`]):
//! it takes the word of each of the triangle's vertices, makes the floats of the halves, and weighs
//! them by the barycentrics the host would have weighed them with. Only values that are halves are
//! taken ([`Module::is_half`]), so what the vertices hold is the same to the bit; of the
//! interpolation only the rounding is another. (Vectors stored in 16 bits and colours in 8
//! were tried too: they lose something, and the programs that need them gained next to nothing.)

use std::collections::HashMap;

use super::super::{Cast, Const, Module, Op, Term, V};
use super::Tree;

/// Where a component of a vertex is stored.
#[derive(Debug, Clone, Copy)]
pub(crate) struct Store {
    block: usize,
    inst: u32,
    value: V,
    vertex: V,
}

/// Two components for one word ([`Module::packs`]): their stores and the block the word is stored in.
#[derive(Debug, Clone, Copy)]
pub(crate) struct Pair {
    stores: [Store; 2],
    block: usize,
}

impl Store {
    /// The store as it is in the program.
    pub(crate) fn taken(&self) -> u32 {
        self.inst
    }
}

/// How deep [`Module::is_half`] and [`Module::brought`] follow a value.
const DEPTH: u32 = 12;

impl Pair {
    /// The two stores as they are in the program.
    pub(crate) fn taken(&self) -> [u32; 2] {
        self.stores.map(|s| s.inst)
    }
}

impl Module {
    /// The name behind `dx.op.` and the arguments of the call that instruction `i` is, if it is one.
    pub(crate) fn dx_call(&self, i: u32) -> Option<(&str, &[V])> {
        match &self.insts[i as usize].op {
            Op::Call(f, args) => Some((self.funcs[*f as usize].name.strip_prefix("dx.op.")?, args)),
            _ => None,
        }
    }

    /// Whether the float `v` is one a half holds, by the way it is made.
    pub(crate) fn is_half(&self, v: V) -> bool {
        self.half_within(v, DEPTH)
    }

    fn half_within(&self, v: V, depth: u32) -> bool {
        if let V::Const(c) = v {
            let bits = match self.consts[c as usize].1 {
                Const::Float(bits) => bits,
                Const::Int(bits) => bits as u32,
                _ => return false,
            };
            // (Zero, and the halves that are no smaller than the least of full precision: the rest are not met.)
            let x = f32::from_bits(bits);
            return x == 0.0 || bits & 0x1fff == 0 && (6.103_515_6e-5..=65504.0).contains(&x.abs());
        }
        let V::Inst(i) = v else { return false };
        if depth == 0 {
            return false;
        }
        match &self.insts[i as usize].op {
            Op::Cast(Cast::Bitcast, x) => self.half_within(*x, depth - 1),
            Op::Select(_, a, b) => self.half_within(*a, depth - 1) && self.half_within(*b, depth - 1),
            Op::Phi(from) => !from.is_empty() && from.iter().all(|&(x, _)| self.half_within(x, depth - 1)),
            Op::Call(..) => self.dx_call(i).is_some_and(|(name, _)| name == "legacyF16ToF32"),
            _ => false,
        }
    }

    /// The one store of component `col` of vertex output `id`; none if there are more.
    fn store_of(&self, tree: &Tree, id: usize, col: u8) -> Option<Store> {
        let mut found = None;
        for &block in &tree.order {
            for &inst in &self.blocks[block].body {
                let Some((name, args)) = self.dx_call(inst) else { continue };
                if !name.starts_with("storeVertexOutput.") || self.int_value(args[1]) != Some(id as i64) {
                    continue;
                }
                match self.int_value(args[3]) {
                    Some(c) if c != i64::from(col) => continue,
                    Some(_) if self.int_value(args[2]) == Some(0) && found.is_none() => {}
                    _ => return None,
                }
                found = Some(Store { block, inst, value: args[4], vertex: args[5] });
            }
        }
        found
    }

    /// The block instruction `i` is in, if one is reached that has it.
    fn home(&self, tree: &Tree, i: u32) -> Option<usize> {
        tree.order.iter().copied().find(|&b| self.blocks[b].body.contains(&i) || self.blocks[b].phis.contains(&i))
    }

    /// Whether `v` can be had at the end of block `at`: it is made on every way there, or it can be made
    /// again there of what is ([`Self::brought`]).
    fn can_bring(&self, tree: &Tree, v: V, at: usize, depth: u32) -> bool {
        let V::Inst(i) = v else { return true };
        let Some(home) = self.home(tree, i) else { return false };
        if tree.common(home, at) == home {
            return true;
        }
        let op = &self.insts[i as usize].op;
        let mut all = depth > 0 && (matches!(op, Op::Select(..)) || self.propagates_demand(op));
        super::for_each_operand(op, |x| all = all && (matches!(x, V::Func(_)) || self.can_bring(tree, x, at, depth - 1)));
        all
    }

    /// `v` for the end of block `at` ([`Self::can_bring`]).
    fn brought(&mut self, tree: &Tree, v: V, at: usize, made: &mut HashMap<V, V>) -> V {
        let V::Inst(i) = v else { return v };
        if let Some(&again) = made.get(&v) {
            return again;
        }
        if self.home(tree, i).is_some_and(|home| tree.common(home, at) == home) {
            return v;
        }
        let (ty, mut op) = (self.insts[i as usize].ty, self.insts[i as usize].op.clone());
        let mut operands = Vec::new();
        super::for_each_operand(&op, |x| operands.push(x));
        for x in operands {
            self.brought(tree, x, at, made);
        }
        super::map_operands(&mut op, |x| made.get(&x).copied().unwrap_or(x));
        let again = self.push(at, ty, op);
        made.insert(v, again);
        again
    }

    /// Whether whoever runs one of two blocks runs the other, once each: they are one, or each stands
    /// alone behind the same side of a branch on the same condition. Not in a loop.
    fn together(&self, tree: &Tree, loops: &[Option<usize>], a: usize, b: usize) -> bool {
        if loops[a].is_some() || loops[b].is_some() {
            return false;
        }
        let behind = |x: usize| match tree.preds[x][..] {
            [p] => match self.blocks[p].term {
                Some(Term::CondBr(c, yes, no)) if yes != no => Some((c, yes == x)),
                _ => None,
            },
            _ => None,
        };
        a == b || behind(a).is_some() && behind(a) == behind(b)
    }

    /// The first `words` pairs of `parts` (vertex outputs and components of them), in their order, that can be
    /// stored as a word of two halves; none if there are not that many. Parts that are no halves are passed over.
    pub(crate) fn packs(&self, parts: &[(usize, u8)], words: usize) -> Option<Vec<((usize, u8), (usize, u8), Pair)>> {
        let tree = self.dominator_tree();
        let loops = tree.loop_preheaders();
        let mut halves = parts.iter().filter_map(|&(id, col)| {
            let store = self.store_of(&tree, id, col)?;
            self.dx_call(store.inst)?.0.ends_with(".f32").then_some(())?;
            self.is_half(store.value).then_some(((id, col), store))
        });
        let place = |b: usize| tree.order.iter().position(|&x| x == b);
        let mut out = Vec::new();
        while out.len() < words {
            let ((a, first), (b, second)) = (halves.next()?, halves.next()?);
            let block = if place(first.block) > place(second.block) { first.block } else { second.block };
            let fits = first.vertex == second.vertex
                && self.together(&tree, &loops, first.block, second.block)
                && [first.value, second.value, first.vertex].iter().all(|&v| self.can_bring(&tree, v, block, DEPTH));
            if !fits {
                return None;
            }
            out.push((a, b, Pair { stores: [first, second], block }));
        }
        Some(out)
    }

    /// The stores of `parts` (vertex outputs and components of them), in their order, and the last block that has one of
    /// them, where all their values can be had; none where not one lane stores all or none of them, once each.
    pub(crate) fn stores_together(&self, parts: &[(usize, u8)]) -> Option<(usize, Vec<Store>)> {
        let tree = self.dominator_tree();
        let loops = tree.loop_preheaders();
        let stores: Vec<Store> = parts.iter().map(|&(id, col)| self.store_of(&tree, id, col)).collect::<Option<_>>()?;
        let block = stores.iter().map(|s| s.block).max_by_key(|&b| tree.order.iter().position(|&x| x == b))?;
        let fit = |s: &Store| {
            s.vertex == stores[0].vertex
                && self.together(&tree, &loops, s.block, block)
                && [s.value, s.vertex].iter().all(|&v| self.can_bring(&tree, v, block, DEPTH))
        };
        stores.iter().all(fit).then_some((block, stores))
    }

    /// Takes `stores` ([`Self::stores_together`]) out of the program: their values and the vertex, all at the end of
    /// `block`.
    pub(crate) fn take_stores(&mut self, block: usize, stores: &[Store]) -> (Vec<V>, V) {
        let tree = self.dominator_tree();
        let mut made = HashMap::new();
        let values = stores.iter().map(|s| self.brought(&tree, s.value, block, &mut made)).collect();
        let vertex = self.brought(&tree, stores[0].vertex, block, &mut made);
        for s in stores {
            self.blocks[s.block].body.retain(|&i| i != s.inst);
        }
        (values, vertex)
    }

    /// Takes the two stores of `pair` out of the program. The block its word is to be stored at the end of, the
    /// two halves as floats and the vertex, all there.
    pub(crate) fn take_pair(&mut self, pair: Pair) -> (usize, [V; 2], V) {
        let tree = self.dominator_tree();
        let mut made = HashMap::new();
        let values = pair.stores.map(|s| self.brought(&tree, s.value, pair.block, &mut made));
        let vertex = self.brought(&tree, pair.stores[0].vertex, pair.block, &mut made);
        for s in pair.stores {
            self.blocks[s.block].body.retain(|&i| i != s.inst);
        }
        (pair.block, values, vertex)
    }

    /// The accesses to the vertex outputs (`stores`) or the inputs of a program but for `taken`, with the number
    /// `now` gives each output or input; none where one is used that has none any more.
    pub(crate) fn numbered(&self, stores: bool, now: &[Option<usize>], taken: &[u32]) -> Option<Vec<(u32, usize)>> {
        const LOADS: [&str; 5] = ["loadInput", "attributeAtVertex", "evalCentroid", "evalSnapped", "evalSampleIndex"];
        let mut all = Vec::new();
        for block in self.dominator_tree().order {
            for &i in &self.blocks[block].body {
                let Some((name, args)) = self.dx_call(i) else { continue };
                let name = name.split('.').next().unwrap_or_default();
                let meant = if stores { name == "storeVertexOutput" } else { LOADS.contains(&name) };
                if meant && !taken.contains(&i) {
                    let id = usize::try_from(self.int_value(args[1])?).ok()?;
                    all.push((i, now.get(id).copied().flatten()?));
                }
            }
        }
        Some(all)
    }

    /// Gives them those numbers.
    pub(crate) fn renumber(&mut self, all: &[(u32, usize)]) {
        for &(i, id) in all {
            let id = self.i32(id as u32);
            if let Op::Call(_, args) = &mut self.insts[i as usize].op {
                args[1] = id;
            }
        }
    }

    /// The loads of component `col` of input `id` as the host hands it on: their blocks and instructions. None where
    /// the program reads it in another way.
    pub(crate) fn loads_of(&self, id: usize, col: u8) -> Option<Vec<(usize, u32)>> {
        let mut found = Vec::new();
        for block in self.dominator_tree().order {
            for &i in &self.blocks[block].body {
                let Some((name, args)) = self.dx_call(i) else { continue };
                let reads = name.starts_with("loadInput.") || name.starts_with("attributeAtVertex.") || name.starts_with("eval");
                if !reads || self.int_value(args[1]) != Some(id as i64) {
                    continue;
                }
                match self.int_value(args[3]) {
                    Some(c) if c != i64::from(col) => {}
                    Some(_) if name.starts_with("loadInput.") => found.push((block, i)),
                    _ => return None,
                }
            }
        }
        Some(found)
    }

    /// Moves each of `loads` (blocks and instructions, of what is the same anywhere) to where it is first needed: before
    /// its first use in the last block that all the uses lie behind, not into a loop. Says the blocks they are in then.
    pub(crate) fn put_late(&mut self, loads: &mut [(usize, u32)]) {
        let tree = self.dominator_tree();
        let loops = tree.loop_preheaders();
        for (home, load) in loads {
            // The block all uses lie behind.
            let mut to: Option<usize> = None;
            let mut behind = |b: usize| to = Some(to.map_or(b, |a| tree.common(a, b)));
            for &b in &tree.order {
                for &i in &self.blocks[b].phis {
                    if let Op::Phi(from) = &self.insts[i as usize].op {
                        from.iter().filter(|x| x.0 == V::Inst(*load)).for_each(|x| behind(x.1));
                    }
                }
                if self.blocks[b].body.iter().any(|&i| self.uses(i, *load)) {
                    behind(b);
                }
            }
            let Some(mut to) = to else { continue };
            while let Some(before) = loops[to].filter(|_| loops[to] != loops[*home]) {
                to = before;
            }
            if to == *home || tree.common(*home, to) != *home || loops[*home].is_some() {
                continue;
            }
            let at = self.blocks[to].body.iter().position(|&i| self.uses(i, *load));
            self.blocks[*home].body.retain(|i| i != load);
            let body = &mut self.blocks[to].body;
            body.insert(at.unwrap_or(body.len()), *load);
            *home = to;
        }
    }

    /// Whether instruction `i` (no phi) has the value of `of` among its operands.
    fn uses(&self, i: u32, of: u32) -> bool {
        let mut any = false;
        super::for_each_operand(&self.insts[i as usize].op, |x| any |= x == V::Inst(of));
        any
    }

    /// Sorts `all` by the block and the instruction `of` names, as those stand in the program.
    pub(crate) fn sort_as_they_stand<T>(&self, all: &mut [T], of: impl Fn(&T) -> (usize, u32)) {
        all.sort_by_key(|x| {
            let (block, i) = of(x);
            (block, self.blocks[block].body.iter().position(|&y| y == i))
        });
    }

    /// Takes the instructions of `block` from `i` on out of it, for what is to stand before them.
    pub(crate) fn cut_before(&mut self, block: usize, i: u32) -> Vec<u32> {
        let body = &mut self.blocks[block].body;
        let at = body.iter().position(|&x| x == i).expect("an instruction of the block");
        body.split_off(at)
    }

    /// Puts back what [`Self::cut_before`] took, its first instruction now being what the last one of the block
    /// (`x`) is, in its place and under its name.
    pub(crate) fn join_as(&mut self, block: usize, rest: Vec<u32>, x: V) {
        let V::Inst(x) = x else { panic!("an instruction") };
        let body = &mut self.blocks[block].body;
        assert_eq!(body.pop(), Some(x));
        body.extend(&rest);
        self.insts[rest[0] as usize] = self.insts[x as usize].clone();
    }
}

#[cfg(test)]
mod tests {
    use super::super::super::{Attr, Bin, pred};
    use super::*;
    use crate::emit::ReadOutput;
    use crate::emit::container::SigElement;
    use crate::emit::lower::with_read_outputs;
    use crate::emit::shader::{Mesh, Shader};

    fn element(name: &str, index: u32, kind: u8, row: u32, cols: u8, interp: u8) -> SigElement {
        SigElement { name: name.into(), index, kind, comp: 9, interp, row: Some(row), col: 0, cols, usage: (1 << cols) - 1, half: false }
    }

    /// The float of a half and the half of a float that is one.
    fn wide(h: u32) -> f32 {
        let (sign, e, m) = (if h & 0x8000 != 0 { -1.0 } else { 1.0 }, h >> 10 & 31, (h & 1023) as f32);
        sign * if e == 0 { m * 2f32.powi(-24) } else { (1.0 + m / 1024.0) * 2f32.powi(e as i32 - 15) }
    }

    fn narrow(x: f32) -> u32 {
        (0..0x7c00u32).flat_map(|h| [h, h | 0x8000]).find(|&h| wide(h).to_bits() == x.to_bits()).expect("a half")
    }

    /// The half nearest to `x`.
    fn near(x: f32) -> f32 {
        (0..0x7c00u32).flat_map(|h| [wide(h), wide(h | 0x8000)]).min_by(|a, b| (a - x).abs().total_cmp(&(b - x).abs())).unwrap()
    }

    /// Runs a program of the few instructions these are made of. `given`: what an input's component is (its name,
    /// semantic index, column and, for the value of one vertex, that vertex). What it stores, by the same names.
    fn run(s: &Shader, thread: u32, given: &dyn Fn(&SigElement, u8, Option<u8>) -> u32) -> Vec<((String, u32, u8), u32)> {
        let m = &s.m;
        let mut vals: HashMap<V, u32> = HashMap::new();
        let (mut out, mut b) = (Vec::new(), 0);
        loop {
            for &i in &m.blocks[b].body {
                let of = |v: V| match v {
                    V::Const(c) => match m.consts[c as usize].1 {
                        Const::Int(x) => x as u32,
                        Const::Float(bits) => bits,
                        _ => 0,
                    },
                    v => *vals.get(&v).expect("a value made on the way there"),
                };
                let float = |v: V| f32::from_bits(of(v));
                let got = match &m.insts[i as usize].op {
                    &Op::Bin(op, x, y) if m.type_of(x) == s.t.f32 => match op {
                        Bin::Sub => float(x) - float(y),
                        Bin::SDiv => float(x) / float(y),
                        Bin::Mul => float(x) * float(y),
                        _ => float(x) + float(y),
                    }
                    .to_bits(),
                    &Op::Bin(op, x, y) => match op {
                        Bin::Shl => of(x) << of(y),
                        Bin::LShr => of(x) >> of(y),
                        Bin::And => of(x) & of(y),
                        Bin::Or => of(x) | of(y),
                        Bin::AShr => ((of(x) as i32) >> of(y)) as u32,
                        Bin::Sub => of(x).wrapping_sub(of(y)),
                        _ => of(x).wrapping_add(of(y)),
                    },
                    &Op::Cmp(how, x, y) if m.type_of(x) == s.t.f32 => u32::from(match how {
                        pred::OEQ => float(x) == float(y),
                        pred::OLT => float(x) < float(y),
                        pred::OLE => float(x) <= float(y),
                        pred::OGE => float(x) >= float(y),
                        _ => panic!("a comparison these programs do not have"),
                    }),
                    &Op::Cmp(how, x, y) => u32::from(match how {
                        pred::NE => of(x) != of(y),
                        pred::SLT => (of(x) as i32) < of(y) as i32,
                        pred::SGT => of(x) as i32 > of(y) as i32,
                        _ => of(x) < of(y),
                    }),
                    &Op::Select(c, x, y) => if of(c) != 0 { of(x) } else { of(y) },
                    &Op::Cast(Cast::UiToFp, x) => (of(x) as f32).to_bits(),
                    &Op::Cast(Cast::SiToFp, x) => (of(x) as i32 as f32).to_bits(),
                    &Op::Cast(Cast::FpToUi, x) => float(x) as u32,
                    &Op::Cast(Cast::FpToSi, x) => float(x) as i32 as u32,
                    &Op::Cast(_, x) => of(x),
                    Op::Call(..) => {
                        let (name, args) = m.dx_call(i).unwrap();
                        let input = |id: V| &s.inputs[of(id) as usize];
                        match name {
                            "threadIdInGroup.i32" => thread,
                            "legacyF16ToF32" => wide(of(args[1]) & 0xffff).to_bits(),
                            "legacyF32ToF16" => narrow(float(args[1])),
                            "tertiary.f32" => float(args[1]).mul_add(float(args[2]), float(args[3])).to_bits(),
                            "unary.f32" => match of(args[0]) {
                                6 => float(args[1]).abs(),
                                25 => 1.0 / float(args[1]).sqrt(),
                                _ => float(args[1]).round_ties_even(),
                            }
                            .to_bits(),
                            "binary.f32" if of(args[0]) == 35 => float(args[1]).max(float(args[2])).to_bits(),
                            "binary.f32" => float(args[1]).min(float(args[2])).to_bits(),
                            "dot3.f32" => (0..3).map(|i| float(args[1 + i]) * float(args[4 + i])).sum::<f32>().to_bits(),
                            "loadInput.f32" | "loadInput.i32" => given(input(args[1]), of(args[3]) as u8, None),
                            "attributeAtVertex.i32" => given(input(args[1]), of(args[3]) as u8, Some(of(args[4]) as u8)),
                            _ => {
                                assert!(name.starts_with("storeVertexOutput") || name.starts_with("storeOutput"), "{name}");
                                let e = &s.outputs[of(args[1]) as usize];
                                out.push(((e.name.clone(), e.index, of(args[3]) as u8), of(args[4])));
                                0
                            }
                        }
                    }
                    _ => panic!("an instruction these programs do not have"),
                };
                vals.insert(V::Inst(i), got);
            }
            b = match m.blocks[b].term.unwrap() {
                Term::Ret => return out,
                Term::Br(to) => to,
                Term::CondBr(c, yes, no) => if vals[&c] != 0 { yes } else { no },
            };
        }
    }

    /// A mesh program whose lane stores a position and, each in a block of its own behind one condition, four
    /// halves, two halves and a float, and three floats. `apart`: the second block has another condition.
    fn mesh(apart: bool) -> Shader {
        let mut s = Shader::new(false);
        s.threads = Some([128, 1, 1]);
        s.mesh = Some(Mesh { max_vertices: 128, max_primitives: 128, topology: 2 });
        s.outputs = vec![
            element("SV_Position", 0, 3, 0, 4, 4),
            element("TEXCOORD", 0, 0, 1, 4, 2),
            element("TEXCOORD", 1, 0, 2, 3, 2),
            element("TEXCOORD", 2, 0, 3, 3, 2),
        ];
        let (i32t, f32t, void) = (s.t.i32, s.t.f32, s.t.void);
        let zero = s.m.i32(0);
        let mut b = s.entry;
        let lane = s.op(b, "threadIdInGroup.i32", Attr::ReadNone, i32t, 95, &[zero]);
        let limits = [100, if apart { 90 } else { 100 }].map(|n| s.m.i32(n));
        let inside = limits.map(|n| s.m.cmp(b, crate::emit::bitcode::pred::IULT, lane, n));
        for id in 0..4u32 {
            let (behind, join) = (s.m.new_block(), s.m.new_block());
            s.m.terminate(b, Term::CondBr(inside[usize::from(id == 2)], behind, join));
            s.m.terminate(behind, Term::Br(join));
            for col in 0..s.outputs[id as usize].cols {
                let k = s.m.i32(0x3800 + 97 * (4 * id + u32::from(col)));
                // (Made in the block, not before it: the other half's block has to make it again.)
                let bits = s.m.bin(behind, Bin::Add, lane, k);
                let x = s.op(behind, "legacyF16ToF32", Attr::ReadNone, f32t, 131, &[bits]);
                let halves = matches!((id, col), (1, _) | (2, 0 | 2));
                let x = if halves { x } else { s.m.bin(behind, Bin::Mul, x, x) };
                let args = [s.m.i32(id), zero, s.m.i8(col), x, lane];
                s.op(behind, "storeVertexOutput.f32", Attr::NoUnwind, void, 171, &args);
            }
            b = join;
        }
        s.m.terminate(b, Term::Ret);
        s
    }

    /// A pixel program that gives out each component it reads, one of them twice.
    fn pixel(interp: u8) -> Shader {
        let mut s = Shader::new(true);
        s.inputs = vec![element("TEXCOORD", 0, 0, 1, 4, interp), element("TEXCOORD", 1, 0, 2, 3, 2), element("TEXCOORD", 2, 0, 3, 3, 2)];
        s.outputs = (0..3).map(|i| element("SV_Target", i, 16, i, 4, 0)).collect();
        let (b, f32t, void, zero) = (s.entry, s.t.f32, s.t.void, s.m.i32(0));
        for id in 0..3u32 {
            for col in 0..4u8 {
                let from = if col < s.inputs[id as usize].cols { col } else { 0 };
                let args = [s.m.i32(id), zero, s.m.i8(from), s.m.undef(s.t.i32)];
                let x = s.op(b, "loadInput.f32", Attr::ReadNone, f32t, 4, &args);
                let args = [s.m.i32(id), zero, s.m.i8(col), x];
                s.op(b, "storeOutput.f32", Attr::NoUnwind, void, 5, &args);
            }
        }
        s.m.terminate(b, Term::Ret);
        s
    }

    fn part(index: u32, mask: u8) -> ReadOutput {
        ReadOutput { name: "TEXCOORD".into(), index, mask }
    }

    /// `s` tidied as the variant `list` asks for.
    fn made(mut s: Shader, list: &[ReadOutput]) -> Shader {
        with_read_outputs(list, || s.tidy());
        s
    }

    fn has_words(elements: &[SigElement]) -> bool {
        elements.iter().any(|e| e.index >= crate::emit::PACKED_INDEX)
    }

    #[test]
    fn halves_go_two_in_a_word_and_come_out_the_same() {
        // Seven may be packed and one of them is no half: six go in three words, and the first output is gone.
        let ask = [part(0, 15), part(1, 7), part(2, 7), part(0, 15).as_halves(), part(1, 7).as_halves(), ReadOutput::words(4, 3)];
        let (plain, packed) = (made(mesh(false), &[]), made(mesh(false), &ask));
        let names = |s: &Shader| s.outputs.iter().map(|e| (e.index, e.row, e.usage)).collect::<Vec<_>>();
        assert_eq!(names(&packed), [(0, Some(0), 15), (1, Some(2), 2), (2, Some(3), 7), (60, Some(4), 7)]);
        let back = [part(0, 15).as_halves(), part(1, 5).as_halves(), ReadOutput::words(4, 3)];
        let (reads, unpacks) = (made(pixel(2), &[]), made(pixel(2), &back));
        assert_eq!(unpacks.inputs.iter().filter(|e| e.kind == 0).map(|e| (e.index, e.row, e.usage)).collect::<Vec<_>>(), names(&packed)[1..]);
        assert_ne!(unpacks.flags & crate::emit::shader::flags::BARYCENTRICS, 0);
        let vertices = [3, 41, 99];
        let stored = |s: &Shader| vertices.map(|lane| run(s, lane, &|_, _, _| panic!("no inputs")).into_iter().collect::<HashMap<_, _>>());
        let (whole, words) = (stored(&plain), stored(&packed));
        // What is not packed is stored as it was.
        for (was, now) in whole.iter().zip(&words) {
            assert_eq!((was.len(), now.len()), (14, 11));
            assert!(now.iter().filter(|x| x.0.1 < 60).all(|(k, x)| was[k] == *x));
        }
        for [i, j] in [[0.0f32, 0.0], [1.0, 0.0], [0.0, 1.0], [0.25, 0.5], [0.111, 0.333]] {
            let input = |of: &[HashMap<(String, u32, u8), u32>; 3], e: &SigElement, col: u8, vertex: Option<u8>| {
                if e.kind == 28 {
                    return [1.0 - i - j, i, j][usize::from(col)].to_bits();
                }
                let at = |v: usize| of[v][&(e.name.clone(), e.index, col)];
                match vertex {
                    Some(v) => at(v.into()),
                    None => {
                        let [x, y, z] = [0, 1, 2].map(|v| f32::from_bits(at(v)));
                        j.mul_add(z - x, i.mul_add(y - x, x)).to_bits()
                    }
                }
            };
            let was = run(&reads, 0, &|e, c, v| input(&whole, e, c, v));
            assert_eq!(was, run(&unpacks, 0, &|e, c, v| input(&words, e, c, v)));
            assert_eq!(was.len(), 12);
        }
    }

    #[test]
    fn what_cannot_be_packed_stays_as_it_is() {
        let halves = [part(0, 15).as_halves(), part(1, 7).as_halves()];
        let with = |words| [&halves[..], &[ReadOutput::words(4, words)]].concat();
        // No list, no words wanted, more words than halves, and halves stored on different conditions.
        for (apart, list, packed) in [(false, vec![], false), (false, with(0), false), (false, with(4), false), (true, with(2), true), (true, with(3), true), (true, vec![part(0, 14).as_halves(), halves[1].clone(), ReadOutput::words(4, 2)], false)] {
            let s = made(mesh(apart), &[&[part(0, 15), part(1, 7), part(2, 7)][..], &list].concat());
            assert_eq!(has_words(&s.outputs), packed, "{list:?}");
            if !packed {
                assert_eq!(s.finish(), mesh(apart).finish());
            }
        }
        // An input the pixel program has from one vertex or at a sample is none it can weigh so.
        let list = [halves[0].clone(), ReadOutput::words(4, 2)];
        assert!(has_words(&made(pixel(2), &list).inputs));
        for interp in [1, 3, 4, 6] {
            assert_eq!(made(pixel(interp), &list).finish(), pixel(interp).finish());
        }
    }

    /// The elements the next two hand on: `T0` coordinates, `T3` a place, `T4` a normal, `T5` a tangent and a sign, `T6`
    /// what is square to both and another number, `T7` a direction, `T23` two numbers of the first vertex, `C0` a colour,
    /// `C3` a whole number.
    fn meant_elements() -> Vec<SigElement> {
        let mut all = vec![
            element("TEXCOORD", 0, 0, 1, 4, 2),
            element("TEXCOORD", 3, 0, 2, 3, 2),
            element("TEXCOORD", 4, 0, 3, 3, 2),
            element("TEXCOORD", 5, 0, 4, 4, 2),
            element("TEXCOORD", 6, 0, 5, 4, 2),
            element("TEXCOORD", 7, 0, 6, 3, 2),
            element("TEXCOORD", 23, 0, 7, 2, 1),
            element("COLOR", 0, 0, 8, 4, 2),
            element("COLOR", 3, 0, 9, 1, 1),
        ];
        all[8].comp = 5;
        all
    }

    /// A program that hands on what it is given, a component at a time; the last elements in a block of their own.
    fn hands_on(pixel: bool) -> Shader {
        let mut s = Shader::new(pixel);
        if pixel {
            s.outputs = (0..9).map(|i| element("SV_Target", i, 16, i, 4, 0)).collect();
            s.inputs = meant_elements();
        } else {
            s.threads = Some([128, 1, 1]);
            s.mesh = Some(Mesh { max_vertices: 128, max_primitives: 128, topology: 2 });
            (s.inputs, s.outputs) = (meant_elements(), meant_elements());
        }
        let (i32t, f32t, void, zero) = (s.t.i32, s.t.f32, s.t.void, s.m.i32(0));
        let first = s.entry;
        let lane = if pixel { s.m.undef(i32t) } else { s.op(first, "threadIdInGroup.i32", Attr::ReadNone, i32t, 95, &[zero]) };
        let mut b = first;
        for (id, e) in meant_elements().iter().enumerate() {
            if id == 7 {
                let next = s.m.new_block();
                s.m.terminate(b, Term::Br(next));
                b = next;
            }
            for col in 0..e.cols {
                let (ty, kind) = if e.comp == 5 { (i32t, "i32") } else { (f32t, "f32") };
                let args = [s.m.i32(id as u32), zero, s.m.i8(col), s.m.undef(i32t)];
                let x = s.op(b, &format!("loadInput.{kind}"), Attr::ReadNone, ty, 4, &args);
                let (name, opcode) = if pixel { ("storeOutput", 5) } else { ("storeVertexOutput", 171) };
                let mut args = vec![s.m.i32(id as u32), zero, s.m.i8(col), x];
                args.extend((!pixel).then_some(lane));
                s.op(b, &format!("{name}.{kind}"), Attr::NoUnwind, void, opcode, &args);
            }
        }
        s.m.terminate(b, Term::Ret);
        s
    }

    const PLAN: &str = "unit T4 15; unit T7 16; turn T5 T4 14; sign T5.w; cross T6 T5 T4; half T6.w T3.x T3.y T3.z; \
        byte C0.x C0.y C0.z C0.w; low C3.x 17; one T23.x; top T0.x T0.y T0.z 24; from T0.w 14";

    #[test]
    fn what_a_plan_names_comes_out_as_near_as_it_says() {
        type Of = HashMap<(String, u32, u8), u32>;
        let normal = |v: [f32; 3]| {
            let l = v.iter().map(|x| x * x).sum::<f32>().sqrt();
            v.map(|x| x / l)
        };
        let cross = |a: [f32; 3], b: [f32; 3]| [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
        let whole = [part(0, 15), part(3, 7), part(4, 7), part(5, 15), part(6, 15), part(7, 7), part(23, 3)];
        let colors = [(0, 15), (3, 1)].map(|(index, mask)| ReadOutput { name: "COLOR".into(), index, mask });
        let ask = [&whole[..], &colors, &[ReadOutput::meant(10, PLAN).unwrap()]].concat();
        let (packs, opens) = (made(hands_on(false), &ask), made(hands_on(true), &ask[9..]));
        // The same opened where it is needed; and with the cross product of the pixel's own two.
        let late = made(hands_on(true), &[ReadOutput::meant(10, &format!("late; {PLAN}")).unwrap()]);
        let own = made(hands_on(true), &[ReadOutput::meant(10, &PLAN.replace("cross", "across")).unwrap()]);
        // 278 bits in nine words, and one number as it was.
        let names = |of: &[SigElement]| of.iter().filter(|e| e.kind == 0).map(|e| (e.index, e.row, e.usage)).collect::<Vec<_>>();
        assert_eq!(names(&packs.outputs), [(23, Some(7), 2), (60, Some(10), 15), (61, Some(11), 15), (62, Some(12), 1)]);
        assert_eq!(names(&opens.inputs), names(&packs.outputs));
        let mut seed = 7u32;
        let mut some = || {
            seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
            (seed >> 8) as f32 / (1 << 23) as f32 - 1.0
        };
        for round in 0..300 {
            // Three vertices, each with directions of its own; among them those on the axes.
            let vertices = [0, 1, 2].map(|k| {
                let mut n = [some(), some(), some()];
                match round % 10 + k {
                    0 => n = [0.0, 0.0, -1.0],
                    1 => n = [0.0, 1.0, 0.0],
                    2 => n = [n[0], n[1], 0.0],
                    _ => {}
                }
                let (n, d) = (normal(n), normal([some(), some(), some()]));
                let t = normal(cross(n, d));
                let sign = if some() < 0.0 { -1.0 } else { 1.0 };
                let c = normal(cross(t, n)).map(|x| x * sign);
                let mut of: Of = HashMap::new();
                let mut put = |name: &str, index: u32, v: &[f32]| {
                    of.extend(v.iter().enumerate().map(|(c, x)| ((name.to_string(), index, c as u8), x.to_bits())));
                };
                put("TEXCOORD", 0, &[some() * 40.0, some(), some() * 0.01, some()]);
                put("TEXCOORD", 3, &[near(some() * 90.0), near(some()), 0.0]);
                put("TEXCOORD", 4, &n);
                put("TEXCOORD", 5, &[t[0], t[1], t[2], sign]);
                put("TEXCOORD", 6, &[c[0], c[1], c[2], near(some())]);
                put("TEXCOORD", 7, &d);
                put("TEXCOORD", 23, &[if some() < 0.0 { 1.0 } else { 3.0 }, some()]);
                put("COLOR", 0, &[0.0, 1.0, (some().abs() * 255.0).round() / 255.0, 100.0 / 255.0]);
                of.insert(("COLOR".into(), 3, 0), (some().abs() * 131071.0) as u32);
                of
            });
            let of_vertex = |of: &Of, e: &SigElement, col: u8| of[&(e.name.to_uppercase(), e.index, col)];
            let words = vertices.each_ref().map(|v| run(&packs, 5, &|e, c, _| of_vertex(v, e, c)).into_iter().collect::<Of>());
            let (i, j) = (some().abs() * 0.5, some().abs() * 0.5);
            let input = |of: &[Of; 3], e: &SigElement, col: u8, vertex: Option<u8>| {
                if e.kind == 28 {
                    return [1.0 - i - j, i, j][usize::from(col)].to_bits();
                }
                let at = |v: usize| of_vertex(&of[v], e, col);
                match vertex {
                    Some(v) => at(v.into()),
                    None if e.interp == 1 => at(0),
                    None => {
                        let [x, y, z] = [0, 1, 2].map(|v| f32::from_bits(at(v)));
                        j.mul_add(z - x, i.mul_add(y - x, x)).to_bits()
                    }
                }
            };
            let was = run(&made(hands_on(true), &[]), 0, &|e, c, v| input(&vertices, e, c, v));
            let now = run(&opens, 0, &|e, c, v| input(&words, e, c, v));
            assert_eq!((was.len(), now.len()), (28, 28));
            assert_eq!(now, run(&late, 0, &|e, c, v| input(&words, e, c, v)));
            let other = run(&own, 0, &|e, c, v| input(&words, e, c, v));
            let six = |of: &[((String, u32, u8), u32)]| of.iter().filter(|x| x.0.1 == 4 && x.0.2 < 3).map(|x| f32::from_bits(x.1)).collect::<Vec<_>>();
            assert!(now.iter().zip(&other).all(|(x, y)| x == y || x.0.1 == 4 && x.0.2 < 3));
            // It is a direction, on the side the vertices say where they agree and square to the pixel's normal.
            let (six, n) = (six(&other), now.iter().filter(|x| x.0.1 == 2 && x.0.2 < 3).map(|x| f32::from_bits(x.1)).collect::<Vec<_>>());
            let side = vertices.each_ref().map(|v| f32::from_bits(v[&("TEXCOORD".into(), 5, 3)]));
            if side[0] == side[1] && side[1] == side[2] {
                let (l, across) = (six.iter().map(|x| x * x).sum::<f32>(), six.iter().zip(&n).map(|(x, y)| x * y).sum::<f32>());
                assert!((l - 1.0).abs() < 1e-3 && across.abs() < 1e-3, "{round}: {six:?}");
            }
            for (((_, id, col), x), (at, y)) in was.iter().zip(&now) {
                assert_eq!((id, col), (&at.1, &at.2));
                let (x, y, most) = match (id, col) {
                    (8, _) => (*x as f32, *y as f32, 0.0),
                    (6, 0) => (f32::from(f32::from_bits(*x) == 1.0), f32::from_bits(*y), 0.0),
                    (6, _) => (f32::from_bits(*x), f32::from_bits(*y), 0.0),
                    (0, _) => (f32::from_bits(*x), f32::from_bits(*y), 40.0 / 65_000.0),
                    (7, _) => (f32::from_bits(*x), f32::from_bits(*y), 1e-6),
                    (1, _) | (4, 3) => (f32::from_bits(*x), f32::from_bits(*y), 0.0),
                    (3, 3) => (f32::from_bits(*x), f32::from_bits(*y), 1e-6),
                    (3 | 4, _) => (f32::from_bits(*x), f32::from_bits(*y), 3e-4),
                    _ => (f32::from_bits(*x), f32::from_bits(*y), 1e-4),
                };
                assert!((x - y).abs() <= most, "{round}: element {id} component {col}: {y} for {x}");
            }
        }
    }

    #[test]
    fn a_load_goes_to_where_it_is_first_needed() {
        // A load used behind both sides of a branch behind another, one used in a loop, one used at once.
        let mut s = Shader::new(true);
        s.inputs = vec![element("TEXCOORD", 0, 0, 1, 4, 2)];
        s.outputs = vec![element("SV_Target", 0, 16, 0, 4, 0)];
        let (b, f32t, void, zero) = (s.entry, s.t.f32, s.t.void, s.m.i32(0));
        let at = [(); 7].map(|()| s.m.new_block());
        let load = [0u8, 1, 2].map(|col| {
            let args = [zero, zero, s.m.i8(col), s.m.undef(s.t.i32)];
            s.op(b, "loadInput.f32", Attr::ReadNone, f32t, 4, &args)
        });
        let half = s.m.f32(0.5f32.to_bits());
        let yes = s.m.cmp(b, pred::OLT, load[0], half);
        let store = |s: &mut Shader, b: usize, col: u8, x: V| {
            let args = [zero, zero, s.m.i8(col), x];
            s.op(b, "storeOutput.f32", Attr::NoUnwind, void, 5, &args);
        };
        // entry -> 0 (or 6) -> 1 or 2 -> 3 -> 4 (and again) -> 6
        s.m.terminate(b, Term::CondBr(yes, at[0], at[6]));
        s.m.terminate(at[0], Term::CondBr(yes, at[1], at[2]));
        store(&mut s, at[1], 1, load[1]);
        store(&mut s, at[2], 1, load[1]);
        s.m.terminate(at[1], Term::Br(at[3]));
        s.m.terminate(at[2], Term::Br(at[3]));
        s.m.terminate(at[3], Term::Br(at[4]));
        store(&mut s, at[4], 2, load[2]);
        s.m.terminate(at[4], Term::CondBr(yes, at[4], at[5]));
        s.m.terminate(at[5], Term::Br(at[6]));
        s.m.terminate(at[6], Term::Ret);
        let mut places = load.map(|x| if let V::Inst(i) = x { (b, i) } else { unreachable!() });
        let were = places;
        s.m.put_late(&mut places);
        assert_eq!(places.map(|p| p.0), [b, at[0], at[3]]);
        assert_eq!(places.map(|p| p.1), were.map(|p| p.1));
        for (block, i) in places {
            assert_eq!(s.m.blocks.iter().filter(|x| x.body.contains(&i)).count(), 1);
            assert!(s.m.blocks[block].body.contains(&i));
        }
    }

    #[test]
    fn a_plan_is_kept_whole_or_not_at_all() {
        let with = |plan: &str| ReadOutput::meant(10, plan).map(|entry| made(hands_on(false), &[entry]).finish());
        assert!(with(PLAN).is_some_and(|code| code != hands_on(false).finish()));
        // Lines that say nothing: a direction out of a later line, a component twice, too many bits, none.
        for plan in ["", "unit T4", "unit T4 17", "turn T5 T4 14", "unit T4 15; half T4.x", "half T4.v", "half", "byte X1.x"] {
            assert!(ReadOutput::meant(10, plan).is_none(), "{plan}");
        }
        // What is not there or is no float, and a whole number that is one.
        for plan in ["half T9.x", "half C3.x", "low T0.x 8", "half T4.x; unit T9 15"] {
            for pixel in [false, true] {
                let asked = made(hands_on(pixel), &[ReadOutput::meant(10, plan).unwrap()]);
                assert!(!has_words(&asked.outputs) && !has_words(&asked.inputs), "{plan}");
            }
        }
    }

    #[test]
    fn halves_are_known_by_how_they_are_made() {
        let mut s = Shader::new(true);
        let (b, f32t, k) = (s.entry, s.t.f32, s.m.i32(5));
        let half = s.op(b, "legacyF16ToF32", Attr::ReadNone, f32t, 131, &[k]);
        let sum = s.m.bin(b, Bin::Add, half, half);
        let yes = s.m.bool(true);
        let consts = [(0.0f32, true), (1.0, true), (-0.5, true), (65504.0, true), (0.1, false), (70000.0, false), (f32::NAN, false)];
        for (x, is) in consts {
            let x = s.m.f32(x.to_bits());
            assert_eq!(s.m.is_half(x), is);
            let either = s.m.select(b, yes, half, x);
            assert_eq!(s.m.is_half(either), is);
        }
        let bits = s.m.cast(b, Cast::Bitcast, half, s.t.i32);
        assert_eq!([half, sum, bits].map(|v| s.m.is_half(v)), [true, false, true]);
    }
}
