//! TENSOR: the vertex outputs of a mesh program packed by what they mean, for one pair of a mesh and a pixel program.
//! The last pass over the two finished modules, as [`super::bitcode::opt::packed`], whose way through them it takes.
//!
//! Packing halves two in a word loses nothing and gains little: a car's 49 components become 34 so. But three of
//! them are a normal, six more a tangent and what is square to both, others bytes. A plan ([`super::by_hash::MEANT`]:
//! data by the hashes of the two programs) says so, and a group of the mesh program takes room for half as many.
//!
//! The mesh program makes the codes of the values it would have stored, in the last block that stores one of them; the
//! pixel program takes the words of the triangle's three vertices, opens them, and weighs the values by the
//! barycentrics as the host would have weighed them. The plan stands whole in the list the two are translated with
//! ([`super::ReadOutput::meant`]), so each translation is kept by the plan it was made after.
//!
//! What the kinds lose, as a part of 1: `half` nothing where the value is a half (nearly all the title's are), `byte`
//! nothing where it is one, `unit` in 16 bits 1/40,000 and in 15 bits 1/20,000, `turn` in 14 bits 1/5,000 along the
//! circle, and all that the direction leans out of the plane across the first; `cross` what the other two lose; `top`
//! with 24 bits 1/65,000 of itself. A half near 1 is good to 1/4,000.

use std::collections::HashMap;

use super::bitcode::opt::packed::Store;
use super::bitcode::{Attr, Bin, Cast, V, pred};
use super::shader::{Shader, flags};

/// What some components are.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Kind {
    /// `half <component> ...`: 16 bits each.
    Half,
    /// `byte <component> ...`: whole numbers of 255ths, 8 bits each.
    Byte,
    /// `from <component> ... <bits>`: from -1 to 1, in so many bits.
    From(u32),
    /// `sign <component> ...`: 1 or -1, a bit each.
    Sign,
    /// `one <component> ...`: 1 where it is that, else 0, a bit each: for what is only compared with 1.
    One,
    /// `unit <vector> <bits>`: a direction, by the octahedron in two numbers of so many bits.
    Unit(u32),
    /// `turn <vector> <unit> <bits>`: a direction square to that one (its item), by its angle round it.
    Turn(usize, u32),
    /// `cross <vector> <vector> <vector>`: the direction of the cross product of the last two (their items: directions, or
    /// three halves) or against it, which a bit says.
    Cross(usize, usize),
    /// `across <vector> <vector> <vector>`: the same, worked out once for the pixel of the two weighed, not for each
    /// vertex and weighed then. Where a triangle's directions lie d apart the two ways do by up to d * d / 8.
    Across(usize, usize),
    /// `top <component> ... <bits>`: the upper so many bits of the float, rounded.
    Top(u32),
    /// `low <component> <bits>`: the lower so many of a whole number that has no others, or whose others nobody reads.
    Low(u32),
}

/// Some bits of a word, and from which bit of the code on they are.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct Piece {
    word: usize,
    at: u32,
    from: u32,
    bits: u32,
}

