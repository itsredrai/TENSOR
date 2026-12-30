use std::{
    fs::{self, File, OpenOptions},
    io::{BufRead, BufReader, Read, Seek, SeekFrom, Write},
    path::{Path, PathBuf},
    process::{Child, Command, ExitStatus, Stdio},
    sync::{Arc, Mutex, mpsc},
    thread,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

use anyhow::{Context, Result, ensure};
use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Emitter, Manager};

use crate::{
    boost, character,
    config::{self, Config, GAME_EXE},
    extras, game_window,
    settings::{self, DEFAULT, SETTINGS, Values},
    trophies, versions,
};

#[derive(Clone, Copy, Debug, Deserialize, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Kind {
    Play,
    Shaders,
    Profile,
}

impl Kind {
    fn label(self) -> &'static str {
        match self {
            Self::Play => "Play",
            Self::Shaders => "Prepare Shaders",
            Self::Profile => "NVIDIA Shader Profile",
        }
    }
}

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
struct Status {
    kind: Kind,
    active: bool,
    message: String,
    done: Option<u64>,
    total: Option<u64>,
    failed: bool,
}

#[derive(Serialize, Clone)]
pub struct Line {
    pub source: &'static str,
    pub text: String,
}

#[derive(Default)]
struct Active {
    kind: Option<Kind>,
    child: Option<Child>,
    cancelled: bool,
}

#[derive(Clone, Default)]
pub struct Runner {
    active: Arc<Mutex<Active>>,
}

pub fn command(path: impl AsRef<std::ffi::OsStr>) -> Command {
    let mut command = Command::new(path);
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        command.creation_flags(0x0800_0000); // CREATE_NO_WINDOW
    }
    command
}

fn ps_single_quote(text: &str) -> String {
    format!("'{}'", text.replace('\'', "''"))
}

/// A declined UAC prompt exits 1223 (ERROR_CANCELLED), not `exit $null` (0).
#[cfg(windows)]
pub(crate) fn run_nvprofile_elevated(exe: &Path, root: &Path) -> bool {
    let script = format!(
        "try {{ $p = Start-Process -FilePath {} -ArgumentList 'nvprofile' -WorkingDirectory {} -Verb RunAs -WindowStyle Hidden -Wait -PassThru -ErrorAction Stop }} catch {{ exit 1223 }}; if (-not $p) {{ exit 1223 }}; exit $p.ExitCode",
        ps_single_quote(&exe.to_string_lossy()),
        ps_single_quote(&root.to_string_lossy()),
    );
    command("powershell.exe")
        .args(["-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-Command", &script])
        .status()
        .is_ok_and(|s| s.success() || s.code() == Some(3))
}

#[cfg(not(windows))]
pub(crate) fn run_nvprofile_elevated(_exe: &Path, _root: &Path) -> bool {
    false
}

/// Says so when OptiScaler is set to a frame generation this card cannot do ([`crate::optiscaler::hopeless_dlssg`]).
fn warn_dlssg(root: &Path, output: &mut Output) {
    match crate::optiscaler::hopeless_dlssg(root) {
        Ok(true) => output.note("DLSS frame generation is on in OptiScaler. This card cannot do it: expect 1 to 2 FPS."),
        Ok(false) => {}
        Err(error) => output.note(format!("OptiScaler settings not checked: {error:#}")),
    }
}

/// Warns in the launcher console before Play / Prepare Shaders when foreign
/// files (such as Victory/ReVictory or LarpCity shader packs) are mixed into
/// AURA's `shader-replace/` folder.
fn warn_foreign_shaders(config: &Config, root: &Path, output: &mut Output) {
    let Some(dir) = crate::pcsetup::resolve_shader_replace_dir(config, root) else {
        return;
    };
    let audit = crate::pcsetup::audit_shader_replace(&dir);
    if audit.foreign_files.is_empty() {
        return;
    }
    let marker = if audit.has_victory_marker {
        " (Victory / ReVictory shader pack detected)"
    } else {
        ""
    };
    // (That is not offered for a folder the player chose.)
    let ours = config.paths.shader_replace.as_os_str().is_empty();
    let clean = if ours { " Open PC Setup -> Remove foreign shaders to clean it." } else { "" };
    output.note(&format!(
        "Warning: found {} foreign file(s) in shader-replace{marker} — foreign shader packs can cause missing pipelines or a black 3D world.{clean}",
        audit.foreign_files.len(),
    ));
}

/// Silently ensures the NVIDIA driver shader-heap profile is registered for
/// the engine before launching Play; prompts UAC once only when exit code 2
/// indicates the profile needs administrator privileges to be created/updated.
fn ensure_nvprofile(exe: &Path, root: &Path, output: &mut Output) {
    let is_nvidia = crate::hardware::detect()
        .gpu
        .is_some_and(|gpu| gpu.to_ascii_lowercase().contains("nvidia"));
    if !is_nvidia || !exe.is_file() {
        return;
    }
    let Ok(status) = command(exe).current_dir(root).arg("nvprofile").status() else {
        return;
    };
    if status.code() == Some(2) {
        output.message("Applying NVIDIA driver shader profile (UAC prompt)…");
        output.note("NVIDIA driver shader heap profile needs one-time administrator approval.");
        if run_nvprofile_elevated(exe, root) {
            output.note("NVIDIA driver shader heap profile applied.");
        } else {
            output.note("Skipped NVIDIA driver shader heap profile (elevation canceled or failed); continuing launch.");
        }
    }
}

pub fn runtime_dir(exe: &Path) -> Result<PathBuf> {
    config::validate_path("larpExe", exe)?;
    Ok(exe
        .parent()
        .context("The LARP executable needs a parent directory")?
        .to_owned())
}

fn resolve_runtime_dir(root: &Path, game_dir: &Path, subdir: &str, marker: &str) -> Option<PathBuf> {
    [root.join(subdir), game_dir.join("bin").join(subdir)]
        .into_iter()
        .find(|dir| dir.join(marker).is_file())
}

fn resolve_mfg_unlocker(
    root: &Path,
    game_dir: &Path,
    launch: &config::LaunchOptions,
    streamline_present: bool,
) -> Result<Option<PathBuf>> {
    if !launch.use_mfg_unlocker || !streamline_present {
        return Ok(None);
    }
    if !launch.mfg_unlocker.as_os_str().is_empty() {
        config::validate_path("mfgUnlocker", &launch.mfg_unlocker)?;
        return Ok(Some(launch.mfg_unlocker.clone()));
    }
    Ok([
        root.join("mfg").join("MFGUnlocker.dll"),
        game_dir.join("bin").join("mfg").join("MFGUnlocker.dll"),
    ]
    .into_iter()
    .find(|file| file.is_file()))
}

/// The MFG Unlocker's overlay settings, beside the working directory.
const MFG_UI_INI: &str = "RTX40MFG-UI.ini";

/// `text` (an `RTX40MFG-UI.ini`) with `[Overlay] FirstLaunchMenuShown=1`, so
/// the unlocker does not open its menu over the game on the first start, or
/// `None` when it already says so. Users still open it with its hotkey.
fn mfg_menu_marked_seen(text: &str) -> Option<String> {
    let mut lines: Vec<String> = text.lines().map(str::to_owned).collect();
    let mut section = String::new();
    let mut overlay_end = None;
    for (i, line) in lines.iter_mut().enumerate() {
        let trimmed = line.trim();
        if trimmed.starts_with('[') {
            section = trimmed.to_ascii_lowercase();
            continue;
        }
        if section == "[overlay]" {
            overlay_end = Some(i + 1);
            if let Some((key, value)) = trimmed.split_once('=') {
                if key.trim().eq_ignore_ascii_case("FirstLaunchMenuShown") {
                    if value.trim() == "1" {
                        return None;
                    }
                    *line = "FirstLaunchMenuShown=1".to_owned();
                    return Some(lines.join("\r\n") + "\r\n");
                }
            }
        }
    }
    match overlay_end.or_else(|| lines.iter().position(|l| l.trim().eq_ignore_ascii_case("[overlay]")).map(|i| i + 1)) {
        Some(at) => lines.insert(at, "FirstLaunchMenuShown=1".to_owned()),
        None => {
            if lines.last().is_some_and(|l| !l.trim().is_empty()) {
                lines.push(String::new());
            }
            lines.push("[Overlay]".to_owned());
            lines.push("FirstLaunchMenuShown=1".to_owned());
        }
    }
    Some(lines.join("\r\n") + "\r\n")
}

/// The engine's own overlays (F9, F10) in the launcher's black and white.
const OVERLAY_THEME: &str = "obsidian;bg=#0a0a0a;bg-elevated=#111111;surface=#171717;surface-hover=#262626;border=#262626;border-strong=#525252;fg=#fafafa;fg-muted=#a3a3a3;fg-subtle=#737373;accent=#fafafa;ok=#fafafa;warn=#a3a3a3;danger=#fafafa";

/// What AURA's own launch script sets on every start. A variable of the player's wins.
const PIPELINE_WORKERS: &str = "LARP_PIPELINE_WORKERS";
const SMOOTH_DEFAULTS: &[(&str, &str)] = &[
    ("LARP_EVEN_PACE", "1"),
    ("LARP_HITCH_MS", "100"),
    ("LARP_D3D_BACKGROUND", "0"),
];
/// Cards under 7 GB sit in PCs with little RAM too: smaller texture blocks on the card, and in
/// RAM fewer returned streaming pages (256 MB by default) and unpacked streams (192 MB) kept.
const COMPACT_MEMORY: &[(&str, &str)] =
    &[("LARP_TEX_BLOCK_MB", "16"), ("LARP_ARENA_KEEP", "64"), ("LARP_INFLATE_CACHE_MB", "64")];
/// A log larger than this is begun anew with the next start.
const LOG_MOST: u64 = 8 << 20;
const RELEASE_DEFAULTS: &[(&str, &str)] = &[(PIPELINE_WORKERS, "8"), ("LARP_COMPILE_RAM_LOW_MB", "1024")];

/// The ray mode the game runs with where `asked` is saved. A GTX (`gtx`) has no RT cores and refuses the programs of
/// "light", which need ray queries (DXR 1.1): there all is "safe" but "full", which only the player chooses. The walks
/// of "full" cost a GTX 1660 a third of its frames (27 to 17 fps).
/// A card with cores for rays runs "light" as "hardware": in "light" every ray of the game misses, which leaves the rooms
/// dark, and all that the rays go through is built all the same.
fn ray_mode(asked: &str, gtx: bool) -> &str {
    match asked {
        "full" => "full",
        _ if gtx => "safe",
        "auto" | "light" => "hardware",
        _ => asked,
    }
}

