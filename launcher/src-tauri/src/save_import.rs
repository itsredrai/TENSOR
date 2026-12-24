//! Import a whole save tree on the destination volume. Only the final two
//! renames touch active saves. A failed second rename rolls the first one back.

use std::{
    fs, io,
    path::{Path, PathBuf},
    time::SystemTime,
};

use anyhow::{Context, Result, bail, ensure};

pub(crate) const TITLE: &str = "7952987A";

/// Where the engine looks: its only user, and the title's service configuration. Saves in any
/// other pair of folders are not read.
const PROFILE: &str = "0009000000000001";
const SERVICE: &str = "00000000-0000-0000-0000-00007952987a";

/// A symlink or a junction. Files of OneDrive are reparse points too, but plain ones to read.
fn linked(metadata: &fs::Metadata) -> bool {
    metadata.file_type().is_symlink()
}

fn plain_dir(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok_and(|m| m.is_dir() && !linked(&m))
}

fn data_file(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok_and(|m| m.is_file() && !linked(&m) && m.len() > 0)
}

// Discovery is best effort. Import separately requires every entry to copy.
fn entries(dir: &Path) -> impl Iterator<Item = fs::DirEntry> {
    fs::read_dir(dir).into_iter().flatten().flatten()
}

/// Recognize the legacy blobs and committed version layout in xgamesave.
/// This checks for story data, not the contents of any individual save.
fn has_story_data(slot: &fs::DirEntry) -> bool {
    let name = slot.file_name();
    let name = name.to_string_lossy();
    if !name.starts_with("SARC") || name.contains('.') || !plain_dir(&slot.path()) {
        return false;
    }
    entries(&slot.path()).any(|entry| {
        let file = entry.file_name();
        let file = file.to_string_lossy();
        if !name.contains('~') {
            return !file.contains('.') && data_file(&entry.path());
        }
        file.strip_prefix('v').is_some_and(|n| {
            !n.starts_with('0') && n.bytes().all(|c| c.is_ascii_digit()) && n.parse::<u64>().is_ok()
        }) && plain_dir(&entry.path())
            && data_file(&entry.path().join("manifest"))
            && data_file(&entry.path().join("0"))
    })
}

/// When a slot was last written. Files keep their time when copied or unpacked, folders do not.
fn slot_time(slot: &Path) -> u64 {
    let files = |dir: &Path| entries(dir).filter(|e| data_file(&e.path())).collect::<Vec<_>>();
    let mut all = files(slot);
    for version in entries(slot).filter(|e| plain_dir(&e.path())) {
        all.extend(files(&version.path()));
    }
    all.iter()
        .filter_map(|e| e.metadata().ok()?.modified().ok()?.duration_since(SystemTime::UNIX_EPOCH).ok())
        .map(|d| d.as_secs())
        .max()
        .unwrap_or(0)
}

/// The folders that hold story slots directly: `saves` itself when it is a loose copy of one,
/// or those one or two levels below. With the slots in each and the newest one's time.
fn title_folders(saves: &Path) -> Vec<(PathBuf, usize, u64)> {
    let mut found = Vec::new();
    let mut level = vec![saves.to_owned()];
    for _ in 0..3 {
        let mut next = Vec::new();
        for dir in level.into_iter().filter(|dir| plain_dir(dir)) {
            let times: Vec<u64> = entries(&dir).filter(has_story_data).map(|slot| slot_time(&slot.path())).collect();
            if let Some(newest) = times.iter().max() {
                found.push((dir, times.len(), *newest));
            } else {
                next.extend(entries(&dir).map(|e| e.path()));
            }
        }
        level = next;
    }
    found
}

pub(crate) fn story_slots(saves: &Path) -> (usize, u64) {
    title_folders(saves).iter().fold((0, 0), |(slots, newest), (_, more, time)| (slots + more, newest.max(*time)))
}