/// A code of so many bits, in one word or in pieces.
#[derive(Debug, Clone, PartialEq, Eq)]
struct Field {
    bits: u32,
    pieces: Vec<Piece>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct Item {
    kind: Kind,
    /// The components, each by name, semantic index and column of its register.
    of: Vec<(&'static str, u32, u8)>,
    fields: Vec<Field>,
}

/// What a pair of programs hands on packed: lines by `;`, one for each [`Kind`]. `T4.x` is a component of `TEXCOORD4`,
/// `C1.y` of `COLOR1`, `T4` alone the first three. A line names only vectors of lines before it. The line `late`: the
/// pixel program opens each where it first needs it, which may be behind a branch, not where it loaded it.
/// (That is for programs with many registers in use. No picture is to be read there by a coordinate opened so with
/// the steps between pixels taken by the card.)
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct Plan {
    items: Vec<Item>,
    words: usize,
    late: bool,
}

impl Plan {
    pub(crate) fn read(text: &str) -> Option<Plan> {
        fn element(word: &str) -> Option<(&'static str, u32)> {
            let name = match word.get(..1)? {
                "T" => "TEXCOORD",
                "C" => "COLOR",
                _ => return None,
            };
            Some((name, word[1..].parse().ok()?))
        }
        let component = |word: &&str| {
            let (e, col) = word.split_once('.')?;
            let (name, index) = element(e)?;
            Some((name, index, ["x", "y", "z", "w"].iter().position(|c| *c == col)? as u8))
        };
        let vector = |word: &str| element(word).map(|(name, index)| [0, 1, 2].map(|col| (name, index, col)).to_vec());
        let bits = |word: &str, least: u32| word.parse().ok().filter(|n| (least..=16).contains(n));
        let (mut items, mut late): (Vec<Item>, bool) = (Vec::new(), false);
        for line in text.split(';').map(str::trim).filter(|line| !line.is_empty()) {
            if line == "late" {
                late = true;
                continue;
            }
            let words: Vec<&str> = line.split_whitespace().collect();
            let known = |word: &str, units: bool| {
                let of = vector(word)?;
                let fits = |kind| matches!(kind, Kind::Unit(_)) || !units && matches!(kind, Kind::Turn(..) | Kind::Half);
                items.iter().position(|i| i.of == of && fits(i.kind))
            };
            let some = |words: &[&str]| words.iter().map(component).collect::<Option<Vec<_>>>().filter(|all| !all.is_empty());
            let (kind, of, widths) = match words[..] {
                ["half", ref all @ ..] => (Kind::Half, some(all)?, vec![16; all.len()]),
                ["byte", ref all @ ..] => (Kind::Byte, some(all)?, vec![8; all.len()]),
                ["from", ref all @ .., n] => {
                    let n = n.parse().ok().filter(|n| (2..=16).contains(n))?;
                    (Kind::From(n), some(all)?, vec![n; all.len()])
                }
                ["sign", ref all @ ..] => (Kind::Sign, some(all)?, vec![1; all.len()]),
                ["one", ref all @ ..] => (Kind::One, some(all)?, vec![1; all.len()]),
                ["unit", v, n] => (Kind::Unit(bits(n, 8)?), vector(v)?, vec![bits(n, 8)?; 2]),
                ["turn", v, of, n] => (Kind::Turn(known(of, true)?, bits(n, 8)?), vector(v)?, vec![bits(n, 8)?]),
                ["cross", v, a, b] => (Kind::Cross(known(a, false)?, known(b, false)?), vector(v)?, vec![1]),
                ["across", v, a, b] => (Kind::Across(known(a, false)?, known(b, false)?), vector(v)?, vec![1]),
                ["top", ref all @ .., n] => {
                    let n = n.parse().ok().filter(|n| (12..32).contains(n))?;
                    (Kind::Top(n), some(all)?, vec![n; all.len()])
                }
                ["low", v, n] => {
                    let n = n.parse().ok().filter(|n| (1..32).contains(n))?;
                    (Kind::Low(n), some(&[v])?, vec![n])
                }
                _ => return None,
            };
            let fields = widths.into_iter().map(|bits| Field { bits, pieces: Vec::new() }).collect();
            items.push(Item { kind, of, fields });
        }
        let mut all: Vec<_> = items.iter().flat_map(|i| &i.of).collect();
        all.sort_unstable();
        if all.is_empty() || all.windows(2).any(|two| two[0] == two[1]) {
            return None;
        }
        // As few words as hold all the bits: the widest first, each in the first word it fits into, and in pieces what
        // fits into none.
        let mut order: Vec<(usize, usize, u32)> = Vec::new();
        for (i, item) in items.iter().enumerate() {
            order.extend(item.fields.iter().enumerate().map(|(k, f)| (i, k, f.bits)));
        }
        order.sort_by_key(|&(.., bits)| std::cmp::Reverse(bits));
        let words = order.iter().map(|o| o.2).sum::<u32>().div_ceil(32) as usize;
        let mut full = vec![0; words];
        order.retain(|&(i, k, bits)| {
            let Some(word) = full.iter().position(|at| at + bits <= 32) else { return true };
            items[i].fields[k].pieces.push(Piece { word, at: full[word], from: 0, bits });
            full[word] += bits;
            false
        });
        for (i, k, bits) in order {
            let mut from = 0;
            while from < bits {
                let word = (0..words).min_by_key(|&w| full[w])?;
                let here = (32 - full[word]).min(bits - from);
                items[i].fields[k].pieces.push(Piece { word, at: full[word], from, bits: here });
                full[word] += here;
                from += here;
            }
        }
        Some(Plan { items, words, late })
    }

    /// The words it takes and the components that go into them.
    pub(crate) fn size(&self) -> (usize, usize) {
        (self.words, self.items.iter().map(|i| i.of.len()).sum())
    }
}

/// The least of what is divided by, for a vector of nothing to stay one.
const LEAST: f32 = 1e-30;

/// A direction, its two codes as signed numbers, and two directions square to it that both programs find alike.
#[derive(Clone, Copy)]
struct Frame {
    n: [V; 3],
    u: [V; 3],
    v: [V; 3],
}

/// Instructions at the end of a block.
struct Code<'a> {
    s: &'a mut Shader,
    b: usize,
}

impl Code<'_> {
    fn k(&mut self, x: f32) -> V {
        self.s.m.f32(x.to_bits())
    }