/// Ray tracing without RT cores, as AURA's launch script sets it.
fn software_rt_env(mode: &str, interior_light: bool) -> Vec<(&'static str, &'static str)> {
    let mut env = vec![("LARP_SOFT_RT_MISS", "1")];
    // Keep translated material passes and initialize the primary gather outputs.
    // Unlike full, safe does not request voxel traversal or hardware ray tracing.
    if mode == "safe" {
        env.extend([("LARP_SOFT_RT", "1"), ("LARP_SOFT_RT_PRIMARY_GATHER_NEUTRAL", "1")]);
    }
    if mode == "full" {
        env.extend([
            ("LARP_SOFT_RT", "1"),
            ("LARP_SOFT_RT_PRIMARY_GATHER_NEUTRAL", "1"),
            ("LARP_SOFT_RT_VOXELS", "1"),
        ]);
    }
    if interior_light {
        env.extend([
            ("LARP_AMBIENT", "0.8"),
            ("LARP_AMBIENT_AIR", "1"),
            ("LARP_AMBIENT_ALPHA", "1"),
            ("LARP_AMBIENT_SPECULAR", "1"),
            ("LARP_AMBIENT_SPECULAR_FILL", "1"),
            ("LARP_AMBIENT_SKY", "0.8"),
            ("LARP_AMBIENT_CHROMA_SCRUB", "1"),
            ("LARP_MIRROR_AMBIENT", "1"),
        ]);
    } else {
        // (Left unset, the engine takes 0.8 and 1 by itself.)
        env.extend([("LARP_AMBIENT", "0"), ("LARP_MIRROR_AMBIENT", "0")]);
    }
    env
}

/// The `LARP_*` variables `prepare_command` sets (or leaves unset on purpose) from the
/// launcher's settings. The settings page's own launch keys (`SETTINGS` entries with an `env`,
/// such as `LARP_RESOLUTION`) are managed too, through [`is_managed_larp_env`].
const MANAGED_LARP_ENV_KEYS: &[&str] = &[
    "LARP_LOG",
    "LARP_GAME_DIR",
    "LARP_CACHE_DIR",
    "LARP_SHADER_REPLACE",
    "LARP_DATA_DIR",
    "LARP_DLSS_PATH",
    "LARP_FSR_PATH",
    "LARP_XESS_PATH",
    "LARP_STREAMLINE_DIR",
    "LARP_MNK_BINDINGS",
    "LARP_OVERLAY_THEME",
    "LARP_OVERLAY_LANG",
    "LARP_XESS_FG",
    "LARP_MFG_UNLOCKER",
    "LARP_DLSS_PRESET",
    "LARP_DLSS_INT8",
    "LARP_DLSS_INT8_DIR",
    "LARP_OWNED",
    "LARP_RT",
    "LARP_SUBRENDER_WORKERS",
    "LARP_LAZY_PIPELINES",
    "LARP_PERF_OVERLAY",
    "LARP_HIDE_PIPELINE_BANNER",
    "LARP_GAME_LANGUAGE",
    "LARP_ULTRAWIDE",
    "LARP_NO_TEARING",
    "LARP_VSYNC",
    "LARP_ASYNC_COMPUTE",
    "LARP_WEATHER_FIX",
    "LARP_DS_TRIGGERS",
    "LARP_DS_HAPTICS",
    "LARP_DS_TRIGGER_STRENGTH",
    "LARP_DS_LIGHTBAR",
    "LARP_MIP_BIAS",
    "LARP_KEPT_MIPS_MB",
    "LARP_DSTORAGE_CACHE_GB",
    "LARP_SOFT_RT",
    "LARP_SOFT_RT_MISS",
    "LARP_SOFT_RT_PRIMARY_GATHER_NEUTRAL",
    "LARP_SOFT_RT_VOXELS",
    "LARP_AMBIENT",
    "LARP_AMBIENT_AIR",
    "LARP_AMBIENT_ALPHA",
    "LARP_AMBIENT_SPECULAR",
    "LARP_AMBIENT_SPECULAR_FILL",
    "LARP_AMBIENT_SKY",
    "LARP_AMBIENT_CHROMA_SCRUB",
    "LARP_MIRROR_AMBIENT",
    "LARP_DYN_LOD",
    "LARP_STREAM_KEEP_SMALL",
    "LARP_CARD_OVER_MOST",
    "LARP_SUBMIT_AHEAD",
];

/// A `LARP_*` variable (its name in upper case) the launcher owns: cleared before each launch
/// so a value from an earlier run or the launcher's own environment cannot leak into this one.
/// Any other `LARP_*` variable is a user's diagnostic or tuning override and passes through.
fn is_managed_larp_env(upper_name: &str) -> bool {
    MANAGED_LARP_ENV_KEYS.contains(&upper_name)
        || SETTINGS
            .iter()
            .filter_map(|def| def.env)
            .any(|key| key.eq_ignore_ascii_case(upper_name))
}

fn prepare_command(config: &Config, root: &Path, kind: Kind) -> Result<Command> {
    command_on(config, root, kind, &crate::hardware::detect())
}