/// TENSOR: the strings of a version's manifest, each after its length: the slot's own name, the one
/// it shows, and those of the blobs, which lie there as the files of their numbers. `None` when it
/// does not read or a blob is missing: the engine passes over such a version.
fn manifest(version: &Path) -> Option<Vec<String>> {
    let bytes = fs::read(version.join("manifest")).ok()?;
    let mut rest = bytes.as_slice();
    let mut names = Vec::new();
    while !rest.is_empty() {
        let (length, tail) = rest.split_first_chunk::<4>()?;
        let (name, tail) = tail.split_at_checked(u32::from_le_bytes(*length) as usize)?;
        names.push(String::from_utf8(name.to_vec()).ok()?);
        rest = tail;
    }
    let blobs = names.len().checked_sub(2)?;
    (0..blobs).all(|number| version.join(number.to_string()).is_file()).then_some(names)
}

/// TENSOR: the file of the blob `name` in a version of [`story_versions`].
pub(crate) fn blob(version: &Path, name: &str) -> Option<PathBuf> {
    let number = manifest(version)?.iter().skip(2).position(|blob| blob == name)?;
    Some(version.join(number.to_string()))
}

/// TENSOR: the story slots of a tree, each with the version the engine takes, its newest complete
/// one, or with `None` when it has versions and none of them is complete. They are those of the folder
/// the engine reads or, when that has no story, of the newest other one, which an import puts there.
/// Slots of the old layout have no versions and are left out.
pub(crate) fn story_versions(saves: &Path) -> Vec<(String, Option<PathBuf>)> {
    let place = fs::canonicalize(saves.join(PROFILE).join(SERVICE)).ok();
    let mut folders = title_folders(saves);
    folders.sort_by_key(|(dir, _, newest)| (place.is_some() && fs::canonicalize(dir).ok() == place, *newest));
    let Some((dir, ..)) = folders.pop() else { return Vec::new() };
    let mut found = Vec::new();
    for slot in entries(&dir) {
        let folder = slot.file_name().to_string_lossy().into_owned();
        let Some((name, _)) = folder.split_once('~') else { continue };
        if !name.starts_with("SARC") || folder.contains('.') || !plain_dir(&slot.path()) {
            continue;
        }
        let mut versions: Vec<(u64, PathBuf)> = entries(&slot.path())
            .filter_map(|version| {
                let file = version.file_name();
                let digits = file.to_str()?.strip_prefix('v')?;
                let number: u64 = digits.parse().ok()?;
                // As the engine writes it: from one up, no sign, no leading zero.
                let named = number > 0 && number.to_string() == digits;
                (named && plain_dir(&version.path())).then(|| (number, version.path()))
            })
            .collect();
        if versions.is_empty() {
            continue;
        }
        versions.sort_by(|a, b| b.cmp(a));
        let complete = versions
            .into_iter()
            .map(|(_, version)| version)
            .find(|version| manifest(version).is_some_and(|names| names[0].eq_ignore_ascii_case(name)));
        found.push((name.to_owned(), complete));
    }
    found
}

/// TENSOR: puts back the saves from before a swap that was cut short between its two renames, as by a
/// power cut. There are none then, and what was to replace them still lies in its staging folder;
/// without that somebody deleted them, and they stay deleted. `false` when there is nothing to undo.
pub(crate) fn undo_interrupted(data_dir: &Path) -> Result<bool> {
    let title = data_dir.join(TITLE);
    let to = title.join("saves");
    if !fs::symlink_metadata(&to).is_err_and(|error| error.kind() == io::ErrorKind::NotFound) {
        return Ok(false);
    }
    let mut staging = Vec::new();
    let mut backups: Vec<(u128, PathBuf)> = Vec::new();
    for entry in entries(&title).filter(|entry| plain_dir(&entry.path())) {
        let name = entry.file_name().to_string_lossy().into_owned();
        if let Some(stamp) = name.strip_prefix("saves-backup-").and_then(|stamp| stamp.parse().ok()) {
            backups.push((stamp, entry.path()));
        } else if name.starts_with(".tmp") && plain_dir(&entry.path().join("saves")) {
            staging.push(entry.path());
        }
    }
    let Some((_, newest)) = backups.into_iter().max().filter(|_| !staging.is_empty()) else {
        return Ok(false);
    };
    fs::rename(&newest, &to).with_context(|| format!("Putting back {}", newest.display()))?;
    for dir in staging {
        let _ = fs::remove_dir_all(dir);
    }
    Ok(true)
}

