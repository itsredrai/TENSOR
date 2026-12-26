//! OptiScaler: installs the pinned GTA VI package beside the engine, where Windows loads its
//! proxy DLL before the system's, and removes exactly what it put there.
//!
//! The package is a collection around a development build of OptiScaler 10 (commit dc0e2a1f of
//! the official repository; the DLL itself is unsigned). The archive and each file taken from
//! it are checked against SHA-256 pins. Of the collection only the variant for every card is
//! used, and of that only what Direct3D 12 needs. The libraries of AMD, Intel and Microsoft are
//! signed, the collection's own upscalers under custom are not. The frame multiplier for RTX cards is opt-in.

use std::{
    collections::BTreeMap,
    fs::{self, File},
    io::{Read, Write},
    path::{Path, PathBuf},
    time::Duration,
};

use anyhow::{Context, Result, bail, ensure};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use tauri::{AppHandle, Emitter};

use crate::{process::command, settings::atomic_write};

/// Where the archive can be downloaded, once it is hosted somewhere.
const URL: Option<&str> = None;
const ARCHIVE_NAME: &str = "OptiScaler_GTA_6_ENOIS_GAMES.rar";
const ARCHIVE_SHA: &str = "6142722b24e61d79cd07d998916d2269e0d140d84548a46c11661c02a91f5407";
const ARCHIVE_SIZE: u64 = 521_187_432;
const FOLDER: &str = "OptiScaler_GTA_6_ENOIS_GAMES/2_MFG_XEFG_FSRFG";
const MANIFEST: &str = "tensor-optiscaler.json";
const INI: &str = "OptiScaler.ini";
const CORE: &str = "OptiScaler.dll";
const BACKUP: &str = ".tensor-backup";
const VERSION: &str = "10.0.0-dev";
/// The engine imports them all, so Windows loads any of them from the engine folder.
const PROXIES: &[&str] = &["d3d12.dll", "dxgi.dll", "winmm.dll"];

const FILES: &[(&str, &str)] = &[
    (CORE, "55082f4e466bb5470b6508ae70e7b36ce3f1a2320eab62bbf857dc280032763e"),
    (INI, "97f5420b8c1bfeb26828e3244f9bec547fddc95d646a951a9e7b8197e5d64865"),
    ("OptiScaler/D3D12_OptiScaler/D3D12Core.dll", "07d286c306f8117321422affd9e6388c12d0fb4be1c7fc689d9e899324feeb24"),
    ("OptiScaler/amd_fidelityfx_loader_dx12.dll", "e2191d3c0828be45eb8affd4e3ec0378f2293adc345b772a7170edcf3b021ecb"),
    ("OptiScaler/amd_fidelityfx_upscaler_dx12.dll", "aad4fccccb29084a655f9a4f9f613bd22c8c03fb4a0f8840148cc6543b4ccace"),
    ("OptiScaler/amd_fidelityfx_framegeneration_dx12.dll", "e6843252f58b0341a0d80f6a20bc0d840643ee95bc48c22cac08745344577bb6"),
    ("OptiScaler/libxess.dll", "251659dd84a3e84de67c886a4186e01f3eca49b00641906fe38bb6b807e5d5b7"),
    ("OptiScaler/libxess_fg.dll", "752b1491350a29fb2850fa4d0d14f62d79980e0b3cd067d147bb2469c1ec3182"),
    ("OptiScaler/libxell.dll", "d2030dcd694fda8f2ec7e044b13e6db8f0b56d4ba9113a5efad334e3f3ded8c7"),
    // The collection's own upscalers, unsigned: OptiScaler loads one only when it is picked.
    ("OptiScaler/custom/FSR 4.1.1 HLX/FFX/amd_fidelityfx_upscaler_dx12.dll", "2d21428902329776ef51da3e4faa43810b9dc102afbce281e0a6c3710df721ee"),
    ("OptiScaler/custom/DLSS 3.7 HLX/DLSS/helixsr.dll", "d4bf2130553d819e017f60808adb3eb3a3c0673df0d38b8835d5110a2a1f2272"),
    ("OptiScaler/custom/DLSS 3.7 HLX/DLSS/helixsr.ini", "e672720f1750a21b96d129a817680c72768446ceb39a13ca10928a3d0c97d12a"),
    ("OptiScaler/custom/DittoSR/FFX/amd_fidelityfx_dx12.dll", "8e7c3ac29f5175d3b30025316d651d691d539afab7944995a34bbbfd52e141ca"),
    ("OptiScaler/custom/DittoSR/FFX/amd_fidelityfx_loader_dx12.dll", "8e7c3ac29f5175d3b30025316d651d691d539afab7944995a34bbbfd52e141ca"),
    ("OptiScaler/custom/DittoSR/FFX/libxess.dll", "15c3adc3a90c24ee6e33330063654f2f2d4b90734ed528553af831f88980e065"),
    ("OptiScaler/custom/DittoSR/FFX/nvngx.dll", "8e7c3ac29f5175d3b30025316d651d691d539afab7944995a34bbbfd52e141ca"),
    ("OptiScaler/dlssg_to_fsr3_amd_is_better.dll", "14e83096f4e7648b89a724208c6219508b44563ce8c44967c60a5fa46a9221e2"),
];

