//! Play time, save backups and the mods folder.

use std::{
    cmp::Reverse,
    fs,
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

use anyhow::{Context, Result, bail, ensure};
use serde::{Deserialize, Serialize};

use crate::{
    character, config,
    save_import::{self, TITLE, story_slots},
    settings::atomic_write,
};

pub fn now() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_secs()
}

// --- Sessions -------------------------------------------------------------

#[derive(Clone, Debug, Default, Deserialize, PartialEq, Serialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Session {
    pub started: u64,
    pub seconds: u64,
    pub failed: bool,
    /// The average frame rate in the world, and the one a twentieth of the time was under.
    pub fps: Option<f32>,
    pub low: Option<f32>,
    /// What it was played with; empty is the game's default.
    pub resolution: String,
    pub upscaler: String,
    pub upscaler_mode: String,
    pub ray_tracing: String,
}

#[derive(Debug, Default, Deserialize, Serialize)]
#[serde(default)]
pub struct Sessions {
    /// All sessions ever, also those no longer in `recent`.
    pub count: u64,
    pub seconds: u64,
    pub recent: Vec<Session>,
}

pub fn sessions(base: &Path) -> Sessions {
    fs::read(base.join("sessions.json"))
        .ok()
        .and_then(|bytes| serde_json::from_slice(&bytes).ok())
        .unwrap_or_default()
}

pub fn record(base: &Path, session: Session) -> Result<()> {
    let mut all = sessions(base);
    all.count += 1;
    all.seconds += session.seconds;
    all.recent.insert(0, session);
    all.recent.truncate(60);
    atomic_write(&base.join("sessions.json"), &serde_json::to_vec(&all)?)
}

// --- Save backups ---------------------------------------------------------

#[derive(Debug, Serialize)]
pub struct Backup {
    id: String,
    created: u64,
    slots: usize,
    auto: bool,
    /// Of the newest save in it, when that reads: the mission, and the percent of the story.
    mission: Option<String>,
    story: Option<f64>,
}

#[derive(Debug, Serialize)]
pub struct Saves {
    slots: usize,
    newest: u64,
    backups: Vec<Backup>,
}

const BACKUPS: &str = "tensor-backups";
const KEEP_AUTO: usize = 10;

/// `auto-<unix time>` or `manual-<unix time>`: when, and whether automatic.
fn backup_name(id: &str) -> Option<(u64, bool)> {
    let (kind, created) = id.split_once('-')?;
    if !created.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let created = created.parse().ok()?;
    match kind {
        "auto" => Some((created, true)),
        "manual" => Some((created, false)),
        _ => None,
    }
}

/// The backups there are, newest first: each with its folder.
pub fn backup_dirs(data_dir: &Path) -> Vec<(String, PathBuf)> {
    let mut found: Vec<(String, PathBuf)> = fs::read_dir(data_dir.join(BACKUPS))
        .into_iter()
        .flatten()
        .flatten()
        .map(|entry| (entry.file_name().to_string_lossy().into_owned(), entry.path()))
        .filter(|(id, _)| backup_name(id).is_some())
        .collect();
    found.sort_by_key(|(id, _)| Reverse(backup_name(id)));
    found
}

pub fn saves(data_dir: &Path) -> Saves {
    let (slots, newest) = story_slots(&data_dir.join(TITLE).join("saves"));
    let backups = backup_dirs(data_dir)
        .into_iter()
        .filter_map(|(id, dir)| {
            let (created, auto) = backup_name(&id)?;
            let slots = story_slots(&dir.join(TITLE).join("saves")).0;
            let (mission, story) = character::newest(&dir).unzip();
            Some(Backup { id, created, slots, auto, mission, story })
        })
        .collect();
    Saves { slots, newest, backups }
}

