//! TENSOR's engine: the build that came with the launcher, in a folder of its own together with
//! the libraries of the AURA release it was set up from.

use std::{
    fs,
    path::{Path, PathBuf},
};

use anyhow::{Context, Result, ensure};

use crate::{config::Config, process::runtime_dir};

/// `launch.engine` until TENSOR's engine is in place.
pub const AURA: &str = "aura";

/// The folder that comes with the launcher: aura.exe, shader-replace and this file.
const BUILD_DIR: &str = "TENSOR Engine";
const VERSION: &str = "TENSOR.txt";

pub fn ours(config: &Config) -> bool {
    config.launch.engine != AURA
}

/// The build beside the launcher and its version.
fn build() -> Option<(PathBuf, String)> {
    let dir = std::env::current_exe().ok()?.parent()?.join(BUILD_DIR);
    let version = version(&dir)?;
    dir.join("aura.exe").is_file().then_some((dir, version))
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

/// Before a start: takes a newer build that came with the launcher.
pub fn refresh(base: &Path, config: &Config) -> Result<()> {
    if ours(config) && runtime_dir(&config.paths.larp_exe).is_ok_and(|dir| dir == place(base)) {
        prepare(base, config, build())?;
    }
    Ok(())
}

/// TENSOR's engine folder: the player's with our build in it. Returns its aura.exe.
fn prepare(base: &Path, config: &Config, build: Option<(PathBuf, String)>) -> Result<PathBuf> {
    let to = place(base);
    let exe = to.join("aura.exe");
    let Some((from, new)) = build else {
        ensure!(exe.is_file(), "The TENSOR engine is missing. Put its folder \"TENSOR Engine\" beside the launcher.");
        return Ok(exe);
    };
    if !exe.is_file() {
        let original = runtime_dir(&config.paths.aura_exe).context("Select the AURA engine first: TENSOR takes its libraries from there")?;
        let staging = to.with_file_name("engine.new");
        if staging.exists() {
            fs::remove_dir_all(&staging)?;
        }
        copy(&original, &staging, true, &|inner| {
            !(inner.starts_with("shader-replace") || inner == Path::new("aura.exe") || inner.extension().is_some_and(|e| e == "log" || e == "pdb"))
        })?;
        overlay(&from, &staging)?;
        fs::rename(&staging, &to).context("Putting the TENSOR engine in place")?;
    } else if version(&to).as_deref() != Some(&new) {
        overlay(&from, &to)?;
    }
    Ok(exe)
}

/// Our build over the folder. The version goes last: an interrupted copy is made again.
fn overlay(from: &Path, to: &Path) -> Result<()> {
    let _ = fs::remove_file(to.join(VERSION));
    let shaders = to.join("shader-replace");
    if shaders.exists() {
        fs::remove_dir_all(&shaders)?;
    }
    copy(from, to, false, &|inner| inner != Path::new(VERSION))?;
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

    #[test]
    fn our_engine_lies_beside_the_players_and_takes_newer_builds() {
        let temp = tempfile::tempdir().unwrap();
        let dir = temp.path();
        let put = |name: &str, text: &str| {
            let file = dir.join(name);
            fs::create_dir_all(file.parent().unwrap()).unwrap();
            fs::write(file, text).unwrap();
        };
        put("aura/engine/aura.exe", "theirs");
        put("aura/engine/shader-replace/old.dxil", "old");
        put("aura/engine/mods/my.asi", "mod");
        put("aura/engine/dlss/big.dll", &"x".repeat(2 << 20));
        put("build/aura.exe", "ours 1");
        put("build/shader-replace/a.dxil", "a");
        put("build/TENSOR.txt", "1.0\n");
        let mut config = Config::default();
        config.paths.aura_exe = dir.join("aura/engine/aura.exe");
        config.launch.engine = "tensor".into();
        let base = dir.join("base");
        let build = || version(&dir.join("build")).map(|v| (dir.join("build"), v));
        let exe = prepare(&base, &config, build()).unwrap();
        let root = exe.parent().unwrap();
        assert_eq!(fs::read_to_string(&exe).unwrap(), "ours 1");
        assert!(root.join("mods/my.asi").exists() && root.join("dlss/big.dll").exists());
        assert!(root.join("shader-replace/a.dxil").exists() && !root.join("shader-replace/old.dxil").exists());
        // A newer build replaces ours and keeps what the player added; theirs is never touched.
        fs::remove_file(root.join("mods/my.asi")).unwrap();
        fs::write(root.join("mods/new.asi"), "new").unwrap();
        put("build/aura.exe", "ours 2");
        assert_eq!(fs::read_to_string(prepare(&base, &config, build()).unwrap()).unwrap(), "ours 1");
        put("build/TENSOR.txt", "1.1\n");
        prepare(&base, &config, build()).unwrap();
        assert_eq!(fs::read_to_string(&exe).unwrap(), "ours 2");
        assert!(root.join("mods/new.asi").exists() && !root.join("mods/my.asi").exists());
        assert_eq!(fs::read_to_string(dir.join("aura/engine/aura.exe")).unwrap(), "theirs");
        assert!(dir.join("aura/engine/shader-replace/old.dxil").exists());
        assert!(prepare(&base, &config, None).is_ok());
    }
}