/// [`prepare_command`] on a PC with this `hardware`. Preparing shaders gets every variable the game gets: their values
/// are part of what the engine finds a prepared shader by (on a GTX those of the software rays), so with others the game
/// would ask for none of them. Left out there are the player's keys and the command line of `run`.
fn command_on(config: &Config, root: &Path, kind: Kind, hardware: &crate::hardware::Hardware) -> Result<Command> {
    let paths = &config.paths;
    ensure!(
        !config::is_launcher_exe(&paths.larp_exe),
        "That is a launcher, not the engine. Select tensor.exe instead."
    );
    let mut child = command(&paths.larp_exe);
    child.current_dir(root);
    child
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());

    // Clear only the launcher's own `LARP_*` keys: user overrides such as
    // `LARP_PIPELINE_WORKERS` or `LARP_RT_FAST_TRACE` reach the game (#57, #66).
    for (key, _) in std::env::vars_os() {
        let name = key.to_string_lossy().to_ascii_uppercase();
        if is_managed_larp_env(&name) {
            child.env_remove(key);
        }
    }
    child.env("LARP_LOG", "info").env("NO_COLOR", "1");
    if kind == Kind::Profile {
        return Ok(child);
    }

    config::validate_path("gameDir", &paths.game_dir)?;
    config::validate_path("cacheDir", &paths.cache_dir)?;
    config::validate_path("shaderReplace", &paths.shader_replace)?;

    let cache_dir = config.paths.cache_dir.clone();
    fs::create_dir_all(&cache_dir).context("Creating the shader cache directory")?;
    child
        .env("LARP_GAME_DIR", &paths.game_dir)
        .env("LARP_CACHE_DIR", &cache_dir);
    let source_shaders = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../shaders/replace");
    let shader_replace = if !paths.shader_replace.as_os_str().is_empty() {
        if !paths.shader_replace.is_dir() {
            anyhow::bail!(
                "The configured shader-replace folder does not exist: {}. Extract the whole TENSOR archive or fix Shader Replacements in Settings -> Advanced.",
                paths.shader_replace.display()
            );
        }
        Some(paths.shader_replace.clone())
    } else {
        [root.join("shader-replace"), source_shaders]
            .into_iter()
            .find(|path| path.is_dir())
    };
    let Some(dir) = shader_replace else {
        anyhow::bail!(crate::pcsetup::NO_SHADERS);
    };
    child.env("LARP_SHADER_REPLACE", dir);

    // A moved game folder can leave a stale, automatically saved path (#311).
    // Only a missing file should fall back. Keep reporting invalid or inaccessible paths.
    let saved_bindings = kind == Kind::Play
        && !paths.bindings.as_os_str().is_empty()
        && paths
            .bindings
            .try_exists()
            .context("Checking the key bindings file (Settings -> Keybinds)")?;
    if saved_bindings {
        config::validate_path("bindings", &paths.bindings)
            .context("Key bindings file (Settings -> Keybinds)")?;
    }
    let data = config::data_dir(&paths.data_dir)?;
    child.env("LARP_DATA_DIR", data);
    let dlss_dir = resolve_runtime_dir(root, &paths.game_dir, "dlss", "nvngx_dlss.dll")
        .unwrap_or_else(|| root.join("dlss"));
    let fsr_dir = resolve_runtime_dir(
        root,
        &paths.game_dir,
        "fsr",
        "amd_fidelityfx_loader_dx12.dll",
    )
    .unwrap_or_else(|| root.join("fsr"));
    let xess_dir = resolve_runtime_dir(root, &paths.game_dir, "xess", "libxess.dll")
        .or_else(|| resolve_runtime_dir(root, &paths.game_dir, "xess", "libxess_fg.dll"))
        .unwrap_or_else(|| root.join("xess"));
    let streamline_dir =
        resolve_runtime_dir(root, &paths.game_dir, "streamline", "sl.interposer.dll");
    child
        .env("LARP_DLSS_PATH", dlss_dir)
        .env("LARP_FSR_PATH", fsr_dir)
        .env("LARP_XESS_PATH", &xess_dir);
    if let Some(ref dir) = streamline_dir {
        child.env("LARP_STREAMLINE_DIR", dir);
    }
    let bindings_file = if kind != Kind::Play {
        None
    } else if saved_bindings {
        Some(paths.bindings.clone())
    } else {
        let candidate = paths.game_dir.join("bindings.ini");
        if candidate.is_file() {
            Some(candidate)
        } else if crate::bindings::save(&candidate, crate::bindings::Bindings::default()).is_ok() {
            Some(candidate)
        } else {
            let fallback = paths.data_dir.join("bindings.ini");
            if fallback.is_file()
                || crate::bindings::save(&fallback, crate::bindings::Bindings::default()).is_ok()
            {
                Some(fallback)
            } else {
                None
            }
        }
    };
    if let Some(bindings) = bindings_file {
        child.env("LARP_MNK_BINDINGS", bindings);
    }
    // TENSOR's panels are black and white by themselves.
    if !versions::ours(config) {
        child.env("LARP_OVERLAY_THEME", OVERLAY_THEME);
    }
    // The menu over the game speaks the launcher's language; without it, that of Windows.
    if matches!(config.language.as_str(), "ru" | "en") {
        child.env("LARP_OVERLAY_LANG", &config.language);
    }

    let launch = &config.launch;
    let saved_settings = crate::settings::load(&paths.data_dir).unwrap_or_default();
    let xess_fg_mult = if saved_settings
        .get("frame_generator")
        .map(String::as_str)
        == Some("xess")
    {
        match saved_settings.get("frame_generation").map(String::as_str) {
            Some("2x") => Some("2"),
            Some("3x") => Some("3"),
            Some("4x") => Some("4"),
            _ => None,
        }
    } else {
        None
    };
    if let Some(mult) = xess_fg_mult {
        child.env("LARP_XESS_FG", mult);
    } else if let Some(mfg) =
        resolve_mfg_unlocker(root, &paths.game_dir, launch, streamline_dir.is_some())?
    {
        child.env("LARP_MFG_UNLOCKER", mfg);
        // AURA already configures the unlocker: keep its first-launch menu closed.
        let ini = root.join(MFG_UI_INI);
        let text = fs::read_to_string(&ini).unwrap_or_default();
        if let Some(seen) = mfg_menu_marked_seen(&text) {
            if let Err(error) = fs::write(&ini, seen) {
                eprintln!("could not write {}: {error}", ini.display());
            }
        }
    }
    if launch.dlss_preset != DEFAULT {
        child.env("LARP_DLSS_PRESET", &launch.dlss_preset);
    }
    if launch.dlss_int8 != "off" {
        let dir = resolve_runtime_dir(root, &paths.game_dir, "dlss-int8", "dlssg_sm86.dll")
            .unwrap_or_else(|| root.join("dlss-int8"));
        child
            .env("LARP_DLSS_INT8", &launch.dlss_int8)
            .env("LARP_DLSS_INT8_DIR", dir);
    }
    let owned = [
        (launch.ultimate_edition, "9PN4LLBR8RCH"),
        (launch.vice_city_pack, "9PLVSSH8849X"),
    ]
    .into_iter()
    .filter_map(|(owned, id)| owned.then_some(id))
    .collect::<Vec<_>>();
    if !owned.is_empty() {
        child.env("LARP_OWNED", owned.join(","));
    }

    let smooth = launch.smooth_gtx && launch.engine == "tensor" && hardware.needs_software_rt();
    let compact = launch.engine == "tensor" && hardware.vram_gb().is_some_and(|gb| gb > 0.0 && gb < 7.0);
    // As with RELEASE_DEFAULTS, preserve explicit environment overrides.
    for (key, value) in [(smooth, SMOOTH_DEFAULTS), (compact, COMPACT_MEMORY)].into_iter().filter(|(on, _)| *on).flat_map(|(_, all)| all).copied() {
        if std::env::var_os(key).is_none() {
            child.env(key, value);
        }
    }
    let mode = ray_mode(&launch.ray_tracing, hardware.needs_software_rt());
    if mode == "hardware" {
        child.env("LARP_RT", "hardware");
    } else {
        child.envs(software_rt_env(mode, launch.interior_light));
    }
    if launch.auto_detail {
        // As AURA starts the game.
        let range = if launch.vram_guard && hardware.needs_software_rt() {
            "0.4,0.75"
        } else if hardware.needs_software_rt() || hardware.under(7.0) {
            "0.6,0.8"
        } else {
            // (These start with 70 % of the distance: no less than that.)
            "0.7,0.8"
        };
        let (low, high) = (launch.detail_target - 2, launch.detail_target + 2);
        child.env("LARP_DYN_LOD", format!("{low},{high},{range}"));
    }
    if launch.vram_guard {
        child.env("LARP_CARD_OVER_MOST", "4");
    }
    if launch.submit_ahead {
        child.env("LARP_SUBMIT_AHEAD", "1");
    }
    if launch.keep_small {
        child.env("LARP_STREAM_KEEP_SMALL", "128");
    }
    for (key, value) in RELEASE_DEFAULTS {
        if std::env::var_os(key).is_none() {
            if *key == PIPELINE_WORKERS && kind == Kind::Play {
                // No more than the processor has threads for beside the game.
                let threads = std::thread::available_parallelism().map_or(4, usize::from);
                let workers = if smooth { (threads / 2).clamp(2, 6) } else { (threads * 3 / 4).clamp(2, 8) };
                child.env(key, workers.to_string());
            } else {
                child.env(key, value);
            }
        }
    }

    child
        .env(
            "LARP_SUBRENDER_WORKERS",
            launch.subrender_workers.to_string(),
        )
        .env(
            "LARP_LAZY_PIPELINES",
            if launch.lazy_pipelines { "1" } else { "0" },
        )
        .env(
            "LARP_PERF_OVERLAY",
            if launch.perf_overlay { "1" } else { "0" },
        )
        .env("LARP_ULTRAWIDE", if launch.ultrawide { "1" } else { "0" });
    if launch.hide_pipeline_banner {
        child.env("LARP_HIDE_PIPELINE_BANNER", "1");
    }
    if !launch.game_language.is_empty() && launch.game_language != "auto" {
        child.env("LARP_GAME_LANGUAGE", &launch.game_language);
    }
    if !launch.allow_tearing {
        child.env("LARP_NO_TEARING", "1");
    }
    if launch.vsync {
        child.env("LARP_VSYNC", "1");
    }
    if !launch.async_compute {
        child.env("LARP_ASYNC_COMPUTE", "0");
    }
    if launch.weather_fix {
        child.env("LARP_WEATHER_FIX", "1");
    }
    // DualSense: left unset when on, so they turn on only while a PlayStation
    // pad is connected (`1` would force the PS5 rumble curve on Xbox pads too).
    if !launch.ds_triggers {
        child.env("LARP_DS_TRIGGERS", "0");
    }
    if !launch.ds_haptics {
        child.env("LARP_DS_HAPTICS", "0");
    }
    if matches!(launch.ds_trigger_strength.as_str(), "strong" | "medium" | "weak" | "off") {
        child.env("LARP_DS_TRIGGER_STRENGTH", &launch.ds_trigger_strength);
    }
    if launch.ds_lightbar != "dynamic" && !launch.ds_lightbar.is_empty() {
        child.env("LARP_DS_LIGHTBAR", &launch.ds_lightbar);
    }
    if let Some(bias) = launch.mip_bias {
        child.env("LARP_MIP_BIAS", bias.to_string());
    }
    if let Some(mb) = launch.kept_mips_mb {
        child.env("LARP_KEPT_MIPS_MB", mb.to_string());
    }
    if let Some(cap) = launch.dstorage_cache_gb {
        child.env("LARP_DSTORAGE_CACHE_GB", cap.to_string());
    }

    if kind == Kind::Shaders {
        return Ok(child);
    }

    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        child.creation_flags(0x0800_0000 | 0x0000_8000); // CREATE_NO_WINDOW, ABOVE_NORMAL_PRIORITY_CLASS
    }
    child
        .arg("run")
        .arg(paths.game_dir.join(GAME_EXE))
        .arg("--execute")
        .args(["--console", &launch.console]);
    for (flag, value) in [
        ("--stream-budget", launch.stream_budget),
        ("--card-budget", launch.card_budget),
    ] {
        if let Some(value) = value {
            child.arg(flag).arg(value.to_string());
        }
    }
    child.arg("--");
    if launch.skip_intro {
        child.arg("-skipToIIS");
    }
    Ok(child)
}

fn progress(text: &str) -> Option<(u64, u64)> {
    let text = text.trim();
    if let Some(rest) = text.strip_prefix("PROGRESS ") {
        let (done, total) = rest.split_whitespace().next()?.split_once('/')?;
        let (done, total): (u64, u64) = (done.parse().ok()?, total.parse().ok()?);
        return (total > 0).then_some((done.min(total), total));
    }
    if let Some(rest) = text.strip_prefix("programs ") {
        let (done, total) = rest.trim().split_once(" translated of ")?;
        let (done, total): (u64, u64) = (
            done.parse().ok()?,
            total.split_whitespace().next()?.parse().ok()?,
        );
        return (total > 0).then_some((done.min(total), total));
    }
    None
}

/// What the button says while the engine makes the title's shaders.
const MAKING: &str = "Preparing shaders";
/// And while it makes everything the title draws its map with (`pipelines    …`).
const WHOLE_MAP: &str = "Preparing everything the map is drawn with";
/// And before that, on a PC where the title has not run to the end of its start: its shaders are taken from its files.
const LOOKING: &str = "Looking for the map's shaders in the game's files";

/// Why not all of the shaders could be made, in the engine's words at its end: `Error: …`, or one of these without it.
fn failure(text: &str) -> Option<&str> {
    let text = text.trim();
    text.strip_prefix("Error: ").or_else(|| {
        let files = text.split_once(" files could not be written. ").map(|(files, _)| files);
        let starts = [
            "No Direct3D 12 device could be made ",
            "The graphics card was reset or ",
            "The disk is nearly full, ",
            "The PC ran out of memory for ",
        ];
        let known = starts.iter().any(|start| text.starts_with(start))
            || files.is_some_and(|files| files.trim_start_matches("The disk is full: ").parse::<u64>().is_ok());
        known.then_some(text)
    })
}

/// What the lines of the shaders run have told so far.
#[derive(Default)]
struct Preparing {
    whole_map: bool,
    /// How many pipelines the whole map has ready, and how many of them were made now.
    ready: Option<(u64, u64)>,
    /// The last [`failure`].
    failure: Option<String>,
}

impl Preparing {
    /// The message and the bar's numbers for this line, if it has something to show.
    fn line(&mut self, text: &str) -> Option<(String, Option<(u64, u64)>)> {
        if let Some(failure) = failure(text) {
            self.failure = Some(failure.to_owned());
            return None;
        }
        if let Some((done, total)) = progress(text) {
            let making = if self.whole_map { WHOLE_MAP } else { MAKING };
            return Some((format!("{making}: {done} of {total}"), Some((done, total))));
        }
        if let Some(looked) = text.strip_prefix("containers ").map(str::trim_start) {
            // `<n> of <all> shaders found`, with or without the files behind it.
            let counted = looked.split_once(" shaders found").and_then(|(counted, _)| counted.split_once(" of "));
            if let Some((found, all)) = counted {
                return Some((LOOKING.into(), Some((found.parse().ok()?, all.parse().ok()?))));
            }
            if looked.starts_with("looking for ") {
                return Some((LOOKING.into(), None));
            }
        }
        let begins = |word: &str| text.get(..word.len()).is_some_and(|start| start.eq_ignore_ascii_case(word));
        if !begins("pipelines ") {
            return (begins("containers ") || begins("programs ")).then(|| (MAKING.into(), None));
        }
        // The last of them: `pipelines    <n> ready, <m> new`, with or without `, <k> refused by the driver`.
        if let Some((ready, new)) = text["pipelines ".len()..].split_once(" ready, ") {
            self.ready = Some((ready.trim().parse().ok()?, new.split(' ').next()?.parse().ok()?));
            return None;
        }
        self.whole_map = true;
        Some((WHOLE_MAP.into(), None))
    }
}

fn read_lines(stream: impl Read, source: &'static str, output: mpsc::Sender<Line>) {
    let mut reader = BufReader::new(stream);
    let mut bytes = Vec::new();
    loop {
        bytes.clear();
        match reader.read_until(b'\n', &mut bytes) {
            Ok(0) => break,
            Ok(_) => {
                let text = String::from_utf8_lossy(&bytes)
                    .trim_end_matches(['\n', '\r'])
                    .to_owned();
                if output.send(Line { source, text }).is_err() {
                    break;
                }
            }
            Err(error) => {
                let _ = output.send(Line {
                    source,
                    text: format!("Reading process output: {error}"),
                });
                break;
            }
        }
    }
}