/// Moves the newest saves of `staged` to the folders the engine reads, unless it has some there.
fn put_where_read(staged: &Path) -> Result<()> {
    let place = staged.join(PROFILE).join(SERVICE);
    let mut folders = title_folders(staged);
    if folders.iter().any(|(dir, ..)| fs::canonicalize(dir).ok() == fs::canonicalize(&place).ok()) {
        return Ok(());
    }
    folders.sort_by_key(|(_, _, newest)| *newest);
    if let Some((dir, ..)) = folders.last() {
        let aside = staged.with_file_name("title");
        fs::rename(dir, &aside)?;
        if place.exists() {
            fs::remove_dir_all(&place)?;
        }
        fs::create_dir_all(staged.join(PROFILE))?;
        fs::rename(aside, place)?;
    }
    Ok(())
}

pub(crate) fn copy_tree(from: &Path, to: &Path) -> Result<u64> {
    // A mapped drive and its UNC path need not canonicalize alike. Never
    // descend into our own randomly named staging folder through an alias.
    let staging_name = to.parent().and_then(Path::file_name);
    let mut pending = vec![(from.to_owned(), to.to_owned())];
    let mut copied = 0;
    while let Some((dir, dest)) = pending.pop() {
        fs::create_dir(&dest)?;
        for entry in fs::read_dir(dir)? {
            let entry = entry?;
            let target = dest.join(entry.file_name());
            // DirEntry::metadata does not follow symlinks.
            let metadata = entry.metadata()?;
            if linked(&metadata) || !(metadata.is_file() || metadata.is_dir()) {
                bail!(
                    "Choose a plain copy of your saves without links or special files. Found {}",
                    entry.path().display()
                );
            }
            if metadata.is_dir() {
                ensure!(
                    Some(entry.file_name().as_os_str()) != staging_name,
                    "Choose a save folder separate from the current saves."
                );
                pending.push((entry.path(), target));
            } else {
                fs::copy(entry.path(), target)
                    .with_context(|| format!("Copying {}", entry.path().display()))?;
                copied += 1;
            }
        }
    }
    Ok(copied)
}

/// The save tree of a data folder, or the folder itself when it is a loose copy of one.
pub(crate) fn saves_in(source: &Path) -> PathBuf {
    let saves = source.join(TITLE).join("saves");
    if !saves.exists() && story_slots(source).0 > 0 { source.to_owned() } else { saves }
}

pub(crate) fn import_saves(source: &Path, data_dir: &Path) -> Result<String> {
    let saves = saves_in(source);
    ensure!(
        plain_dir(&saves),
        "Choose a data folder with a regular saves directory: {}",
        source.display()
    );
    let from = fs::canonicalize(saves)?;
    let title = crate::config::data_dir(data_dir)?.join(TITLE);
    let to = title.join("saves");

    // Check the nearest existing ancestor before creating a directory that
    // could be inside the source. Resolve aliases in either direction.
    let parent = title
        .ancestors()
        .find(|p| p.exists())
        .context("Missing destination drive")?;
    if fs::canonicalize(parent)?.starts_with(&from)
        || (to.try_exists()? && from.starts_with(fs::canonicalize(&to)?))
    {
        bail!("Choose a save folder separate from the current saves.");
    }
    fs::create_dir_all(&title)?;
    let staging = tempfile::tempdir_in(&title)?;
    let staged = staging.path().join("saves");
    let copied = copy_tree(&from, &staged).context("Copying the saves")?;
    ensure!(
        story_slots(&staged).0 > 0,
        "No story saves in {}",
        source.display()
    );
    put_where_read(&staged).context("Copying the saves")?;

    let backup = install_staged_saves(&staged, &title)?;
    // What the engine noted of these saves lies beside them.
    if let Some(beside) = from.parent() {
        crate::character::bring(beside, &title);
    }
    let note = backup.map_or_else(String::new, |path| {
        format!(
            " Your previous saves were kept in {}.",
            path.display()
        )
    });
    Ok(format!("Imported {copied} save files.{note}"))
}