    fn bin(&mut self, op: Bin, a: V, b: V) -> V {
        self.s.m.bin(self.b, op, a, b)
    }

    fn add(&mut self, a: V, b: V) -> V {
        self.bin(Bin::Add, a, b)
    }

    fn sub(&mut self, a: V, b: V) -> V {
        self.bin(Bin::Sub, a, b)
    }

    fn mul(&mut self, a: V, b: V) -> V {
        self.bin(Bin::Mul, a, b)
    }

    /// `op` with the whole number `b`; nothing to do for a shift by none.
    fn by(&mut self, op: Bin, a: V, b: u32) -> V {
        if b == 0 && matches!(op, Bin::Shl | Bin::LShr | Bin::AShr) {
            return a;
        }
        let b = self.s.m.i32(b);
        self.bin(op, a, b)
    }

    fn neg(&mut self, x: V) -> V {
        let zero = self.k(-0.0);
        self.sub(zero, x)
    }

    fn float(&mut self, name: &str, opcode: u32, args: &[V]) -> V {
        let f32t = self.s.t.f32;
        self.s.op(self.b, name, Attr::ReadNone, f32t, opcode, args)
    }

    fn abs(&mut self, x: V) -> V {
        self.float("unary.f32", 6, &[x])
    }

    fn one_by_root(&mut self, x: V) -> V {
        self.float("unary.f32", 25, &[x])
    }

    fn round(&mut self, x: V) -> V {
        self.float("unary.f32", 26, &[x])
    }

    fn max(&mut self, a: V, b: V) -> V {
        self.float("binary.f32", 35, &[a, b])
    }

    fn min(&mut self, a: V, b: V) -> V {
        self.float("binary.f32", 36, &[a, b])
    }

    fn mad(&mut self, a: V, b: V, c: V) -> V {
        self.float("tertiary.f32", 46, &[a, b, c])
    }

    fn dot(&mut self, a: [V; 3], b: [V; 3]) -> V {
        self.float("dot3.f32", 55, &[a[0], a[1], a[2], b[0], b[1], b[2]])
    }

    fn cmp(&mut self, pred: u8, a: V, b: V) -> V {
        self.s.m.cmp(self.b, pred, a, b)
    }

    fn select(&mut self, c: V, a: V, b: V) -> V {
        self.s.m.select(self.b, c, a, b)
    }

    fn cast(&mut self, op: Cast, x: V) -> V {
        let to = if matches!(op, Cast::UiToFp | Cast::SiToFp) { self.s.t.f32 } else { self.s.t.i32 };
        self.s.m.cast(self.b, op, x, to)
    }

    fn normal(&mut self, v: [V; 3]) -> [V; 3] {
        let (square, least) = (self.dot(v, v), self.k(LEAST));
        let some = self.max(square, least);
        let r = self.one_by_root(some);
        v.map(|x| self.mul(x, r))
    }

    fn cross(&mut self, a: [V; 3], b: [V; 3]) -> [V; 3] {
        [(1, 2), (2, 0), (0, 1)].map(|(i, j)| {
            let back = self.mul(a[j], b[i]);
            let back = self.neg(back);
            self.mad(a[i], b[j], back)
        })
    }