struct RunReport {
    exit: ExitStatus,
    pid: u32,
    started: u64,
    unknown_prepare: bool,
    compatibility_mode: bool,
    /// The most recent Rust panic. Earlier panics may have been caught.
    panic: Option<String>,
    /// The latest runtime fault header and any following title output.
    fault: Vec<String>,
    /// The frame rates the engine gave while the world was drawn.
    fps: Vec<f32>,
    /// [`Preparing::ready`].
    pipelines: Option<(u64, u64)>,
    /// [`Preparing::failure`].
    failure: Option<String>,
}

struct Output {
    app: AppHandle,
    log: std::io::BufWriter<File>,
    status: Status,
}

impl Output {
    fn message(&mut self, message: impl Into<String>) {
        self.status.message = message.into();
        let _ = self.app.emit("process-status", &self.status);
    }

    fn lines(&mut self, lines: &[Line]) {
        for line in lines {
            let _ = writeln!(self.log, "[{}] {}", line.source, line.text);
        }
        let _ = self.log.flush();
        let _ = self.app.emit("process-log", lines);
    }

    fn note(&mut self, text: impl Into<String>) {
        self.lines(&[Line {
            source: "launcher",
            text: text.into(),
        }]);
    }
}

impl Runner {
    pub fn busy(&self) -> bool {
        self.active.lock().unwrap().kind.is_some()
    }

    /// The game runs: it rewrites settings.ini and bindings.ini whole from its F10 menu.
    pub fn playing(&self) -> bool {
        self.active.lock().unwrap().kind == Some(Kind::Play)
    }

    pub fn stop(&self) -> Result<()> {
        let mut active = self.active.lock().unwrap();
        if active.kind.is_some() {
            active.cancelled = true;
            if let Some(child) = active.child.as_mut()
                && child.try_wait()?.is_none()
            {
                child.kill().context("Stopping tensor.exe")?;
            }
        }
        Ok(())
    }

    pub fn start(
        &self,
        app: AppHandle,
        base: &Path,
        config: Config,
        kind: Kind,
        changes: Values,
    ) -> Result<()> {
        let mut active = self.active.lock().unwrap();
        ensure!(active.kind.is_none(), "An operation is already running");
        config.validate()?;
        let root = runtime_dir(&config.paths.larp_exe)?;
        let first = prepare_command(&config, &root, kind)?;
        if kind == Kind::Play {
            settings::save(&config.paths.data_dir, &changes)?;
        }
        let logs = base.join("logs");
        fs::create_dir_all(&logs)?;
        // It grew by 4 MB an hour and to 160 MB in four days. The one before stays beside it.
        if fs::metadata(logs.join("launcher.log")).is_ok_and(|log| log.len() > LOG_MOST) {
            let _ = fs::rename(logs.join("launcher.log"), logs.join("launcher.old.log"));
        }
        let log = OpenOptions::new()
            .create(true)
            .append(true)
            .open(logs.join("launcher.log"))?;
        let mut output = Output {
            app,
            log: std::io::BufWriter::with_capacity(32768, log),
            status: Status {
                kind,
                active: true,
                message: String::new(),
                done: None,
                total: None,
                failed: false,
            },
        };
        *active = Active {
            kind: Some(kind),
            child: None,
            cancelled: false,
        };
        drop(active);
        let runner = self.clone();
        let base = base.to_owned();
        output.message(format!("Starting {}", kind.label()));
        thread::spawn(move || {
            output.note(format!(
                "{} • {}",
                kind.label(),
                config.paths.larp_exe.display()
            ));
            let raised = kind == Kind::Play && config.launch.high_power;
            if raised && let Err(error) = boost::raise_power(&base) {
                output.note(format!("Power plan not changed: {error:#}"));
            }
            let result = runner.run(first, &config, &root, &mut output);
            if raised && let Err(error) = boost::restore_power(&base) {
                output.note(format!("Power plan not restored: {error:#}"));
            }
            if kind == Kind::Play
                && let Ok(report) = &result
            {
                let values = settings::load(&config.paths.data_dir).unwrap_or_default();
                let value = |key: &str| values.get(key).cloned().unwrap_or_default();
                let rates = boost::summary(&report.fps);
                let session = extras::Session {
                    fps: rates.map(|r| r.0),
                    low: rates.map(|r| r.1),
                    resolution: value("resolution"),
                    upscaler: value("upscaler"),
                    upscaler_mode: value("upscaler_mode"),
                    // What it ran with, not what was asked for.
                    ray_tracing: ray_mode(&config.launch.ray_tracing, crate::hardware::detect().needs_software_rt()).into(),
                    started: report.started,
                    seconds: extras::now().saturating_sub(report.started),
                    failed: !report.exit.success() && !runner.active.lock().unwrap().cancelled,
                };
                if let Err(error) = extras::record(&base, session) {
                    output.note(format!("Saving the play time: {error:#}"));
                }
                // TENSOR: what the engine told of saves long gone.
                if let Err(error) = character::tidy(&config.paths.data_dir) {
                    output.note(format!("Tidying the character figures: {error:#}"));
                }
            }
            if kind == Kind::Play && config.launch.auto_minimize {
                if let Some(window) = output.app.get_webview_window("main") {
                    let _ = window.unminimize();
                    let _ = window.set_focus();
                }
            }
            let mut active = runner.active.lock().unwrap();
            output.status.active = false;
            let message = if active.cancelled {
                if kind == Kind::Play {
                    "Game stopped".into()
                } else {
                    "Operation canceled".into()
                }
            } else {
                match result {
                    Ok(report) if report.exit.success() && report.compatibility_mode => {
                        "Shader translation finished in compatibility mode".into()
                    }
                    Ok(RunReport { exit, pipelines: Some((ready, new)), .. }) if exit.success() => {
                        format!("Shaders for the whole map are ready: {ready}, new: {new}")
                    }
                    Ok(report) if report.exit.success() => format!("{} finished", kind.label()),
                    Ok(report) if kind == Kind::Profile && report.exit.code() == Some(3) => {
                        "NVIDIA shader profile needs no changes".into()
                    }
                    Ok(report) => {
                        output.status.failed = true;
                        if kind == Kind::Profile && report.exit.code() == Some(2) {
                            "NVIDIA shader profile requires administrator rights".into()
                        } else {
                            why(kind, &report, &root, &config.paths.data_dir)
                        }
                    }
                    Err(error) => {
                        output.status.failed = true;
                        format!("{error:#}")
                    }
                }
            };
            output.note(&message);
            output.message(message);
            *active = Active::default();
        });
        Ok(())
    }

    fn run(
        &self,
        mut first: Command,
        config: &Config,
        root: &Path,
        output: &mut Output,
    ) -> Result<RunReport> {
        let kind = output.status.kind;
        match kind {
            Kind::Play => {
                let bindings = &config.paths.bindings;
                if !bindings.as_os_str().is_empty() && !bindings.exists() {
                    output.note(format!(
                        "Saved key bindings file {} is missing. Using default bindings location.",
                        bindings.display()
                    ));
                }
                if config.launch.backup_saves {
                    match extras::backup_saves(&config.paths.data_dir, true) {
                        Ok(true) => output.note("Saves backed up."),
                        Ok(false) => {}
                        Err(error) => output.note(format!("Saves not backed up: {error:#}")),
                    }
                }
                warn_foreign_shaders(config, root, output);
                warn_dlssg(root, output);
                ensure_nvprofile(&config.paths.larp_exe, root, output);
            }
            Kind::Shaders => {
                warn_foreign_shaders(config, root, output);
                first
                    .arg("prepare-shaders")
                    .arg(&config.paths.game_dir)
                    .arg("--pipelines");
            }
            Kind::Profile => {
                first.arg("nvprofile");
            }
        };
        let report = self.execute(first, output, kind == Kind::Play && config.launch.auto_minimize)?;
        if kind == Kind::Profile
            && report.exit.code() == Some(2)
            && !self.active.lock().unwrap().cancelled
        {
            output.message("Applying NVIDIA shader profile (UAC prompt)…");
            if run_nvprofile_elevated(&config.paths.larp_exe, root) {
                let mut recheck = prepare_command(config, root, kind)?;
                recheck.arg("nvprofile");
                return self.execute(recheck, output, false);
            }
        }
        if kind == Kind::Shaders
            && !report.exit.success()
            && report.unknown_prepare
            && !self.active.lock().unwrap().cancelled
        {
            output.status.done = None;
            output.status.total = None;
            output.message("Translating shaders in compatibility mode");
            output.note("This LARP build uses translate --pipelines. Compatibility mode reports shader and pipeline results, and may leave the gameplay cache unchanged.");
            let mut fallback = prepare_command(config, root, kind)?;
            fallback
                .arg("translate")
                .arg(&config.paths.game_dir)
                .arg("--pipelines");
            let mut report = self.execute(fallback, output, false)?;
            report.compatibility_mode = true;
            return Ok(report);
        }
        Ok(report)
    }