fn install_staged_saves(staged: &Path, title: &Path) -> Result<Option<PathBuf>> {
    let to = title.join("saves");
    let backup = match fs::symlink_metadata(&to) {
        Ok(metadata) => {
            ensure!(
                metadata.is_dir() && !linked(&metadata),
                "Cannot replace {}. The active saves must be a regular directory.",
                to.display()
            );
            let stamp = SystemTime::now()
                .duration_since(SystemTime::UNIX_EPOCH)
                .map_or(0, |d| d.as_nanos());
            let backup = title.join(format!("saves-backup-{stamp}"));
            ensure!(
                !backup.try_exists()?,
                "Backup already exists. Please retry the import."
            );
            fs::rename(&to, &backup).with_context(|| format!("Backing up {}", to.display()))?;
            Some(backup)
        }
        Err(e) if e.kind() == io::ErrorKind::NotFound => None,
        Err(e) => return Err(e).context("Checking the current saves"),
    };
    install_or_restore(staged, &to, backup.as_deref())?;
    Ok(backup)
}

fn install_or_restore(staged: &Path, to: &Path, backup: Option<&Path>) -> Result<()> {
    if let Err(error) = fs::rename(staged, to) {
        if let Some(backup) = backup {
            fs::rename(backup, to).with_context(|| {
                format!(
                    "Import failed ({error}). Restore your previous saves from {}",
                    backup.display()
                )
            })?;
        }
        return Err(error).context("Installing the imported saves");
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    const LEGACY: &str = "saves/0009000000000001/00000000-0000-0000-0000-00007952987a/SARC0001/save";

    fn write(path: &Path, bytes: &[u8]) {
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, bytes).unwrap();
    }

    fn assert_unchanged(title: &Path) {
        assert_eq!(fs::read(title.join(LEGACY)).unwrap(), b"original");
        // No displaced saves, backups, or abandoned staging directories.
        assert_eq!(fs::read_dir(title).unwrap().count(), 1);
    }

    #[test]
    fn only_live_story_slots_are_discovered_and_imported() {
        let temp = tempfile::tempdir().unwrap();
        let source = temp.path().join("source");
        let saves = source.join(TITLE).join("saves");
        let game = saves.join("0009000000000001/00000000-0000-0000-0000-00007952987a");
        let current = temp.path().join("current");
        let title = current.join(TITLE);
        write(&title.join(LEGACY), b"original");

        write(&game.join("SARC0001/.display"), b"slot");
        write(&game.join("SARC0001/save"), b"");
        write(&game.join("settings"), b"unrelated");
        write(&game.join("SARC0002~x/v1/0"), b"no manifest");
        write(&game.join("SARC0003~x/v1/manifest"), b"no blob");
        for version in ["SARC0004~x.gone/v1", "SARC0005~x/v1.new", "SARC0006~x/v01"] {
            write(&game.join(version).join("0"), b"unused");
            write(&game.join(version).join("manifest"), b"unused");
        }
        assert_eq!(story_slots(&saves).0, 0);
        assert!(import_saves(&source, &current).is_err());
        assert_unchanged(&title);

        write(&game.join("SARC0001/save"), b"legacy");
        assert_eq!(story_slots(&saves).0, 1);
        import_saves(&source, &current).unwrap();
        assert_eq!(fs::read(title.join(LEGACY)).unwrap(), b"legacy");
        assert_eq!(
            fs::read(source.join(TITLE).join(LEGACY)).unwrap(),
            b"legacy"
        );
    }

    #[test]
    fn loose_and_foreign_folders_land_where_the_engine_reads() {
        let temp = tempfile::tempdir().unwrap();
        let place = Path::new(TITLE).join("saves").join(PROFILE).join(SERVICE);
        // A copy of the title's folder alone, of the user's folder, and another user's saves.
        for (i, source) in ["SARC0001", "title/SARC0001", "7952987A/saves/000900000000BEEF/title/SARC0001"].into_iter().enumerate() {
            let from = temp.path().join(format!("from{i}"));
            write(&from.join(source).join("save"), b"story");
            let to = temp.path().join(format!("to{i}"));
            import_saves(&from, &to).unwrap();
            assert_eq!(fs::read(to.join(&place).join("SARC0001/save")).unwrap(), b"story", "{source}");
        }
        // Where the engine finds saves already, others stay beside them.
        let both = temp.path().join("both");
        write(&both.join(&place).join("SARC0001/save"), b"read");
        write(&both.join(TITLE).join("saves/other/title/SARC0001/save"), b"not read");
        let to = temp.path().join("to");
        import_saves(&both, &to).unwrap();
        assert_eq!(fs::read(to.join(&place).join("SARC0001/save")).unwrap(), b"read");
    }

    #[test]
    fn what_the_engine_noted_of_the_saves_comes_with_them() {
        let temp = tempfile::tempdir().unwrap();
        let (source, current) = (temp.path().join("source"), temp.path().join("current"));
        let [from, to] = [&source, &current].map(|data| data.join(TITLE).join("character"));
        let (here, there) = ("1797960005-36652d85.json", "1797960068-53f81616.json");
        write(&source.join(TITLE).join(LEGACY), b"story");
        write(&from.join(here), b"theirs");
        write(&from.join(there), b"theirs");
        // The running game's, the probe's, and names that are not a save's.
        for other in ["now.json", "probe.txt", "1797960068-53f8161.json", "a-53f81616.json", "1797960068-53f81616.json.new"] {
            write(&from.join(other), b"no");
        }
        write(&to.join(here), b"ours");
        import_saves(&source, &current).unwrap();
        let mut left: Vec<_> = fs::read_dir(&to)
            .unwrap()
            .map(|entry| entry.unwrap().file_name().into_string().unwrap())
            .collect();
        left.sort();
        assert_eq!(left, [here, there]);
        assert_eq!(fs::read(to.join(here)).unwrap(), b"ours");
        assert_eq!(fs::read(to.join(there)).unwrap(), b"theirs");
    }

    #[test]
    fn repeated_imports_keep_each_previous_tree() {
        let temp = tempfile::tempdir().unwrap();
        let source = temp.path().join("source");
        let current = temp.path().join("current");
        let title = current.join(TITLE);
        for data in [b"first", b"other", b"final"] {
            write(&source.join(TITLE).join(LEGACY), data);
            let message = import_saves(&source, &current).unwrap();
            assert_eq!(message.contains("saves-backup-"), data != b"first");
            assert_eq!(fs::read(title.join(LEGACY)).unwrap(), data);
        }

        let mut backups: Vec<_> = fs::read_dir(&title)
            .unwrap()
            .map(|e| e.unwrap().path())
            .filter(|p| p != &title.join("saves"))
            .map(|p| fs::read(p.join("0009000000000001/00000000-0000-0000-0000-00007952987a/SARC0001/save")).unwrap())
            .collect();
        backups.sort();
        assert_eq!(backups, [b"first".to_vec(), b"other".to_vec()]);
    }

    /// TENSOR: the power went between the two renames of a swap.
    #[test]
    fn a_swap_cut_short_is_undone() {
        let temp = tempfile::tempdir().unwrap();
        let data = temp.path();
        let title = data.join(TITLE);
        assert!(!undo_interrupted(data).unwrap() && !title.exists());
        let slot = Path::new(LEGACY).strip_prefix("saves").unwrap();
        write(&title.join(LEGACY), b"before");
        write(&title.join("saves-backup-9").join(slot), b"older");
        write(&title.join(".tmpA1b2C3").join(LEGACY), b"after");
        // Not yet: the saves are there.
        assert!(!undo_interrupted(data).unwrap());

        fs::rename(title.join("saves"), title.join("saves-backup-10")).unwrap();
        assert!(undo_interrupted(data).unwrap());
        assert_eq!(fs::read(title.join(LEGACY)).unwrap(), b"before");
        let mut left: Vec<_> = entries(&title).map(|entry| entry.file_name()).collect();
        left.sort();
        assert_eq!(left, ["saves", "saves-backup-9"]);

        // Deleted by hand: no older ones come back.
        fs::remove_dir_all(title.join("saves")).unwrap();
        assert!(!undo_interrupted(data).unwrap() && !title.join("saves").exists());
    }

    #[test]
    fn empty_or_overlapping_sources_leave_active_saves_in_place() {
        let temp = tempfile::tempdir().unwrap();
        let current = temp.path().join("current");
        let title = current.join(TITLE);
        let saves = title.join("saves");
        write(&title.join(LEGACY), b"original");
        let empty = temp.path().join("empty");
        fs::create_dir_all(empty.join(TITLE).join("saves")).unwrap();
        for source in [&empty, &current] {
            assert!(import_saves(source, &current).is_err());
            assert_unchanged(&title);
        }

        let nested = saves.join("nested");
        assert!(import_saves(&current, &nested).is_err());
        assert!(!nested.exists());
        write(&nested.join(TITLE).join(LEGACY), b"nested");
        assert!(import_saves(&nested, &current).is_err());
        assert_unchanged(&title);
    }

    #[test]
    fn failed_install_restores_the_backup() {
        let temp = tempfile::tempdir().unwrap();
        let title = temp.path();
        write(&title.join(LEGACY), b"original");
        let error = install_staged_saves(&title.join("missing"), title).unwrap_err();
        assert!(error.to_string().contains("Installing the imported saves"));
        assert_unchanged(title);
    }

    #[test]
    fn failed_rollback_keeps_and_identifies_the_backup() {
        let temp = tempfile::tempdir().unwrap();
        let title = temp.path();
        let backup = title.join("saves-backup-test");
        let active = title.join("saves");
        write(&backup.join("old"), b"original");
        // Simulate another writer recreating the active tree during the swap.
        write(&active.join("new"), b"other");
        let error = install_or_restore(&title.join("missing"), &active, Some(&backup)).unwrap_err();
        assert!(error.to_string().contains(&backup.display().to_string()));
        assert_eq!(fs::read(backup.join("old")).unwrap(), b"original");
        assert_eq!(fs::read(active.join("new")).unwrap(), b"other");
    }

    #[cfg(windows)]
    #[test]
    fn locked_source_file_does_not_displace_current_saves() {
        use std::os::windows::fs::OpenOptionsExt;

        let temp = tempfile::tempdir().unwrap();
        let source = temp.path().join("source");
        let slot = source.join(TITLE).join(LEGACY);
        write(&slot, b"valid");
        let _lock = fs::OpenOptions::new()
            .read(true)
            .share_mode(0)
            .open(slot)
            .unwrap();
        let current = temp.path().join("current");
        let title = current.join(TITLE);
        write(&title.join(LEGACY), b"original");
        let error = import_saves(&source, &current).unwrap_err();
        assert!(error.to_string().contains("Copying the saves"));
        assert_unchanged(&title);
    }

    #[cfg(unix)]
    #[test]
    fn linked_source_entry_is_rejected_without_following_it() {
        let temp = tempfile::tempdir().unwrap();
        let source = temp.path().join("source");
        let current = temp.path().join("current");
        let title = current.join(TITLE);
        write(&title.join(LEGACY), b"original");
        write(&source.join(TITLE).join(LEGACY), b"valid");
        std::os::unix::fs::symlink(&source, source.join(TITLE).join("saves/loop")).unwrap();
        assert!(import_saves(&source, &current).is_err());
        assert_unchanged(&title);
    }
}