/// Copies the saves. An automatic backup is skipped (`false`) when there is a whole one of the same.
pub fn backup_saves(data_dir: &Path, auto: bool) -> Result<bool> {
    let data_dir = config::data_dir(data_dir)?;
    let before = saves(&data_dir);
    if before.slots == 0 {
        ensure!(auto, "There are no saves to back up yet");
        return Ok(false);
    }
    // Imported saves keep their old times; the folder is as new as the import.
    let placed = fs::metadata(data_dir.join(TITLE).join("saves"))
        .and_then(|m| m.created())
        .ok()
        .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
        .map_or(0, |d| d.as_secs());
    let held = || match character::contents(&data_dir) {
        Some(now) => backup_dirs(&data_dir).iter().any(|(_, dir)| holds(dir, &now)),
        // Saves that do not read are told apart by their times alone.
        None => before.backups.first().is_some_and(|last| last.created >= before.newest.max(placed)),
    };
    if auto && held() {
        return Ok(false);
    }
    let root = data_dir.join(BACKUPS);
    let id = format!("{}-{}", if auto { "auto" } else { "manual" }, now());
    ensure!(!root.join(&id).exists(), "A backup was made just now");
    fs::create_dir_all(&root)?;
    let staging = tempfile::tempdir_in(&root)?;
    let copy = staging.path().join("copy");
    fs::create_dir_all(copy.join(TITLE))?;
    save_import::copy_tree(&data_dir.join(TITLE).join("saves"), &copy.join(TITLE).join("saves"))
        .context("Copying the saves")?;
    fs::rename(copy, root.join(id)).context("Finishing the backup")?;
    // One made by hand leaves the automatic ones alone: it may be made to restore the oldest of them.
    for old in saves(&data_dir).backups.iter().filter(|b| auto && b.auto).skip(KEEP_AUTO) {
        let _ = fs::remove_dir_all(root.join(&old.id));
    }
    Ok(true)
}

fn backup_path(data_dir: &Path, id: &str) -> Result<PathBuf> {
    ensure!(backup_name(id).is_some(), "Unknown backup");
    let path = config::data_dir(data_dir)?.join(BACKUPS).join(id);
    ensure!(path.is_dir(), "This backup no longer exists");
    Ok(path)
}

/// Whether a backup holds these saves, every byte of them.
fn holds(backup: &Path, saves: &character::Contents) -> bool {
    character::contents(backup).as_ref() == Some(saves) && character::whole(backup).is_ok()
}

/// Sees to it that the current saves are among the backups that stay: the automatic ones are cleared
/// away in time, so one of these saves is made one of the others.
fn keep_current(data_dir: &Path, chosen: &Path) -> Result<()> {
    let data_dir = config::data_dir(data_dir)?;
    if let Some(now) = character::contents(&data_dir) {
        // The backup about to be restored holds the same: nothing goes, and it keeps its name.
        if holds(chosen, &now) {
            return Ok(());
        }
        let same: Vec<(String, PathBuf)> =
            backup_dirs(&data_dir).into_iter().filter(|(_, dir)| holds(dir, &now)).collect();
        if same.iter().any(|(id, _)| id.starts_with("manual-")) {
            return Ok(());
        }
        if let Some((id, dir)) = same.first() {
            let kept = dir.with_file_name(id.replacen("auto-", "manual-", 1));
            if !kept.exists() && fs::rename(dir, &kept).is_ok() {
                return Ok(());
            }
        }
    }
    if story_slots(&data_dir.join(TITLE).join("saves")).0 > 0 {
        backup_saves(&data_dir, false)?;
    }
    Ok(())
}

/// Puts a backup in the place of the current saves. These are among the backups then, for good, and
/// beside as `saves-backup-*`, as after an import. Whatever fails, they stay as they are.
pub fn restore_saves(data_dir: &Path, id: &str) -> Result<()> {
    let backup = backup_path(data_dir, id)?;
    character::whole(&backup)?;
    keep_current(data_dir, &backup)?;
    save_import::import_saves(&backup, data_dir).map(drop)
}

pub fn delete_backup(data_dir: &Path, id: &str) -> Result<()> {
    fs::remove_dir_all(backup_path(data_dir, id)?).context("Deleting the backup")
}

// --- Mods -----------------------------------------------------------------

#[derive(Debug, Serialize)]
pub struct Mod {
    name: String,
    size: u64,
    enabled: bool,
}

fn is_mod(path: &Path) -> bool {
    path.extension()
        .is_some_and(|e| e.eq_ignore_ascii_case("dll") || e.eq_ignore_ascii_case("asi"))
}

pub fn mods_dir(root: &Path) -> PathBuf {
    root.join("mods")
}

