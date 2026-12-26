//! TENSOR: the keys of an earlier translator, kept by one that makes the same translations.
//!
//! A translation's key begins with what its translator was made of ([`super::build_of`]), so any change of the
//! translator's sources gives all of a player's 18,000 a new key: an hour of the whole processor at the first start of
//! a new version, for bytes that are there already. But a change that reaches only the programs a list names is told
//! by those programs' rules (`larp_shader::emit::rules_for`), and what the others were made with is the same.
//!
//! `kept.txt` says so for one earlier translator, that of 1.8.1 and 1.8.2: what its sources left in the hash, its
//! switches, and the digest of the sources of today (`now`) that were found to make the same translations. While the
//! sources are those, the keys are the earlier ones: whatever that version left on a disk is found, wherever it lies,
//! with nothing to read over, to copy or to ask the player for, and only programs whose rules changed are translated.
//! Any other edit of the sources gives keys of their own again, until `the_kept_keys_name_what_is_made` (the tests
//! below) has compared the translations and written the new `now`.
//!
//! So a change of the translator's code keeps the keys if every program it changes has a rule that says so, with a
//! number of its own in `rules_for`: a second change of the same programs needs a new number.

use blake3::hazmat::{ChainingValue, HasherExt, Mode, left_subtree_len, merge_subtrees_non_root, merge_subtrees_root};
use blake3::{CHUNK_LEN, Hasher};

const TEXT: &str = include_str!("kept.txt");

/// Switches whose whole effect on a translation is among its rules: they are no part of the kept identity, so a run
/// with one set shares every translation it does not change.
const BY_RULES: &[&str] = &["LARP_TIMED"];

/// What an earlier translator's keys begin with, and for which sources they are kept.
#[derive(Debug, Default, PartialEq, Eq)]
struct Kept {
    /// BLAKE3 of the earlier sources, as far as it can be carried on: the subtrees of the whole chunks, the
    /// longest first, and the bytes behind them.
    parts: Vec<ChainingValue>,
    chunks: u64,
    rest: Vec<u8>,
    /// Its switches, in its order.
    switches: Vec<String>,
    /// The digest of the sources that make the same translations.
    now: Option<[u8; 32]>,
}

fn bytes_of(hex: &str) -> Option<Vec<u8>> {
    let digits = hex.as_bytes().chunks(2);
    digits.map(|pair| u8::from_str_radix(std::str::from_utf8(pair).ok().filter(|p| p.len() == 2)?, 16).ok()).collect()
}

impl Kept {
    /// Lines `chunks <n>`, `part <hex>`, `rest <hex>`, `switch <name>`, `now <hex>`; `#` begins a note.
    fn read(text: &str) -> Option<Kept> {
        let mut kept = Kept::default();
        for line in text.lines().filter(|line| !line.is_empty() && !line.starts_with('#')) {
            let (what, value) = line.split_once(' ')?;
            match what {
                "chunks" => kept.chunks = value.parse().ok()?,
                "part" => kept.parts.push(bytes_of(value)?.try_into().ok()?),
                "rest" => kept.rest.extend(bytes_of(value)?),
                "switch" => kept.switches.push(value.to_owned()),
                "now" => kept.now = Some(bytes_of(value)?.try_into().ok()?),
                _ => return None,
            }
        }
        (kept.parts.len() == kept.chunks.count_ones() as usize).then_some(kept)
    }

    /// The hash of the earlier sources with `more` behind them.
    fn hash(&self, more: &[u8]) -> [u8; 32] {
        let tail = [&self.rest[..], more].concat();
        let whole = self.chunks * CHUNK_LEN as u64;
        let len = whole + tail.len() as u64;
        if len <= CHUNK_LEN as u64 {
            return *blake3::hash(&tail).as_bytes();
        }
        let left = left_subtree_len(len);
        *merge_subtrees_root(&self.node(&tail, 0, left), &self.node(&tail, left, len - left), Mode::Hash).as_bytes()
    }

    /// The subtree over `len` bytes from byte `at` on. One over whole chunks of the earlier sources alone is among
    /// [`Kept::parts`]: they are the subtrees any longer input has there.
    fn node(&self, tail: &[u8], at: u64, len: u64) -> ChainingValue {
        let whole = self.chunks * CHUNK_LEN as u64;
        if at + len <= whole {
            let before = (at / CHUNK_LEN as u64).count_ones() as usize;
            return self.parts[before];
        }
        if len <= CHUNK_LEN as u64 {
            let from = (at - whole) as usize;
            return Hasher::new().set_input_offset(at).update(&tail[from..from + len as usize]).finalize_non_root();
        }
        let left = left_subtree_len(len);
        merge_subtrees_non_root(&self.node(tail, at, left), &self.node(tail, at + left, len - left), Mode::Hash)
    }

