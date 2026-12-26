//! TENSOR's engine: the build that came with the launcher, in a folder of its own together with
//! the libraries of the AURA release it was set up from.

use std::{
    fs,
    path::{Path, PathBuf},
};

use anyhow::{Context, Result, ensure};

use crate::{boost, config::Config, pcsetup, process::runtime_dir};

/// `launch.engine` until TENSOR's engine is in place.
pub const AURA: &str = "aura";

/// The folder that comes with the launcher: tensor.exe, shader-replace and this file.
const BUILD_DIR: &str = "TENSOR Engine";
const VERSION: &str = "TENSOR.txt";
const SHADERS: &str = "shader-replace";
pub const EXE: &str = "tensor.exe";
/// Its name up to 1.8.0, and that of the player's own AURA. In our folder it is a second name of [`EXE`]'s file.
const OLD_EXE: &str = "aura.exe";
pub const MISSING: &str = "The TENSOR engine is missing. Put its folder \"TENSOR Engine\" beside the launcher.";

pub fn ours(config: &Config) -> bool {
    config.launch.engine != AURA
}

/// `exe` by the name our engine has now: its old one is in a configuration of 1.8.0, and on a page that was opened
/// before the engine got the new one.
pub fn renamed(exe: PathBuf) -> PathBuf {
    let new = exe.with_file_name(EXE);
    if exe.file_name().is_some_and(|name| name == OLD_EXE) && new.is_file() { new } else { exe }
}

/// The build beside the launcher and its version.
fn build() -> Option<(PathBuf, String)> {
    build_in(&std::env::current_exe().ok()?.parent()?.join(BUILD_DIR))
}

/// A build of ours in `dir` and its version. In those up to 1.8.0 the engine has its old name.
pub fn build_in(dir: &Path) -> Option<(PathBuf, String)> {
    let version = version(dir)?;
    (dir.join(EXE).is_file() || dir.join(OLD_EXE).is_file()).then(|| (dir.to_owned(), version))
}

fn version(dir: &Path) -> Option<String> {
    Some(fs::read_to_string(dir.join(VERSION)).ok()?.lines().next()?.trim().to_owned())
}

fn place(base: &Path) -> PathBuf {
    base.join("tensor").join("engine")
}

/// TENSOR's version, when its build is at hand.
pub fn current(base: &Path) -> Option<String> {
    build().map(|b| b.1).or_else(|| version(&place(base)))
}

/// `config` with TENSOR's engine, put in place first if it is not yet.
pub fn choose(base: &Path, mut config: Config) -> Result<Config> {
    if !ours(&config) {
        config.paths.aura_exe = config.paths.larp_exe.clone();
    }
    config.launch.engine = "tensor".into();
    config.paths.larp_exe = prepare(base, &config, build())?;
    config.save(base)?;
    Ok(config)
}

/// Before a start: takes a newer build that came with the launcher, and has `config` name the engine as it is called now.
/// Not beside a game that another launcher, or this one before it was started anew, has left running.
pub fn refresh(base: &Path, config: &mut Config) -> Result<()> {
    ensure!(!runs_in(&place(base), &engines(pcsetup::programs())), "Close the game first");
    renew(base, config, build())
}

/// The engines among the programs that run, by their files: `None` where Windows does not tell.
fn engines(running: Vec<(String, u32)>) -> Vec<Option<PathBuf>> {
    if running.is_empty() {
        return vec![None];
    }
    running.into_iter().filter(|(name, _)| name == EXE || name == OLD_EXE).map(|(_, id)| boost::program(id)).collect()
}

/// Whether one of `engines` is that in `dir`.
fn runs_in(dir: &Path, engines: &[Option<PathBuf>]) -> bool {
    let Ok(dir) = fs::canonicalize(dir) else { return false };
    engines.iter().any(|exe| match exe {
        // (Its file may have another name by now.)
        Some(exe) => exe.parent().and_then(|at| fs::canonicalize(at).ok()).is_some_and(|at| at.starts_with(&dir)),
        // Nobody can write to a program that runs: it is "being used by another process" (32).
        None => [EXE, OLD_EXE].iter().any(|name| {
            let opened = fs::OpenOptions::new().write(true).open(dir.join(name));
            opened.is_err_and(|error| error.raw_os_error() == Some(32))
        }),
    })
}