/// The engine loads what lies in `mods`; switched-off files wait in `mods\.disabled`.
pub fn mods(root: &Path) -> Vec<Mod> {
    let dir = mods_dir(root);
    let mut found = Vec::new();
    for (dir, enabled) in [(dir.clone(), true), (dir.join(".disabled"), false)] {
        for entry in fs::read_dir(dir).into_iter().flatten().flatten() {
            let path = entry.path();
            if is_mod(&path) && path.is_file() {
                found.push(Mod {
                    name: entry.file_name().to_string_lossy().into_owned(),
                    size: entry.metadata().map_or(0, |m| m.len()),
                    enabled,
                });
            }
        }
    }
    found.sort_by_key(|m| m.name.to_ascii_lowercase());
    found
}

pub fn set_mod(root: &Path, name: &str, enabled: bool) -> Result<()> {
    let plain = Path::new(name).file_name().is_some_and(|file| file == name);
    ensure!(plain && is_mod(Path::new(name)), "Unknown mod");
    let dir = mods_dir(root);
    fs::create_dir_all(dir.join(".disabled"))?;
    let (on, off) = (dir.join(name), dir.join(".disabled").join(name));
    let (from, to) = if enabled { (off, on) } else { (on, off) };
    ensure!(!to.exists(), "{name} is already there");
    fs::rename(from, to).with_context(|| format!("Moving {name}"))
}

pub fn add_mods(root: &Path, files: &[PathBuf]) -> Result<()> {
    let dir = mods_dir(root);
    fs::create_dir_all(&dir)?;
    for file in files {
        let name = file.file_name().context("Missing file name")?;
        ensure!(is_mod(file), "Choose .dll or .asi files");
        if dir.join(name).exists() || dir.join(".disabled").join(name).exists() {
            bail!("{} is already installed", name.to_string_lossy());
        }
        fs::copy(file, dir.join(name)).with_context(|| format!("Copying {}", file.display()))?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn totals_outlive_the_recent_list() {
        let temp = tempfile::tempdir().unwrap();
        for started in 0..70 {
            record(temp.path(), Session { started, seconds: 10, ..Session::default() }).unwrap();
        }
        let all = sessions(temp.path());
        assert_eq!((all.count, all.seconds, all.recent.len()), (70, 700, 60));
        assert_eq!(all.recent[0].started, 69);
    }

    #[test]
    fn a_backup_restores_the_saves_it_holds() {
        let temp = tempfile::tempdir().unwrap();
        let data = temp.path().join("data");
        assert!(backup_saves(&data, false).is_err());
        let save = data.join(TITLE).join("saves/0009000000000001/00000000-0000-0000-0000-00007952987a/SARC0001/save");
        fs::create_dir_all(save.parent().unwrap()).unwrap();
        fs::write(&save, "one").unwrap();
        assert!(backup_saves(&data, true).unwrap());
        assert!(!backup_saves(&data, true).unwrap(), "unchanged saves are not copied again");
        fs::write(&save, "two").unwrap();
        let id = saves(&data).backups[0].id.clone();
        restore_saves(&data, &id).unwrap();
        assert_eq!(fs::read_to_string(&save).unwrap(), "one");
        assert!(delete_backup(&data, "../7952987A").is_err());
        delete_backup(&data, &id).unwrap();
        // One is left, of what was there before the restore: not an automatic one, so that it stays.
        let left = saves(&data).backups;
        assert!(left.len() == 1 && !left[0].auto && save.exists());
        let kept = data.join(BACKUPS).join(&left[0].id).join(save.strip_prefix(&data).unwrap());
        assert_eq!(fs::read_to_string(kept).unwrap(), "two");
    }

    #[test]
    fn mods_are_switched_by_moving_them() {
        let temp = tempfile::tempdir().unwrap();
        let file = temp.path().join("Cool.ASI");
        fs::write(&file, "mod").unwrap();
        let root = temp.path().join("engine");
        add_mods(&root, std::slice::from_ref(&file)).unwrap();
        assert!(add_mods(&root, &[file]).is_err());
        set_mod(&root, "Cool.ASI", false).unwrap();
        assert!(!mods(&root)[0].enabled && !root.join("mods/Cool.ASI").exists());
        set_mod(&root, "Cool.ASI", true).unwrap();
        assert!(mods(&root)[0].enabled);
        assert!(set_mod(&root, "../aura.dll", false).is_err());
    }
}