    fn execute(&self, mut command: Command, output: &mut Output, minimize_window: bool) -> Result<RunReport> {
        let mut active = self.active.lock().unwrap();
        ensure!(!active.cancelled, "Operation canceled");
        let started = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();
        let mut child = command.spawn().context("Starting tensor.exe")?;
        let pid = child.id();
        let stdout = child.stdout.take().unwrap();
        let stderr = child.stderr.take().unwrap();
        active.child = Some(child);
        drop(active);

        // Kept until this function ends, whichever way.
        let _window = (output.status.kind == Kind::Play).then(|| game_window::watch(pid));
        if output.status.kind == Kind::Play {
            output.message("Game running");
            if minimize_window {
                if let Some(window) = output.app.get_webview_window("main") {
                    let _ = window.minimize();
                }
            }
        } else if output.status.kind == Kind::Profile {
            output.message("Applying NVIDIA shader profile");
        } else if !output.status.message.starts_with("Translating") {
            output.message("Preparing shaders");
        }
        let (send, receive) = mpsc::channel();
        let error_send = send.clone();
        thread::spawn(move || read_lines(stdout, "stdout", send));
        thread::spawn(move || read_lines(stderr, "stderr", error_send));
        let mut unknown_prepare = false;
        let mut panic: Option<String> = None;
        let mut fault: Vec<String> = Vec::new();
        let mut exit = None;
        let mut fps = Vec::new();
        let mut preparing = Preparing::default();
        let mut disconnected = false;
        let mut exited_at = None;
        while exit.is_none() || !disconnected {
            let mut lines = Vec::new();
            match receive.recv_timeout(Duration::from_millis(60)) {
                Ok(line) => lines.push(line),
                Err(mpsc::RecvTimeoutError::Disconnected) => disconnected = true,
                Err(mpsc::RecvTimeoutError::Timeout) => {}
            }
            for _ in 0..255 {
                match receive.try_recv() {
                    Ok(line) => lines.push(line),
                    Err(mpsc::TryRecvError::Disconnected) => {
                        disconnected = true;
                        break;
                    }
                    Err(mpsc::TryRecvError::Empty) => break,
                }
            }
            let mut update = None;
            for line in &lines {
                if output.status.kind == Kind::Play {
                    fps.extend(boost::world_fps(&line.text));
                    if let Some((id, percent)) = trophies::progress(&line.text) {
                        let base = &output.app.state::<crate::Launcher>().base;
                        match trophies::note(base, id, percent) {
                            Ok(true) => drop(output.app.emit("trophy", (id, percent))),
                            Ok(false) => {}
                            Err(error) => eprintln!("keeping a trophy: {error:#}"),
                        }
                    }
                }
                let lower = line.text.to_ascii_lowercase();
                if let Some(at) = lower.find("panicked at ") {
                    panic = Some(line.text[at..].trim().to_owned());
                }
                let trimmed = lower.trim_start();
                if trimmed.starts_with("larp: unhandled exception ")
                    || trimmed.starts_with("larp: host gpu failure:")
                    || trimmed.starts_with("larp: the graphics card cannot run this game:")
                    || trimmed.starts_with("larp: windows commit limit reached")
                    || trimmed.starts_with("llvm error: out of memory")
                {
                    fault.clear();
                    fault.push(line.text.trim().trim_start_matches("larp: ").to_owned());
                } else if !fault.is_empty() && fault.len() < 9 && trimmed.starts_with("title said:") {
                    fault.push(line.text.trim().to_owned());
                }
                unknown_prepare |= lower.contains("prepare-shaders")
                    && (lower.contains("unrecognized subcommand")
                        || lower.contains("unknown command")
                        || lower.contains("unexpected argument")
                        || lower.contains("unknown subcommand"));
                if output.status.kind == Kind::Shaders
                    && let Some((message, bar)) = preparing.line(&line.text)
                {
                    (output.status.done, output.status.total) = bar.unzip();
                    update = Some(message);
                }
            }
            if !lines.is_empty() {
                output.lines(&lines);
            }
            if let Some(message) = update {
                output.message(message);
            }
            if exit.is_none() {
                exit = self
                    .active
                    .lock()
                    .unwrap()
                    .child
                    .as_mut()
                    .unwrap()
                    .try_wait()?;
                if exit.is_some() {
                    exited_at = Some(Instant::now());
                }
            }
            if exited_at.is_some_and(|time| time.elapsed() > Duration::from_secs(1)) {
                break;
            }
            if disconnected && exit.is_none() {
                thread::sleep(Duration::from_millis(60));
            }
        }
        self.active.lock().unwrap().child = None;
        Ok(RunReport {
            exit: exit.unwrap(),
            pid,
            started,
            unknown_prepare,
            compatibility_mode: false,
            panic,
            fault,
            fps,
            pipelines: preparing.ready,
            failure: preparing.failure,
        })
    }
}

/// The loader appends one timestamped record per panic or fault. A stack alone
/// can exceed 24 lines, and the previous run can be just seconds old.
fn latest_crash_record(text: &str, pid: u32, started: u64) -> Option<&str> {
    text.rsplit("unix time ").find_map(|record| {
        let (header, body) = record.split_once('\n')?;
        let (time, process) = header.trim_end().split_once(", process ")?;
        (process.parse::<u32>().ok()? == pid && time.parse::<u64>().ok()? >= started)
            .then_some(body.trim())
    })
}

/// What the engine made is kept, so the next run has only the rest to do.
const AGAIN: &str = "Press the button again: it goes on where it stopped.";

/// All there is to say of a code nothing is known of.
const BARE_CODE: &str = " ended with exit code ";

/// Why a run failed: in the engine's own words where there is only a number to tell.
fn why(kind: Kind, report: &RunReport, root: &Path, data_dir: &Path) -> String {
    let told = diagnose_exit(kind, report, root, data_dir);
    report.failure.clone().filter(|_| told.contains(BARE_CODE)).unwrap_or(told)
}

fn diagnose_exit(kind: Kind, report: &RunReport, root: &Path, data_dir: &Path) -> String {
    // Prefer the child's own output. It survives a fault before the file was flushed.
    if !report.fault.is_empty() {
        return diagnose_run(kind, report.exit.code(), report.panic.as_deref(), &report.fault.join("\n"));
    }
    let tail = [data_dir, root]
        .into_iter()
        .filter(|dir| !dir.as_os_str().is_empty())
        .find_map(|dir| {
            let mut file = File::open(dir.join("7952987A").join("crashes.log")).ok()?;
            let start = file.metadata().ok()?.len().saturating_sub(64 * 1024);
            file.seek(SeekFrom::Start(start)).ok()?;
            let mut bytes = Vec::new();
            file.read_to_end(&mut bytes).ok()?;
            latest_crash_record(&String::from_utf8_lossy(&bytes), report.pid, report.started)
                .map(str::to_owned)
        })
        .unwrap_or_default();
    diagnose_run(kind, report.exit.code(), report.panic.as_deref(), &tail)
}

/// The engine stopped on an internal error of its own (a Rust panic). Those also
/// end with 0xC0000409 (a panic on a thread that cannot unwind) or exit code
/// 101, which must not be reported as a VRAM, pagefile or GPU problem.
fn diagnose_panic(kind: Kind, code: Option<i32>, panic: &str) -> String {
    let code = code.map(|raw| format!(" ({:#010x})", raw as u32)).unwrap_or_default();
    // (The line ends with a colon: the message is in the next.)
    let panic = panic.trim_end_matches(':');
    let mut at: String = panic.chars().take(160).collect();
    if at.len() < panic.len() {
        at.push('…');
    }
    let then = if kind == Kind::Shaders {
        AGAIN
    } else {
        "Update the engine to the latest version; if it still happens, report it on GitHub with your logs (Console → Open Logs Folder)."
    };
    format!("{} stopped on an internal TENSOR error{code}: {at}. {then}", kind.label())
}

/// Match only the last unhandled exception header, never a caller or a
/// first-chance exception. The loader prints optional details after the site.
fn fault_site(lower: &str, code: u32) -> Option<(&str, u64)> {
    let header = lower.lines().rev().find_map(|line| {
        let line = line.trim();
        line.strip_prefix("larp: ")
            .unwrap_or(line)
            .strip_prefix("unhandled exception ")
    })?;
    let (reported, location) = header.split_once(" at ")?;
    if u32::from_str_radix(reported.strip_prefix("0x")?, 16).ok()? != code {
        return None;
    }
    let token = location.split_whitespace().next()?;
    let (module, offset) = token.rsplit_once("+0x")?;
    if token.len() > 120 || module.is_empty() || !offset.bytes().all(|b| b.is_ascii_hexdigit()) {
        return None;
    }
    Some((module, u64::from_str_radix(offset, 16).ok()?))
}

fn diagnose_run(kind: Kind, code: Option<i32>, panic: Option<&str>, crash_tail: &str) -> String {
    let Some(raw) = code else {
        return format!("{} ended unexpectedly", kind.label());
    };
    let hex = raw as u32;
    let lower = crash_tail.to_ascii_lowercase();
    if matches!(hex, 0x887A_0005..=0x887A_0007) {
        return format!("GPU failure (0x{hex:08X}). Check the driver and see launcher.log for details.");
    }
    if lower.contains("os error 1455")
        || lower.contains("paging file is too small")
        || lower.contains("windows commit limit reached")
    {
        return "Windows ran out of virtual memory / pagefile (os error 1455): Your Windows commit limit was exhausted. Set Windows pagefile to System Managed in PC Setup (with 20+ GB free on your Windows drive), close heavy background apps, and restart Windows.".into();
    }
    if lower.contains("llvm error: out of memory") {
        return format!("{} stopped because LLVM ran out of memory (0x{hex:08X}). Close heavy apps and check the Windows pagefile.", kind.label());
    }
    // Mip and audio workers can recover from panics. A subsequent fault,
    // GPU failure or unrelated exit code takes precedence over that panic.
    if matches!(hex, 101 | 0xC000_0409) && !lower.contains("unhandled exception ") {
        if lower.contains("host gpu failure")
            || lower.contains("device removed")
            || ["0x887a0005", "0x887a0006", "0x887a0007"]
                .iter()
                .any(|code| lower.contains(code))
        {
            return format!("{} stopped after a reported GPU failure (exit 0x{hex:08X}). Check launcher.log for the device error.", kind.label());
        }
        if let Some(panic) = panic {
            return diagnose_panic(kind, code, panic);
        }
    }
    let site = fault_site(&lower, hex);
    let module = site.map_or("", |(name, _)| name);
    let game_offset = site.and_then(|(name, offset)| {
        (name.starts_with("larp-image-") && name.ends_with(".dll")).then_some(offset)
    });
    match hex {
        0xC000_001D => {
            let location = site
                .map(|(name, offset)| format!(" at {name}+0x{offset:x}"))
                .unwrap_or_default();
            format!(
                "{} stopped on an illegal instruction (0xC000001D){location}. Include your CPU model and launcher.log in the report (Console → Open Logs Folder).",
                kind.label()
            )
        }
        0xC000_0005 if kind == Kind::Shaders => {
            "Shader preparation crashed (0xC0000005). Click Prepare Shaders again: finished shaders are kept, so it continues where it stopped. If it keeps crashing, update your GPU driver, set your Windows pagefile to System Managed, and close other heavy apps.".into()
        }
        0xC000_0005 => {
            if matches!(game_offset, Some(0x2215c35 | 0x23cf683)) {
                "30-Second Hang Watchdog (0xC0000005): A game frame or shader/pipeline compile stalled for over 30s. Click Play again — compiled shaders are already saved. If it happens mid-game, close heavy background apps and check crashes.log.".into()
            } else if module == "amdxc64.dll" {
                "Crash (0xC0000005 in AMD shader compiler): Update your AMD Radeon driver, delete the cache folder, and try Series S.".into()
            } else if matches!(module, "nvwgf2umx.dll" | "sl.interposer.dll") || module.contains("mfgunlocker") {
                "Crash (0xC0000005 in NVIDIA / Frame Gen driver): Try turning off Built-in MFG-Unlocker or Frame Generation, and update your NVIDIA driver.".into()
            } else if game_offset.is_some() {
                "Crash (0xC0000005 inside game code): Check that your Windows pagefile is System Managed (at least 2x RAM) and verify your game .rpf files are not corrupted.".into()
            } else {
                "Crash (0xC0000005 access violation): Try disabling Built-in MFG-Unlocker in Settings -> Upscaling, ensure Windows pagefile is System Managed, and check crashes.log in Open Logs Folder.".into()
            }
        }
        0xC000_0409 => {
            format!("{} stopped unexpectedly (0xC0000409). This code alone does not identify the cause. Check launcher.log for the last error (Console → Open Logs Folder).", kind.label())
        }
        0x8000_0003 => {
            if game_offset == Some(0x3e42541) {
                "Game Assertion (0x80000003): Missing data\\ttdb\\graphics\\ttdb_graphics.ttpf in your game folder. Re-verify your game dump.".into()
            } else if matches!(game_offset, Some(0x2237178 | 0x2237320)) {
                "Game Assertion (0x80000003): Missing or corrupted appdata0.rpf. Ensure game_scarlett_master.exe is in the same folder as your .rpf files.".into()
            } else if game_offset == Some(0x2219650) {
                "Game assertion at +0x2219650 (0x80000003). If you use Native/DLAA on Series S, try Quality or Performance. Otherwise check crashes.log for details.".into()
            } else if matches!(game_offset, Some(0x1ce6e13 | 0x29defb1)) {
                "Game Assertion (0x80000003): Corrupted or truncated .rpf archive in your game folder. Re-copy your game files.".into()
            } else if matches!(game_offset, Some(0x2215c35 | 0x23cf683)) {
                "30-Second Hang Watchdog (0x80000003): First-time shader/pipeline compile took over 30s. Simply click Play again — compiled shaders are already saved!".into()
            } else {
                "Game Assertion / Breakpoint (0x80000003): Check data\\7952987A\\crashes.log for the +0x offset, or verify your game files.".into()
            }
        }
        0xE06D_7363 => diagnose_cpp_exception(kind, crash_tail),
        78 => {
            // TENSOR: rays are not asked for (a GTX 1650 has none); the engine says itself what the card lacks.
            let why = crash_tail
                .lines()
                .find_map(|line| line.split_once("the graphics card cannot run this game:"))
                .map_or("it lacks what the engine draws with", |(_, why)| why.trim());
            format!("This graphics card cannot run the game: {why}. It needs a GTX 16, RTX 20 or RX 6000 series card or newer.")
        }
        101 if kind == Kind::Shaders => format!("Preparing the shaders broke off. {AGAIN}"),
        _ => format!("{}{BARE_CODE}{raw} ({hex:#010x})", kind.label()),
    }
}

