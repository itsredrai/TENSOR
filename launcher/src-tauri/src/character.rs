//! The character: what a story save openly says of itself, and the figures the TENSOR engine leaves
//! beside the saves as the game writes one (`larp-hle`, `character.rs`). Saves are only read here;
//! the body of one is encrypted and is left alone.

use std::{
    cmp::Reverse,
    collections::BTreeSet,
    fs::{self, File},
    io::Read,
    path::{Path, PathBuf},
};

use anyhow::{Context, Result, ensure};
use serde::Serialize;
use serde_json::Value;

use crate::{
    extras,
    save_import::{self, TITLE},
};

/// The folder of the engine's files: `<time>-<hash>.json` for a save, `now.json` for the game.
const FIGURES: &str = "character";
/// How many of them stay besides those of the saves there are.
const KEEP_FIGURES: usize = 300;

#[derive(Debug, Serialize)]
pub struct Save {
    /// The backup it lies in; `now` is the saves in use.
    id: String,
    slot: String,
    /// The mission, or the slot when the save has no name.
    title: String,
    time: u64,
    hash: String,
    /// Percent.
    story: f64,
    total: f64,
    /// The newest of its tree.
    #[serde(skip)]
    newest: bool,
    /// There is no other in its tree. With others beside it, it is picked in the game's Load menu.
    alone: bool,
    /// Its header is as the game left it, its data as long as that says, and both say the same of it.
    sound: bool,
    /// What the engine read in the game for this very save.
    figures: Option<Value>,
}

impl Save {
    /// What its figures are filed under. A copy keeps both.
    fn key(&self) -> String {
        format!("{}-{}", self.time, self.hash)
    }
}

#[derive(Debug, Serialize)]
pub struct Character {
    /// The saves in use first, then those of the backups; newest first.
    saves: Vec<Save>,
    /// There are saves, and none of them reads.
    unread: bool,
    /// The game as it runs, or as it last ran.
    live: Option<Value>,
}

// --- One save -------------------------------------------------------------

/// The first bytes of a file, at most `most`.
fn start(file: &Path, most: u64) -> Option<Vec<u8>> {
    let mut bytes = Vec::new();
    File::open(file).ok()?.take(most).read_to_end(&mut bytes).ok()?;
    Some(bytes)
}

fn u32_at(bytes: &[u8], at: usize) -> Option<u32> {
    Some(u32::from_le_bytes(*bytes.get(at..)?.first_chunk::<4>()?))
}

fn u64_at(bytes: &[u8], at: usize) -> Option<u64> {
    Some(u64::from_le_bytes(*bytes.get(at..)?.first_chunk::<8>()?))
}

/// A name in UTF-16, without the "(Autosave)" the game writes before that of the mission.
fn mission(name: &[u8]) -> String {
    let units: Vec<u16> =
        name.chunks_exact(2).map(|c| u16::from_le_bytes([c[0], c[1]])).take_while(|&c| c != 0).collect();
    let name = String::from_utf16_lossy(&units);
    let rest = name.strip_prefix('(').and_then(|rest| rest.split_once(')'));
    rest.map_or(name.as_str(), |(_, mission)| mission).trim().to_owned()
}

/// The game's hash: Jenkins' one-at-a-time, over signed bytes.
fn joaat(seed: u32, bytes: &[u8]) -> u32 {
    let mut hash = seed;
    for byte in bytes {
        hash = hash.wrapping_add(*byte as i8 as u32);
        hash = hash.wrapping_add(hash << 10);
        hash ^= hash >> 6;
    }
    hash = hash.wrapping_add(hash << 3);
    hash ^= hash >> 11;
    hash.wrapping_add(hash << 15)
}

/// What the game keeps at 0x0C of a header (title+0x28D1930): the hash of its fields one after
/// another, in this order, each seeded with that of the one before.
fn seal(head: &[u8]) -> u32 {
    [0x10..0x18, 0x24..0x124, 0x18..0x1C, 0x1C..0x20, 0x20..0x24, 0x08..0x0C]
        .into_iter()
        .fold(0, |hash, field| joaat(hash, &head[field]))
}