/// DLSS frame generation for RTX 20 to 40, with a frame multiplier.
const RTX_FILES: &[(&str, &str)] = &[
    ("OptiScaler/plugins/MFGUnlocker.asi", "ae31d1d40ad47c017e7a61c94b40ee828475ebc544bf4a84711c70b7fa46db7c"),
    ("OptiScaler/dlss-enabler-headless.dll", "c66c97d7fbb97ec09ac9a102bb90e5d5047bd0386e40dbf808bd4a402ed2c167"),
    ("OptiScaler/streamline/NvLowLatencyVk.dll", "2a77dc3e1c724b7eea5755be0ae7423752e79a2459fae72181a9f00e3507e5d6"),
    ("OptiScaler/streamline/nvngx_deepdvc.dll", "306556a9e64b90e9f94a6645c9425980a74a6ee47ae895bc10e3937edfa77419"),
    ("OptiScaler/streamline/nvngx_dlss.dll", "d00b5b0ab29c3ca101b70c3a5ecb3a01b7ef33766a3383a28a18623083e6123e"),
    ("OptiScaler/streamline/nvngx_dlssd.dll", "b49435ae346f227feafe7bbe937d88277ea0ee7323975ec06488f377fdb46cee"),
    ("OptiScaler/streamline/nvngx_dlssg.dll", "8d59d49b36410dd6b62fef2503a5871d347415bd85d943fa0848563a95dd50c7"),
    ("OptiScaler/streamline/sl.common.dll", "38eea3b4209afc455636ea372b5933d65fcc13becec6c84d101dcfc4d8648f75"),
    ("OptiScaler/streamline/sl.deepdvc.dll", "2d493dccfefdc0580deb85afc65e70ae36adf77c6dd3c745c60623d9b8ac54f9"),
    ("OptiScaler/streamline/sl.directsr.dll", "e3bbaf3e5eb906a63b3f00413c2d1c4c585ab3a2ee1946fcfa9ee2d804001c8e"),
    ("OptiScaler/streamline/sl.dlss.dll", "18871eea87c90345da97d8109faa81ea7d5840e8d99b51b55b0e46cfa177f84e"),
    ("OptiScaler/streamline/sl.dlss_d.dll", "8dff36fd063094eb1f659e8d4dcd52c7423859a9c4a3df3796084c48412d60ac"),
    ("OptiScaler/streamline/sl.dlss_g.dll", "3ed9538df724993bea8a050195a6a78b9c8c8a566d5b05ade477aab3c390e90f"),
    ("OptiScaler/streamline/sl.interposer.dll", "b1d7395aebd7b9722841d64dcf7433680020b6a8e421f851c16d5ba0c2182edf"),
    ("OptiScaler/streamline/sl.nis.dll", "f9f3873c00e2737b22df1bf7605d4fdc7978dbf2955df4e152c5b52aada13b79"),
    ("OptiScaler/streamline/sl.nvperf.dll", "dc5a820b97943c4d697a9ddec59b0dcde86ecadc093b401cf55980f7f89be43b"),
    ("OptiScaler/streamline/sl.pcl.dll", "5698c38e722318681f215c9fe68e45b9bedd51378acc699d8eee26e961e57770"),
    ("OptiScaler/streamline/sl.reflex.dll", "443577e869352436ff7ec8f4d9c90418d3e95368436ce219261e0f4f07a38122"),
];

/// Files of the 0.9.5 package this launcher installed before: they can still be removed.
const OLD_FILES: &[&str] = &[
    "plugins/MFGUnlocker.asi",
    "D3D12_Optiscaler/D3D12Core.dll",
    "libxess.dll",
    "libxess_dx11.dll",
    "libxess_fg.dll",
    "libxell.dll",
    "fakenvapi.dll",
    "fakenvapi.ini",
    "dlssg_to_fsr3_amd_is_better.dll",
    "amd_fidelityfx_dx12.dll",
    "amd_fidelityfx_upscaler_dx12.dll",
    "amd_fidelityfx_framegeneration_dx12.dll",
    "amd_fidelityfx_vk.dll",
    "amd_fidelityfx_upscaler_vk.dll",
    "amd_fidelityfx_framegeneration_vk.dll",
    "Licenses/DirectX_LICENSE.txt",
    "Licenses/XeSS_LICENSE.txt",
    "Licenses/FidelityFX_v1_LICENSE.md",
    "Licenses/FidelityFX_v2_LICENSE.md",
];

/// What the launcher starts OptiScaler with, from the PC its starting settings come from.
const START: &[(&str, &str, &str)] = &[
    ("Upscalers", "Dx12Upscaler", "FSR 4.1.1 HLX"),
    ("FrameGen", "Enabled", "true"),
    ("FrameGen", "FGInput", "upscaler"),
    ("Reprojection", "FillMode", "soft"),
    ("Reprojection", "EdgeBlend", "crossfade"),
    ("Menu", "FpsScale", "1.300000"),
    ("Menu", "FpsOverlayType", "6"),
    ("Menu", "FpsOverlayCompactLabels", "true"),
    ("Menu", "FpsOverlayUpdateInterval", "500.000000"),
    ("Menu", "FpsOverlayAlpha", "1.000000"),
    ("Menu", "FpsOverlayLabelColor", "0xff9c00"),
    ("Menu", "FpsOverlayGraphColor", "0xff9c00"),
    ("Menu", "FpsOverlayShadow", "2"),
    ("Menu", "FpsOverlayShadowStrength", "0.500000"),
    ("Menu", "FpsOverlayRounding", "0.000000"),
    ("fakenvapi", "ForceReflex", "1"),
    ("fakenvapi", "LowLatencyOutput", "4"),
    ("Sharpness", "Shader", "baba"),
    ("Sharpness", "OverrideSharpness", "true"),
    ("Sharpness", "Sharpness", "0.468000"),
    ("CAS", "Enabled", "true"),
];
/// Frame generation by card: NVIDIA's with the multiplier plugin, FSR's on the others.
const START_NVIDIA: &[(&str, &str, &str)] = &[
    ("FrameGen", "FGOutput", "dlssg"),
    ("FrameGen", "FGNvngxReplacement", "MFGUnlocker"),
    ("DLSSG", "InterpolationCount", "5"),
];
const START_OTHER: &[(&str, &str, &str)] = &[("FrameGen", "FGOutput", "fsrfg")];
/// GeForce without RT cores (GTX 16 and 10): `(section, key, what it had, what it gets, the
/// [`GTX_PRESET`] that brought the row)`. DLSS frame generation cannot run there, yet with it about
/// 700 MB more of a GTX 1650's 4 GB were held and every frame ended in `eWarnOutOfVRAM`.
/// The first preset also took the upscaler to `ffx`. Measured alone, without frame generation, that
/// saves no memory there and makes the whole frame 11-18 ms longer than FSR 4.1.1 HLX (GTX 1650, one
/// scene, 73-78 ms against 91-94; the game's other passes slow down with it), so the second takes it back.
const START_GTX: &[(&str, &str, &str, &str, u32)] = &[
    ("Upscalers", "Dx12Upscaler", "ffx", "FSR 4.1.1 HLX", 2),
    ("FrameGen", "Enabled", "true", "false", 1),
    ("FrameGen", "FGInput", "upscaler", "nofg", 1),
    ("FrameGen", "FGOutput", "dlssg", "nofg", 1),
    ("FrameGen", "FGNvngxReplacement", "MFGUnlocker", "None", 1),
];
/// Raised when these change and everyone should get them once.
const PRESET: u32 = 1;
/// Raised when [`START_GTX`] changes: installs made before get its new rows once.
const GTX_PRESET: u32 = 2;

