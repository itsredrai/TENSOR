//! The AURA engine (aura.exe and its runtimes): looks up the latest release for the player's
//! card and unpacks the engine folder alone, checked against the SHA-256 GitHub lists for it.

use std::{
    fs::{self, File},
    io::{Read, Seek, SeekFrom, Write},
    path::{Path, PathBuf},
    time::Duration,
};

use anyhow::{Context, Result, ensure};
use reqwest::blocking::Client;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use tauri::{AppHandle, Emitter};
use zip::ZipArchive;

const RELEASES: &str = "https://api.github.com/repos/nogueiraaaabb/aura/releases?per_page=30";
const MAX_ZIP: u64 = 1024 * 1024 * 1024;
const MAX_UNPACKED: u64 = 4 * 1024 * 1024 * 1024;

#[derive(Debug, Clone, Deserialize)]
struct Release {
    tag_name: String,
    #[serde(default)]
    prerelease: bool,
    #[serde(default)]
    assets: Vec<Asset>,
}

#[derive(Debug, Clone, Deserialize)]
struct Asset {
    name: String,
    size: u64,
    browser_download_url: String,
    digest: Option<String>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Info {
    installed: Option<String>,
    latest: String,
    update_available: bool,
    size: u64,
}

#[derive(Clone, Serialize)]
struct Progress {
    message: &'static str,
    bytes: u64,
    total: u64,
}

fn client(seconds: u64) -> Result<Client> {
    Ok(Client::builder()
        .https_only(true)
        .connect_timeout(Duration::from_secs(15))
        .timeout(Duration::from_secs(seconds))
        .user_agent("TENSOR-Launcher")
        .build()?)
}

fn version(tag: &str) -> Option<[u32; 3]> {
    let core = tag.trim().trim_start_matches(['v', 'V']).split('-').next()?;
    let mut parts = core.split('.').map(|part| part.parse::<u32>().ok());
    Some([parts.next()??, parts.next().flatten().unwrap_or(0), parts.next().flatten().unwrap_or(0)])
}

/// The newest stable release for the card: its zip, its version and its SHA-256.
fn pick(releases: &[Release], amd: bool) -> Option<(&Asset, String, String)> {
    let (wanted, ending) = if amd { (Some("amd"), "AMD-windows.zip") } else { (None, "NVIDIA-windows.zip") };
    releases
        .iter()
        .filter(|r| !r.prerelease && r.tag_name.split_once('-').map(|(_, suffix)| suffix) == wanted)
        .filter_map(|r| {
            let asset = r.assets.iter().find(|a| a.name.ends_with(ending))?;
            let sha = asset.digest.as_deref()?.strip_prefix("sha256:")?.to_ascii_lowercase();
            Some((version(&r.tag_name)?, asset, r.tag_name.split('-').next()?.to_owned(), sha))
        })
        .max_by_key(|(version, ..)| *version)
        .map(|(_, asset, tag, sha)| (asset, tag, sha))
}

fn latest(amd: bool) -> Result<(Asset, String, String)> {
    let body = client(30)?
        .get(RELEASES)
        .send()
        .and_then(|r| r.error_for_status())
        .and_then(|r| r.text())
        .context("Checking GitHub for the engine")?;
    let releases: Vec<Release> = serde_json::from_str(&body).context("Reading the release list")?;
    let (asset, tag, sha) = pick(&releases, amd).context("No engine release for this graphics card")?;
    Ok((asset.clone(), tag, sha))
}

/// `AURA v1.1.2 - Windows NVIDIA` in BUILD.txt, beside the engine or one folder up.
pub fn installed(root: &Path) -> Option<String> {
    [Some(root), root.parent()].into_iter().flatten().find_map(|dir| {
        let text = fs::read_to_string(dir.join("BUILD.txt")).ok()?;
        text.split_whitespace()
            .find(|word| word.starts_with('v') && version(word).is_some())
            .map(str::to_owned)
    })
}

pub fn info(root: Option<&Path>, amd: bool) -> Result<Info> {
    let (asset, tag, _) = latest(amd)?;
    let installed = root.and_then(installed);
    Ok(Info {
        update_available: installed
            .as_deref()
            .and_then(version)
            .is_some_and(|have| version(&tag).is_some_and(|new| new > have)),
        installed,
        latest: tag,
        size: asset.size,
    })
}

/// Unpacks the latest engine into `dir\engine` and returns the path of aura.exe.
pub fn install(app: &AppHandle, dir: &Path, amd: bool) -> Result<PathBuf> {
    let emit = |message, bytes, total| {
        let _ = app.emit("engine-progress", Progress { message, bytes, total });
    };
    let (asset, _, sha) = latest(amd)?;
    ensure!(asset.size <= MAX_ZIP, "The engine download is larger than expected");
    fs::create_dir_all(dir).with_context(|| format!("Creating {}", dir.display()))?;
    emit("Downloading", 0, asset.size);
    let mut response = client(3600)?
        .get(&asset.browser_download_url)
        .send()
        .and_then(|r| r.error_for_status())
        .context("Downloading the engine")?;
    let mut file = tempfile::tempfile_in(dir)?;
    let mut hash = Sha256::new();
    let mut buffer = vec![0u8; 256 * 1024];
    let (mut bytes, mut shown) = (0u64, 0u64);
    loop {
        let read = response.read(&mut buffer).context("Downloading the engine")?;
        if read == 0 {
            break;
        }
        bytes += read as u64;
        ensure!(bytes <= asset.size, "The engine download is larger than expected");
        hash.update(&buffer[..read]);
        file.write_all(&buffer[..read])?;
        if bytes - shown > 2 << 20 {
            shown = bytes;
            emit("Downloading", bytes, asset.size);
        }
    }
    ensure!(format!("{:x}", hash.finalize()) == sha, "The engine download is damaged (SHA-256 mismatch)");
    emit("Installing", asset.size, asset.size);
    file.seek(SeekFrom::Start(0))?;
    let staging = tempfile::tempdir_in(dir)?;
    unpack(file, staging.path())?;
    put_in_place(staging.path(), dir)?;
    Ok(dir.join("engine").join("aura.exe"))
}

/// Takes `*/engine/**`, BUILD.txt and LICENSE.txt only: their launcher is not ours to ship.
fn unpack(file: File, to: &Path) -> Result<()> {
    let mut archive = ZipArchive::new(file).context("Opening the engine archive")?;
    let mut total = 0;
    for i in 0..archive.len() {
        let entry = archive.by_index(i)?;
        let path = entry.enclosed_name().context("The engine archive has an unsafe path")?;
        let inner: PathBuf = path.components().skip(1).collect();
        let wanted = inner.starts_with("engine")
            || inner == Path::new("BUILD.txt")
            || inner == Path::new("LICENSE.txt");
        if entry.is_dir() || !wanted {
            continue;
        }
        let target = to.join(&inner);
        fs::create_dir_all(target.parent().context("Missing parent folder")?)?;
        total += std::io::copy(&mut entry.take(MAX_UNPACKED - total + 1), &mut File::create(&target)?)?;
        ensure!(total <= MAX_UNPACKED, "The engine archive is larger than expected");
    }
    ensure!(to.join("engine").join("aura.exe").is_file(), "The release has no aura.exe");
    Ok(())
}

/// Moves file by file over an existing engine, so mods and OptiScaler in it stay.
fn put_in_place(from: &Path, to: &Path) -> Result<()> {
    let mut pending = vec![PathBuf::new()];
    while let Some(dir) = pending.pop() {
        for entry in fs::read_dir(from.join(&dir))? {
            let entry = entry?;
            let inner = dir.join(entry.file_name());
            let target = to.join(&inner);
            if entry.file_type()?.is_dir() {
                fs::create_dir_all(&target)?;
                pending.push(inner);
            } else {
                fs::rename(entry.path(), &target).with_context(|| format!("Installing {}", inner.display()))?;
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn release(tag: &str, asset: &str, prerelease: bool) -> Release {
        Release {
            tag_name: tag.into(),
            prerelease,
            assets: vec![Asset {
                name: asset.into(),
                size: 1,
                browser_download_url: tag.into(),
                digest: Some("sha256:AB".into()),
            }],
        }
    }

    #[test]
    fn picks_the_newest_stable_release_for_the_card() {
        let list = [
            release("v1.1.2-amd", "AURA-v1.1.2-AMD-windows.zip", false),
            release("v1.1.2", "AURA-v1.1.2-NVIDIA-windows.zip", false),
            release("v1.10.0", "AURA-v1.10.0-NVIDIA-windows.zip", false),
            release("v2.0.0", "AURA-v2.0.0-NVIDIA-windows.zip", true),
            release("v3.0.0-rx580", "AURA-RX580-v3.0.0-windows.zip", false),
        ];
        assert_eq!(pick(&list, false).unwrap().1, "v1.10.0");
        assert_eq!(pick(&list, true).unwrap().1, "v1.1.2");
        assert_eq!(pick(&list, true).unwrap().2, "ab");
        assert!(pick(&[], false).is_none());
    }

    #[test]
    fn unpacks_the_engine_without_their_launcher_and_keeps_mods() {
        let temp = tempfile::tempdir().unwrap();
        let mut zip = zip::ZipWriter::new(tempfile::tempfile().unwrap());
        let options: zip::write::SimpleFileOptions = Default::default();
        for name in [
            "AURA/Aura Launcher.exe",
            "AURA/launcher/x.png",
            "AURA/engine/aura.exe",
            "AURA/engine/fsr/a.dll",
            "AURA/BUILD.txt",
        ] {
            zip.start_file(name, options).unwrap();
            zip.write_all(b"AURA v1.1.2 - Windows NVIDIA").unwrap();
        }
        let mut file = zip.finish().unwrap();
        file.seek(SeekFrom::Start(0)).unwrap();
        let (staging, to) = (temp.path().join("s"), temp.path().join("t"));
        fs::create_dir_all(to.join("engine/mods")).unwrap();
        fs::write(to.join("engine/aura.exe"), "old").unwrap();
        fs::write(to.join("engine/mods/my.asi"), "mod").unwrap();
        unpack(file, &staging).unwrap();
        put_in_place(&staging, &to).unwrap();
        assert!(!to.join("Aura Launcher.exe").exists() && !to.join("launcher").exists());
        assert_ne!(fs::read(to.join("engine/aura.exe")).unwrap(), b"old");
        assert!(to.join("engine/mods/my.asi").exists() && to.join("engine/fsr/a.dll").exists());
        assert_eq!(installed(&to.join("engine")).unwrap(), "v1.1.2");
    }
}