/// What `Save Game Header` says of a version's `Save Game Data`.
struct Head {
    length: u64,
    hash: u32,
    time: u64,
    /// Among others the story, from bit 18, and the whole game, from bit 25: seven bits each, 127 is 100 %.
    word: u32,
    title: String,
    /// Its own hash is right: the game leaves other saves out of its list (title+0x28D18E0).
    sealed: bool,
    data: PathBuf,
}

impl Head {
    /// `None` for a kind other than the known one: version 6, 0x128 bytes long.
    fn read(version: &Path) -> Option<Self> {
        let bytes = start(&save_import::blob(version, "Save Game Header")?, 0x129)?;
        if bytes.len() != 0x128 || u32_at(&bytes, 0)? != 6 {
            return None;
        }
        Some(Self {
            length: u64::from(u32_at(&bytes, 4)?),
            hash: u32_at(&bytes, 8)?,
            time: u64_at(&bytes, 0x10)?,
            word: u32_at(&bytes, 0x18)?,
            title: mission(&bytes[0x24..0x124]),
            sealed: u32_at(&bytes, 0x0C)? == seal(&bytes),
            data: save_import::blob(version, "Save Game Data")?,
        })
    }
}

/// `None` for a save of another kind, and for a version that went as it was read: the running game
/// replaces them.
fn read(id: &str, slot: String, version: &Path) -> Option<Save> {
    let head = Head::read(version)?;
    let bytes = start(&head.data, 0x170)?;
    if !bytes.starts_with(b"ASAV") || u32_at(&bytes, 4)? != 2 || u32_at(&bytes, 8)? != 1 {
        return None;
    }
    // Only one percent is there in full: the story's or, once that is done, the whole game's.
    let exact = f64::from(f32::from_bits(u32_at(&bytes, 0x158)?));
    if !exact.is_finite() {
        return None;
    }
    let bits = |from: u32| (head.word >> from) & 0x7F;
    let (story, total) =
        if bits(18) == 0x7F { (100.0, exact) } else { (exact, f64::from(bits(25)) / 1.27) };
    Some(Save {
        id: id.to_owned(),
        time: head.time,
        hash: format!("{:08x}", head.hash),
        story: story.clamp(0.0, 100.0),
        total: total.clamp(0.0, 100.0),
        newest: false,
        alone: false,
        sound: head.sealed
            && fs::metadata(&head.data).is_ok_and(|data| data.len() == head.length)
            && u32_at(&bytes, 0x154) == Some(head.word)
            && u64_at(&bytes, 0x20) == Some(head.time),
        figures: None,
        title: if head.title.is_empty() { slot.clone() } else { head.title },
        slot,
    })
}

// --- Trees of saves -------------------------------------------------------

/// The saves of a data folder or of a backup.
fn saves_dir(root: &Path) -> PathBuf {
    root.join(TITLE).join("saves")
}

fn tree(id: &str, root: &Path) -> Vec<Save> {
    let mut found: Vec<Save> = save_import::story_versions(&saves_dir(root))
        .into_iter()
        .filter_map(|(slot, version)| read(id, slot, &version?))
        .collect();
    found.sort_by_key(|save| Reverse(save.time));
    let alone = found.len() == 1;
    for (place, save) in found.iter_mut().enumerate() {
        save.newest = place == 0;
        save.alone = alone;
    }
    found
}

/// Every save once: as it is in use rather than in a backup, and there from one where nothing newer
/// lies beside it. Only a damaged one gives way to a whole copy.
fn saves(data_dir: &Path) -> Vec<Save> {
    let mut found = tree("now", data_dir);
    let mut copies: Vec<Save> =
        extras::backup_dirs(data_dir).iter().flat_map(|(id, dir)| tree(id, dir)).collect();
    copies.sort_by_key(|save| (Reverse(save.time), !save.sound, !save.newest));
    for save in copies {
        let same = |other: &Save| {
            other.slot == save.slot && other.key() == save.key() && (other.sound || !save.sound)
        };
        if !found.iter().any(same) {
            found.push(save);
        }
    }
    found
}

/// The slots of a tree with the keys of their saves.
pub type Contents = BTreeSet<(String, String)>;