/// An unhandled C++ exception (0xE06D7363): thrown by the game or by a graphics
/// component (driver, Streamline, frame generation). AURA's crash line names
/// what was thrown; it is shown, with a hint for the causes it points to.
fn diagnose_cpp_exception(kind: Kind, crash_tail: &str) -> String {
    let lower = crash_tail.to_ascii_lowercase();
    let thrown = crash_tail
        .lines()
        .find(|l| l.contains("0xe06d7363") || l.contains("0xE06D7363"))
        .and_then(|l| l.split_once("(C++ "))
        .map(|(_, rest)| rest.trim_end_matches(')').trim_end_matches(" thrown").to_owned());
    let said = crash_tail
        .lines()
        .filter_map(|l| l.trim().strip_prefix("title said:"))
        .map(str::trim)
        .find(|l| !l.is_empty());
    let mut message = format!(
        "{} stopped on an error the game or a graphics component did not handle (0xE06D7363)",
        kind.label()
    );
    if let Some(said) = said {
        let said: String = said.chars().take(140).collect();
        message.push_str(&format!(": the game said \"{said}\""));
    } else if let Some(thrown) = thrown {
        message.push_str(&format!(" ({thrown})"));
    }
    message.push_str(". ");
    let hint = if lower.contains("887a0005") || lower.contains("887a0006") || lower.contains("887a0007") {
        "The GPU driver reset: run Apply NVIDIA Profile in Settings -> Advanced, use Series S on 8 GB cards, and close browsers and overlays."
    } else if lower.contains("d3d12 xdxr error") || lower.contains("887e0003") {
        "D3D12 / Agility SDK initialization failed: open Runtimes -> verify Direct3D 12 Agility SDK, set tensor.exe to High Performance NVIDIA GPU in Windows Graphics Settings, and close overlays (RivaTuner/MSI Afterburner)."
    } else if lower.contains("8007000e") || lower.contains("bad_alloc") || lower.contains("out of memory") {
        "Windows ran out of memory: set your pagefile to System Managed and close other heavy apps."
    } else if lower.contains("sl.") || lower.contains("mfgunlocker") || lower.contains("nvngx") {
        "It came from DLSS / Frame Generation: turn off Built-in MFG-Unlocker or Frame Generation and update your NVIDIA driver."
    } else {
        "Update your GPU driver, try with Frame Generation and Built-in MFG-Unlocker off, and click Play again. If it keeps happening, report it on GitHub with your logs (Console -> Open Logs Folder)."
    };
    message.push_str(hint);
    message
}

#[cfg(test)]
mod tests {
    use super::*;

    /// What Play starts for the player's own settings (arguments and environment), written as JSON
    /// to `TENSOR_DUMP`: the bench starts the engine with the same. The settings are read from a copy.
    #[test]
    #[ignore = "reads the player's settings"]
    fn dump_play_command() {
        let out = PathBuf::from(std::env::var_os("TENSOR_DUMP").expect("TENSOR_DUMP"));
        let base = PathBuf::from(std::env::var_os("TENSOR_BASE").expect("TENSOR_BASE"));
        let temp = tempfile::tempdir().unwrap();
        fs::copy(base.join("launcher-config.json"), temp.path().join("launcher-config.json")).unwrap();
        let config = Config::load(temp.path()).unwrap();
        let root = runtime_dir(&config.paths.larp_exe).unwrap();
        let child = prepare_command(&config, &root, Kind::Play).unwrap();
        let env: serde_json::Map<String, serde_json::Value> = child
            .get_envs()
            .map(|(k, v)| (k.to_string_lossy().into_owned(), v.map_or(serde_json::Value::Null, |v| v.to_string_lossy().into())))
            .collect();
        let args: Vec<String> = child.get_args().map(|a| a.to_string_lossy().into_owned()).collect();
        let program = child.get_program().to_string_lossy().into_owned();
        let text = serde_json::json!({ "program": program, "root": root, "args": args, "env": env });
        fs::write(out, serde_json::to_vec_pretty(&text).unwrap()).unwrap();
    }

    /// TENSOR: the saves are not swapped under a game or beside another operation.
    #[test]
    fn saves_are_not_touched_while_the_game_runs() {
        let launcher = crate::Launcher {
            base: PathBuf::new(),
            operations: Arc::default(),
            settings_io: Arc::default(),
            runner: Runner::default(),
        };
        let refusal = |game_running: Result<bool>| {
            let touch = || -> Result<()> { panic!("the saves were touched") };
            launcher.with_saves(|| game_running, touch).unwrap_err().to_string()
        };
        // Started by another launcher, and by this one.
        assert_eq!(refusal(Ok(true)), "Close the game before moving saves.");
        launcher.runner.active.lock().unwrap().kind = Some(Kind::Play);
        assert_eq!(refusal(Ok(false)), "Close the game first");
        launcher.runner.active.lock().unwrap().kind = None;
        let operation = launcher.operations.lock().unwrap();
        assert_eq!(refusal(Ok(false)), "An installation is already in progress");
        drop(operation);
        // Nobody knows whether it runs.
        assert_eq!(refusal(Err(anyhow::anyhow!("no answer"))), "no answer");
        assert_eq!(launcher.with_saves(|| Ok(false), || Ok(1)).unwrap(), 1);
    }

    #[test]
    fn breakpoint_hints_require_the_actual_game_fault_site() {
        let diagnose = |tail: &str| diagnose_run(Kind::Play, Some(0x8000_0003_u32 as i32), None, tail);
        let direct = "unhandled exception 0x80000003 at larp-image-test.dll+0x2219650";
        // #485: +0x2219650 was frame 1. The breakpoint was at +0x22106e0.
        let frame = "larp: unhandled exception 0x80000003 at larp-image-test.dll+0x22106e0\n\
                     #1  larp-image-test.dll+0x2219650\n#2  larp-image-test.dll+0x2237178";
        for tail in [
            frame.to_owned(),
            format!("{direct}\n{frame}"),
            format!("{direct}0"),
            direct.replace("larp-image-test", "other"),
            direct.replace("0x80000003", "0xc0000005"),
            direct.replace("unhandled exception", "first-chance exception"),
        ] {
            let message = diagnose(&tail);
            assert!(!message.contains("DLAA") && !message.contains("appdata0"), "{message}");
        }
        for header in [direct.to_owned(), format!("larp: {direct}")] {
            assert!(diagnose(&header).contains("If you use Native/DLAA"));
        }
    }

    #[test]
    fn crash_record_is_scoped_to_this_process_and_launch() {
        let log = format!(
            "unix time 17, process 42\nlarp: panic on thread \"worker\": os error 1455\n\
             unix time 19, process 42\nlarp: unhandled exception 0xc000001d at aura.exe+0x28589f\n{}\
             unix time 20, process 142\nlarp: host GPU failure: device removed\n",
            "  #1  other.dll+0x1\n".repeat(40)
        );
        let record = latest_crash_record(&log, 42, 18).unwrap();
        assert!(record.starts_with("larp: unhandled exception"));
        assert!(!record.contains("1455") && !record.contains("device removed"));
        assert_eq!(latest_crash_record(&log, 42, 20), None);
        assert_eq!(latest_crash_record(&log, 2, 18), None);
    }

    #[test]
    fn illegal_instruction_only_reports_a_matching_site() {
        let code = Some(0xC000_001D_u32 as i32);
        let tail = "larp: unhandled exception 0xc000001d at aura.exe+0x28589f (code 07 85 e9)";
        let message = diagnose_run(Kind::Play, code, None, tail);
        assert!(message.contains("illegal instruction (0xC000001D) at aura.exe+0x28589f"));
        assert!(!message.contains("07 85"));
        for invalid in [
            String::new(),
            tail.replace("28589f", "xyz"),
            format!("{tail}\nlarp: unhandled exception 0xc0000005 at other.dll+0x1"),
        ] {
            let text = diagnose_run(Kind::Shaders, code, None, &invalid);
            assert!(text.starts_with("Prepare Shaders stopped on an illegal instruction (0xC000001D)."));
        }
    }

    #[test]
    fn gpu_exits_keep_their_code_even_after_a_caught_panic() {
        for code in [0x887A_0005_u32, 0x887A_0006, 0x887A_0007] {
            for kind in [Kind::Play, Kind::Shaders] {
                let text = diagnose_run(kind, Some(code as i32), Some("panicked at mips.rs:42"), "");
                assert!(text.starts_with(&format!("GPU failure (0x{code:08X})")), "{text}");
            }
        }
    }

    #[test]
    fn a_refused_card_is_told_why() {
        let tail = "the graphics card cannot run this game: it has no mesh shaders";
        for tail in [tail.to_owned(), format!("larp: {tail}\n")] {
            let text = diagnose_run(Kind::Play, Some(78), None, &tail);
            assert!(text.starts_with("This graphics card cannot run the game: it has no mesh shaders. "), "{text}");
        }
        assert!(diagnose_run(Kind::Play, Some(78), None, "").contains("it lacks what the engine draws with"));
    }