    /// The value of the three vertices weighed for the pixel.
    fn weighed(&mut self, [u, v]: [V; 2], [x0, x1, x2]: [V; 3]) -> V {
        let (along, across) = (self.sub(x1, x0), self.sub(x2, x0));
        let part = self.mad(u, along, x0);
        self.mad(v, across, part)
    }

    /// The `bits` lowest of the whole number nearest to `x`, which may be below nothing.
    fn whole(&mut self, x: V, bits: u32) -> V {
        let x = self.round(x);
        let x = self.cast(Cast::FpToSi, x);
        self.by(Bin::And, x, (1 << bits) - 1)
    }

    /// The signed number in the `bits` lowest of `x`.
    fn signed(&mut self, x: V, bits: u32) -> V {
        let x = self.by(Bin::Shl, x, 32 - bits);
        self.by(Bin::AShr, x, 32 - bits)
    }

    /// The direction `v` by the octahedron.
    fn fold(&mut self, v: [V; 3], bits: u32) -> [V; 2] {
        let most = self.k(((1 << (bits - 1)) - 1) as f32);
        let (one, minus, zero, least) = (self.k(1.0), self.k(-1.0), self.k(0.0), self.k(LEAST));
        let a = v.map(|x| self.abs(x));
        let sum = self.add(a[0], a[1]);
        let sum = self.add(sum, a[2]);
        let sum = self.max(sum, least);
        let r = self.bin(Bin::SDiv, one, sum);
        let p = [v[0], v[1]].map(|x| self.mul(x, r));
        let down = self.cmp(pred::OLT, v[2], zero);
        [0, 1].map(|i| {
            let other = self.abs(p[1 - i]);
            let other = self.sub(one, other);
            let back = self.neg(other);
            let right = self.cmp(pred::OGE, p[i], zero);
            let turned = self.select(right, other, back);
            let x = self.select(down, turned, p[i]);
            let x = self.max(x, minus);
            let x = self.min(x, one);
            let x = self.mul(x, most);
            self.whole(x, bits)
        })
    }

    /// The direction [`Self::fold`] made `codes` of, and those as signed numbers.
    fn unfold(&mut self, codes: [V; 2], bits: u32) -> ([V; 3], [V; 2]) {
        let part = self.k(1.0 / ((1 << (bits - 1)) - 1) as f32);
        let (one, zero) = (self.k(1.0), self.k(0.0));
        let q = codes.map(|x| self.signed(x, bits));
        let p = q.map(|x| {
            let x = self.cast(Cast::SiToFp, x);
            self.mul(x, part)
        });
        let a = p.map(|x| self.abs(x));
        let z = self.sub(one, a[0]);
        let z = self.sub(z, a[1]);
        let over = self.neg(z);
        let over = self.max(over, zero);
        let under = self.neg(over);
        let [x, y] = p.map(|x| {
            let right = self.cmp(pred::OGE, x, zero);
            let by = self.select(right, under, over);
            self.add(x, by)
        });
        (self.normal([x, y, z]), q)
    }

    /// The direction again with two square to it. Which half of the ball it is in is told by whole numbers: on the
    /// border the last bit of a sum would say, and the two programs might not agree.
    fn frame(&mut self, codes: [V; 2], bits: u32) -> Frame {
        let (n, q) = self.unfold(codes, bits);
        let zero = self.s.m.i32(0);
        let [a, b] = q.map(|x| {
            let back = self.bin(Bin::Sub, zero, x);
            let below = self.cmp(pred::SLT, x, zero);
            self.select(below, back, x)
        });
        let sum = self.bin(Bin::Add, a, b);
        let most = self.s.m.i32((1 << (bits - 1)) - 1);
        let down = self.cmp(pred::SGT, sum, most);
        let (one, minus) = (self.k(1.0), self.k(-1.0));
        let side = self.select(down, minus, one);
        let [x, y, z] = n;
        let c = self.add(side, z);
        let c = self.bin(Bin::SDiv, minus, c);
        let xy = self.mul(x, y);
        let d = self.mul(xy, c);
        let square = self.mul(x, x);
        let square = self.mul(side, square);
        let ux = self.mad(square, c, one);
        let uy = self.mul(side, d);
        let uz = self.mul(side, x);
        let uz = self.neg(uz);
        let square = self.mul(y, y);
        let vy = self.mad(square, c, side);
        let vz = self.neg(y);
        Frame { n, u: [ux, uy, uz], v: [d, vy, vz] }
    }