/// To tell whether another tree holds the same. `None` when a slot does not read or shows damage;
/// that past the header shows only in [`whole`].
pub fn contents(root: &Path) -> Option<Contents> {
    let dir = saves_dir(root);
    let slots = save_import::story_versions(&dir);
    if slots.len() != save_import::story_slots(&dir).0 {
        return None;
    }
    slots
        .into_iter()
        .map(|(slot, version)| {
            let save = read("", slot, &version?).filter(|save| save.sound)?;
            Some((save.slot.clone(), save.key()))
        })
        .collect()
}

/// The mission and the story of the newest save of a tree.
pub fn newest(root: &Path) -> Option<(String, f64)> {
    tree("", root).into_iter().next().map(|save| (save.title, save.story))
}

/// Refuses a tree without a save, with one the game would leave out of its list, and with one whose
/// data is not what its header was written for. Slots of the old layout have nothing to compare with.
pub fn whole(root: &Path) -> Result<()> {
    let dir = saves_dir(root);
    let mut good = save_import::story_slots(&dir).0 > 0;
    for (_, version) in save_import::story_versions(&dir) {
        let Some(head) = version.and_then(|version| Head::read(&version)) else {
            good = false;
            break;
        };
        let bytes = fs::read(&head.data).with_context(|| format!("Reading {}", head.data.display()))?;
        good &= head.sealed && bytes.len() as u64 == head.length && joaat(0, &bytes) == head.hash;
    }
    ensure!(good, "A save in this backup is damaged or of another version of the game. Nothing was changed.");
    Ok(())
}

// --- The engine's figures -------------------------------------------------

/// A file of the engine's. One that does not read or is of another version is as good as none.
fn figures(data_dir: &Path, name: &str) -> Option<Value> {
    let file = data_dir.join(TITLE).join(FIGURES).join(format!("{name}.json"));
    let value: Value = serde_json::from_slice(&start(&file, 1 << 16)?).ok()?;
    (value["version"] == 1).then_some(value)
}

/// Makes no folders: there may be no data folder yet.
pub fn character(data_dir: &Path) -> Character {
    let mut saves = saves(data_dir);
    for save in &mut saves {
        save.figures = figures(data_dir, &save.key());
    }
    let any = |root: &Path| save_import::story_slots(&saves_dir(root)).0 > 0;
    let unread = saves.is_empty()
        && (any(data_dir) || extras::backup_dirs(data_dir).iter().any(|(_, dir)| any(dir)));
    Character { saves, unread, live: figures(data_dir, "now") }
}

/// The time in the name of a save's figures, `<time>-<hash>.json`; none for any other file.
fn noted(name: &str) -> Option<u64> {
    let (time, hash) = name.strip_suffix(".json")?.split_once('-')?;
    let hashed = hash.len() == 8 && hash.bytes().all(|c| c.is_ascii_hexdigit());
    time.parse().ok().filter(|_| hashed)
}

/// Saves came from beside `from/character`: copies the figures there to those of the title's folder
/// `to` that has none of the same name. The saves are as good without, so what fails is left out.
pub fn bring(from: &Path, to: &Path) {
    let folder = to.join(FIGURES);
    for entry in fs::read_dir(from.join(FIGURES)).into_iter().flatten().flatten() {
        let name = entry.file_name();
        let theirs = name.to_str().and_then(noted).is_some()
            && entry.metadata().is_ok_and(|file| file.is_file() && file.len() < 1 << 16);
        let file = folder.join(name);
        if theirs && !file.exists() && fs::create_dir_all(&folder).is_ok() {
            let _ = fs::copy(entry.path(), file);
        }
    }
}

