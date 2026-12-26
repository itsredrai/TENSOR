use std::{
    collections::{BTreeMap, HashMap, HashSet},
    fs,
    path::Path,
};

use anyhow::{Context, Result, ensure};
use serde::Serialize;

use crate::hardware::{Hardware, Rays};

/// The table of the TENSOR engine, which has all that AURA has.
#[allow(dead_code)]
#[path = "../../../crates/larp-game/src/settings.rs"]
mod title;
/// What TENSOR added to it: AURA passes these over.
const ADDED: &[(&str, &str)] = &[
    ("frame_rate", "90"),
    ("frame_rate", "120"),
    ("frame_rate", "144"),
    ("frame_rate", "165"),
    ("frame_rate", "240"),
    ("upscaler", "tensor"),
];
pub use title::{Page, SETTINGS};

pub type Values = BTreeMap<String, String>;
pub const DEFAULT: &str = "default";

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Definition {
    key: &'static str,
    label: &'static str,
    description: &'static str,
    choices: Vec<&'static str>,
    /// Those of them AURA knows; none when it has no such setting.
    aura_choices: Vec<&'static str>,
    default_detail: Option<&'static str>,
    advanced: bool,
    /// When a change takes effect: "now", "reset" (a frame reset) or "start".
    when: String,
    /// An environment variable that wins over the file, when it is set.
    overridden: bool,
}

pub fn definitions() -> Vec<Definition> {
    SETTINGS
        .iter()
        .filter(|def| !def.ini_only())
        .map(|def| Definition {
            key: def.key,
            label: def.label,
            description: def.about,
            choices: def.choices.iter().map(|choice| choice.text).collect(),
            aura_choices: def
                .choices
                .iter()
                .map(|choice| choice.text)
                .filter(|text| !ADDED.contains(&(def.key, text)))
                .collect(),
            default_detail: def.target.layer_default(),
            advanced: def.page == Page::Untested,
            when: format!("{:?}", def.when).split(['(', ' ']).next().unwrap_or_default().to_ascii_lowercase(),
            overridden: def.env.is_some_and(|key| std::env::var_os(key).is_some_and(|v| !v.is_empty())),
        })
        .collect()
}

fn entry(line: &str) -> Option<(&str, &str)> {
    let line = line.trim();
    if line.starts_with([';', '#', '[']) {
        return None;
    }
    let (key, value) = line.split_once('=')?;
    Some((key.trim(), value.split([';', '#']).next()?.trim()))
}

fn parse_value(def: &title::Setting, value: &str) -> Option<&'static str> {
    if value.eq_ignore_ascii_case(DEFAULT) {
        return Some(DEFAULT);
    }
    def.choices
        .iter()
        .find(|choice| choice.text.eq_ignore_ascii_case(value))
        .or_else(|| {
            let number = value.parse::<f64>().ok()?;
            def.choices
                .iter()
                .find(|choice| (choice.value - number).abs() < 1e-4)
        })
        .map(|choice| choice.text)
}

fn parse(text: &str) -> Values {
    let mut values = Values::new();
    for (key, value) in text
        .trim_start_matches('\u{feff}')
        .lines()
        .filter_map(entry)
    {
        if let Some(def) = SETTINGS
            .iter()
            .find(|def| !def.at_launch() && !def.ini_only() && def.key == key)
            && let Some(value) = parse_value(def, value)
        {
            if value == DEFAULT {
                values.remove(key);
            } else {
                values.insert(key.into(), value.into());
            }
        }
    }
    values
}

pub fn read_optional(path: &Path) -> Result<String> {
    match fs::read_to_string(path) {
        Ok(text) => Ok(text),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(String::new()),
        Err(error) => Err(error).with_context(|| format!("Reading {}", path.display())),
    }
}

pub fn atomic_write(path: &Path, data: &[u8]) -> Result<()> {
    use std::io::Write;
    let parent = path
        .parent()
        .context("Destination has no parent directory")?;
    fs::create_dir_all(parent).with_context(|| format!("Creating {}", parent.display()))?;
    let mut file = tempfile::NamedTempFile::new_in(parent)?;
    file.write_all(data)?;
    file.as_file().sync_all()?;
    file.persist(path)
        .with_context(|| format!("Replacing {}", path.display()))?;
    Ok(())
}

pub fn path(data_dir: &Path) -> std::path::PathBuf {
    data_dir.join("7952987A").join("settings.ini")
}

/// The settings a new installation starts with, from a GTX 1650 that is played with them.
const PRESET: &str = include_str!("preset.ini");
/// What a card with cores for rays has instead of some of them, by [`Rays`].
const RAYS: &str = include_str!("preset-rays.ini");
const RAYS_FULL: &str = include_str!("preset-rays-full.ini");
/// What a card with 10 GB and more has.
const LARGE: &str = include_str!("preset-large.ini");