    /// The angle of `t` round the first of `f`, along a square instead of a circle.
    fn turn(&mut self, t: [V; 3], f: &Frame, bits: u32) -> V {
        let (x, y) = (self.dot(t, f.u), self.dot(t, f.v));
        let (a, b) = (self.abs(x), self.abs(y));
        let (one, three, zero, least) = (self.k(1.0), self.k(3.0), self.k(0.0), self.k(LEAST));
        let sum = self.add(a, b);
        let sum = self.max(sum, least);
        let at = self.bin(Bin::SDiv, y, sum);
        let near = self.add(at, one);
        let far = self.sub(three, at);
        let right = self.cmp(pred::OGE, x, zero);
        let at = self.select(right, near, far);
        let steps = self.k((1u32 << (bits - 2)) as f32);
        let at = self.mul(at, steps);
        self.whole(at, bits)
    }

    fn turned(&mut self, code: V, f: &Frame, bits: u32) -> [V; 3] {
        let (one, two, minus, step) = (self.k(1.0), self.k(2.0), self.k(-1.0), self.k(1.0 / (1u32 << (bits - 2)) as f32));
        let at = self.cast(Cast::UiToFp, code);
        let at = self.mad(at, step, minus);
        let near = self.cmp(pred::OLE, at, one);
        let far = self.sub(two, at);
        let y = self.select(near, at, far);
        let a = self.abs(y);
        let x = self.sub(one, a);
        let back = self.neg(x);
        let x = self.select(near, x, back);
        let v = [0, 1, 2].map(|i| {
            let part = self.mul(y, f.v[i]);
            self.mad(x, f.u[i], part)
        });
        self.normal(v)
    }
}

fn three(v: &[V]) -> [V; 3] {
    [v[0], v[1], v[2]]
}