/// The card OptiScaler is set up for.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Card {
    Rtx,
    Gtx,
    Other,
}

impl Card {
    pub fn detect() -> Self {
        let hardware = crate::hardware::detect();
        match (hardware.is_nvidia(), hardware.needs_software_rt()) {
            (true, true) => Self::Gtx,
            (true, false) => Self::Rtx,
            _ => Self::Other,
        }
    }
}

fn start_ini(text: String, card: Card) -> Result<String> {
    let text = START
        .iter()
        .chain(if card == Card::Other { START_OTHER } else { START_NVIDIA })
        .try_fold(text, |text, (section, key, value)| ini_set(&text, section, key, value))?;
    if card == Card::Gtx { gtx_ini(text, 0) } else { Ok(text) }
}

/// Turns the options of [`START_GTX`] newer than preset `had` from the launcher's own values; one the
/// player changed stays, and one an earlier preset gave is not given again.
fn gtx_ini(text: String, had: u32) -> Result<String> {
    START_GTX.iter().filter(|row| row.4 > had).try_fold(text, |text, (section, key, given, value, _)| {
        match ini_find(&text, section, key) {
            Some((_, now)) if now.eq_ignore_ascii_case(given) => ini_set(&text, section, key, value),
            _ => Ok(text),
        }
    })
}

/// An install from before [`START_GTX`] gets it once; the ini before it is kept beside.
fn relieve_gtx(root: &Path) -> Result<bool> {
    let Some(mut manifest) = read_manifest(root)? else {
        return Ok(false);
    };
    if manifest.version != VERSION || manifest.preset < PRESET || manifest.gtx_preset >= GTX_PRESET {
        return Ok(false);
    }
    let path = root.join(INI);
    let text = fs::read_to_string(&path).context("Reading OptiScaler.ini")?;
    let edited = gtx_ini(text.clone(), manifest.gtx_preset)?;
    let changed = edited != text;
    if changed {
        atomic_write(&root.join("OptiScaler.before-gtx.ini"), text.as_bytes())?;
        atomic_write(&path, edited.as_bytes())?;
    }
    manifest.gtx_preset = GTX_PRESET;
    atomic_write(&root.join(MANIFEST), &serde_json::to_vec_pretty(&manifest)?)?;
    Ok(changed)
}

/// Whether DLSS frame generation is on where the card cannot do it (OptiScaler's own menu offers it there
/// all the same), for the player to be told before the game starts. With it, through MFG Unlocker, a
/// GTX 1650 showed 1.4 pictures a second in the scene it draws at 20 without. Only read here: what the
/// player saved in that menu stays as it is.
pub fn hopeless_dlssg(root: &Path) -> Result<bool> {
    if read_manifest(root)?.is_none() || Card::detect() != Card::Gtx {
        return Ok(false);
    }
    Ok(dlssg_on(&fs::read_to_string(root.join(INI)).context("Reading OptiScaler.ini")?))
}

fn dlssg_on(text: &str) -> bool {
    let is = |key: &str, value: &str| ini_find(text, "FrameGen", key).is_some_and(|(_, now)| now.eq_ignore_ascii_case(value));
    is("Enabled", "true") && is("FGOutput", "dlssg")
}

/// The values offered in the launcher: `(section, key, allowed)`.
const OPTIONS: &[(&str, &str, &[&str])] = &[
    ("Upscalers", "Dx12Upscaler", &["auto", "xess", "fsr21", "fsr22", "ffx", "dlss", "FSR 4.1.1 HLX", "DLSS 3.7 HLX", "DittoSR"]),
    ("FrameGen", "Enabled", &["auto", "true", "false"]),
    ("FrameGen", "FGInput", &["auto", "nofg", "upscaler", "fsrfg", "dlssg", "nvngxfg", "fsrfg30", "xefg"]),
    ("FrameGen", "FGOutput", &["auto", "nofg", "fsrfg", "xefg", "dlssg"]),
    ("FrameGen", "FGNvngxReplacement", &["auto", "None", "MFGUnlocker", "Arturs"]),
    ("Menu", "ShowFps", &["auto", "true", "false"]),
    ("Menu", "DisableSplash", &["auto", "true", "false"]),
];