/// What this PC has instead of some lines of [`PRESET`]: rays and textures by its card, the size of the picture by its
/// screen, people and cars by its processor.
fn instead(pc: &Hardware) -> Values {
    let lines = |text: &str| -> Vec<(String, String)> {
        text.lines().filter_map(entry).map(|(key, value)| (key.to_owned(), value.to_owned())).collect()
    };
    let mut values = Values::from_iter(match pc.rays {
        Rays::None => Vec::new(),
        Rays::Console => lines(RAYS),
        Rays::Full => lines(RAYS_FULL),
    });
    if pc.vram_gb().is_some_and(|gb| gb >= 9.5) {
        values.extend(lines(LARGE));
    }
    if let Some(size) = size(pc) {
        values.insert("resolution".into(), size.into());
    }
    let crowd = match pc.cpu_power {
        ..8 => Some("65%"),
        20.. => Some("100%"),
        _ => None,
    };
    for key in ["crowd_density", "traffic_density"] {
        values.extend(crowd.map(|share| (key.to_owned(), share.to_owned())));
    }
    values
}

/// The size of the picture on this PC, where its screen is known.
fn size(pc: &Hardware) -> Option<&'static str> {
    let def = SETTINGS.iter().find(|def| def.key == "resolution")?;
    pc.size(def.choices.iter().map(|choice| choice.text))
}

/// The settings a new installation has on this PC.
pub fn start(pc: &Hardware) -> Values {
    let mut values = parse(PRESET);
    for (key, value) in instead(pc) {
        if value == DEFAULT {
            values.remove(&key);
        } else {
            values.insert(key, value);
        }
    }
    values
}

/// Puts the launcher's own settings in place. What was there before stays beside them.
pub fn start_with_preset(data_dir: &Path, pc: &Hardware) -> Result<()> {
    let path = path(data_dir);
    let before = read_optional(&path)?;
    if !before.trim().is_empty() {
        atomic_write(&path.with_file_name("settings.before-preset.ini"), before.as_bytes())?;
    }
    let preset = rewrite(PRESET, &instead(pc))?;
    atomic_write(&path, preset.replace("\r\n", "\n").replace('\n', "\r\n").as_bytes())
}

pub fn load(data_dir: &Path) -> Result<Values> {
    Ok(parse(&read_optional(&path(data_dir))?))
}

fn comment_only(line: &str) -> Option<String> {
    let (_, value) = line.split_once('=')?;
    let i = value.find([';', '#'])?;
    let leading = &line[..line.len() - line.trim_start().len()];
    Some(format!("{leading}{}", &value[i..]))
}

fn rewrite(text: &str, changes: &Values) -> Result<String> {
    let defs: HashMap<_, _> = SETTINGS.iter().filter(|def| !def.ini_only()).map(|def| (def.key, def)).collect();
    for (key, value) in changes {
        let def = defs
            .get(key.as_str())
            .with_context(|| format!("Unknown setting {key}"))?;
        ensure!(!def.at_launch(), "{key} is a launch setting");
        ensure!(
            value == DEFAULT || def.choices.iter().any(|choice| choice.text == value),
            "Invalid value for {}",
            def.label
        );
    }

    let (bom, source) = text
        .strip_prefix('\u{feff}')
        .map_or(("", text), |source| ("\u{feff}", source));
    let newline = if source.contains("\r\n") || source.is_empty() {
        "\r\n"
    } else {
        "\n"
    };
    let lines: Vec<_> = source.lines().collect();
    let last: HashMap<_, _> = lines
        .iter()
        .enumerate()
        .filter_map(|(i, line)| entry(line).map(|(key, _)| (key, i)))
        .collect();
    let mut explicit_defaults = HashSet::new();
    for (key, value) in lines.iter().filter_map(|line| entry(line)) {
        if let Some(def) = defs.get(key)
            && let Some(value) = parse_value(def, value)
        {
            if value == DEFAULT {
                explicit_defaults.insert(key);
            } else {
                explicit_defaults.remove(key);
            }
        }
    }
    let mut written = HashSet::new();
    let mut out = Vec::with_capacity(lines.len() + changes.len());
    for (i, line) in lines.into_iter().enumerate() {
        let Some((key, value)) = entry(line) else {
            out.push(line.to_owned());
            continue;
        };
        let Some(def) = defs.get(key) else {
            out.push(line.to_owned());
            continue;
        };

        if let Some(new) = changes.get(key) {
            if new != DEFAULT && last.get(key) == Some(&i) {
                let (prefix, value) = line.split_once('=').unwrap();
                let after_indent = value.trim_start();
                let whitespace = &value[..value.len() - after_indent.len()];
                let suffix = after_indent.find([';', '#']).map_or("", |pos| {
                    let start = after_indent[..pos].trim_end().len();
                    &after_indent[start..]
                });
                let suffix = if suffix.starts_with([';', '#']) {
                    format!(" {suffix}")
                } else {
                    suffix.to_owned()
                };
                out.push(format!("{prefix}={whitespace}{new}{suffix}"));
                written.insert(key);
            } else if let Some(comment) = comment_only(line) {
                out.push(comment);
            }
        } else if def.at_launch()
            || explicit_defaults.contains(key)
            || value.eq_ignore_ascii_case(DEFAULT)
        {
            if let Some(comment) = comment_only(line) {
                out.push(comment);
            }
        } else {
            out.push(line.to_owned());
        }
    }

    for (page, section) in [(Page::Picture, "picture"), (Page::Untested, "untested")] {
        let additions: Vec<_> = SETTINGS
            .iter()
            .filter_map(|def| {
                let value = changes.get(def.key)?;
                (def.page == page && value != DEFAULT && !written.contains(def.key))
                    .then(|| format!("{} = {value}", def.key))
            })
            .collect();
        if additions.is_empty() {
            continue;
        }
        let header = format!("[{section}]");
        if let Some(start) = out
            .iter()
            .rposition(|line| line.trim().eq_ignore_ascii_case(&header))
        {
            let end = out[start + 1..]
                .iter()
                .position(|line| line.trim_start().starts_with('['))
                .map_or(out.len(), |next| start + 1 + next);
            let after = (start + 1..end)
                .rev()
                .find(|i| entry(&out[*i]).is_some())
                .unwrap_or(start);
            out.splice(after + 1..after + 1, additions);
        } else {
            if out.last().is_some_and(|line| !line.is_empty()) {
                out.push(String::new());
            }
            out.push(header);
            out.extend(additions);
        }
    }

    if out.is_empty() {
        return Ok(bom.to_owned());
    }
    Ok(format!("{bom}{}{newline}", out.join(newline)))
}

