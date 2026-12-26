use crate::{Config, Launcher, versions};
use anyhow::{Context, Result, ensure};
use reqwest::blocking::Client;
use ring::signature::{ED25519, UnparsedPublicKey};
use semver::Version;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File},
    io::{Read, Write},
    path::{Path, PathBuf},
    sync::Mutex,
    time::Duration,
};
use tauri::{AppHandle, Emitter};
use zip::ZipArchive;

/// The GitHub repository with the releases, "owner/name", given at the build. Empty: none yet.
const REPOSITORY: &str = match option_env!("TENSOR_UPDATE_REPO") {
    Some(repository) => repository,
    None => "",
};
/// Only what is signed with the key kept beside the build scripts is installed.
const KEY: &str = "7d6987b1029dc6dc00b4e70ce98640f9635808bdcb42c176e4360de5843bb56c";
/// What the archive of a release holds, named as beside the launcher.
const LAUNCHER: &str = "TENSOR Launcher.exe";
const ENGINE: &str = "TENSOR Engine";
/// The guide beside them. The archives of 1.8.0 and later have one.
const GUIDE: &str = "README_RU.txt";
const MOST: u64 = 512 * 1024 * 1024;

static INSTALLED: Mutex<Option<String>> = Mutex::new(None);

#[derive(Deserialize)]
struct Release {
    version: String,
    url: String,
    sha256: String,
    signature: String,
}

#[derive(Clone, Serialize)]
struct Progress<'a> {
    message: &'a str,
    bytes: u64,
    total: Option<u64>,
}

fn bytes<const N: usize>(s: &str) -> Result<[u8; N]> {
    ensure!(
        s.len() == N * 2 && s.bytes().all(|c| c.is_ascii_hexdigit()),
        "Invalid hex string"
    );
    let mut out = [0; N];
    for (i, b) in out.iter_mut().enumerate() {
        *b = u8::from_str_radix(&s[i * 2..i * 2 + 2], 16)?;
    }
    Ok(out)
}

fn verify(r: &Release, key: &str) -> Result<bool> {
    let version = Version::parse(&r.version)?;
    let current = Version::parse(env!("CARGO_PKG_VERSION"))?;
    ensure!(
        version.pre.is_empty() && version.build.is_empty(),
        "Expected a stable release"
    );
    let message = format!("TENSOR-WIN64\n{}\n{}\n{}", r.version, r.url, r.sha256);
    UnparsedPublicKey::new(&ED25519, bytes::<32>(key)?)
        .verify(message.as_bytes(), &bytes::<64>(&r.signature)?)
        .map_err(|_| anyhow::anyhow!("Invalid TENSOR update signature"))?;
    Ok(version > current)
}

/// Where new versions come from: the description of the newest release, signed with `KEY`'s other half.
/// Settings of the player's own, if there are any, go first.
fn source(config: &Config) -> Option<(String, String)> {
    if !config.update_url.is_empty() {
        return Some((config.update_url.clone(), config.update_key.clone()));
    }
    (!REPOSITORY.is_empty()).then(|| {
        (format!("https://github.com/{REPOSITORY}/releases/latest/download/tensor.json"), KEY.to_owned())
    })
}

/// Downloads and puts in place a newer version of the launcher and its engine, if there is one. It
/// runs from the next start on; what was there before stays beside it as `.old`.
pub(super) fn check(config: &Config, state: &Launcher, app: &AppHandle) -> Result<Option<String>> {
    let mut installed = INSTALLED
        .try_lock()
        .map_err(|_| anyhow::anyhow!("Update in progress"))?;
    if installed.is_some() {
        return Ok(installed.clone());
    }
    let (url, key) = source(config).context("Updates are not connected yet")?;
    let client = Client::builder()
        .https_only(true)
        .connect_timeout(Duration::from_secs(8))
        .timeout(Duration::from_secs(1800))
        .user_agent("TENSOR-Launcher")
        .build()?;
    let mut data = Vec::new();
    client
        .get(&url)
        .send()
        .and_then(|r| r.error_for_status())
        .context("Checking for updates")?
        .take(65537)
        .read_to_end(&mut data)?;
    ensure!(data.len() <= 65536, "Update manifest too large");
    let r: Release = serde_json::from_slice(&data)?;
    if !verify(&r, &key)? {
        return Ok(None);
    }
    let exe = std::env::current_exe()?;
    let dir = exe.parent().context("Missing launcher directory")?;
    let mut file = tempfile::tempfile_in(dir)?;
    let mut response = client.get(&r.url).send().and_then(|r| r.error_for_status()).context("Downloading the update")?;
    let total = response.content_length();
    let mut hash = Sha256::new();
    let mut buf = [0; 65536];
    let (mut size, mut shown) = (0u64, 0u64);
    loop {
        let n = response.read(&mut buf)?;
        if n == 0 {
            break;
        }
        size += n as u64;
        ensure!(size <= MOST, "Launcher too large");
        hash.update(&buf[..n]);
        file.write_all(&buf[..n])?;
        if size - shown >= 1 << 20 {
            shown = size;
            let _ = app.emit("update-progress", Progress { message: &r.version, bytes: size, total });
        }
    }
    ensure!(
        size > 0 && format!("{:x}", hash.finalize()) == r.sha256,
        "Invalid launcher checksum"
    );
    let staging = tempfile::tempdir_in(dir)?;
    unpack(file, staging.path())?;
    state.exclusive(|| swap(&exe, staging.path()))?;
    *installed = Some(r.version);
    Ok(installed.clone())
}