#[derive(Debug, Deserialize, Serialize)]
struct Manifest {
    /// The package; records of 0.9.5 have none.
    #[serde(default)]
    version: String,
    proxy: String,
    asi: bool,
    /// Installed files, relative to the engine folder.
    files: Vec<String>,
    /// Files that were there before and wait beside under `BACKUP`.
    backups: Vec<String>,
    /// The starting settings its OptiScaler.ini was given ([`PRESET`]).
    #[serde(default)]
    preset: u32,
    /// The settings for cards without RT cores it was given ([`GTX_PRESET`]).
    #[serde(default)]
    gtx_preset: u32,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Status {
    version: &'static str,
    size: u64,
    /// The archive, where it was found on this PC.
    archive: Option<PathBuf>,
    downloadable: bool,
    /// An older package is installed.
    outdated: bool,
    installed: bool,
    proxy: Option<String>,
    asi: bool,
    /// Installed files that are gone (an antivirus, a reinstalled engine).
    missing: Vec<String>,
    options: BTreeMap<String, String>,
}

#[derive(Clone, Serialize)]
struct Progress {
    message: &'static str,
    bytes: u64,
    total: u64,
}

fn read_manifest(root: &Path) -> Result<Option<Manifest>> {
    let bytes = match fs::read(root.join(MANIFEST)) {
        Ok(bytes) => bytes,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error).context("Reading the OptiScaler install record"),
    };
    let manifest: Manifest = serde_json::from_slice(&bytes).context("Reading the OptiScaler install record")?;
    // The record decides what is deleted: take only names this module can have written.
    let known = |name: &String| {
        PROXIES.contains(&name.as_str())
            || OLD_FILES.contains(&name.as_str())
            || FILES.iter().chain(RTX_FILES).any(|(file, _)| file == name)
    };
    ensure!(
        known(&manifest.proxy) && manifest.files.iter().all(known) && manifest.backups.iter().all(known),
        "The OptiScaler install record is damaged"
    );
    Ok(Some(manifest))
}

/// The archive beside the launcher or among the player's downloads.
fn find_archive() -> Option<PathBuf> {
    let beside = std::env::current_exe().ok().and_then(|exe| exe.parent().map(Path::to_owned));
    let downloads = std::env::var_os("USERPROFILE").map(|home| PathBuf::from(home).join("Downloads"));
    [beside, downloads]
        .into_iter()
        .flatten()
        .map(|dir| dir.join(ARCHIVE_NAME))
        .find(|path| path.metadata().is_ok_and(|file| file.len() == ARCHIVE_SIZE))
}

/// After the package's own setup was run here, the DLL lies under the name chosen there: the
/// record follows it.
fn follow_setup(root: &Path, core_sha: &str) -> Result<Option<Manifest>> {
    let Some(mut manifest) = read_manifest(root)? else {
        return Ok(None);
    };
    if !root.join(&manifest.proxy).exists()
        && let Some(now) = PROXIES.iter().find(|name| hash_file(&root.join(name)).is_ok_and(|sha| sha == core_sha))
    {
        for name in &mut manifest.files {
            if *name == manifest.proxy {
                *name = (*now).to_owned();
            }
        }
        manifest.proxy = (*now).to_owned();
        atomic_write(&root.join(MANIFEST), &serde_json::to_vec_pretty(&manifest)?)?;
    }
    Ok(Some(manifest))
}

pub fn status(root: &Path) -> Result<Status> {
    let manifest = follow_setup(root, FILES[0].1)?;
    // What an earlier launcher left out of this package counts as missing too.
    let left_out = FILES[1..].iter().map(|(name, _)| *name);
    let missing = manifest
        .iter()
        .flat_map(|m| m.files.iter().map(String::as_str).chain(left_out.clone().filter(|name| !m.files.iter().any(|f| f == name))))
        .filter(|name| !root.join(name).is_file())
        .map(str::to_owned)
        .collect();
    let text = if manifest.is_some() { fs::read_to_string(root.join(INI)).unwrap_or_default() } else { String::new() };
    let options = OPTIONS
        .iter()
        .filter_map(|(section, key, allowed)| {
            let value = ini_find(&text, section, key)?.1;
            // OptiScaler's own menu writes the same words with other capitals.
            let value = allowed.iter().find(|word| word.eq_ignore_ascii_case(&value)).map_or(value, |word| (*word).to_owned());
            Some((format!("{section}.{key}"), value))
        })
        .collect();
    Ok(Status {
        version: VERSION,
        size: ARCHIVE_SIZE,
        archive: find_archive(),
        downloadable: URL.is_some(),
        outdated: manifest.as_ref().is_some_and(|m| m.version != VERSION),
        installed: manifest.is_some(),
        proxy: manifest.as_ref().map(|m| m.proxy.clone()),
        asi: manifest.as_ref().is_some_and(|m| m.asi),
        missing,
        options,
    })
}

/// `(line number, value)` of `key` in `[section]`.
fn ini_find(text: &str, section: &str, key: &str) -> Option<(usize, String)> {
    let mut inside = false;
    for (i, line) in text.lines().enumerate() {
        let line = line.trim();
        if line.starts_with(';') {
            continue;
        }
        if let Some(name) = line.strip_prefix('[').and_then(|l| l.strip_suffix(']')) {
            inside = name.eq_ignore_ascii_case(section);
        } else if inside
            && let Some((k, v)) = line.split_once('=')
            && k.trim().eq_ignore_ascii_case(key)
        {
            return Some((i, v.trim().to_owned()));
        }
    }
    None
}

fn ini_set(text: &str, section: &str, key: &str, value: &str) -> Result<String> {
    let (at, _) = ini_find(text, section, key).with_context(|| format!("OptiScaler.ini has no {section}.{key}"))?;
    let newline = if text.contains("\r\n") { "\r\n" } else { "\n" };
    let line = format!("{key} = {value}");
    let mut lines: Vec<&str> = text.lines().collect();
    lines[at] = &line;
    Ok(lines.join(newline) + newline)
}

pub fn set_option(root: &Path, name: &str, value: &str) -> Result<Status> {
    ensure!(read_manifest(root)?.is_some(), "OptiScaler is not installed");
    let (section, key, _) = OPTIONS
        .iter()
        .find(|(section, key, allowed)| name == format!("{section}.{key}") && allowed.contains(&value))
        .context("Unknown OptiScaler option")?;
    let path = root.join(INI);
    let text = fs::read_to_string(&path).context("Reading OptiScaler.ini")?;
    atomic_write(&path, ini_set(&text, section, key, value)?.as_bytes())?;
    status(root)
}