/// After a game: deletes the figures of saves long gone. Those of a save in use or in a backup stay,
/// and the newest besides; files not named after a save are not looked at.
pub fn tidy(data_dir: &Path) -> Result<()> {
    let used: BTreeSet<String> = saves(data_dir).iter().map(Save::key).collect();
    let mut rest: Vec<(u64, PathBuf)> = fs::read_dir(data_dir.join(TITLE).join(FIGURES))
        .into_iter()
        .flatten()
        .flatten()
        .filter_map(|entry| {
            let name = entry.file_name();
            let name = name.to_str()?;
            let time = noted(name)?;
            (!used.contains(name.strip_suffix(".json")?)).then(|| (time, entry.path()))
        })
        .collect();
    rest.sort_by_key(|(time, _)| Reverse(*time));
    for (_, file) in rest.iter().skip(KEEP_FIGURES) {
        fs::remove_file(file).with_context(|| format!("Deleting {}", file.display()))?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// What the engine writes, as agreed with it.
    const SAVED: &str = r#"{"version":1,"build":"b99f876b74d4a77f","taken":1797935617,"from":"save","save":{"slot":"SARC0015","time":1797935616,"hash":"0a1c0f3e"},"hero":"jason","story":10.89,"total":7.35,"relationship":41,"jason":{"muscle":13,"cardio":20,"focus":8,"weight":50,"health":1,"stamina":1,"melee":0,"special":0,"workouts":4,"played":13619691},"lucia":{"muscle":9,"cardio":17,"focus":11,"weight":50,"health":1,"stamina":2,"melee":0,"special":0,"workouts":2,"played":116787},"money":{"cash":12345,"all":12345},"progress":{"challenges":3,"collected":0,"animals":20,"vehicles":15,"weapons":6},"counters":{"arrests":1,"kills":57,"topSpeed":61.25,"played":13736478}}"#;
    const NOW: &str = r#"{"version":1,"build":"b99f876b74d4a77f","taken":1797935700,"from":"now","save":null,"hero":"lucia","story":10.89,"total":7.35,"relationship":null,"jason":{"muscle":13,"cardio":20,"focus":8,"weight":50,"health":1,"stamina":1,"melee":0,"special":0,"workouts":4,"played":13619691},"lucia":{"muscle":9,"cardio":17,"focus":11,"weight":50,"health":1,"stamina":2,"melee":0,"special":0,"workouts":null,"played":116787},"money":{"cash":800,"all":null},"progress":{"challenges":3,"collected":0,"animals":20,"vehicles":15,"weapons":6},"counters":{"arrests":1,"kills":57,"topSpeed":null,"played":13736478}}"#;

    /// Where the engine keeps the saves in a data folder.
    const PLACE: &str = "7952987A/saves/0009000000000001/00000000-0000-0000-0000-00007952987a";

    const DAMAGED: &str = "A save in this backup is damaged or of another version of the game. Nothing was changed.";

    fn set(bytes: &mut [u8], at: usize, value: &[u8]) {
        bytes[at..at + value.len()].copy_from_slice(value);
    }

    fn sign(head: &mut [u8]) {
        let hash = seal(head).to_le_bytes();
        set(head, 0x0C, &hash);
    }

    /// Changes a file of a save. A header is signed again, as if the game had written it like that.
    fn edit(file: &Path, at: usize, value: &[u8]) {
        let mut bytes = fs::read(file).unwrap();
        set(&mut bytes, at, value);
        if bytes.len() == 0x128 {
            sign(&mut bytes);
        }
        fs::write(file, bytes).unwrap();
    }

    /// A version of a slot as the game and the engine write it: 10.89 % of the story, 9 / 1.27 % in all.
    fn put(root: &Path, slot: &str, number: u32, name: &str, time: u64) -> PathBuf {
        let version = root.join(PLACE).join(format!("{slot}~0")).join(format!("v{number}"));
        let name: Vec<u8> = name.encode_utf16().flat_map(u16::to_le_bytes).collect();
        let word = ((9_u32 << 25) | (14 << 18)).to_le_bytes();
        let mut data = vec![0xE7_u8; 0x800];
        data[..0x170].fill(0);
        set(&mut data, 0, b"ASAV");
        set(&mut data, 4, &2_u32.to_le_bytes());
        set(&mut data, 8, &1_u32.to_le_bytes());
        set(&mut data, 0x20, &time.to_le_bytes());
        set(&mut data, 0x28, &name);
        set(&mut data, 0x154, &word);
        set(&mut data, 0x158, &10.89_f32.to_le_bytes());
        let mut head = vec![0_u8; 0x128];
        set(&mut head, 0, &6_u32.to_le_bytes());
        set(&mut head, 4, &(data.len() as u32).to_le_bytes());
        set(&mut head, 8, &joaat(0, &data).to_le_bytes());
        set(&mut head, 0x10, &time.to_le_bytes());
        set(&mut head, 0x18, &word);
        set(&mut head, 0x24, &name);
        sign(&mut head);
        let mut manifest = Vec::new();
        for text in [slot, slot, "Save Game Data", "Save Game Header"] {
            manifest.extend_from_slice(&(text.len() as u32).to_le_bytes());
            manifest.extend_from_slice(text.as_bytes());
        }
        fs::create_dir_all(&version).unwrap();
        fs::write(version.join("0"), data).unwrap();
        fs::write(version.join("1"), head).unwrap();
        fs::write(version.join("manifest"), manifest).unwrap();
        version
    }

    /// Every file under a folder with its bytes, to see that nothing changed.
    fn files(dir: &Path) -> Vec<(PathBuf, Vec<u8>)> {
        let mut found = Vec::new();
        let mut pending = vec![dir.to_owned()];
        while let Some(dir) = pending.pop() {
            for entry in fs::read_dir(dir).unwrap() {
                let path = entry.unwrap().path();
                if path.is_dir() {
                    pending.push(path);
                } else {
                    let bytes = fs::read(&path).unwrap();
                    found.push((path, bytes));
                }
            }
        }
        found.sort();
        found
    }

    /// The names of the backups, newest first.
    fn backups(data: &Path) -> Vec<String> {
        extras::backup_dirs(data).into_iter().map(|(id, _)| id).collect()
    }

    #[test]
    fn data_is_hashed_as_the_game_does() {
        assert_eq!(joaat(0, b"muscle"), 0xBA36_579A);
        assert_eq!(joaat(0, b"story000"), 0x5B5E_EFFE);
        // Bytes from 0x80 up count as negative.
        assert_eq!(joaat(0, &[0x81, 0xFF]), 0x1D54_72B1);
        // By the function that gives nine headers of the game's own what they hold.
        let head: Vec<u8> = (0..0x128).map(|at| (at * 37 + 11) as u8).collect();
        assert_eq!(seal(&head), 0x598C_BE75);
    }

    #[test]
    fn each_save_is_listed_once_with_the_figures_of_its_key() {
        let temp = tempfile::tempdir().unwrap();
        let data = temp.path().join("data");
        let none = character(&data);
        assert!(none.saves.is_empty() && !none.unread && !data.exists());

        // In use: an old version, the current one and one that was never finished; another slot.
        put(&data, "SARC0015", 1, "(Автосохранение) Крупный улов", 100);
        let hash = 0x0A1C_0F3E_u32.to_le_bytes();
        edit(&put(&data, "SARC0015", 2, "(Автосохранение) Фэншуй", 1_797_935_616).join("1"), 8, &hash);
        fs::remove_file(put(&data, "SARC0015", 3, "torn", 1_797_935_617).join("1")).unwrap();
        put(&data, "SARC0003", 1, "", 300);
        // Another user's saves beside them are not the game's.
        let other = temp.path().join("other");
        put(&other, "SARC0009", 1, "not read", 1_797_935_618);
        fs::create_dir_all(data.join("7952987A/saves/other")).unwrap();
        fs::rename(other.join(PLACE), data.join("7952987A/saves/other/title")).unwrap();
        // The same save in two backups: alone in the older one, in the other beside a newer save.
        let backups = data.join("tensor-backups");
        put(&backups.join("auto-10"), "SARC0003", 1, "Пролог", 200);
        put(&backups.join("auto-20"), "SARC0003", 1, "Пролог", 200);
        put(&backups.join("auto-20"), "SARC0015", 1, "Ненужное внимание", 250);
        let copy = put(&backups.join("manual-30"), "SARC0015", 7, "(Автосохранение) Фэншуй", 1_797_935_616);
        edit(&copy.join("1"), 8, &hash);

        let figures = data.join(TITLE).join(FIGURES);
        fs::create_dir_all(&figures).unwrap();
        fs::write(figures.join("1797935616-0a1c0f3e.json"), SAVED).unwrap();
        fs::write(figures.join("now.json"), NOW).unwrap();
        let seen = character(&data);
        let listed: Vec<_> =
            seen.saves.iter().map(|s| (s.id.as_str(), s.slot.as_str(), s.title.as_str(), s.time, s.alone)).collect();
        assert_eq!(
            listed,
            [
                ("now", "SARC0015", "Фэншуй", 1_797_935_616, false),
                ("now", "SARC0003", "SARC0003", 300, false),
                ("auto-20", "SARC0015", "Ненужное внимание", 250, false),
                ("auto-10", "SARC0003", "Пролог", 200, true),
            ]
        );
        assert!(seen.saves.iter().all(|save| save.sound) && !seen.unread);
        assert_eq!((seen.saves[0].story, seen.saves[0].hash.as_str()), (f64::from(10.89_f32), "0a1c0f3e"));
        assert!((seen.saves[0].total - 7.09).abs() < 0.01);
        assert_eq!(seen.saves[0].figures.as_ref().unwrap()["jason"]["muscle"], 13);
        assert!(seen.saves[1..].iter().all(|save| save.figures.is_none()));
        assert_eq!(seen.live.unwrap()["hero"], "lucia");

        // Another version of the format, and a file that was cut short.
        fs::write(figures.join("now.json"), NOW.replace(r#""version":1"#, r#""version":2"#)).unwrap();
        fs::write(figures.join("1797935616-0a1c0f3e.json"), &SAVED[..400]).unwrap();
        // The save in use is cut short too: its whole copy is then offered beside it.
        let current = data.join(PLACE).join("SARC0015~0/v2/0");
        fs::write(&current, &fs::read(&current).unwrap()[..0x400]).unwrap();
        let seen = character(&data);
        assert!(seen.live.is_none() && seen.saves[0].figures.is_none());
        let first: Vec<_> = seen.saves[..3].iter().map(|s| (s.id.as_str(), s.time, s.sound)).collect();
        assert_eq!(first, [("now", 1_797_935_616, false), ("now", 300, true), ("manual-30", 1_797_935_616, true)]);
    }

    #[test]
    fn only_saves_of_the_known_kind_are_read() {
        let temp = tempfile::tempdir().unwrap();
        let version = put(temp.path(), "SARC0015", 1, "(Автосохранение) Финал", 5);
        let (data, head) = (version.join("0"), version.join("1"));
        // The story is done: the percent there in full is then the whole game's.
        let word = ((80_u32 << 25) | (127 << 18)).to_le_bytes();
        edit(&head, 0x18, &word);
        edit(&data, 0x154, &word);
        edit(&data, 0x158, &62.5_f32.to_le_bytes());
        let seen = character(temp.path());
        assert_eq!((seen.saves[0].story, seen.saves[0].total, seen.saves[0].sound), (100.0, 62.5, true));

        for (file, at, value) in [(&head, 0, 7_u32), (&data, 4, 3), (&data, 0, 0), (&data, 0x158, f32::NAN.to_bits())] {
            let before = fs::read(file).unwrap();
            edit(file, at, &value.to_le_bytes());
            let seen = character(temp.path());
            assert!(seen.saves.is_empty() && seen.unread, "{at:#x} of {}", file.display());
            assert_eq!(contents(temp.path()), None);
            fs::write(file, before).unwrap();
        }
        assert_eq!(character(temp.path()).saves.len(), 1);
    }

    #[test]
    fn a_damaged_backup_is_refused_and_nothing_changes() {
        let temp = tempfile::tempdir().unwrap();
        let data = temp.path();
        put(data, "SARC0015", 2, "Фэншуй", 200);
        let backup = data.join("tensor-backups/auto-1");
        put(&backup, "SARC0015", 1, "Пролог", 100);
        // Not the newest of the backup, and any file of it.
        let older = put(&backup, "SARC0003", 1, "Пролог", 50);
        let refused = |name: &str, damage: fn(&mut Vec<u8>)| {
            let file = older.join(name);
            let good = fs::read(&file).unwrap();
            let mut bad = good.clone();
            damage(&mut bad);
            fs::write(&file, bad).unwrap();
            let before = files(data);
            let error = extras::restore_saves(data, "auto-1").unwrap_err();
            assert_eq!(error.to_string(), DAMAGED, "{name}");
            assert_eq!(files(data), before);
            fs::write(file, good).unwrap();
        };
        refused("0", |save| save[0x500] ^= 1);
        refused("0", |save| save.truncate(0x600));
        // Nothing of it left, so that it does not count as a story save any more.
        refused("0", Vec::clear);
        refused("1", |head| head[0x30] ^= 1);
        refused("1", |head| head.truncate(0x100));
        refused("manifest", |names| names.truncate(9));
        refused("manifest", |names| names[4] ^= 1);
        let lone = put(&data.join("tensor-backups/auto-2"), "SARC0015", 1, "Пролог", 100);
        fs::write(lone.join("0"), b"").unwrap();
        assert_eq!(extras::restore_saves(data, "auto-2").unwrap_err().to_string(), DAMAGED);
        extras::restore_saves(data, "auto-1").unwrap();
        assert_eq!(character(data).saves[0].title, "Пролог");
    }

    /// What shows of damage without the whole of a save: a changed header, data cut short.
    #[test]
    fn a_save_is_sound_as_far_as_its_header_tells() {
        let temp = tempfile::tempdir().unwrap();
        let version = put(temp.path(), "SARC0015", 1, "Фэншуй", 5);
        let sound = || character(temp.path()).saves[0].sound;
        assert!(sound() && contents(temp.path()).is_some());
        let mut head = fs::read(version.join("1")).unwrap();
        head[0x30] ^= 1;
        fs::write(version.join("1"), head).unwrap();
        assert!(!sound() && contents(temp.path()).is_none());
        edit(&version.join("1"), 0x30, &[0]);
        assert!(sound());
        let data = fs::read(version.join("0")).unwrap();
        fs::write(version.join("0"), &data[..0x600]).unwrap();
        assert!(!sound() && contents(temp.path()).is_none());
    }

    #[test]
    fn a_restore_keeps_what_was_there_for_good() {
        let temp = tempfile::tempdir().unwrap();
        let data = temp.path();
        let dir = data.join("tensor-backups");
        put(data, "SARC0015", 40, "Фэншуй", 4000);
        for n in 1..=11 {
            put(&dir.join(format!("auto-{n}")), "SARC0015", n, "Пролог", u64::from(n) * 100);
        }
        let (before, chosen) = (contents(data), contents(&dir.join("auto-1")));
        extras::restore_saves(data, "auto-1").unwrap();
        assert!(before.is_some() && chosen.is_some() && contents(data) == chosen);
        // One more, and none is gone: the oldest was the one that was wanted.
        let there = extras::backup_dirs(data);
        assert_eq!((there.len(), there[11].0.as_str()), (12, "auto-1"));
        assert!(there[0].0.starts_with("manual-") && contents(&there[0].1) == before);
        let listed = serde_json::to_value(extras::saves(data)).unwrap();
        assert_eq!(listed["backups"][0]["mission"], "Фэншуй");
        assert_eq!(listed["backups"][11]["mission"], "Пролог");
        assert_eq!(listed["backups"][11]["story"], f64::from(10.89_f32));

        // The restored save lies in a backup already, old as it is: the next start makes no second one.
        assert!(!extras::backup_saves(data, true).unwrap());
        // Later ones clear the old automatic ones away, and never what was there before the restore.
        put(data, "SARC0015", 2, "Крупный улов", 150);
        assert!(extras::backup_saves(data, true).unwrap());
        let left = backups(data);
        assert_eq!(left.iter().filter(|id| id.starts_with("auto-")).count(), 10);
        assert!(!left.contains(&"auto-1".to_owned()) && left.contains(&there[0].0));
    }

    /// An automatic backup of the saves in use becomes one that stays, if it is whole.
    #[test]
    fn a_restore_needs_no_second_backup_of_what_was_there() {
        let temp = tempfile::tempdir().unwrap();
        let data = temp.path();
        let dir = data.join("tensor-backups");
        put(data, "SARC0015", 40, "Фэншуй", 4000);
        put(&dir.join("auto-7"), "SARC0015", 40, "Фэншуй", 4000);
        put(&dir.join("auto-3"), "SARC0015", 3, "Пролог", 300);
        extras::restore_saves(data, "auto-3").unwrap();
        assert_eq!(backups(data), ["manual-7", "auto-3"]);
        // There and back: each is kept once.
        extras::restore_saves(data, "manual-7").unwrap();
        assert_eq!(backups(data), ["manual-7", "manual-3"]);
        extras::restore_saves(data, "manual-3").unwrap();
        assert_eq!(backups(data), ["manual-7", "manual-3"]);
        // The very saves in use put back: the backup stays under its name.
        put(&dir.join("auto-9"), "SARC0015", 3, "Пролог", 300);
        fs::remove_dir_all(dir.join("manual-3")).unwrap();
        extras::restore_saves(data, "auto-9").unwrap();
        assert_eq!(backups(data), ["auto-9", "manual-7"]);

        // Damaged past its header it is no backup of them, neither here nor before a start.
        edit(&dir.join("auto-9").join(PLACE).join("SARC0015~0/v3/0"), 0x500, &[0]);
        assert_eq!(contents(&dir.join("auto-9")), contents(data));
        extras::restore_saves(data, "manual-7").unwrap();
        let left = backups(data);
        assert_eq!(left[1..], ["auto-9", "manual-7"]);
        assert!(left[0].starts_with("manual-") && whole(&dir.join(&left[0])).is_ok());
        fs::remove_dir_all(dir.join(&left[0])).unwrap();
        extras::restore_saves(data, "auto-9").unwrap_err();
        fs::remove_dir_all(data.join(PLACE)).unwrap();
        put(data, "SARC0015", 3, "Пролог", 300);
        assert!(extras::backup_saves(data, true).unwrap());
    }

    /// The saves in use cannot be copied: nothing is put in their place.
    #[cfg(windows)]
    #[test]
    fn a_failed_backup_stops_the_restore() {
        use std::os::windows::fs::OpenOptionsExt;

        let temp = tempfile::tempdir().unwrap();
        let data = temp.path();
        let held = put(data, "SARC0015", 2, "Фэншуй", 200).join("0");
        put(&data.join("tensor-backups/auto-1"), "SARC0015", 1, "Пролог", 100);
        let before = files(data);
        let lock = fs::OpenOptions::new().read(true).share_mode(0).open(held).unwrap();
        let error = extras::restore_saves(data, "auto-1").unwrap_err();
        assert_eq!(error.to_string(), "Copying the saves");
        drop(lock);
        assert_eq!(files(data), before);
    }

    #[test]
    fn tidying_keeps_the_figures_of_saves_and_the_newest_besides() {
        let temp = tempfile::tempdir().unwrap();
        let data = temp.path();
        put(data, "SARC0015", 1, "Фэншуй", 5);
        put(&data.join("tensor-backups/manual-1"), "SARC0015", 1, "Пролог", 4);
        tidy(data).unwrap();
        let dir = data.join(TITLE).join(FIGURES);
        fs::create_dir_all(&dir).unwrap();
        let mut kept: Vec<String> = saves(data).iter().map(|save| format!("{}.json", save.key())).collect();
        assert_eq!(kept.len(), 2);
        kept.extend(["now.json", "probe.txt", "notes.json"].map(String::from));
        kept.extend((1010..1310).map(|time| format!("{time}-0000000a.json")));
        let gone = (1000..1010).map(|time| format!("{time}-0000000a.json"));
        for name in kept.iter().cloned().chain(gone) {
            fs::write(dir.join(name), SAVED).unwrap();
        }
        tidy(data).unwrap();
        let mut left: Vec<String> =
            fs::read_dir(&dir).unwrap().map(|entry| entry.unwrap().file_name().into_string().unwrap()).collect();
        left.sort();
        kept.sort();
        assert_eq!(left, kept);
    }
}