fn unpack(file: File, to: &Path) -> Result<()> {
    let mut zip = ZipArchive::new(file).context("Opening the update")?;
    let mut size = 0;
    for i in 0..zip.len() {
        let mut entry = zip.by_index(i)?;
        let path = to.join(entry.enclosed_name().context("Unexpected path in the update")?);
        size += entry.size();
        ensure!(size <= 4 * MOST, "The update is larger than expected");
        if entry.is_dir() {
            fs::create_dir_all(&path)?;
        } else {
            fs::create_dir_all(path.parent().unwrap())?;
            std::io::copy(&mut entry, &mut File::create(&path)?)?;
        }
    }
    ensure!(
        to.join(LAUNCHER).is_file() && versions::build_in(&to.join(ENGINE)).is_some(),
        "The update is incomplete"
    );
    Ok(())
}

/// The new launcher and engine in the place of those at `exe`: both of them or neither. The guide follows them.
fn swap(exe: &Path, new: &Path) -> Result<()> {
    let old = |path: &Path| {
        let mut name = path.as_os_str().to_owned();
        name.push(".old");
        PathBuf::from(name)
    };
    let engine = exe.with_file_name(ENGINE);
    if old(exe).exists() {
        fs::remove_file(old(exe)).context("Close the other TENSOR window first")?;
    }
    if old(&engine).exists() {
        fs::remove_dir_all(old(&engine))?;
    }
    let mut done: Vec<(&Path, bool)> = Vec::new();
    let result = [(exe, new.join(LAUNCHER)), (&engine, new.join(ENGINE))].into_iter().try_for_each(|(place, from)| {
        let had = place.exists();
        if had {
            fs::rename(place, old(place)).with_context(|| format!("Replacing {}", place.display()))?;
        }
        done.push((place, had));
        fs::rename(from, place).with_context(|| format!("Replacing {}", place.display()))
    });
    if result.is_err() {
        for (place, had) in done.into_iter().rev() {
            if place.is_dir() {
                let _ = fs::remove_dir_all(place);
            } else {
                let _ = fs::remove_file(place);
            }
            if had {
                fs::rename(old(place), place).with_context(|| format!("Restore {}", old(place).display()))?;
            }
        }
    } else {
        // (An archive without one leaves the one that is there, and one that cannot be replaced stops nothing.)
        let _ = fs::rename(new.join(GUIDE), exe.with_file_name(GUIDE));
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    use ring::signature::{Ed25519KeyPair, KeyPair};
    #[test]
    fn signed_metadata() {
        fn hex(b: &[u8]) -> String {
            b.iter().map(|x| format!("{x:02x}")).collect()
        }
        let key = Ed25519KeyPair::from_seed_unchecked(&[3; 32]).unwrap();
        let public = hex(key.public_key().as_ref());
        let mut r = Release {
            version: "99.0.0".into(),
            url: "https://example.org/app.exe".into(),
            sha256: "0".repeat(64),
            signature: String::new(),
        };
        r.signature = hex(key
            .sign(format!("TENSOR-WIN64\n{}\n{}\n{}", r.version, r.url, r.sha256).as_bytes())
            .as_ref());
        assert!(verify(&r, &public).unwrap());
        r.url.push('x');
        assert!(verify(&r, &public).is_err());
    }

    #[test]
    fn an_update_replaces_both_or_neither() {
        let temp = tempfile::tempdir().unwrap();
        let put = |name: &str, text: &str| {
            let path = temp.path().join(name);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, text).unwrap();
        };
        let read = |name: &str| fs::read_to_string(temp.path().join(name)).unwrap();
        put("home/My TENSOR.exe", "1");
        put("home/TENSOR Engine/aura.exe", "1");
        put("home/README_RU.txt", "1");
        let exe = temp.path().join("home/My TENSOR.exe");
        // Without its engine nothing changes.
        put("half/TENSOR Launcher.exe", "2");
        put("half/README_RU.txt", "2");
        assert!(swap(&exe, &temp.path().join("half")).is_err());
        assert_eq!((read("home/My TENSOR.exe"), read("home/TENSOR Engine/aura.exe")), ("1".into(), "1".into()));
        assert_eq!(read("home/README_RU.txt"), "1");
        for version in ["2", "3"] {
            put("new/TENSOR Launcher.exe", version);
            put("new/TENSOR Engine/tensor.exe", version);
            // Of the last archive the guide is left out.
            if version == "2" {
                put("new/README_RU.txt", version);
            }
            swap(&exe, &temp.path().join("new")).unwrap();
            assert_eq!((read("home/My TENSOR.exe"), read("home/TENSOR Engine/tensor.exe")), (version.into(), version.into()));
            assert!(!temp.path().join("home/TENSOR Engine/aura.exe").exists());
            assert_eq!(read("home/README_RU.txt"), "2");
        }
        assert_eq!((read("home/My TENSOR.exe.old"), read("home/TENSOR Engine.old/tensor.exe")), ("2".into(), "2".into()));
    }

    #[test]
    fn a_package_has_the_engine_by_its_new_name_or_the_old_one() {
        let unpacked = |engine: &str| {
            let mut zip = zip::ZipWriter::new(tempfile::tempfile().unwrap());
            for name in [LAUNCHER, "TENSOR Engine/TENSOR.txt", engine] {
                zip.start_file(name, zip::write::SimpleFileOptions::default()).unwrap();
                zip.write_all(b"1.8.2\n").unwrap();
            }
            unpack(zip.finish().unwrap(), tempfile::tempdir().unwrap().path())
        };
        unpacked("TENSOR Engine/tensor.exe").unwrap();
        unpacked("TENSOR Engine/aura.exe").unwrap();
        assert_eq!(unpacked("TENSOR Engine/larp.exe").unwrap_err().to_string(), "The update is incomplete");
    }
}