fn renew(base: &Path, config: &mut Config, build: Option<(PathBuf, String)>) -> Result<()> {
    let place = place(base);
    // An engine elsewhere is left alone while it is there: not after the launcher's folder was moved.
    let elsewhere = config.paths.larp_exe.parent() != Some(place.as_path()) && config.paths.larp_exe.is_file();
    if !ours(config) || elsewhere {
        return Ok(());
    }
    let old = !place.join(EXE).is_file();
    let exe = prepare(base, config, build)?;
    if old || exe != config.paths.larp_exe {
        config.paths.larp_exe = exe;
        // Unsaved, the old path is still read as the new one.
        let _ = config.save(base);
    }
    Ok(())
}

/// TENSOR's engine folder: the player's with our build in it. Returns the engine there.
fn prepare(base: &Path, config: &Config, build: Option<(PathBuf, String)>) -> Result<PathBuf> {
    let to = place(base);
    let (exe, old) = (to.join(EXE), to.join(OLD_EXE));
    if old.is_file() {
        let _ = pcsetup::keep_gpu_pref(&old, &exe);
    }
    let Some((from, new)) = build else {
        // The engine that is there goes on, under its new name. Without its version it was not copied to the end.
        ensure!(version(&to).is_some(), MISSING);
        if !exe.is_file() && old.is_file() && fs::rename(&old, &exe).is_err() {
            return Ok(old);
        }
        ensure!(exe.is_file(), MISSING);
        name_twice(&to);
        return Ok(exe);
    };
    if !to.is_dir() {
        let original = runtime_dir(&config.paths.aura_exe).context("Select the AURA engine first: TENSOR takes its libraries from there")?;
        let staging = to.with_file_name("engine.new");
        if staging.exists() {
            fs::remove_dir_all(&staging)?;
        }
        copy(&original, &staging, true, &|inner| {
            !(inner.starts_with(SHADERS) || inner == Path::new(OLD_EXE) || inner.extension().is_some_and(|e| e == "log" || e == "pdb"))
        })?;
        overlay(&from, &staging)?;
        fs::rename(&staging, &to).context("Putting the TENSOR engine in place")?;
    } else if !exe.is_file() || !to.join(SHADERS).is_dir() || version(&to).as_deref() != Some(&new) {
        overlay(&from, &to)?;
    }
    // A package may have both: the updater of 1.8.0 takes none without the old one.
    if from.join(EXE).is_file() {
        let _ = fs::remove_file(from.join(OLD_EXE));
    }
    name_twice(&to);
    Ok(exe)
}

/// The engine in `dir` answers to its old name too, for whoever goes back to 1.8.0: that one looks for aura.exe alone and
/// copies its own engine over it. As both names are one file, tensor.exe, which the configuration names by then, is 1.8.0's
/// as well. Where a file cannot have two names there is only the new one: two files would go apart.
fn name_twice(dir: &Path) {
    let _ = fs::remove_file(dir.join(OLD_EXE));
    let _ = fs::hard_link(dir.join(EXE), dir.join(OLD_EXE));
}

/// Our build over the folder. The version goes last: an interrupted copy is made again.
fn overlay(from: &Path, to: &Path) -> Result<()> {
    let _ = fs::remove_file(to.join(VERSION));
    let shaders = to.join(SHADERS);
    if shaders.exists() {
        fs::remove_dir_all(&shaders)?;
    }
    copy(from, to, false, &|inner| inner != Path::new(VERSION) && inner != Path::new(OLD_EXE))?;
    if !from.join(EXE).is_file() {
        fs::copy(from.join(OLD_EXE), to.join(EXE)).context("Copying aura.exe")?;
    }
    fs::copy(from.join(VERSION), to.join(VERSION))?;
    Ok(())
}