    #[test]
    fn fast_fail_needs_evidence_before_identifying_a_cause() {
        let panic = Some("panicked at mips.rs:42");
        let code = Some(0xC000_0409_u32 as i32);
        for exit in [code, Some(101)] {
            let text = diagnose_run(Kind::Play, exit, panic, "");
            assert!(text.contains("internal TENSOR error") && text.contains("mips.rs:42"));
            let pagefile = diagnose_run(Kind::Play, exit, panic, "The paging file is too small (os error 1455)");
            assert!(pagefile.contains("os error 1455"));
            let memory = diagnose_run(Kind::Play, exit, panic, "LLVM ERROR: out of memory");
            assert!(memory.contains("LLVM") && !memory.contains("1455"));
            let gpu = diagnose_run(Kind::Play, exit, panic, "larp: host GPU failure: device removed");
            assert!(gpu.contains("GPU failure") && !gpu.contains("internal TENSOR error"));
        }
        let fault = "unhandled exception 0xc0000409 at other.dll+0x1234";
        for text in [
            diagnose_run(Kind::Play, code, None, ""),
            diagnose_run(Kind::Play, code, panic, fault),
            diagnose_run(Kind::Play, Some(0xC000_0005_u32 as i32), panic, ""),
        ] {
            assert!(!text.contains("internal TENSOR error") && !text.contains("VRAM"), "{text}");
        }
    }

    #[test]
    fn cpp_exceptions_show_what_was_thrown() {
        let tail = "unhandled exception 0xe06d7363 at KERNELBASE.dll+0xc569a (C++ .J = 0x887e0003 thrown)\ntitle said: D3D12 XDXR Error:";
        let message = diagnose_run(Kind::Play, Some(0xE06D_7363_u32 as i32), None, tail);
        assert!(message.contains("0xE06D7363"), "{message}");
        assert!(message.contains("D3D12 XDXR Error:"), "{message}");
        let message = diagnose_run(Kind::Play, Some(0xE06D_7363_u32 as i32), None, "");
        assert!(message.contains("Update your GPU driver"), "{message}");
        assert!(!message.contains("exit code"), "{message}");
    }

    #[test]
    fn shader_prepare_crashes_get_their_own_advice() {
        let message = diagnose_run(Kind::Shaders, Some(0xC000_0005_u32 as i32), None, "");
        assert!(message.contains("Prepare Shaders again"), "{message}");
        assert!(!message.contains("MFG"), "{message}");
    }

    #[test]
    fn panics_are_not_reported_as_vram_problems() {
        let text = diagnose_panic(
            Kind::Shaders,
            Some(101),
            "panicked at crates\\larp-shader\\src\\emit\\bitcode\\opt.rs:4211:27:",
        );
        assert!(text.contains("internal TENSOR error (0x00000065)"));
        assert!(text.contains("opt.rs:4211"));
        assert!(!text.contains("VRAM"));
    }

    #[test]
    fn shader_progress_accepts_both_cli_formats() {
        assert_eq!(progress("PROGRESS 4/12 compiling"), Some((4, 12)));
        assert_eq!(
            progress("programs     59 translated of 60 (600 IR instructions)"),
            Some((59, 60))
        );
        assert_eq!(progress("PROGRESS 0/0"), None);
        assert_eq!(progress("containers   10 (1 duplicates skipped)"), None);
    }

    #[test]
    fn preparing_shaders_tells_of_the_whole_map_after_them() {
        let mut preparing = Preparing::default();
        let mut said = |text: &str| preparing.line(text);
        assert_eq!(said("cache_dir    C:\\cache"), None);
        assert_eq!(said("containers   scanning for shaders"), Some((MAKING.into(), None)));
        assert_eq!(said("PROGRESS 64/25753"), Some((format!("{MAKING}: 64 of 25753"), Some((64, 25753)))));
        assert_eq!(said("containers   looking for 19534 shaders in the game's files"), Some((LOOKING.into(), None)));
        let found = |n| Some((LOOKING.into(), Some((n, 19534))));
        assert_eq!(said("containers   812 of 19534 shaders found (files scanned: 31)"), found(812));
        assert_eq!(said("containers   19534 of 19534 shaders found"), found(19534));
        assert_eq!(said("pipelines    everything the title draws its map with"), Some((WHOLE_MAP.into(), None)));
        assert_eq!(said("PROGRESS 0/112143"), Some((format!("{WHOLE_MAP}: 0 of 112143"), Some((0, 112143)))));
        assert_eq!(said("pipelines    112143 ready, 5021 new (98304 translations from the cache, 12 new)"), None);
        assert_eq!(preparing.ready, Some((112143, 5021)));
        assert_eq!(preparing.line("pipelines    112143 ready, 40 new, 12 refused by the driver"), None);
        assert_eq!((preparing.ready, preparing.failure), (Some((112143, 40)), None));
    }

    #[cfg(windows)]
    #[test]
    fn preparing_shaders_that_failed_says_why() {
        use std::os::windows::process::ExitStatusExt;
        let ended = |code: u32, panic: Option<&str>, lines: &[&str]| {
            let fault = lines.iter().filter(|line| line.contains("commit limit")).map(|line| line.to_string()).collect();
            let mut preparing = Preparing::default();
            for line in lines {
                preparing.line(line);
            }
            let report = RunReport {
                exit: ExitStatus::from_raw(code),
                pid: 0,
                started: 0,
                unknown_prepare: false,
                compatibility_mode: false,
                panic: panic.map(str::to_owned),
                fault,
                fps: Vec::new(),
                pipelines: preparing.ready,
                failure: preparing.failure,
            };
            why(Kind::Shaders, &report, Path::new(""), Path::new(""))
        };
        let last = "pipelines    112143 ready, 5021 new, 12 refused by the driver";
        for reason in [
            "No Direct3D 12 device could be made with this PC's graphics card, so nothing can be prepared. Restart the PC; if it stays so, install the card's driver again.",
            "The disk is full: 3120 files could not be written. The whole map takes about 12 GB. Free some space and press the button again.",
            "17 files could not be written. Check the disk and press the button again.",
            "The graphics card was reset or its driver was replaced, so the rest could not be prepared. What is done is kept: press the button again.",
            "The disk is nearly full, so the rest was not prepared. The whole map takes about 12 GB. Free some space and press the button again.",
            "The PC ran out of memory for 7 pipelines. Close other programs and press the button again.",
        ] {
            assert_eq!(ended(1, None, &[last, reason]), reason);
            // (The two come from two pipes, in any order. An earlier panic was caught.)
            let caught = Some("panicked at mips.rs:42");
            assert_eq!(ended(1, caught, &[&format!("Error: {reason}"), last, "PROGRESS 5/10"]), reason);
        }
        let another = ["Error: no paths given and LARP_GAME_DIR is not set", "", "Caused by:", "    0: a file"];
        assert_eq!(ended(1, None, &another), "no paths given and LARP_GAME_DIR is not set");
        assert_eq!(ended(1, None, &[last]), "Prepare Shaders ended with exit code 1 (0x00000001)");
        // What the launcher explains better.
        assert!(ended(0xC000_0005, None, &another).contains("Prepare Shaders again"));
        assert!(ended(1, None, &["windows commit limit reached", another[0]]).contains("pagefile"));
        // It broke off.
        assert_eq!(ended(101, None, &another), format!("Preparing the shaders broke off. {AGAIN}"));
        let text = ended(101, Some("panicked at crates\\larp-gpu\\src\\pipeline.rs:42:7:"), &[]);
        assert!(text.contains("pipeline.rs:42:7. ") && text.ends_with(AGAIN), "{text}");
    }

    #[test]
    fn play_falls_back_only_for_missing_saved_bindings() {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path();
        let game = root.join("game");
        fs::create_dir_all(&game).unwrap();
        fs::create_dir_all(root.join("shader-replace")).unwrap();
        fs::write(game.join(GAME_EXE), b"exe").unwrap();
        let mut config = Config {
            paths: config::Paths {
                game_dir: game.clone(),
                larp_exe: root.join("aura.exe"),
                data_dir: root.join("data"),
                cache_dir: root.join("cache"),
                bindings: root.join("moved").join("bindings.ini"),
                ..Default::default()
            },
            ..Default::default()
        };
        let selected = |cfg: &Config| {
            let child = prepare_command(cfg, root, Kind::Play).unwrap();
            child
                .get_envs()
                .find(|(k, _)| *k == "LARP_MNK_BINDINGS")
                .and_then(|(_, v)| v.map(PathBuf::from))
                .unwrap()
        };
        let default = game.join("bindings.ini");
        assert_eq!(selected(&config), default);
        assert!(default.is_file() && !config.paths.bindings.exists());
        fs::write(&default, b"existing custom bindings").unwrap();
        assert_eq!(selected(&config), default);
        assert_eq!(fs::read(&default).unwrap(), b"existing custom bindings");
        config.paths.bindings = root.join("custom.ini");
        fs::write(&config.paths.bindings, b"custom").unwrap();
        assert_eq!(selected(&config), config.paths.bindings);
        config.paths.bindings = game.join(GAME_EXE);
        let err = prepare_command(&config, root, Kind::Play).unwrap_err();
        assert!(format!("{err:#}").contains("Key bindings file"));
    }

    #[test]
    fn play_sets_dlss_int8_environment_only_when_enabled() {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path().join("launcher");
        let game = temp.path().join("game");
        let runtime = game.join("bin").join("dlss-int8");
        fs::create_dir_all(&runtime).unwrap();
        fs::write(runtime.join("dlssg_sm86.dll"), b"marker").unwrap();
        fs::write(game.join(GAME_EXE), b"exe").unwrap();
        let mut config = Config {
            paths: config::Paths {
                game_dir: game,
                larp_exe: root.join("aura.exe"),
                data_dir: temp.path().join("data"),
                cache_dir: temp.path().join("cache"),
                ..Default::default()
            },
            ..Default::default()
        };

        let child = prepare_command(&config, &root, Kind::Play).unwrap();
        assert!(child.get_envs().all(|(key, value)| {
            !key.to_string_lossy().starts_with("LARP_DLSS_INT8") || value.is_none()
        }));

        config.launch.dlss_int8 = "m-int8".into();
        let child = prepare_command(&config, &root, Kind::Play).unwrap();
        let env: std::collections::HashMap<_, _> = child.get_envs().collect();
        assert_eq!(
            env[std::ffi::OsStr::new("LARP_DLSS_INT8")],
            Some(std::ffi::OsStr::new("m-int8"))
        );
        assert_eq!(
            env[std::ffi::OsStr::new("LARP_DLSS_INT8_DIR")],
            Some(runtime.as_os_str())
        );
    }

    #[test]
    fn mfg_first_launch_menu_is_marked_seen() {
        assert_eq!(mfg_menu_marked_seen("").unwrap(), "[Overlay]\r\nFirstLaunchMenuShown=1\r\n");
        assert_eq!(
            mfg_menu_marked_seen("[Overlay]\nLayoutScale=1.5\n[Diagnostics]\nLogging=0\n").unwrap(),
            "[Overlay]\r\nLayoutScale=1.5\r\nFirstLaunchMenuShown=1\r\n[Diagnostics]\r\nLogging=0\r\n"
        );
        assert_eq!(
            mfg_menu_marked_seen("[Overlay]\r\nFirstLaunchMenuShown=0\r\n").unwrap(),
            "[Overlay]\r\nFirstLaunchMenuShown=1\r\n"
        );
        assert_eq!(mfg_menu_marked_seen("[overlay]\nFirstLaunchMenuShown = 1\n"), None);
        assert_eq!(
            mfg_menu_marked_seen("[Diagnostics]\nLogging=0").unwrap(),
            "[Diagnostics]\r\nLogging=0\r\n\r\n[Overlay]\r\nFirstLaunchMenuShown=1\r\n"
        );
    }