impl Shader {
    /// The mesh program's side of `plan`, its words in outputs from register `row` on. None, and all is as it was,
    /// where a component is not stored in one place, or not all of them on one condition.
    pub(super) fn store_meant(&mut self, plan: &Plan, row: u32) -> Option<()> {
        let mut parts = Vec::new();
        for item in &plan.items {
            for part in &item.of {
                parts.push(place(&self.outputs, item.kind, part)?);
            }
        }
        let (block, stores) = self.m.stores_together(&parts)?;
        let (outputs, now) = Self::with_words(&self.outputs, row, plan.words, &parts);
        let mesh = self.mesh?;
        let bytes = super::container::mesh_output_bytes(&outputs, &self.prims, mesh.max_vertices, mesh.max_primitives);
        if bytes > super::container::MESH_OUTPUT_LIMIT {
            return None;
        }
        let gone: Vec<u32> = stores.iter().map(Store::taken).collect();
        let numbers = self.m.numbered(true, &now, &gone)?;
        self.m.renumber(&numbers);
        let (values, vertex) = self.m.take_stores(block, &stores);
        let mut left = &values[..];
        let mut words: Vec<Option<V>> = vec![None; plan.words];
        // (Of each item before: what it is of, and of a direction its codes.)
        let mut known: Vec<(Vec<V>, Vec<V>)> = Vec::new();
        let mut frames: HashMap<usize, Frame> = HashMap::new();
        for item in &plan.items {
            let (v, rest) = left.split_at(item.of.len());
            left = rest;
            let mut c = Code { s: self, b: block };
            let codes = match item.kind {
                Kind::Half => {
                    let i32t = c.s.t.i32;
                    v.iter().map(|&x| c.s.op(block, "legacyF32ToF16", Attr::ReadNone, i32t, 130, &[x])).collect()
                }
                Kind::Byte => {
                    let (zero, one, most, half) = (c.k(0.0), c.k(1.0), c.k(255.0), c.k(0.5));
                    let code = |&x: &V| {
                        let x = c.max(x, zero);
                        let x = c.min(x, one);
                        let x = c.mad(x, most, half);
                        c.cast(Cast::FpToUi, x)
                    };
                    v.iter().map(code).collect()
                }
                Kind::From(bits) => {
                    let (one, minus, most) = (c.k(1.0), c.k(-1.0), c.k(((1 << (bits - 1)) - 1) as f32));
                    let code = |&x: &V| {
                        let x = c.max(x, minus);
                        let x = c.min(x, one);
                        let x = c.mul(x, most);
                        c.whole(x, bits)
                    };
                    v.iter().map(code).collect()
                }
                Kind::Sign => {
                    let zero = c.k(0.0);
                    let code = |&x: &V| {
                        let below = c.cmp(pred::OLT, x, zero);
                        c.cast(Cast::ZExt, below)
                    };
                    v.iter().map(code).collect()
                }
                Kind::One => {
                    let one = c.k(1.0);
                    let code = |&x: &V| {
                        let is = c.cmp(pred::OEQ, x, one);
                        c.cast(Cast::ZExt, is)
                    };
                    v.iter().map(code).collect()
                }
                Kind::Unit(bits) => c.fold(three(v), bits).to_vec(),
                Kind::Turn(of, bits) => {
                    let Kind::Unit(unit) = plan.items[of].kind else { return None };
                    let codes = &known[of].1;
                    let f = *frames.entry(of).or_insert_with(|| c.frame([codes[0], codes[1]], unit));
                    vec![c.turn(three(v), &f, bits)]
                }
                Kind::Cross(a, b) | Kind::Across(a, b) => {
                    let across = c.cross(three(&known[a].0), three(&known[b].0));
                    let along = c.dot(across, three(v));
                    let zero = c.k(0.0);
                    let against = c.cmp(pred::OLT, along, zero);
                    vec![c.cast(Cast::ZExt, against)]
                }
                Kind::Top(bits) => {
                    let code = |&x: &V| {
                        let x = c.cast(Cast::Bitcast, x);
                        let x = c.by(Bin::Add, x, 1 << (31 - bits));
                        c.by(Bin::LShr, x, 32 - bits)
                    };
                    v.iter().map(code).collect()
                }
                Kind::Low(bits) => v.iter().map(|&x| c.by(Bin::And, x, (1 << bits) - 1)).collect(),
            };
            for (&code, f) in codes.iter().zip(&item.fields) {
                for p in &f.pieces {
                    let mut part = c.by(Bin::LShr, code, p.from);
                    if p.from + p.bits < f.bits {
                        part = c.by(Bin::And, part, (1 << p.bits) - 1);
                    }
                    let part = c.by(Bin::Shl, part, p.at);
                    words[p.word] = Some(match words[p.word] {
                        Some(word) => c.bin(Bin::Or, word, part),
                        None => part,
                    });
                }
            }
            known.push((v.to_vec(), codes));
        }
        let first = outputs.len() - plan.words.div_ceil(4);
        for (k, word) in words.into_iter().enumerate() {
            let args = [self.m.i32((first + k / 4) as u32), self.m.i32(0), self.m.i8((k % 4) as u8), word?, vertex];
            self.op(block, "storeVertexOutput.i32", Attr::NoUnwind, self.t.void, 171, &args);
        }
        self.outputs = outputs;
        Some(())
    }