pub fn save(data_dir: &Path, changes: &Values) -> Result<Values> {
    let path = path(data_dir);
    let before = read_optional(&path)?;
    let after = rewrite(&before, changes)?;
    if before != after || !path.exists() {
        atomic_write(&path, after.as_bytes())?;
    }
    Ok(parse(&after))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// What the page gets, for a look at it without the launcher: into the file `TENSOR_DEFINITIONS`.
    #[test]
    #[ignore = "writes a file"]
    fn definitions_as_the_page_gets_them() {
        std::fs::write(std::env::var("TENSOR_DEFINITIONS").unwrap(), serde_json::to_string(&definitions()).unwrap()).unwrap();
    }

    #[test]
    fn what_only_our_engine_knows_is_marked() {
        let find = |key: &str| definitions().into_iter().find(|d| d.key == key).unwrap();
        let rate = find("frame_rate");
        assert!(rate.choices.contains(&"120") && !rate.aura_choices.contains(&"120") && rate.aura_choices.contains(&"60"));
        for (key, value) in ADDED {
            assert!(find(key).choices.contains(value), "{key} {value}");
        }
    }

    #[test]
    fn every_line_of_the_preset_is_a_setting_and_the_old_file_is_kept() {
        let lines: Vec<_> = PRESET.lines().filter_map(entry).collect();
        assert!(lines.len() > 50);
        let instead: Vec<_> = [RAYS, RAYS_FULL, LARGE].into_iter().flat_map(str::lines).filter_map(entry).collect();
        for (key, value) in lines.iter().chain(&instead) {
            let def = SETTINGS.iter().find(|def| def.key == *key).unwrap_or_else(|| panic!("{key}"));
            assert!(!def.at_launch() && parse_value(def, value).is_some(), "{key} = {value}");
        }
        // Each of them stands for a line of the preset, with another value.
        for (key, value) in &instead {
            assert_ne!(lines.iter().find(|(name, _)| name == key).unwrap_or_else(|| panic!("{key}")).1, *value, "{key}");
        }
        let dir = tempfile::tempdir().unwrap();
        atomic_write(&path(dir.path()), b"frame_rate = 30\r\n").unwrap();
        start_with_preset(dir.path(), &Hardware::with_card("NVIDIA GeForce GTX 1650", 4)).unwrap();
        assert_eq!(load(dir.path()).unwrap(), parse(PRESET));
        assert_eq!(load(dir.path()).unwrap()["frame_rate"], "120");
        let kept = path(dir.path()).with_file_name("settings.before-preset.ini");
        assert_eq!(fs::read_to_string(kept).unwrap(), "frame_rate = 30\r\n");
        // What the player changes afterwards is what is shown.
        save(dir.path(), &Values::from([("crowd_density".into(), "100%".into())])).unwrap();
        assert_eq!(load(dir.path()).unwrap()["crowd_density"], "100%");
        // Another PC has other values for some lines, and the page is told the same as is written.
        let small = Hardware::with_card("NVIDIA GeForce RTX 2060", 6).with_processor("Intel(R) Core(TM) i5-9400F CPU @ 2.90GHz", 6);
        let large = Hardware::with_card("NVIDIA GeForce RTX 4070", 12)
            .with_processor("AMD Ryzen 7 7800X3D 8-Core Processor", 16)
            .with_screen(2560, 1440, 165);
        for (pc, values) in [
            (small, [("rt_dynamic_shadows", Some("on")), ("bvh_quality", Some("low")), ("texture_detail", Some("1 level down")), ("tex_lod_scale_hd", Some("0.5")), ("crowd_density", Some("65%")), ("resolution", Some("1920x1080"))]),
            (large, [("rt_dynamic_shadows", Some("on")), ("bvh_quality", Some("high")), ("texture_detail", Some("full")), ("tex_lod_scale_hd", None), ("crowd_density", Some("100%")), ("resolution", Some("2560x1440"))]),
        ] {
            start_with_preset(dir.path(), &pc).unwrap();
            let written = load(dir.path()).unwrap();
            assert_eq!(written, start(&pc));
            for (key, value) in values {
                assert_eq!(written.get(key).map(String::as_str), value, "{key}");
            }
        }
    }

    #[test]
    fn upscaler_mode_native_loads_by_text_and_number() {
        for line in ["upscaler_mode = native\r\n", "upscaler_mode = 1.0\r\n"] {
            let temp = tempfile::tempdir().unwrap();
            let text = format!("[picture]\r\n{line}");
            atomic_write(&path(temp.path()), text.as_bytes()).unwrap();
            assert_eq!(load(temp.path()).unwrap()["upscaler_mode"], "native", "{line}");
        }
    }

    #[test]
    fn round_trip_preserves_comments_sections_and_f10_edits() {
        let temp = tempfile::tempdir().unwrap();
        let original = concat!(
            "\u{feff}; header\r\n[picture]\r\n",
            "frame_rate = 40 ; cap\r\n",
            "frame_rate = 60 # active\r\n",
            "resolution = 1280x720 ; launch only\r\n",
            "taa = default ; existing note\r\n",
            "upscaler_mode = 0.5\r\n",
            "newer_key = setting\r\n",
            "[untested]\r\n",
            "water_quality = high\r\n",
        );
        atomic_write(&path(temp.path()), original.as_bytes()).unwrap();
        assert_eq!(load(temp.path()).unwrap()["upscaler_mode"], "performance");
        let edits = Values::from([
            ("frame_rate".into(), "30".into()),
            ("motion_blur".into(), "off".into()),
            ("vehicle_hd_count".into(), "4".into()),
        ]);
        let loaded = save(temp.path(), &edits).unwrap();
        let updated = fs::read_to_string(path(temp.path())).unwrap();
        assert!(updated.starts_with("\u{feff}; header\r\n[picture]"));
        for comment in ["; cap", "# active", "; launch only", "; existing note"] {
            assert!(updated.contains(comment));
        }
        assert!(updated.contains("newer_key = setting"));
        assert_eq!(loaded["water_quality"], "high");
        assert_eq!(loaded["frame_rate"], "30");
        assert_eq!(loaded, load(temp.path()).unwrap());
        assert!(updated.contains("resolution = 1280x720 ; launch only"));
        assert!(!updated.contains(" = default"));
        assert_eq!(rewrite(&updated, &edits).unwrap(), updated);
    }

    #[test]
    fn removing_a_default_override_does_not_reactivate_a_duplicate() {
        let text = "taa = 1\ntaa = default\n";
        let cleaned = rewrite(text, &Values::new()).unwrap();
        assert!(parse(&cleaned).is_empty());
    }

    #[test]
    fn screen_effect_toggles_round_trip_through_settings_ini() {
        let temp = tempfile::tempdir().unwrap();
        let edits = Values::from([
            ("depth_of_field".into(), "off".into()),
            ("vignette".into(), "off".into()),
            ("aim_vignette".into(), "off".into()),
            ("dark_edges".into(), "off".into()),
            ("heat_haze".into(), "off".into()),
        ]);
        let loaded = save(temp.path(), &edits).unwrap();
        for key in ["depth_of_field", "vignette", "aim_vignette", "dark_edges", "heat_haze"] {
            assert_eq!(loaded.get(key).map(String::as_str), Some("off"), "{key}");
        }
        assert!(rewrite("", &Values::from([("resolution".into(), "1920x1080".into())])).unwrap().contains("resolution = 1920x1080"));
    }
}