fn hash_file(path: &Path) -> Result<String> {
    let mut hash = Sha256::new();
    let mut file = File::open(path).with_context(|| format!("Opening {}", path.display()))?;
    std::io::copy(&mut file, &mut hash)?;
    Ok(format!("{:x}", hash.finalize()))
}

fn emit(app: &AppHandle, message: &'static str, bytes: u64) {
    let _ = app.emit("optiscaler-progress", Progress { message, bytes, total: ARCHIVE_SIZE });
}

fn download(app: &AppHandle, to: &Path) -> Result<()> {
    let mut response = reqwest::blocking::Client::builder()
        .https_only(true)
        .connect_timeout(Duration::from_secs(15))
        .timeout(Duration::from_secs(1800))
        .user_agent("TENSOR-Launcher")
        .build()?
        .get(URL.context("Choose the OptiScaler archive on this PC")?)
        .send()
        .and_then(|r| r.error_for_status())
        .context("Downloading OptiScaler")?;
    let mut file = File::create(to)?;
    let mut buffer = vec![0u8; 128 * 1024];
    let (mut bytes, mut shown) = (0u64, 0u64);
    loop {
        let read = response.read(&mut buffer).context("Downloading OptiScaler")?;
        if read == 0 {
            return Ok(());
        }
        bytes += read as u64;
        ensure!(bytes <= ARCHIVE_SIZE, "The OptiScaler download is larger than expected");
        file.write_all(&buffer[..read])?;
        if bytes - shown > 1 << 20 {
            shown = bytes;
            emit(app, "Downloading", bytes);
        }
    }
}

/// Windows' own bsdtar reads RAR. The archive is the pinned one, so its paths are known.
fn unpack(archive: &Path, to: &Path) -> Result<()> {
    ensure!(hash_file(archive)? == ARCHIVE_SHA, "This is not the expected OptiScaler archive (SHA-256 mismatch)");
    let tar = PathBuf::from(std::env::var_os("SystemRoot").context("Missing SystemRoot")?)
        .join("System32")
        .join("tar.exe");
    let members = FILES.iter().chain(RTX_FILES).map(|(name, _)| format!("{FOLDER}/{name}"));
    let done = command(tar).arg("-xf").arg(archive).arg("-C").arg(to).args(members).output().context("Starting tar.exe")?;
    ensure!(
        done.status.success(),
        "Unpacking OptiScaler failed: {}",
        String::from_utf8_lossy(&done.stderr).trim()
    );
    Ok(())
}

/// Sets OptiScaler up without being asked: once per engine folder, when its archive is at hand.
/// Returns whether anything was done.
pub fn setup(app: &AppHandle, root: &Path) -> Result<bool> {
    let now = status(root)?;
    let card = Card::detect();
    if read_manifest(root)?.is_some_and(|m| m.preset >= PRESET) {
        if card == Card::Gtx {
            relieve_gtx(root)?;
        }
        return Ok(false);
    }
    if now.archive.is_none() {
        return Ok(false);
    }
    install(app, root, PROXIES[0], card == Card::Rtx, None)?;
    Ok(true)
}

/// Installs from `local` (an already downloaded archive) or from the network.
pub fn install(app: &AppHandle, root: &Path, proxy: &str, asi: bool, local: Option<&Path>) -> Result<Status> {
    ensure!(PROXIES.contains(&proxy), "Choose a supported proxy DLL");
    let work = tempfile::tempdir_in(root).context("Writing to the engine folder")?;
    let archive = match local.map(Path::to_owned).or_else(find_archive) {
        Some(path) => path,
        None => {
            emit(app, "Downloading", 0);
            let path = work.path().join("optiscaler.rar");
            download(app, &path)?;
            path
        }
    };
    emit(app, "Installing", ARCHIVE_SIZE);
    let out = work.path().join("files");
    fs::create_dir(&out)?;
    unpack(&archive, &out)?;
    place(root, &out.join(FOLDER), proxy, asi, Card::detect(), true)?;
    status(root)
}

fn place(root: &Path, source: &Path, proxy: &str, asi: bool, card: Card, check: bool) -> Result<()> {
    let chosen: Vec<_> = FILES.iter().chain(if asi { RTX_FILES } else { &[] }).collect();
    if check {
        for (name, sha) in &chosen {
            ensure!(hash_file(&source.join(name))? == *sha, "SHA-256 mismatch for {name}");
        }
    }
    // A reinstall starts from a clean folder; the player's OptiScaler.ini is carried over,
    // except from another version, whose options have other names.
    let before = read_manifest(root)?.filter(|m| m.version == VERSION);
    let given = before.as_ref().is_some_and(|m| m.preset >= PRESET);
    let gtx_before = before.as_ref().map_or(0, |m| m.gtx_preset);
    // A fresh start for a GTX has START_GTX in it already.
    let gtx_preset = if card == Card::Gtx && !given { GTX_PRESET } else { gtx_before };
    let own_ini = before.and_then(|_| fs::read_to_string(root.join(INI)).ok());
    if let Some(own) = own_ini.as_ref().filter(|_| !given) {
        atomic_write(&root.join("OptiScaler.before-preset.ini"), own.as_bytes())?;
    }
    uninstall(root)?;

    let target = |name: &str| if name == CORE { proxy.to_owned() } else { name.to_owned() };
    let files: Vec<String> = chosen.iter().map(|(name, _)| target(name)).collect();
    // A file that is already the package's (its own setup was run here) is no original to keep.
    let backups: Vec<String> = chosen
        .iter()
        .map(|(name, sha)| (target(name), *sha))
        .filter(|(name, sha)| root.join(name).exists() && !hash_file(&root.join(name)).is_ok_and(|own| own == *sha))
        .map(|(name, _)| name)
        .collect();
    for name in &backups {
        ensure!(!root.join(format!("{name}{BACKUP}")).exists(), "An older backup of {name} is in the way");
    }
    // The record goes first: a copy that fails half-way can still be undone.
    let manifest = Manifest { version: VERSION.into(), proxy: proxy.into(), asi, files, backups, preset: PRESET, gtx_preset };
    atomic_write(&root.join(MANIFEST), &serde_json::to_vec_pretty(&manifest)?)?;
    let copied = (|| -> Result<()> {
        for name in &manifest.backups {
            fs::rename(root.join(name), root.join(format!("{name}{BACKUP}")))?;
        }
        for (name, _) in &chosen {
            let to = root.join(target(name));
            fs::create_dir_all(to.parent().context("Missing parent folder")?)?;
            if *name == INI {
                let text = match &own_ini {
                    Some(text) => text.clone(),
                    None => fs::read_to_string(source.join(name))?,
                };
                let text = if given { text } else { start_ini(text, card)? };
                let text = ini_set(&text, "Plugins", "LoadAsiPlugins", if asi { "true" } else { "false" })?;
                atomic_write(&to, text.as_bytes())?;
            } else {
                fs::copy(source.join(name), &to).with_context(|| format!("Installing {name}"))?;
            }
        }
        Ok(())
    })();
    if let Err(error) = copied {
        if let Err(undo) = uninstall(root) {
            bail!("{error:#}. Undoing the install also failed: {undo:#}");
        }
        return Err(error);
    }
    Ok(())
}