    /// The pixel program's side of `plan`. None, and all is as it was, where it reads a component in another way than
    /// interpolated linearly with perspective, or from one vertex.
    pub(super) fn load_meant(&mut self, plan: &Plan, row: u32) -> Option<()> {
        // Each load of a packed component: its block, itself, its item and which of that one's it is.
        let (mut parts, mut loads) = (Vec::new(), Vec::new());
        for (i, item) in plan.items.iter().enumerate() {
            for (k, part) in item.of.iter().enumerate() {
                let (id, col) = place(&self.inputs, item.kind, part)?;
                let flat = match self.inputs[id].interp {
                    1 => true,
                    2 if !matches!(item.kind, Kind::Low(_)) => false,
                    _ => return None,
                };
                parts.push((id, col));
                loads.extend(self.m.loads_of(id, col)?.into_iter().map(|(b, inst)| (b, inst, (i, k), flat)));
            }
        }
        let (mut inputs, now) = Self::with_words(&self.inputs, row, plan.words, &parts);
        let first = inputs.len() - plan.words.div_ceil(4);
        let bary = Self::with_weights(&mut inputs)?;
        let gone: Vec<u32> = loads.iter().map(|l| l.1).collect();
        let numbers = self.m.numbered(false, &now, &gone)?;
        self.m.renumber(&numbers);
        if plan.late {
            let mut places: Vec<(usize, u32)> = loads.iter().map(|l| (l.0, l.1)).collect();
            self.m.put_late(&mut places);
            for (l, place) in loads.iter_mut().zip(places) {
                (l.0, l.1) = place;
            }
        }
        self.m.sort_as_they_stand(&mut loads, |l| (l.0, l.1));
        while let Some(&(b, ..)) = loads.first() {
            let rest = loads.split_off(loads.iter().position(|l| l.0 != b).unwrap_or(loads.len()));
            let here = std::mem::replace(&mut loads, rest);
            // The items it takes to have these.
            let mut wanted: Vec<bool> = (0..plan.items.len()).map(|i| here.iter().any(|l| l.2.0 == i)).collect();
            for i in (0..plan.items.len()).rev().filter(|&i| wanted[i]).collect::<Vec<_>>() {
                let of = match plan.items[i].kind {
                    Kind::Turn(a, _) => vec![a],
                    Kind::Cross(a, b) | Kind::Across(a, b) => vec![a, b],
                    _ => Vec::new(),
                };
                for a in of {
                    wanted[a] = true;
                    if let Kind::Turn(unit, _) = plan.items[a].kind {
                        wanted[unit] = true;
                    }
                }
            }
            let mut made: Option<([V; 2], Vec<Vec<Vec<V>>>)> = None;
            // (Of each cross product worked out for the pixel: its direction and the side.)
            let mut across: HashMap<usize, ([V; 3], V)> = HashMap::new();
            for (_, inst, (i, k), flat) in here {
                let whole = matches!(plan.items[i].kind, Kind::Low(_));
                let after = self.m.cut_before(b, inst);
                if made.is_none() {
                    let (id, zero, none) = (self.m.i32(bary as u32), self.m.i32(0), self.m.undef(self.t.i32));
                    let weights = [1u8, 2].map(|col| {
                        let args = [id, zero, self.m.i8(col), none];
                        self.op(b, "loadInput.f32", Attr::ReadNone, self.t.f32, 4, &args)
                    });
                    let at = |s: &mut Shader, vertex| s.open_meant(plan, &wanted, first, b, vertex);
                    made = Some((weights, vec![at(self, 0), at(self, 1), at(self, 2)]));
                }
                let (weights, of) = made.as_ref()?;
                let at = |i: usize, k: usize| [0, 1, 2].map(|vertex| of[vertex][i][k]);
                let mut c = Code { s: self, b };
                if let Kind::Across(p, q) = plan.items[i].kind {
                    let (n, side) = *across.entry(i).or_insert_with(|| {
                        let [p, q] = [p, q].map(|i| [0, 1, 2].map(|k| c.weighed(*weights, at(i, k))));
                        let n = c.cross(p, q);
                        (c.normal(n), c.weighed(*weights, at(i, 0)))
                    });
                    let x = c.mul(n[k], side);
                    self.m.join_as(b, after, x);
                    continue;
                }
                let [x0, ..] = at(i, k);
                let x = if whole {
                    c.by(Bin::Or, x0, 0)
                } else if flat {
                    let zero = c.k(-0.0);
                    c.add(x0, zero)
                } else {
                    c.weighed(*weights, at(i, k))
                };
                self.m.join_as(b, after, x);
            }
        }
        self.inputs = inputs;
        self.flags |= flags::BARYCENTRICS;
        Some(())
    }

