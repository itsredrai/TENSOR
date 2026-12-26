use std::{
    env, fs,
    path::{Path, PathBuf},
};

use anyhow::{Context, Result, ensure};
use serde::{Deserialize, Serialize};

use crate::{
    hardware::{Hardware, Rays},
    settings::{self, DEFAULT},
    versions,
};

pub const GAME_EXE: &str = "game_scarlett_master.exe";
#[derive(Clone, Debug, Default, Deserialize, PartialEq, Serialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Paths {
    pub game_dir: PathBuf,
    /// The engine that runs.
    #[serde(deserialize_with = "engine_path")]
    pub larp_exe: PathBuf,
    /// The player's own AURA while TENSOR's engine is the chosen one (`versions`).
    pub aura_exe: PathBuf,
    pub data_dir: PathBuf,
    pub cache_dir: PathBuf,
    pub bindings: PathBuf,
    pub shader_replace: PathBuf,
}

/// From the file and from the page alike ([`versions::renamed`]).
fn engine_path<'de, D: serde::Deserializer<'de>>(path: D) -> std::result::Result<PathBuf, D::Error> {
    PathBuf::deserialize(path).map(versions::renamed)
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
#[serde(default, rename_all = "camelCase")]
pub struct LaunchOptions {
    /// "aura" or "tensor" (`versions`).
    pub engine: String,
    pub console: String,
    pub skip_intro: bool,
    pub stream_budget: Option<u64>,
    pub card_budget: Option<u64>,
    pub kept_mips_mb: Option<u64>,
    pub ultimate_edition: bool,
    pub vice_city_pack: bool,
    pub dlss_preset: String,
    pub dlss_int8: String,
    pub mip_bias: Option<f32>,
    pub subrender_workers: u8,
    pub lazy_pipelines: bool,
    pub perf_overlay: bool,
    pub hide_pipeline_banner: bool,
    pub auto_minimize: bool,
    pub game_language: String,
    pub ultrawide: bool,
    pub allow_tearing: bool,
    pub vsync: bool,
    pub async_compute: bool,
    pub weather_fix: bool,
    pub ds_triggers: bool,
    pub ds_trigger_strength: String,
    pub ds_lightbar: String,
    pub ds_haptics: bool,
    pub dstorage_cache_gb: Option<u64>,
    pub use_mfg_unlocker: bool,
    pub mfg_unlocker: PathBuf,
    /// "auto" (by the card), "hardware", "light", "safe" or "full": what was chosen. On a GTX all but "full" run as
    /// "safe", on a card with cores for rays "light" runs as "hardware" (`process::ray_mode`).
    pub ray_tracing: String,
    /// Ambient light for interiors when rays are not traced in hardware.
    pub interior_light: bool,
    /// Detail distance that follows the frame rate.
    pub auto_detail: bool,
    /// The frame rate that detail distance aims at.
    pub detail_target: u32,
    /// Thin near textures too before the card runs out of memory.
    pub vram_guard: bool,
    /// Windows' High performance plan while the game runs.
    pub high_power: bool,
    /// Send the card's work from a thread of its own.
    pub submit_ahead: bool,
    pub smooth_gtx: bool,
    /// The stream budget leaves small categories (people) alone.
    pub keep_small: bool,
    /// Copy the saves before each start, when they changed.
    pub backup_saves: bool,
}

impl Default for LaunchOptions {
    fn default() -> Self {
        Self {
            engine: crate::versions::AURA.into(),
            console: "series-s".into(),
            skip_intro: true,
            stream_budget: None,
            card_budget: None,
            kept_mips_mb: None,
            ultimate_edition: false,
            vice_city_pack: false,
            dlss_preset: DEFAULT.into(),
            dlss_int8: "off".into(),
            mip_bias: None,
            subrender_workers: 8,
            lazy_pipelines: false,
            perf_overlay: false,
            hide_pipeline_banner: false,
            auto_minimize: true,
            game_language: "auto".into(),
            ultrawide: false,
            allow_tearing: true,
            vsync: false,
            async_compute: true,
            weather_fix: false,
            ds_triggers: true,
            ds_trigger_strength: "strong".into(),
            ds_lightbar: "dynamic".into(),
            ds_haptics: true,
            dstorage_cache_gb: Some(20),
            use_mfg_unlocker: true,
            mfg_unlocker: PathBuf::new(),
            ray_tracing: "auto".into(),
            interior_light: true,
            auto_detail: true,
            detail_target: 17,
            vram_guard: false,
            high_power: false,
            submit_ahead: false,
            smooth_gtx: false,
            keep_small: true,
            backup_saves: true,
        }
    }
}

/// Use the Windows display language, which may differ from the regional format.
pub fn system_language() -> Option<String> {
    #[cfg(windows)]
    {
        use windows::Win32::Globalization::{GetUserDefaultUILanguage, LCIDToLocaleName};
        let mut name = [0u16; 85];
        // SAFETY: the default sort ID is zero. The binding supplies the buffer length.
        let n = unsafe { LCIDToLocaleName(u32::from(GetUserDefaultUILanguage()), Some(&mut name), 0) };
        if n > 1 {
            return String::from_utf16(&name[..n as usize - 1]).ok();
        }
    }
    None
}

fn default_language() -> String {
    "auto".into()
}

pub const SUPPORTED_LANGUAGES: &[&str] = &[
    "auto", "en", "ru",
];

pub const SUPPORTED_GAME_LANGUAGES: &[&str] = &[
    "auto", "en-US", "fr-FR", "de-DE", "it-IT", "es-ES", "es-MX", "pt-BR", "pt-PT", "ru-RU",
    "pl-PL", "ko-KR", "zh-CN", "zh-TW",
];

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
#[serde(default)]
pub struct Config {
    pub paths: Paths,
    pub launch: LaunchOptions,
    /// "dark", "light" or "system".
    pub appearance: String,
    #[serde(default = "default_language")]
    pub language: String,
    /// Which starting settings this player was given ([`PRESET`]); 0: none.
    pub preset: u32,
    /// Set OptiScaler up by itself; off once the player has removed it.
    #[serde(rename = "autoOptiscaler")]
    pub auto_optiscaler: bool,
    #[serde(rename = "updateUrl")]
    pub update_url: String,
    #[serde(rename = "updateKey")]
    pub update_key: String,
}

/// Of the starting settings, which only a new installation gets.
const PRESET: u32 = 1;

impl Default for Config {
    fn default() -> Self {
        Self {
            paths: Paths::default(),
            launch: LaunchOptions::default(),
            appearance: "dark".into(),
            language: default_language(),
            preset: 0,
            auto_optiscaler: true,
            update_url: String::new(),
            update_key: String::new(),
        }
    }
}

impl Config {
    /// Gives a new installation the starting settings: whoever has settings or a configuration already keeps them as they are.
    /// Returns whether it did.
    pub fn start_with_preset(&mut self, base: &Path) -> Result<bool> {
        if self.preset >= PRESET || base.join("launcher-config.json").exists() {
            return Ok(false);
        }
        let data = data_dir(&self.paths.data_dir)?;
        let card = crate::hardware::detect();
        if settings::load(&data)?.is_empty() {
            settings::start_with_preset(&data, &card)?;
        }
        self.start_by_card(&card);
        self.preset = PRESET;
        self.save(base)?;
        Ok(true)
    }

    /// The launch options a new installation has with this card.
    fn start_by_card(&mut self, card: &Hardware) {
        let launch = &mut self.launch;
        // 1700 MB of streaming do not fit in what Windows leaves the game of 4 GB.
        launch.stream_budget = if card.under(5.0) { Some(1024) } else { card.under(7.0).then_some(1700) };
        launch.kept_mips_mb = card.under(7.0).then_some(64);
        launch.vram_guard = card.under(7.0);
        // A card that traces in hardware does so.
        launch.ray_tracing = "auto".into();
        launch.interior_light = true;
        launch.auto_detail = true;
        // Frames above it go into farther detail: a card that has more of them keeps them.
        launch.detail_target = match card.rays {
            Rays::Full => 60,
            Rays::Console if !card.under(7.0) => 40,
            _ => 30,
        };
        launch.keep_small = true;
        launch.high_power = true;
        launch.smooth_gtx = card.needs_software_rt();
        // OptiScaler brings its own.
        launch.use_mfg_unlocker = false;
    }

    /// Those of the launch options that follow from the PC, as a new installation has them. The page gives them again.
    pub fn start_launch(card: &Hardware) -> serde_json::Map<String, serde_json::Value> {
        const BY_PC: [&str; 15] = [
            "console", "asyncCompute", "lazyPipelines", "submitAhead", "rayTracing", "interiorLight", "autoDetail", "detailTarget",
            "keepSmall", "highPower", "useMfgUnlocker", "smoothGtx", "streamBudget", "keptMipsMb", "vramGuard",
        ];
        let mut config = Self::default();
        config.start_by_card(card);
        let Ok(serde_json::Value::Object(mut options)) = serde_json::to_value(&config.launch) else { return serde_json::Map::new() };
        options.retain(|key, _| BY_PC.contains(&key.as_str()));
        options
    }

    /// A first configuration: what lies beside the launcher, tuned to the card's memory.
    pub fn initial(base: &Path) -> Self {
        let mut launch = LaunchOptions::default();
        if crate::hardware::detect().vram_gb().is_some_and(|gb| gb < 7.0) {
            launch.stream_budget = Some(1700);
            launch.kept_mips_mb = Some(64);
        }
        let from_env = |key| {
            env::var_os(key)
                .filter(|v| !v.is_empty())
                .map(PathBuf::from)
        };
        let cwd = env::current_dir().ok();
        let launcher = env::current_exe().ok();
        let beside = launcher.as_deref().and_then(Path::parent);
        let game_dir = from_env("LARP_GAME_DIR")
            .or_else(|| {
                [cwd.as_deref(), beside, beside.and_then(Path::parent)]
                    .into_iter()
                    .flatten()
                    .find(|dir| dir.join(GAME_EXE).is_file())
                    .map(Path::to_owned)
            })
            .unwrap_or_default();
        let larp_exe = [beside, cwd.as_deref(), Some(game_dir.as_path())]
            .into_iter()
            .flatten()
            .filter(|dir| !dir.as_os_str().is_empty())
            .flat_map(|dir| {
                [
                    dir.join(versions::EXE),
                    dir.join("bin").join(versions::EXE),
                    dir.join("aura.exe"),
                    dir.join("bin").join("aura.exe"),
                    dir.join("vodka.exe"),
                    dir.join("bin").join("vodka.exe"),
                    dir.join("larp.exe"),
                    dir.join("bin").join("larp.exe"),
                ]
            })
            .find(|file| file.is_file())
            .unwrap_or_default();
        let bindings = from_env("LARP_MNK_BINDINGS").unwrap_or_else(|| {
            let file = game_dir.join("bindings.ini");
            if file.is_absolute() && file.is_file() {
                file
            } else {
                PathBuf::new()
            }
        });
        let data_dir = from_env("LARP_DATA_DIR").unwrap_or_else(|| {
            let packaged = game_dir.join("data");
            if packaged.is_absolute() && packaged.is_dir() {
                packaged
            } else {
                base.join("data")
            }
        });
        Self {
            paths: Paths {
                game_dir,
                larp_exe,
                aura_exe: PathBuf::new(),
                data_dir,
                bindings,
                cache_dir: from_env("LARP_CACHE_DIR").unwrap_or_else(|| base.join("cache")),
                shader_replace: from_env("LARP_SHADER_REPLACE").unwrap_or_default(),
            },
            launch,
            ..Self::default()
        }
    }

    pub fn load(base: &Path) -> Result<Self> {
        let path = base.join("launcher-config.json");
        match fs::read(&path) {
            Ok(bytes) => {
                let mut config: Self = serde_json::from_slice(&bytes)
                    .with_context(|| format!("Reading {}", path.display()))?;
                let beside = env::current_exe()
                    .ok()
                    .and_then(|exe| exe.parent().map(Path::to_owned));
                let mut dirty = migrate_core_exe(&mut config.paths, beside.as_deref());
                // TENSOR Lite lowered detail and shadows; the one build left looks as AURA does.
                if config.launch.engine == "lite" {
                    config.launch.engine = "tensor".into();
                    dirty = true;
                }
                let clamped = config.launch.subrender_workers.clamp(5, 8);
                if clamped != config.launch.subrender_workers {
                    config.launch.subrender_workers = clamped;
                    dirty = true;
                }
                if !SUPPORTED_LANGUAGES.contains(&config.language.as_str()) {
                    config.language = default_language();
                    dirty = true;
                }
                if !SUPPORTED_GAME_LANGUAGES.contains(&config.launch.game_language.as_str()) {
                    config.launch.game_language = "auto".into();
                    dirty = true;
                }
                if dirty {
                    let _ = config.save(base);
                }
                Ok(config)
            }
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(Self::initial(base)),
            Err(error) => Err(error).with_context(|| format!("Opening {}", path.display())),
        }
    }

    pub fn save(&self, base: &Path) -> Result<()> {
        self.validate()?;
        let mut bytes = serde_json::to_vec_pretty(self)?;
        bytes.push(b'\n');
        settings::atomic_write(&base.join("launcher-config.json"), &bytes)
    }

    pub fn validate(&self) -> Result<()> {
        let options = &self.launch;
        ensure!(
            matches!(options.console.as_str(), "series-x" | "series-s"),
            "Choose a console"
        );
        ensure!(
            matches!(
                options.dlss_preset.as_str(),
                "default" | "M" | "L" | "K" | "J" | "E" | "D" | "C" | "B" | "A"
            ),
            "Choose a supported DLSS preset"
        );
        ensure!(
            matches!(
                options.dlss_int8.as_str(),
                "off"
                    | "auto-precision"
                    | "auto-performance"
                    | "m-int8"
                    | "m-perf"
                    | "l-int8"
                    | "l-perf"
            ),
            "Choose a supported DLSS INT8 mode"
        );
        ensure!(
            matches!(options.ray_tracing.as_str(), "auto" | "hardware" | "light" | "safe" | "full"),
            "Choose a ray tracing mode"
        );
        ensure!([versions::AURA, "tensor"].contains(&options.engine.as_str()), "Unknown engine version");
        ensure!((15..=60).contains(&options.detail_target), "Detail must aim at 15 to 60 FPS");
        ensure!(
            SUPPORTED_LANGUAGES.contains(&self.language.as_str()),
            "Choose a supported launcher language"
        );
        ensure!(
            SUPPORTED_GAME_LANGUAGES.contains(&options.game_language.as_str()),
            "Choose a supported game language"
        );
        ensure!(
            options.mip_bias.is_none_or(f32::is_finite),
            "Mip bias must be a finite number"
        );
        ensure!(
            (5..=8).contains(&options.subrender_workers),
            "Subrender workers must be between 5 and 8"
        );
        for (label, value) in [
            ("Stream budget", options.stream_budget),
            ("Card budget", options.card_budget),
        ] {
            ensure!(
                value.is_none_or(|amount| (1..=(u64::MAX >> 20)).contains(&amount)),
                "{label} must be a positive number of MB"
            );
        }
        ensure!(
            options
                .dstorage_cache_gb
                .is_none_or(|amount| amount <= (u64::MAX >> 30)),
            "DirectStorage cache cap is too large"
        );
        ensure!(matches!(self.appearance.as_str(), "dark" | "light" | "system"), "Unknown appearance");
        Ok(())
    }
}

pub fn absolute(path: &Path) -> Result<PathBuf> {
    ensure!(path.is_absolute(), "Choose an absolute path");
    // Keep the user-facing Windows path syntax for arguments and environment variables.
    Ok(path.to_owned())
}

fn is_in_source_tree(path: &Path) -> bool {
    path.ancestors().any(|dir| dir.join(".larp-root").is_file())
}

pub fn writable_dir(path: &Path) -> Result<PathBuf> {
    let path = absolute(path)?;
    let parent = path
        .ancestors()
        .find(|dir| dir.exists())
        .context("This drive does not exist")?;
    let resolved = parent.canonicalize()?;
    ensure!(resolved.is_dir(), "{} is a file", parent.display());
    ensure!(
        !is_in_source_tree(&resolved),
        "Choose a folder outside the LARP source tree"
    );
    Ok(path)
}

pub fn data_dir(path: &Path) -> Result<PathBuf> {
    let dir = writable_dir(path)?;
    writable_dir(&dir.join("7952987A"))?;
    Ok(dir)
}

pub fn is_launcher_exe(path: &Path) -> bool {
    let by_name = path
        .file_name()
        .and_then(|n| n.to_str())
        .is_some_and(|n| {
            ["tensor-launcher.exe", "TENSOR Launcher.exe", "Aura Launcher.exe", "vodka-launcher.exe", "larp-launcher.exe"]
                .iter()
                .any(|name| n.eq_ignore_ascii_case(name))
        });
    if by_name {
        return true;
    }
    if let (Ok(given), Ok(current)) = (path.canonicalize(), std::env::current_exe().and_then(|p| p.canonicalize())) {
        return given == current;
    }
    false
}

pub fn validate_path(key: &str, path: &Path) -> Result<()> {
    match key {
        "gameDir" => {
            ensure!(
                absolute(path)?.join(GAME_EXE).is_file(),
                "Select the folder containing {GAME_EXE}"
            );
        }
        "larpExe" | "auraExe" => {
            let path = versions::renamed(path.to_owned());
            let ours = path.file_name().is_some_and(|name| name == versions::EXE);
            ensure!(
                absolute(&path)?.is_file()
                    && path
                        .extension()
                        .is_some_and(|ext| ext.eq_ignore_ascii_case("exe")),
                if ours { versions::MISSING } else { "Select the engine: tensor.exe or aura.exe" }
            );
            ensure!(
                !is_launcher_exe(&path),
                "That is a launcher, not the engine. Select tensor.exe instead."
            );
        }
        "dataDir" => {
            data_dir(path)?;
        }
        "cacheDir" => {
            writable_dir(path)?;
        }
        "shaderReplace" => {
            ensure!(
                path.as_os_str().is_empty() || absolute(path)?.is_dir(),
                "Select a shader replacement folder"
            );
        }
        "bindings" | "mfgUnlocker" => {
            let ext = if key == "bindings" { "ini" } else { "dll" };
            ensure!(
                path.as_os_str().is_empty()
                    || (absolute(path)?.is_file()
                        && path
                            .extension()
                            .is_some_and(|given| given.eq_ignore_ascii_case(ext))),
                "Select an existing .{ext} file"
            );
        }
        _ => anyhow::bail!("Unknown path field"),
    }
    Ok(())
}

/// The folders an unpacked AURA release keeps beside its engine: the game folder chosen in it,
/// its saves and its compiled shaders. Empty where there are none.
pub fn beside_engine(exe: &Path) -> Paths {
    let mut found = Paths { larp_exe: exe.to_owned(), ..Paths::default() };
    let Some(root) = exe.parent().and_then(Path::parent) else {
        return found;
    };
    if let Ok(text) = fs::read_to_string(root.join("game-dir.txt")) {
        let dir = PathBuf::from(text.trim_start_matches('\u{feff}').trim().trim_matches('"'));
        if dir.is_absolute() && dir.join(GAME_EXE).is_file() {
            found.game_dir = dir;
        }
    }
    let existing = |name: &str| Some(root.join(name)).filter(|dir| dir.is_dir()).unwrap_or_default();
    found.data_dir = existing("data");
    found.cache_dir = existing("cache-aura");
    found
}

pub fn migrate_core_exe(paths: &mut Paths, beside: Option<&Path>) -> bool {
    let is_legacy_name = paths
        .larp_exe
        .file_name()
        .and_then(|n| n.to_str())
        .is_some_and(|n| n.eq_ignore_ascii_case("larp.exe"));
    if is_legacy_name
        && let Some(parent) = paths.larp_exe.parent()
    {
        let sibling = parent.join("vodka.exe");
        if sibling.is_file() {
            paths.larp_exe = sibling;
            return true;
        }
    }
    if (paths.larp_exe.as_os_str().is_empty() || !paths.larp_exe.is_file())
        && let Some(dir) = beside
    {
        // The core is tensor.exe; those of the engines it comes from are taken when there is no other.
        for name in [versions::EXE, "aura.exe", "vodka.exe"] {
            let beside_core = dir.join(name);
            if beside_core.is_file() {
                paths.larp_exe = beside_core;
                return true;
            }
        }
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_new_installation_starts_with_the_preset_and_changes_stay() {
        let dir = tempfile::tempdir().unwrap();
        let mut config = Config::default();
        config.paths.data_dir = dir.path().join("data");
        assert!(config.auto_optiscaler && config.start_with_preset(dir.path()).unwrap());
        assert_eq!(settings::load(&config.paths.data_dir).unwrap()["upscaler"], "tensor");
        assert_eq!(config.launch.ray_tracing, "auto");
        config.launch.detail_target = 35;
        config.save(dir.path()).unwrap();
        let mut again = Config::load(dir.path()).unwrap();
        assert!(!again.start_with_preset(dir.path()).unwrap());
        assert_eq!(again.launch.detail_target, 35);
    }

    #[test]
    fn whoever_plays_already_keeps_everything() {
        let dir = tempfile::tempdir().unwrap();
        let data = dir.path().join("data");
        let (file, played) = (dir.path().join("launcher-config.json"), settings::path(&data));
        settings::atomic_write(&played, b"frame_rate = 30").unwrap();
        // Settings without a configuration: only the launch options are new.
        let mut config = Config::default();
        config.paths.data_dir = data.clone();
        assert!(config.start_with_preset(dir.path()).unwrap());
        assert_eq!(config.launch.detail_target, 30);
        assert_eq!(fs::read_to_string(&played).unwrap(), "frame_rate = 30");
        // A configuration from before there were starting settings, with settings and without.
        let theirs = r#"{"launch": {"detailTarget": 40}}"#;
        fs::write(&file, theirs).unwrap();
        for has_settings in [true, false] {
            if !has_settings {
                fs::remove_file(&played).unwrap();
            }
            let mut config = Config::load(dir.path()).unwrap();
            config.paths.data_dir = data.clone();
            assert!(!config.start_with_preset(dir.path()).unwrap());
            assert_eq!(config.launch.detail_target, 40);
            assert_eq!((fs::read_to_string(&file).unwrap().as_str(), played.exists()), (theirs, has_settings));
        }
    }

    #[test]
    fn a_new_installation_starts_by_its_card() {
        let (off, console, full) = (["low", "low", "off"], ["low", "low", "on"], ["high", "high", "on"]);
        for (gpu, gb, budget, small, target, rays) in [
            ("NVIDIA GeForce GTX 1650", 4, Some(1024), true, 30, off),
            ("NVIDIA GeForce GTX 1660 SUPER", 6, Some(1700), true, 30, off),
            ("NVIDIA GeForce GTX 1080", 8, None, false, 30, off),
            ("AMD Radeon RX 580", 8, None, false, 30, off),
            ("NVIDIA GeForce RTX 3050 Laptop GPU", 4, Some(1024), true, 30, console),
            ("NVIDIA GeForce RTX 2060", 6, Some(1700), true, 30, console),
            ("NVIDIA GeForce RTX 4060", 8, None, false, 40, console),
            ("NVIDIA GeForce RTX 3070", 8, None, false, 60, full),
            ("AMD Radeon RX 6600", 8, None, false, 40, console),
        ] {
            let card = Hardware::with_card(gpu, gb);
            let mut config = Config::default();
            config.start_by_card(&card);
            let (launch, values) = (&config.launch, settings::start(&card));
            assert_eq!((launch.stream_budget, launch.kept_mips_mb, launch.vram_guard), (budget, small.then_some(64), small), "{gpu}");
            assert_eq!((launch.ray_tracing.as_str(), launch.detail_target), ("auto", target), "{gpu}");
            assert_eq!((launch.high_power, launch.use_mfg_unlocker, launch.smooth_gtx), (true, false, rays == off), "{gpu}");
            assert_eq!(["bvh_quality", "rt_local_shadows", "rt_dynamic_shadows"].map(|key| values[key].as_str()), rays, "{gpu}");
            let options = Config::start_launch(&card);
            assert_eq!((options.len(), &options["detailTarget"]), (15, &serde_json::json!(target)), "{gpu}");
        }
        // For the preview of the page: what it is told on a few PCs.
        if let Some(file) = env::var_os("TENSOR_STARTS") {
            let all = [("NVIDIA GeForce GTX 1650", 4), ("NVIDIA GeForce RTX 2060", 6), ("NVIDIA GeForce RTX 4070", 12)].map(|(gpu, gb)| {
                let card = Hardware::with_card(gpu, gb).with_screen(1920, 1080, 60);
                serde_json::json!({ "gpu": gpu, "launch": Config::start_launch(&card), "values": settings::start(&card) })
            });
            fs::write(file, serde_json::to_vec_pretty(&all).unwrap()).unwrap();
        }
    }

    #[test]
    fn lite_becomes_the_one_build() {
        let dir = tempfile::tempdir().unwrap();
        fs::write(dir.path().join("launcher-config.json"), r#"{"launch": {"engine": "lite", "enterEarly": true}}"#).unwrap();
        for _ in 0..2 {
            assert_eq!(Config::load(dir.path()).unwrap().launch.engine, "tensor");
        }
    }

    #[test]
    fn dlss_int8_defaults_to_off_and_validates_modes() {
        let mut config: Config =
            serde_json::from_str(r#"{"launch": {"dlssPreset": "K"}}"#).unwrap();
        assert_eq!(config.launch.dlss_int8, "off");
        for mode in [
            "off",
            "auto-precision",
            "auto-performance",
            "m-int8",
            "m-perf",
            "l-int8",
            "l-perf",
        ] {
            config.launch.dlss_int8 = mode.into();
            config.validate().unwrap();
        }
        config.launch.dlss_int8 = "unsupported".into();
        assert_eq!(
            config.validate().unwrap_err().to_string(),
            "Choose a supported DLSS INT8 mode"
        );
    }

    #[test]
    fn an_unpacked_release_gives_its_game_data_and_cache() {
        let dir = tempfile::tempdir().unwrap();
        let game = dir.path().join("game");
        let engine = dir.path().join("AURA").join("engine");
        fs::create_dir_all(&game).unwrap();
        fs::create_dir_all(&engine).unwrap();
        fs::create_dir_all(dir.path().join("AURA").join("data")).unwrap();
        fs::write(game.join(GAME_EXE), b"").unwrap();
        fs::write(dir.path().join("AURA").join("game-dir.txt"), format!("\u{feff}{}\r\n", game.display())).unwrap();
        let found = beside_engine(&engine.join("aura.exe"));
        assert_eq!(found.game_dir, game);
        assert_eq!(found.data_dir, dir.path().join("AURA").join("data"));
        assert_eq!(found.cache_dir, PathBuf::new());
    }

    #[test]
    fn launcher_language_follows_windows_unless_explicitly_chosen() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("launcher-config.json");
        for (json, expected) in [
            ("{}", "auto"),
            (r#"{"language":"en"}"#, "en"),
            (r#"{"language":"ru"}"#, "ru"),
            (r#"{"language":"ar"}"#, "auto"),
            (r#"{"language":"unknown"}"#, "auto"),
        ] {
            fs::write(&path, json).unwrap();
            let config = Config::load(dir.path()).unwrap();
            assert_eq!(config.language, expected);
            assert_eq!(config.launch.game_language, "auto");
            config.validate().unwrap();
        }
    }

    #[test]
    fn migrates_legacy_larp_exe_to_vodka_exe() {
        let dir = tempfile::tempdir().unwrap();
        let legacy = dir.path().join("larp.exe");
        let vodka = dir.path().join("vodka.exe");
        fs::write(&legacy, b"old").unwrap();
        fs::write(&vodka, b"new").unwrap();
        let mut paths = Paths {
            larp_exe: legacy,
            ..Paths::default()
        };
        assert!(migrate_core_exe(&mut paths, None));
        assert_eq!(paths.larp_exe, vodka);
    }

    #[test]
    fn config_round_trips_and_rejects_bad_values() {
        let dir = tempfile::tempdir().unwrap();
        let mut config = Config::initial(dir.path());
        config.launch.card_budget = Some(6144);
        config.launch.ray_tracing = "light".into();
        config.appearance = "light".into();
        config.save(dir.path()).unwrap();
        assert_eq!(Config::load(dir.path()).unwrap(), config);
        config.appearance = "ember".into();
        assert!(config.save(dir.path()).is_err());
        assert_eq!(Config::load(dir.path()).unwrap().appearance, "light");
    }
}