/// Copies a folder. With `link`, the large libraries in its subfolders, which are only ever
/// replaced whole, take no space twice on the same drive.
fn copy(from: &Path, to: &Path, link: bool, wanted: &dyn Fn(&Path) -> bool) -> Result<()> {
    let mut pending = vec![PathBuf::new()];
    while let Some(dir) = pending.pop() {
        fs::create_dir_all(to.join(&dir))?;
        for entry in fs::read_dir(from.join(&dir))? {
            let entry = entry?;
            let inner = dir.join(entry.file_name());
            if !wanted(&inner) {
                continue;
            }
            if entry.file_type()?.is_dir() {
                pending.push(inner);
                continue;
            }
            let target = to.join(&inner);
            let large = !dir.as_os_str().is_empty() && entry.metadata()?.len() > 1 << 20;
            if !(link && large && fs::hard_link(entry.path(), &target).is_ok()) {
                fs::copy(entry.path(), &target).with_context(|| format!("Copying {}", inner.display()))?;
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn put(dir: &Path, files: &[(&str, &str)]) {
        for (name, text) in files {
            let file = dir.join(name);
            fs::create_dir_all(file.parent().unwrap()).unwrap();
            fs::write(file, text).unwrap();
        }
    }

    fn read(dir: &Path, name: &str) -> String {
        fs::read_to_string(dir.join(name)).unwrap()
    }

    /// The build of 1.8.1 as others get it: with the old name too, for the updater of 1.8.0.
    fn new_build(dir: &Path) -> Option<(PathBuf, String)> {
        put(dir, &[(EXE, "1.8.1"), (OLD_EXE, "for 1.8.0"), ("shader-replace/new.dxil", "new"), (VERSION, "1.8.1\n")]);
        build_in(dir)
    }

    /// What 1.8.0 has left with a player whose own AURA is gone: the engine's folder and the configuration, also returned.
    fn of_1_8_0(base: &Path) -> Config {
        put(
            &place(base),
            &[(OLD_EXE, "1.8.0"), ("shader-replace/old.dxil", "old"), (VERSION, "1.8.0\n"), ("mods/my.asi", "mod"), ("OptiScaler.ini", "mine")],
        );
        let mut config = Config::default();
        config.launch.engine = "tensor".into();
        config.launch.detail_target = 40;
        config.language = "ru".into();
        config.paths.larp_exe = place(base).join(OLD_EXE);
        config.paths.aura_exe = base.join("aura/engine/aura.exe");
        config.save(base).unwrap();
        config
    }

    /// The folder holds 1.8.1 and nothing of the engine before, and still what the player put there.
    fn assert_new(root: &Path) {
        assert_eq!((read(root, EXE), read(root, VERSION)), ("1.8.1".into(), "1.8.1\n".into()));
        assert!(root.join("shader-replace/new.dxil").exists() && !root.join("shader-replace/old.dxil").exists());
        assert_eq!(read(root, OLD_EXE), "1.8.1");
        assert_eq!((read(root, "mods/my.asi"), read(root, "OptiScaler.ini")), ("mod".into(), "mine".into()));
    }

    #[test]
    fn our_engine_lies_beside_the_players_and_takes_newer_builds() {
        let temp = tempfile::tempdir().unwrap();
        let dir = temp.path();
        let theirs = dir.join("aura/engine");
        put(&theirs, &[(OLD_EXE, "theirs"), ("shader-replace/old.dxil", "old"), ("mods/my.asi", "mod"), ("OptiScaler.ini", "mine")]);
        put(&theirs, &[("dlss/big.dll", &"x".repeat(2 << 20))]);
        let mut config = Config::default();
        config.paths.aura_exe = theirs.join(OLD_EXE);
        config.launch.engine = "tensor".into();
        let (base, from) = (dir.join("base"), dir.join("TENSOR Engine"));
        // One broken off before is begun anew.
        put(&base.join("tensor/engine.new"), &[("half.dll", "")]);
        let exe = prepare(&base, &config, new_build(&from)).unwrap();
        let root = exe.parent().unwrap();
        assert_eq!(exe, base.join("tensor/engine/tensor.exe"));
        assert_new(root);
        assert!(root.join("dlss/big.dll").exists() && !root.join("half.dll").exists() && !from.join(OLD_EXE).exists());
        // A newer build replaces ours and keeps what the player added; theirs is never touched.
        fs::remove_file(root.join("mods/my.asi")).unwrap();
        put(root, &[("mods/new.asi", "new")]);
        put(&from, &[(EXE, "1.8.2")]);
        prepare(&base, &config, build_in(&from)).unwrap();
        assert_eq!(read(root, EXE), "1.8.1");
        put(&from, &[(VERSION, "1.8.2\n")]);
        prepare(&base, &config, build_in(&from)).unwrap();
        assert_eq!(read(root, EXE), "1.8.2");
        assert!(root.join("mods/new.asi").exists() && !root.join("mods/my.asi").exists());
        assert_eq!(read(&theirs, OLD_EXE), "theirs");
        assert!(theirs.join("shader-replace/old.dxil").exists() && !theirs.join(EXE).exists());
        assert_eq!(prepare(&base, &config, None).unwrap(), exe);
    }

    #[test]
    fn the_engine_of_1_8_0_becomes_tensor_exe_and_the_settings_stay() {
        let temp = tempfile::tempdir().unwrap();
        let (base, from) = (temp.path().join("base"), temp.path().join("TENSOR Engine"));
        let before = of_1_8_0(&base);
        // Until the first start all is as it was.
        let mut config = Config::load(&base).unwrap();
        assert_eq!(config, before);
        assert_eq!(runtime_dir(&config.paths.larp_exe).unwrap(), place(&base));
        renew(&base, &mut config, new_build(&from)).unwrap();
        assert_new(&place(&base));
        assert!(!from.join(OLD_EXE).exists());
        // In the file too nothing but the path is another.
        let file: serde_json::Value = serde_json::from_str(&read(&base, "launcher-config.json")).unwrap();
        let mut expected = serde_json::to_value(&before).unwrap();
        expected["paths"]["larpExe"] = place(&base).join(EXE).to_str().unwrap().into();
        assert_eq!(file, expected);
        // The page goes on with the old path: it is as good as the new one, and is not saved again.
        assert_eq!(runtime_dir(&before.paths.larp_exe).unwrap(), place(&base));
        let page: Config = serde_json::from_value(serde_json::to_value(&before).unwrap()).unwrap();
        assert_eq!(page, config);
    }

    /// 1.8.0 copies its engine over aura.exe and starts what the configuration names.
    #[test]
    fn whoever_goes_back_to_1_8_0_gets_its_engine_and_can_come_again() {
        let temp = tempfile::tempdir().unwrap();
        let (base, from) = (temp.path().join("base"), temp.path().join("TENSOR Engine"));
        let theirs = temp.path().join("1.8.0/aura.exe");
        put(temp.path(), &[("1.8.0/aura.exe", "1.8.0")]);
        let mut config = of_1_8_0(&base);
        let root = place(&base);
        for _ in 0..2 {
            renew(&base, &mut config, new_build(&from)).unwrap();
            assert_new(&root);
            fs::copy(&theirs, root.join(OLD_EXE)).unwrap();
            put(&root, &[(VERSION, "1.8.0\n")]);
            assert_eq!(fs::read_to_string(&config.paths.larp_exe).unwrap(), "1.8.0");
        }
        // An engine that is as new as the package: nothing is copied, and the configuration is not written again.
        renew(&base, &mut config, new_build(&from)).unwrap();
        fs::remove_file(base.join("launcher-config.json")).unwrap();
        renew(&base, &mut config, new_build(&from)).unwrap();
        assert!(!base.join("launcher-config.json").exists());
        assert_new(&root);
    }

    #[test]
    fn an_update_broken_off_is_made_again() {
        type Break = fn(&Path);
        let broken: [Break; 4] = [
            // Before the new engine, within it, and before the old one was gone.
            |_| {},
            |root| put(root, &[(EXE, "1.8")]),
            |root| put(root, &[(EXE, "1.8.1"), ("shader-replace/new.dxil", "n")]),
            // Not broken off: 1.8.0 itself laid the package there, on a start before it was itself replaced.
            |root| put(root, &[(EXE, "1.8.1"), (OLD_EXE, "for 1.8.0"), ("shader-replace/new.dxil", "new"), (VERSION, "1.8.1\n")]),
        ];
        for broken in broken {
            let temp = tempfile::tempdir().unwrap();
            let (base, from) = (temp.path().join("base"), temp.path().join("TENSOR Engine"));
            of_1_8_0(&base);
            let root = place(&base);
            fs::remove_file(root.join(VERSION)).unwrap();
            fs::remove_dir_all(root.join(SHADERS)).unwrap();
            broken(&root);
            let mut config = Config::load(&base).unwrap();
            renew(&base, &mut config, new_build(&from)).unwrap();
            assert_new(&root);
            assert_eq!(config.paths.larp_exe, root.join(EXE));
            assert_eq!(Config::load(&base).unwrap(), config);
        }
    }

    #[test]
    fn an_older_build_beside_the_launcher_is_taken() {
        let temp = tempfile::tempdir().unwrap();
        let (base, from) = (temp.path().join("base"), temp.path().join("TENSOR Engine"));
        put(&from, &[(OLD_EXE, "an older one"), ("shader-replace/a.dxil", "a"), (VERSION, "1.8.0\n")]);
        // The same version is there already, under the old name; then a newer one.
        of_1_8_0(&base);
        for _ in 0..2 {
            let mut config = Config::load(&base).unwrap();
            renew(&base, &mut config, build_in(&from)).unwrap();
            assert_eq!(config.paths.larp_exe, place(&base).join(EXE));
            assert_eq!((read(&place(&base), EXE), read(&place(&base), VERSION)), ("an older one".into(), "1.8.0\n".into()));
            assert!(read(&place(&base), OLD_EXE) == "an older one" && from.join(OLD_EXE).exists());
            put(&place(&base), &[(EXE, "1.8.1"), (VERSION, "1.8.1\n")]);
        }
    }

    #[test]
    fn without_a_build_the_engine_that_is_there_goes_on() {
        let temp = tempfile::tempdir().unwrap();
        let mut config = of_1_8_0(temp.path());
        for _ in 0..2 {
            renew(temp.path(), &mut config, None).unwrap();
            assert_eq!(config.paths.larp_exe, place(temp.path()).join(EXE));
            assert_eq!((read(&place(temp.path()), EXE), read(&place(temp.path()), OLD_EXE)), ("1.8.0".into(), "1.8.0".into()));
        }
        fs::remove_file(&config.paths.larp_exe).unwrap();
        fs::remove_file(place(temp.path()).join(OLD_EXE)).unwrap();
        assert_eq!(renew(temp.path(), &mut config, None).unwrap_err().to_string(), MISSING);
        assert_eq!(runtime_dir(&config.paths.larp_exe).unwrap_err().to_string(), MISSING);
        // Not copied to the end, under either name.
        for name in [OLD_EXE, EXE] {
            put(&place(temp.path()), &[(name, "1.8.1")]);
            let _ = fs::remove_file(place(temp.path()).join(VERSION));
            assert_eq!(renew(temp.path(), &mut config, None).unwrap_err().to_string(), MISSING);
        }
        // The player's own AURA is none of this.
        let theirs = temp.path().join("aura/engine");
        put(&theirs, &[(OLD_EXE, "theirs")]);
        config.paths.larp_exe = theirs.join(OLD_EXE);
        renew(temp.path(), &mut config, None).unwrap();
        assert_eq!(config.paths.larp_exe, theirs.join(OLD_EXE));
    }

    #[test]
    fn a_launcher_moved_to_another_folder_takes_its_own_engine() {
        for with_build in [true, false] {
            let temp = tempfile::tempdir().unwrap();
            let (before, base) = (temp.path().join("before"), temp.path().join("moved"));
            let mut config = of_1_8_0(&before);
            fs::rename(before, &base).unwrap();
            let build = with_build.then(|| new_build(&temp.path().join("TENSOR Engine"))).flatten();
            renew(&base, &mut config, build).unwrap();
            assert_eq!(config.paths.larp_exe, place(&base).join(EXE));
            assert_eq!(read(&place(&base), EXE), if with_build { "1.8.1" } else { "1.8.0" });
            assert_eq!(Config::load(&base).unwrap(), config);
        }
    }

    #[cfg(windows)]
    #[test]
    fn no_second_game_is_started_beside_ours() {
        use std::os::windows::fs::OpenOptionsExt;
        let temp = tempfile::tempdir().unwrap();
        let (ours, theirs) = (temp.path().join("tensor/engine"), temp.path().join("another/engine"));
        put(&ours, &[(EXE, "")]);
        put(&theirs, &[(EXE, "")]);
        // Another's does not matter, nor one Windows tells nothing of while nobody holds our files.
        assert!(!runs_in(&ours, &[]) && !runs_in(&ours, &[Some(theirs.join(EXE)), None]));
        // Ours under both names: the file of one that runs can be renamed.
        for name in [EXE, OLD_EXE] {
            assert!(runs_in(&ours, &[Some(theirs.join(EXE)), Some(ours.join(name))]));
        }
        for name in [EXE, OLD_EXE] {
            put(&ours, &[(name, "")]);
            let held = fs::OpenOptions::new().read(true).share_mode(1).open(ours.join(name)).unwrap();
            assert!(runs_in(&ours, &[None]) && !runs_in(&ours, &[Some(theirs.join(EXE))]));
            drop(held);
            assert!(!runs_in(&ours, &[None]));
        }
        assert!(!runs_in(&temp.path().join("not there"), &[None]));
        // What Windows tells of the programs that run, on this one.
        let (this, id) = (std::env::current_exe().unwrap(), std::process::id());
        let name = this.file_name().unwrap().to_str().unwrap().to_ascii_lowercase();
        assert!(pcsetup::programs().contains(&(name.clone(), id)));
        assert!(engines(vec![(name, id)]).is_empty());
        for name in [EXE, OLD_EXE] {
            let found = engines(vec![("explorer.exe".into(), 4), (name.into(), id)]);
            assert!(found.len() == 1 && runs_in(this.parent().unwrap(), &found) && !runs_in(&ours, &found));
        }
        assert_eq!(engines(Vec::new()), [None::<PathBuf>]);
    }
}