    #[test]
    fn mfg_unlocker_auto_resolves_and_requires_streamline() {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path().join("bin");
        let game = temp.path().join("game");
        let mfg = root.join("mfg").join("MFGUnlocker.dll");
        fs::create_dir_all(mfg.parent().unwrap()).unwrap();
        fs::write(&mfg, b"dll").unwrap();

        let mut launch = config::LaunchOptions::default();
        assert!(launch.use_mfg_unlocker);
        assert_eq!(
            resolve_mfg_unlocker(&root, &game, &launch, false).unwrap(),
            None
        );
        assert_eq!(
            resolve_mfg_unlocker(&root, &game, &launch, true).unwrap(),
            Some(mfg.clone())
        );

        launch.use_mfg_unlocker = false;
        assert_eq!(
            resolve_mfg_unlocker(&root, &game, &launch, true).unwrap(),
            None
        );
    }

    /// Every `"LARP_*"` key literal in `prepare_command`'s source, so a key added there later
    /// without adding it to [`MANAGED_LARP_ENV_KEYS`] fails this test.
    fn prepare_command_literal_keys() -> Vec<String> {
        let source = include_str!("process.rs");
        let start = source.find("fn command_on(").expect("command_on in process.rs");
        // (up to its closing brace, the first line that is only `}`, whatever the line endings)
        let mut keys = Vec::new();
        let mut closed = false;
        for line in source[start..].lines() {
            if line.trim_end() == "}" {
                closed = true;
                break;
            }
            let mut rest = line;
            while let Some(at) = rest.find("\"LARP_") {
                let tail = &rest[at + 1..];
                let end = tail.find('"').expect("closing quote");
                keys.push(tail[..end].to_owned());
                rest = &tail[end + 1..];
            }
        }
        assert!(closed, "end of prepare_command");
        keys
    }

    /// A launch with every optional key turned on, and the engine's folder.
    fn every_option(temp: &Path) -> (Config, PathBuf) {
        let root = temp.join("launcher");
        let game = temp.join("game");
        let runtime = game.join("bin").join("dlss-int8");
        fs::create_dir_all(&runtime).unwrap();
        fs::write(runtime.join("dlssg_sm86.dll"), b"marker").unwrap();
        fs::write(game.join(GAME_EXE), b"exe").unwrap();
        let mut config = Config {
            paths: config::Paths {
                game_dir: game,
                larp_exe: root.join("aura.exe"),
                data_dir: temp.join("data"),
                cache_dir: temp.join("cache"),
                ..Default::default()
            },
            ..Default::default()
        };
        let launch = &mut config.launch;
        launch.ray_tracing = "full".into();
        launch.dlss_preset = "k".into();
        launch.dlss_int8 = "m-int8".into();
        launch.ultimate_edition = true;
        launch.allow_tearing = false;
        launch.ds_triggers = false;
        launch.ds_haptics = false;
        launch.ds_trigger_strength = "weak".into();
        launch.ds_lightbar = "off".into();
        launch.mip_bias = Some(-0.5);
        launch.kept_mips_mb = Some(1024);
        launch.dstorage_cache_gb = Some(4);
        (config, root)
    }

    #[test]
    fn every_key_prepare_command_sets_is_managed() {
        let literals = prepare_command_literal_keys();
        // (a sanity check that the scan found the body: these are set on every launch)
        for key in ["LARP_LOG", "LARP_GAME_DIR", "LARP_RT", "LARP_NO_TEARING", "LARP_XESS_FG", "LARP_XESS_PATH"] {
            assert!(literals.iter().any(|k| k == key), "{key} not found in prepare_command");
        }
        for key in &literals {
            assert!(is_managed_larp_env(key), "{key} is set by prepare_command but not managed");
        }
        for def in SETTINGS {
            if let Some(key) = def.env {
                assert!(is_managed_larp_env(&key.to_ascii_uppercase()), "SETTINGS env key {key} not managed");
            }
        }

        // And what a launch with every optional key turned on really sets.
        let temp = tempfile::tempdir().unwrap();
        let (config, root) = every_option(temp.path());
        let child = prepare_command(&config, &root, Kind::Play).unwrap();
        let set: Vec<String> = child
            .get_envs()
            .filter(|(_, value)| value.is_some())
            .map(|(key, _)| key.to_string_lossy().to_ascii_uppercase())
            .filter(|key| key.starts_with("LARP_") && RELEASE_DEFAULTS.iter().all(|(name, _)| name != key))
            .collect();
        // Hardware tracing must not be asked of a card that traces in software.
        assert!(!set.iter().any(|k| k == "LARP_RT"));
        for key in ["LARP_SOFT_RT_VOXELS", "LARP_AMBIENT", "LARP_DYN_LOD", "LARP_STREAM_KEEP_SMALL", "LARP_NO_TEARING", "LARP_MIP_BIAS", "LARP_KEPT_MIPS_MB", "LARP_DSTORAGE_CACHE_GB"] {
            assert!(set.iter().any(|k| k == key), "{key} not set by the test launch");
        }
        for key in &set {
            assert!(is_managed_larp_env(key), "{key} is set by prepare_command but not managed");
        }
    }

    /// What was prepared is found again only by a game with the same variables: the engine puts their values into the names
    /// of its translations and into the identity of its list of pipelines.
    #[test]
    fn shaders_are_prepared_with_the_variables_of_the_game() {
        // The engine counts neither: the player's keys, and the fewer workers beside a game that has to run evenly.
        const THE_GAMES_ALONE: [&str; 2] = ["LARP_MNK_BINDINGS", PIPELINE_WORKERS];
        let temp = tempfile::tempdir().unwrap();
        let (mut config, root) = every_option(temp.path());
        let launch = &mut config.launch;
        launch.engine = "tensor".into();
        launch.smooth_gtx = true;
        launch.vram_guard = true;
        launch.submit_ahead = true;
        launch.vsync = true;
        launch.weather_fix = true;
        launch.async_compute = false;
        for (gpu, gb) in [("NVIDIA GeForce GTX 1650", 4), ("NVIDIA GeForce RTX 4070", 12)] {
            let card = crate::hardware::Hardware::with_card(gpu, gb);
            for mode in ["auto", "light", "safe", "full"] {
                config.launch.ray_tracing = mode.into();
                let variables = |kind| -> std::collections::BTreeMap<String, String> {
                    let child = command_on(&config, &root, kind, &card).unwrap();
                    let set = child.get_envs().filter_map(|(key, value)| Some((key.to_str()?, value?.to_str()?)));
                    set.filter(|(key, _)| !THE_GAMES_ALONE.contains(key)).map(|(key, value)| (key.into(), value.into())).collect()
                };
                let shaders = variables(Kind::Shaders);
                assert_eq!(shaders, variables(Kind::Play), "{mode} on {gpu}");
                let rays = if card.needs_software_rt() || !["auto", "light"].contains(&mode) { "LARP_SOFT_RT_MISS" } else { "LARP_RT" };
                assert!(shaders.contains_key(rays), "{rays} for {mode} on {gpu}");
            }
        }
    }

    /// Where the engine is told nothing it lights the rooms by itself, so the switch has to say it both ways.
    #[test]
    fn rooms_are_lit_only_with_the_interior_light_on() {
        let temp = tempfile::tempdir().unwrap();
        let (mut config, root) = every_option(temp.path());
        for (gpu, gb, mode) in [
            ("NVIDIA GeForce GTX 1650", 4, "auto"),
            ("NVIDIA GeForce GTX 1650", 4, "full"),
            ("NVIDIA GeForce RTX 4070", 12, "safe"),
        ] {
            let card = crate::hardware::Hardware::with_card(gpu, gb);
            config.launch.ray_tracing = mode.into();
            for kind in [Kind::Play, Kind::Shaders] {
                let mut light = |on: bool| -> std::collections::BTreeMap<String, String> {
                    config.launch.interior_light = on;
                    let child = command_on(&config, &root, kind, &card).unwrap();
                    let set = child.get_envs().filter_map(|(key, value)| Some((key.to_str()?, value?.to_str()?)));
                    set.filter(|(key, _)| key.contains("_AMBIENT")).map(|(key, value)| (key.into(), value.into())).collect()
                };
                let on = light(true);
                assert_eq!((on["LARP_AMBIENT"].as_str(), on["LARP_MIRROR_AMBIENT"].as_str()), ("0.8", "1"), "{mode} on {gpu}");
                // Nothing else of it, and these two at nothing.
                let off = [("LARP_AMBIENT", "0"), ("LARP_MIRROR_AMBIENT", "0")].map(|(key, value)| (key.to_owned(), value.to_owned()));
                assert_eq!(light(false), std::collections::BTreeMap::from(off), "{mode} on {gpu}");
            }
        }
    }

    #[test]
    fn preparing_shaders_leaves_the_players_keys_alone() {
        let temp = tempfile::tempdir().unwrap();
        let (mut config, root) = every_option(temp.path());
        // (a file no game would start with)
        config.paths.bindings = temp.path().join("keys.txt");
        fs::write(&config.paths.bindings, b"").unwrap();
        assert!(prepare_command(&config, &root, Kind::Play).is_err());
        let child = prepare_command(&config, &root, Kind::Shaders).unwrap();
        assert_eq!(child.get_args().count(), 0);
        assert!(!config.paths.game_dir.join("bindings.ini").exists());
    }

    #[test]
    fn a_gtx_runs_with_the_rays_off_unless_full_was_chosen() {
        for (asked, gtx, other) in [
            ("auto", "safe", "hardware"),
            ("hardware", "safe", "hardware"),
            ("light", "safe", "hardware"),
            ("safe", "safe", "safe"),
            ("full", "full", "full"),
        ] {
            assert_eq!((ray_mode(asked, true), ray_mode(asked, false)), (gtx, other), "{asked}");
        }
    }

    #[test]
    fn unmanaged_larp_overrides_pass_through() {
        for key in [
            "LARP_PIPELINE_WORKERS",
            "LARP_SL_BUFFERS",
            "LARP_RT_FAST_TRACE",
            "LARP_SLFG_NO_CAMERA",
            "LARP_SHADER_OPT",
            "LARP_NO_MODS",
        ] {
            assert!(!is_managed_larp_env(key), "{key} is a user override and must not be cleared");
        }
        // (a managed key matches whatever case the variable was set in)
        assert!(is_managed_larp_env("LARP_RESOLUTION"));
        assert!(is_managed_larp_env("LARP_CACHE_DIR"));
    }
}