    /// What the `wanted` items of `plan` are of at one vertex of the triangle, by the words from input `first` on.
    fn open_meant(&mut self, plan: &Plan, wanted: &[bool], first: usize, b: usize, vertex: u8) -> Vec<Vec<V>> {
        let mut words: HashMap<usize, V> = HashMap::new();
        let mut frames: HashMap<usize, Frame> = HashMap::new();
        let mut out: Vec<Vec<V>> = Vec::new();
        for (i, item) in plan.items.iter().enumerate() {
            if !wanted[i] {
                out.push(Vec::new());
                continue;
            }
            let codes: Vec<V> = item
                .fields
                .iter()
                .filter_map(|f| {
                    let mut code = None;
                    for p in &f.pieces {
                        let word = *words.entry(p.word).or_insert_with(|| {
                            let id = self.m.i32((first + p.word / 4) as u32);
                            let args = [id, self.m.i32(0), self.m.i8((p.word % 4) as u8), self.m.i8(vertex)];
                            self.op(b, "attributeAtVertex.i32", Attr::ReadNone, self.t.i32, 137, &args)
                        });
                        let mut c = Code { s: self, b };
                        let x = c.by(Bin::LShr, word, p.at);
                        let x = if p.at + p.bits < 32 { c.by(Bin::And, x, (1 << p.bits) - 1) } else { x };
                        let x = c.by(Bin::Shl, x, p.from);
                        code = Some(code.map_or(x, |low| c.bin(Bin::Or, low, x)));
                    }
                    code
                })
                .collect();
            let mut c = Code { s: self, b };
            let v = match item.kind {
                Kind::Half => codes.iter().map(|&x| c.float("legacyF16ToF32", 131, &[x])).collect(),
                Kind::Byte => {
                    let part = c.k(1.0 / 255.0);
                    let value = |&x: &V| {
                        let x = c.cast(Cast::UiToFp, x);
                        c.mul(x, part)
                    };
                    codes.iter().map(value).collect()
                }
                Kind::From(bits) => {
                    let part = c.k(1.0 / ((1 << (bits - 1)) - 1) as f32);
                    let value = |&x: &V| {
                        let x = c.signed(x, bits);
                        let x = c.cast(Cast::SiToFp, x);
                        c.mul(x, part)
                    };
                    codes.iter().map(value).collect()
                }
                // (For a cross product still to be made only the side it is on.)
                Kind::Sign | Kind::Across(..) => {
                    let (zero, one, minus) = (c.s.m.i32(0), c.k(1.0), c.k(-1.0));
                    let value = |&x: &V| {
                        let below = c.cmp(pred::NE, x, zero);
                        c.select(below, minus, one)
                    };
                    codes.iter().map(value).collect()
                }
                Kind::One => codes.iter().map(|&x| c.cast(Cast::UiToFp, x)).collect(),
                Kind::Unit(bits) => {
                    // (With its frame where a tangent is wanted.)
                    let turns = plan.items.iter().zip(wanted).any(|(o, w)| *w && matches!(o.kind, Kind::Turn(of, _) if of == i));
                    if turns {
                        let f = c.frame([codes[0], codes[1]], bits);
                        frames.insert(i, f);
                        f.n.to_vec()
                    } else {
                        c.unfold([codes[0], codes[1]], bits).0.to_vec()
                    }
                }
                Kind::Turn(of, bits) => c.turned(codes[0], &frames[&of], bits).to_vec(),
                Kind::Cross(x, y) => {
                    let across = c.cross(three(&out[x]), three(&out[y]));
                    let across = c.normal(across);
                    let zero = c.s.m.i32(0);
                    let against = c.cmp(pred::NE, codes[0], zero);
                    let value = |x| {
                        let back = c.neg(x);
                        c.select(against, back, x)
                    };
                    across.map(value).to_vec()
                }
                Kind::Top(bits) => {
                    let value = |&x: &V| {
                        let x = c.by(Bin::Shl, x, 32 - bits);
                        let f32t = c.s.t.f32;
                        c.s.m.cast(b, Cast::Bitcast, x, f32t)
                    };
                    codes.iter().map(value).collect()
                }
                Kind::Low(_) => codes,
            };
            out.push(v);
        }
        out
    }
}

/// Where the component `part` is in a signature, as a float or for some kinds as a whole number, if it is stored or
/// read: element and column of it.
fn place(elements: &[super::container::SigElement], kind: Kind, part: &(&'static str, u32, u8)) -> Option<(usize, u8)> {
    let &(name, index, col) = part;
    let comp = if matches!(kind, Kind::Low(_)) { 5 } else { 9 };
    let id = elements.iter().position(|e| {
        e.kind == 0 && e.comp == comp && e.index == index && e.name.eq_ignore_ascii_case(name) && (e.col..e.col + e.cols).contains(&col)
    })?;
    let col = col - elements[id].col;
    (elements[id].usage >> col & 1 != 0).then_some((id, col))
}