    /// Whether these keys hold for sources of the digest `now`, in a run with these switches (`set`: is it?). One
    /// the earlier translator did not know has no place in its keys.
    fn holds<'a>(&self, now: &[u8; 32], mut switches: impl Iterator<Item = &'a str>, set: impl Fn(&str) -> bool) -> bool {
        self.now.as_ref() == Some(now) && !switches.any(|name| !self.switches.iter().any(|known| known == name) && set(name))
    }
}

/// The digest of the translator's sources, comments and spaces aside.
pub(super) fn digest<'a>(sources: impl Iterator<Item = &'a str>) -> [u8; 32] {
    let mut hash = Hasher::new();
    for source in sources {
        hash.update(&super::normalized(source));
    }
    *hash.finalize().as_bytes()
}

/// The earlier translator's [`super::build_of`] in this run, if the present `sources` make the same translations.
pub(super) fn build<'a>(sources: impl Iterator<Item = &'a str>) -> Option<[u8; 32]> {
    let kept = Kept::read(TEXT)?;
    let set = |name: &str| std::env::var_os(name).is_some_and(|value| !value.is_empty());
    let switches = larp_shader::SWITCHES.iter().copied();
    kept.holds(&digest(sources), switches, set).then(|| build_with(&kept))
}

fn build_with(kept: &Kept) -> [u8; 32] {
    kept.hash(&super::settings(kept.switches.iter().map(String::as_str), BY_RULES))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::shader_cache::{KEYED, Translate, build_of, encode, postfx_key, present_sources};
    use larp_pipeline::{Cache, CacheKey};
    use larp_shader::emit::{self, HostShader, Strips};
    use std::collections::HashMap;
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};

    /// [`Kept::parts`] and the rest of `bytes`.
    fn kept_of(bytes: &[u8]) -> Kept {
        let chunks = bytes.len() / CHUNK_LEN;
        let (mut parts, mut at) = (Vec::new(), 0);
        for bit in (0..usize::BITS).rev().filter(|bit| chunks >> bit & 1 == 1) {
            let part = &bytes[at..at + (CHUNK_LEN << bit)];
            parts.push(Hasher::new().set_input_offset(at as u64).update(part).finalize_non_root());
            at += part.len();
        }
        Kept { parts, chunks: chunks as u64, rest: bytes[at..].to_vec(), switches: Vec::new(), now: None }
    }

    fn written(kept: &Kept) -> String {
        let hex = |bytes: &[u8]| bytes.iter().map(|b| format!("{b:02x}")).collect::<String>();
        let mut text = format!("chunks {}\n", kept.chunks);
        kept.parts.iter().for_each(|part| text += &format!("part {}\n", hex(part)));
        kept.rest.chunks(48).for_each(|rest| text += &format!("rest {}\n", hex(rest)));
        kept.switches.iter().for_each(|name| text += &format!("switch {name}\n"));
        kept.now.iter().for_each(|now| text += &format!("now {}\n", hex(now)));
        text
    }

    #[test]
    fn a_hash_goes_on_from_what_is_kept_of_it() {
        let bytes: Vec<u8> = (0..40_000u32).map(|n| ((n * n) >> 3) as u8).collect();
        for sources in [0, 1, 1023, 1024, 1025, 2048, 3000, 5 * 1024, 7 * 1024 + 9, 16 * 1024, 21 * 1024 + 1000] {
            let kept = kept_of(&bytes[..sources]);
            assert_eq!(Kept::read(&written(&kept)), Some(kept_of(&bytes[..sources])));
            for more in [1, 24, 1023, 1024, 1500, 4096, 9000] {
                let all = &bytes[..sources + more];
                assert_eq!(kept.hash(&all[sources..]), *blake3::hash(all).as_bytes(), "{sources} and {more} bytes");
            }
        }
        assert_eq!(Kept::read("chunks 3\npart 00\n"), None);
        assert_eq!(Kept::read("nonsense"), None);
    }

    #[test]
    fn a_kept_key_is_the_earlier_translators() {
        let sources = ["fn a() {} // a note", "fn b() {}"];
        let mut kept = kept_of(&sources.map(super::super::normalized).concat());
        kept.switches = ["LARP_X", "LARP_TIMED"].map(str::to_owned).to_vec();
        assert_eq!(build_with(&kept), build_of(sources.into_iter(), ["LARP_X", "LARP_TIMED"].into_iter()));
        // It holds for the sources it was compared with alone, and not where a later switch is set.
        let now = digest(["fn c() {}"].into_iter());
        let holds = |kept: &Kept, names: &[&str], set: bool| kept.holds(&now, names.iter().copied(), |_| set);
        assert!(!holds(&kept, &["LARP_X"], false));
        kept.now = Some(now);
        assert!(holds(&kept, &["LARP_X"], true));
        assert!(holds(&kept, &["LARP_X", "LARP_LATER"], false));
        assert!(!holds(&kept, &["LARP_X", "LARP_LATER"], true));
        assert!(!kept.holds(&digest(["fn d() {}"].into_iter()), ["LARP_X"].into_iter(), |_| false));
    }

    /// The translator was edited since its translations were compared, and a release of it would have every player's
    /// made anew. If the edit changes only programs whose rules say so: `the_kept_keys_name_what_is_made`.
    #[test]
    fn the_present_translator_keeps_the_keys() {
        let kept = Kept::read(TEXT).expect("kept.txt reads");
        assert_eq!(kept.now, Some(digest(present_sources())), "see `the_kept_keys_name_what_is_made`");
    }

    /// Of every program and pixel program's quad mask form in the folder `LARP_KNOWN_PIPELINES`: is what the
    /// translations' folder `LARP_KEPT_STORE` holds under the kept key what this translator makes? If none differs,
    /// `LARP_KEPT_WRITE=<file>` gets the `kept.txt` that names the present sources. `LARP_KEPT_COPY=<folder>` gets a
    /// copy of the entries found; `LARP_KEPT_PART=<k>/<n>` looks at every n-th program alone; `LARP_KEPT_OF=<list>` (a
    /// list as `LARP_TRANSLATIONS_OF` takes) starts from another earlier translator than `kept.txt` does. A program
    /// whose rules changed is looked up as it was ([`emit::as_before`]) and has to be made the same that way.
    #[test]
    #[ignore = "compares a store of translations with the translator (LARP_KNOWN_PIPELINES, LARP_KEPT_STORE)"]
    fn the_kept_keys_name_what_is_made() {
        let folder = |name: &str| std::env::var_os(name).map(PathBuf::from);
        let _ = crate::host::host();
        let mut kept = match folder("LARP_KEPT_OF") {
            None => Kept::read(TEXT).expect("kept.txt reads"),
            Some(list) => {
                let (sources, switches) = super::super::listed_sources(&list).unwrap();
                let kept = Kept {
                    switches: switches.clone(),
                    ..kept_of(&sources.iter().flat_map(|source| super::super::normalized(source)).collect::<Vec<u8>>())
                };
                let whole = build_of(sources.iter().map(String::as_str), switches.iter().map(String::as_str));
                assert_eq!(build_with(&kept), whole, "LARP_TIMED is set, or the hash is not carried on");
                kept
            }
        };
        let build = build_with(&kept);
        let store = Cache::open(folder("LARP_KEPT_STORE").expect("LARP_KEPT_STORE names the translations' folder")).unwrap();
        let copy = folder("LARP_KEPT_COPY").map(|to| Cache::open(to).unwrap());
        let list = std::fs::read(folder("LARP_KNOWN_PIPELINES").expect("the lists' folder").join("created-shaders.bin")).unwrap();
        let programs = part(programs(&list));
        // What came of each: not in the store, the same, another; and programs that do not translate.
        let counts = [const { AtomicUsize::new(0) }; 4];
        let others = std::sync::Mutex::new(HashMap::<String, usize>::new());
        let next = AtomicUsize::new(0);
        let look = |container: &[u8], id: &'static str, translate: fn(&[u8]) -> Result<HostShader, String>| {
            let rules = postfx_key(emit::rules_for(container), Strips::default());
            let marks = [u8::from(emit::host_uses_wave32()), u8::from(emit::differs_by_diagnostics(container))];
            let input = [&build[..], &marks, &rules, container].concat();
            assert_eq!(input.len(), KEYED + container.len());
            let name = Translate { id, translate, ran: AtomicBool::new(false), asked: 0, earlier: None };
            let key = CacheKey::new(&name, &input);
            let made = translate(container);
            let stage = made.as_ref().ok().map(|made| made.stage);
            let came = match (std::fs::read(store.path_for(&key)), made) {
                (_, Err(_)) => 3,
                (Err(_), Ok(_)) => 0,
                (Ok(entry), Ok(made)) => {
                    if let Some(copy) = &copy {
                        let to = copy.path_for(&key);
                        std::fs::create_dir_all(to.parent().unwrap()).unwrap();
                        std::fs::write(to, &entry).unwrap();
                    }
                    1 + usize::from(entry != encode(&made))
                }
            };
            counts[came].fetch_add(1, Ordering::Relaxed);
            if came == 2 {
                others.lock().unwrap().insert(blake3::hash(container).to_hex()[..16].to_owned() + " " + id, container.len());
            }
            stage
        };
        std::thread::scope(|s| {
            for _ in 0..std::thread::available_parallelism().map_or(4, |n| n.get().saturating_sub(2).max(1)) {
                s.spawn(|| emit::as_before(|| {
                    while let Some(container) = programs.get(next.fetch_add(1, Ordering::Relaxed)) {
                        let stage = look(container, "shader.dxil", |c| emit::translate(c).map_err(|e| e.to_string()));
                        if stage == Some(larp_shader::HwStage::Ps) {
                            look(container, "shader-quad-mask.dxil", |c| emit::translate_quad_masked(c).map_err(|e| e.to_string()));
                        }
                    }
                }));
            }
        });
        let [absent, same, other, untranslated] = counts.map(AtomicUsize::into_inner);
        println!("{} programs: {same} in the store and the same, {other} other, {absent} not in it, {untranslated} do not translate", programs.len());
        let others = others.into_inner().unwrap();
        assert!(others.is_empty(), "their rules have to tell these from what they were: {others:?}");
        assert!(same > 0, "no entry of the earlier translator in this store, on this card and with these switches");
        if let Some(file) = folder("LARP_KEPT_WRITE") {
            kept.now = Some(digest(present_sources()));
            let notes: String = TEXT.lines().filter(|line| line.starts_with('#')).map(|line| format!("{line}\n")).collect();
            std::fs::write(&file, notes + &written(&kept)).unwrap();
            println!("written: {}", file.display());
        }
    }

    /// The start of a new version on a store of the earlier one, which `LARP_KEPT_STORE` names (a copy: it is written
    /// to): of the programs of `LARP_KEPT_PART` in `LARP_KNOWN_PIPELINES`, those that have the form they had come from
    /// it, and those formed anew are translated once.
    #[test]
    #[ignore = "translates into a copy of a store of translations (LARP_KNOWN_PIPELINES, LARP_KEPT_STORE)"]
    fn an_earlier_store_serves_a_new_version() {
        let folder = |name: &str| PathBuf::from(std::env::var_os(name).expect(name));
        let _ = crate::host::host();
        super::super::use_shader_cache(folder("LARP_KEPT_STORE"));
        let list = std::fs::read(folder("LARP_KNOWN_PIPELINES").join("created-shaders.bin")).unwrap();
        for turn in ["first start", "second start"] {
            let (mut from_store, mut anew, mut again) = (0, 0, 0);
            for container in part(programs(&list)) {
                let before = super::super::stats().1;
                super::super::host_shader(container).unwrap();
                match (super::super::stats().1 > before, emit::formed_anew(&blake3::hash(container).to_hex()[..16])) {
                    (false, _) => from_store += 1,
                    (true, true) => anew += 1,
                    (true, false) => again += 1,
                }
            }
            println!("{turn}: {from_store} from the store, {anew} of a new form translated, {again} others translated");
            assert_eq!(again, 0);
            assert!(turn == "first start" || anew == 0);
        }
    }

    /// The containers in a list of a run (`created-shaders.bin`).
    fn programs(list: &[u8]) -> Vec<&[u8]> {
        let (mut at, mut programs) = (8, Vec::new());
        while let Some(len) = list.get(at..at + 4).map(|b| u32::from_le_bytes(b.try_into().unwrap()) as usize) {
            let Some(program) = list.get(at + 4..at + 4 + len) else { break };
            programs.push(program);
            at += 4 + len;
        }
        programs
    }

    /// Those of `LARP_KEPT_PART=<k>/<n>`: every n-th from the k-th on; all without it.
    fn part(programs: Vec<&[u8]>) -> Vec<&[u8]> {
        let Ok(part) = std::env::var("LARP_KEPT_PART") else { return programs };
        let (k, n) = part.split_once('/').expect("LARP_KEPT_PART=<k>/<n>");
        programs.into_iter().skip(k.parse().unwrap()).step_by(n.parse().unwrap()).collect()
    }
}