pub fn uninstall(root: &Path) -> Result<()> {
    let Some(manifest) = read_manifest(root)? else {
        return Ok(());
    };
    for name in &manifest.files {
        // Interrupted before this file was backed up: what lies there is still the original.
        if manifest.backups.contains(name) && !root.join(format!("{name}{BACKUP}")).exists() {
            continue;
        }
        match fs::remove_file(root.join(name)) {
            Err(error) if error.kind() != std::io::ErrorKind::NotFound => {
                return Err(error).with_context(|| format!("Removing {name}"));
            }
            _ => {}
        }
    }
    for name in &manifest.backups {
        let backup = root.join(format!("{name}{BACKUP}"));
        if backup.exists() {
            fs::rename(&backup, root.join(name)).with_context(|| format!("Restoring {name}"))?;
        }
    }
    // Only empty folders go; anything the player added stays.
    for dir in [
        "D3D12_Optiscaler", "Licenses", "plugins", "OptiScaler/D3D12_OptiScaler", "OptiScaler/plugins",
        "OptiScaler/streamline", "OptiScaler/custom/FSR 4.1.1 HLX/FFX", "OptiScaler/custom/FSR 4.1.1 HLX",
        "OptiScaler/custom/DLSS 3.7 HLX/DLSS", "OptiScaler/custom/DLSS 3.7 HLX", "OptiScaler/custom/DittoSR/FFX",
        "OptiScaler/custom/DittoSR", "OptiScaler/custom", "OptiScaler",
    ] {
        let _ = fs::remove_dir(root.join(dir));
    }
    fs::remove_file(root.join(MANIFEST))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    const TEXT: &str = "; FGInput=comment\r\n[FrameGen]\r\nEnabled=true\r\nFGInput=auto\r\nFGOutput=auto\r\n[FSRFG]\r\nEnabled=auto\r\n[Upscalers]\r\nDx12Upscaler = auto\r\n[Plugins]\r\nLoadAsiPlugins=true\r\n";

    /// [`TEXT`] with every option the starting settings name.
    fn ini() -> String {
        START.iter().chain(START_NVIDIA).chain(START_OTHER).fold(TEXT.to_owned(), |text, (section, key, _)| {
            if ini_find(&text, section, key).is_some() { text } else { format!("{text}[{section}]\r\n{key} = auto\r\n") }
        })
    }

    fn package(dir: &Path) {
        for (name, _) in FILES.iter().chain(RTX_FILES) {
            let path = dir.join(name);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, if *name == INI { ini() } else { (*name).to_owned() }).unwrap();
        }
    }

    fn listing(dir: &Path) -> Vec<String> {
        let mut names: Vec<_> = fs::read_dir(dir)
            .unwrap()
            .map(|e| e.unwrap().file_name().to_string_lossy().into_owned())
            .collect();
        names.sort();
        names
    }

    #[test]
    fn ini_edits_touch_one_line_of_the_right_section() {
        let edited = ini_set(TEXT, "FrameGen", "Enabled", "false").unwrap();
        assert_eq!(edited, TEXT.replace("Enabled=true", "Enabled = false"));
        assert_eq!(ini_find(&edited, "FSRFG", "Enabled").unwrap().1, "auto");
        assert!(ini_set(TEXT, "FrameGen", "Missing", "1").is_err());
    }

    #[test]
    fn install_then_remove_leaves_the_engine_folder_as_it_was() {
        let temp = tempfile::tempdir().unwrap();
        let (root, source) = (temp.path().join("engine"), temp.path().join("package"));
        fs::create_dir_all(root.join("plugins")).unwrap();
        package(&source);
        fs::write(root.join("aura.exe"), "engine").unwrap();
        fs::write(root.join("dxgi.dll"), "someone else's").unwrap();
        fs::write(root.join("plugins/mine.asi"), "mine").unwrap();
        let before = listing(&root);

        place(&root, &source, "dxgi.dll", false, Card::Other, false).unwrap();
        assert_eq!(fs::read_to_string(root.join("dxgi.dll")).unwrap(), CORE);
        assert!(!root.join(CORE).exists() && !root.join(RTX_FILES[0].0).exists());
        assert_eq!(status(&root).unwrap().options["FrameGen.FGInput"], "upscaler");
        assert!(fs::read_to_string(root.join(INI)).unwrap().contains("LoadAsiPlugins = false"));

        // Another proxy and the plugin: the player's own ini values survive.
        set_option(&root, "FrameGen.Enabled", "false").unwrap();
        assert!(set_option(&root, "FrameGen.Enabled", "1\n[x]").is_err());
        place(&root, &source, "winmm.dll", true, Card::Rtx, false).unwrap();
        assert_eq!(fs::read_to_string(root.join("dxgi.dll")).unwrap(), "someone else's");
        let now = status(&root).unwrap();
        assert!(now.asi && now.missing.is_empty() && now.options["FrameGen.Enabled"] == "false");

        uninstall(&root).unwrap();
        assert_eq!(listing(&root), before);
        assert_eq!(listing(&root.join("plugins")), ["mine.asi"]);
    }

    #[test]
    fn the_starting_settings_come_once() {
        let temp = tempfile::tempdir().unwrap();
        let (root, source) = (temp.path().join("engine"), temp.path().join("package"));
        fs::create_dir_all(&root).unwrap();
        package(&source);
        place(&root, &source, "dxgi.dll", false, Card::Other, false).unwrap();
        // As an earlier launcher left it: no mark in the record, the player's own ini.
        let record = fs::read_to_string(root.join(MANIFEST)).unwrap().replace("\"preset\": 1", "\"preset\": 0");
        fs::write(root.join(MANIFEST), record).unwrap();
        set_option(&root, "Upscalers.Dx12Upscaler", "xess").unwrap();
        place(&root, &source, "d3d12.dll", true, Card::Rtx, false).unwrap();
        let options = status(&root).unwrap().options;
        assert_eq!((options["Upscalers.Dx12Upscaler"].as_str(), options["FrameGen.FGOutput"].as_str()), ("FSR 4.1.1 HLX", "dlssg"));
        let kept = fs::read_to_string(root.join("OptiScaler.before-preset.ini")).unwrap();
        assert_eq!(ini_find(&kept, "Upscalers", "Dx12Upscaler").unwrap().1, "xess");
        // From then on the player's choice stays, also as OptiScaler's menu spells it.
        let text = fs::read_to_string(root.join(INI)).unwrap();
        fs::write(root.join(INI), ini_set(&text, "FrameGen", "FGOutput", "FSRFG").unwrap()).unwrap();
        place(&root, &source, "d3d12.dll", true, Card::Rtx, false).unwrap();
        assert_eq!(status(&root).unwrap().options["FrameGen.FGOutput"], "fsrfg");
    }

    #[test]
    fn a_gtx_starts_without_frame_generation() {
        let temp = tempfile::tempdir().unwrap();
        let (root, source) = (temp.path().join("engine"), temp.path().join("package"));
        fs::create_dir_all(&root).unwrap();
        package(&source);
        place(&root, &source, "d3d12.dll", false, Card::Gtx, false).unwrap();
        let options = status(&root).unwrap().options;
        for (section, key, _, value, _) in START_GTX {
            assert_eq!(options[&format!("{section}.{key}")], *value);
        }
        // Turned on by hand afterwards, it stays on.
        set_option(&root, "FrameGen.Enabled", "true").unwrap();
        assert!(!relieve_gtx(&root).unwrap());
        assert_eq!(status(&root).unwrap().options["FrameGen.Enabled"], "true");
    }

    #[test]
    fn what_the_player_saved_in_optiscalers_menu_stays_on_a_gtx() {
        let temp = tempfile::tempdir().unwrap();
        let (root, source) = (temp.path().join("engine"), temp.path().join("package"));
        fs::create_dir_all(&root).unwrap();
        package(&source);
        place(&root, &source, "d3d12.dll", true, Card::Gtx, false).unwrap();
        // As OptiScaler's menu in the game leaves it.
        let saved = |on: &str, output: &str, unlocker: &str| {
            let text = fs::read_to_string(root.join(INI)).unwrap();
            let text = ini_set(&text, "FrameGen", "Enabled", on).unwrap();
            let text = ini_set(&text, "FrameGen", "FGOutput", output).unwrap();
            let text = ini_set(&text, "FrameGen", "FGNvngxReplacement", unlocker).unwrap();
            fs::write(root.join(INI), &text).unwrap();
            text
        };
        for (on, output, unlocker, warned) in [
            ("true", "DLSSG", "MFGUnlocker", true),
            ("false", "DLSSG", "MFGUnlocker", false),
            ("true", "fsrfg", "None", false),
        ] {
            let text = saved(on, output, unlocker);
            assert_eq!(dlssg_on(&text), warned);
            // What the launcher does with OptiScaler when it opens and before every start of the game.
            assert!(!relieve_gtx(&root).unwrap());
            hopeless_dlssg(&root).unwrap();
            assert_eq!(fs::read_to_string(root.join(INI)).unwrap(), text);
        }
    }

    #[test]
    fn an_older_gtx_install_is_relieved_once_and_keeps_the_players_choice() {
        let temp = tempfile::tempdir().unwrap();
        let (root, source) = (temp.path().join("engine"), temp.path().join("package"));
        fs::create_dir_all(&root).unwrap();
        package(&source);
        place(&root, &source, "d3d12.dll", true, Card::Rtx, false).unwrap();
        // As the launcher before wrote the record, and as OptiScaler's menu spells the values.
        let record = fs::read_to_string(root.join(MANIFEST)).unwrap().replace(",\n  \"gtx_preset\": 0", "");
        assert!(!record.contains("gtx_preset"));
        fs::write(root.join(MANIFEST), record).unwrap();
        let text = fs::read_to_string(root.join(INI)).unwrap();
        let text = ini_set(&text, "FrameGen", "FGOutput", "DLSSG").unwrap();
        fs::write(root.join(INI), ini_set(&text, "Upscalers", "Dx12Upscaler", "xess").unwrap()).unwrap();

        assert!(relieve_gtx(&root).unwrap());
        let options = status(&root).unwrap().options;
        assert_eq!((options["FrameGen.Enabled"].as_str(), options["FrameGen.FGOutput"].as_str()), ("false", "nofg"));
        assert_eq!(options["Upscalers.Dx12Upscaler"], "xess");
        let kept = fs::read_to_string(root.join("OptiScaler.before-gtx.ini")).unwrap();
        assert_eq!(ini_find(&kept, "FrameGen", "FGOutput").unwrap().1, "DLSSG");

        set_option(&root, "FrameGen.Enabled", "true").unwrap();
        assert!(!relieve_gtx(&root).unwrap());
        assert_eq!(status(&root).unwrap().options["FrameGen.Enabled"], "true");
    }

    #[test]
    fn the_first_gtx_presets_upscaler_is_taken_back_and_nothing_else() {
        let temp = tempfile::tempdir().unwrap();
        let (root, source) = (temp.path().join("engine"), temp.path().join("package"));
        fs::create_dir_all(&root).unwrap();
        package(&source);
        place(&root, &source, "d3d12.dll", false, Card::Gtx, false).unwrap();
        let record = fs::read_to_string(root.join(MANIFEST)).unwrap();
        fs::write(root.join(MANIFEST), record.replace("\"gtx_preset\": 2", "\"gtx_preset\": 1")).unwrap();
        set_option(&root, "Upscalers.Dx12Upscaler", "ffx").unwrap();
        // Turned on by the player after the first preset had turned it off.
        set_option(&root, "FrameGen.Enabled", "true").unwrap();

        assert!(relieve_gtx(&root).unwrap());
        let options = status(&root).unwrap().options;
        assert_eq!(options["Upscalers.Dx12Upscaler"], "FSR 4.1.1 HLX");
        assert_eq!(options["FrameGen.Enabled"], "true");

        // Chosen by hand from here on, it stays.
        set_option(&root, "Upscalers.Dx12Upscaler", "ffx").unwrap();
        assert!(!relieve_gtx(&root).unwrap());
        assert_eq!(status(&root).unwrap().options["Upscalers.Dx12Upscaler"], "ffx");
    }

    #[test]
    fn a_failed_copy_is_rolled_back() {
        let temp = tempfile::tempdir().unwrap();
        let (root, source) = (temp.path().join("engine"), temp.path().join("package"));
        fs::create_dir_all(&root).unwrap();
        package(&source);
        fs::remove_file(source.join("OptiScaler/libxell.dll")).unwrap();
        fs::write(root.join("dxgi.dll"), "original").unwrap();
        assert!(place(&root, &source, "dxgi.dll", true, Card::Rtx, false).is_err());
        assert_eq!(listing(&root), ["dxgi.dll"]);
        assert_eq!(fs::read_to_string(root.join("dxgi.dll")).unwrap(), "original");
    }

    #[test]
    fn the_package_before_is_replaced_whole() {
        let temp = tempfile::tempdir().unwrap();
        let (root, source) = (temp.path().join("engine"), temp.path().join("package"));
        fs::create_dir_all(root.join("plugins")).unwrap();
        package(&source);
        for name in ["dxgi.dll", INI, "libxess.dll", "plugins/MFGUnlocker.asi"] {
            fs::write(root.join(name), "old").unwrap();
        }
        fs::write(root.join("libxess.dll.tensor-backup"), "the engine's").unwrap();
        let record = r#"{"proxy":"dxgi.dll","asi":true,"files":["dxgi.dll","OptiScaler.ini","libxess.dll","plugins/MFGUnlocker.asi"],"backups":["libxess.dll"]}"#;
        fs::write(root.join(MANIFEST), record).unwrap();
        assert!(status(&root).unwrap().outdated);

        place(&root, &source, "dxgi.dll", false, Card::Other, false).unwrap();
        assert_eq!(fs::read_to_string(root.join("libxess.dll")).unwrap(), "the engine's");
        assert!(!root.join("plugins").exists() && !status(&root).unwrap().outdated);
        uninstall(&root).unwrap();
        assert_eq!(listing(&root), ["libxess.dll"]);
    }

    #[test]
    fn the_record_follows_the_packages_own_setup() {
        let temp = tempfile::tempdir().unwrap();
        let (root, source) = (temp.path().join("engine"), temp.path().join("package"));
        fs::create_dir_all(&root).unwrap();
        package(&source);
        place(&root, &source, "dxgi.dll", false, Card::Other, false).unwrap();
        let sha = hash_file(&root.join("dxgi.dll")).unwrap();
        fs::rename(root.join("dxgi.dll"), root.join("d3d12.dll")).unwrap();
        assert_eq!(follow_setup(&root, &sha).unwrap().unwrap().proxy, "d3d12.dll");
        assert!(status(&root).unwrap().missing.is_empty());
        fs::remove_file(root.join("OptiScaler/custom/DittoSR/FFX/nvngx.dll")).unwrap();
        assert_eq!(status(&root).unwrap().missing.len(), 1);
        uninstall(&root).unwrap();
        assert!(listing(&root).is_empty());
    }

    #[test]
    fn a_tampered_record_cannot_delete_other_files() {
        let temp = tempfile::tempdir().unwrap();
        let record = r#"{"proxy":"dxgi.dll","asi":false,"files":["../saves"],"backups":[]}"#;
        fs::write(temp.path().join(MANIFEST), record).unwrap();
        assert!(uninstall(temp.path()).is_err());
    }

    /// Runs on the real archive when `TENSOR_OPTISCALER_RAR` gives its path.
    #[test]
    fn the_real_archive_matches_every_pin() {
        let Some(path) = std::env::var_os("TENSOR_OPTISCALER_RAR").map(PathBuf::from) else {
            return;
        };
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path().join("engine");
        fs::create_dir(&root).unwrap();
        unpack(&path, temp.path()).unwrap();
        place(&root, &temp.path().join(FOLDER), "dxgi.dll", true, Card::Rtx, true).unwrap();
        let now = status(&root).unwrap();
        assert_eq!(now.options.len(), OPTIONS.len());
        assert_eq!(now.options["FrameGen.FGOutput"], "dlssg");
        assert_eq!(now.options["Upscalers.Dx12Upscaler"], "FSR 4.1.1 HLX");
        uninstall(&root).unwrap();
        assert!(listing(&root).is_empty());
    }
}
