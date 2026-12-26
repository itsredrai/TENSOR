//! The settings menu over the game: toggled with F10, driven by a pad's
//! d-pad or left stick, A and B and the shoulders, or by the keyboard's
//! arrows, Enter, Escape, Tab and the page keys (`crate::modules::gameinput`
//! gives the buttons held at each of its polls). While it is open, and
//! until everything is let go after it closes, the title is given no pad
//! or keyboard input. Drawn by `larp_gpu::overlay`; its words are in
//! [`super::ru`] and [`super::en`].

use std::time::{Duration, Instant};

use larp_game::settings::{Page, Target, When, size_of};
use larp_gpu::overlay::{self, KeyHint, SettingsView, settings as look};
use look::{Control, Lead, Row, Setting, Tone};

use crate::modules::gameinput::mnk;
use crate::vehicle::AutoCenterMode;

use super::lang::{Trouble, Words, fill, words};
use super::{Pick, QUEUED, State, save, state};

/// The menu's actions, as bits of what is held.
pub const UP: u32 = 1;
pub const DOWN: u32 = 2;
pub const LEFT: u32 = 4;
pub const RIGHT: u32 = 8;
pub const CONFIRM: u32 = 0x10;
pub const BACK: u32 = 0x20;
pub const PREV_PAGE: u32 = 0x40;
pub const NEXT_PAGE: u32 = 0x80;
pub const TOGGLE: u32 = 0x100;
/// F7 switches the `first_person` option even when the menu is closed.
pub const FIRST_PERSON: u32 = 0x200;

/// The keyboard's page keys, which come as [`PREV_PAGE`] and [`NEXT_PAGE`]: they move along the
/// list ([`page_keys`]).
const JUMP_UP: u32 = 0x400;
const JUMP_DOWN: u32 = 0x800;

const DIRECTIONS: u32 = UP | DOWN | LEFT | RIGHT;
/// A direction held repeats after this, then this often.
const REPEAT_AFTER: Duration = Duration::from_millis(350);
const REPEAT_EVERY: Duration = Duration::from_millis(90);

/// TENSOR: the sections, named in [`Words::sections`].
const SECTIONS: usize = 5;
const PICTURE: usize = 1;
const CONTROLS: usize = 2;
const KEYS: usize = 3;
const UNTESTED: usize = 4;
const SECTION_ICONS: [&str; SECTIONS] = ["sliders-horizontal", "image", "gamepad-2", "keyboard", "flask-conical"];

/// The options of the first two sections in their order there. One of the Picture page not named
/// here ends the second.
const ORDER: [&[&str]; 2] = [
    &[
        "upscaler", "upscaler_mode", "scaling_mode", "upscaler_sharpening", "upscaler_sharpener", "ray_reconstruction",
        "frame_rate", "frame_generation", "frame_generator", "reflex", "texture_detail", "draw_scale", "crowd_density",
        "traffic_density",
    ],
    &[
        "resolution", "display_mode", "hdr", "gamma", "taa", "depth_of_field", "vignette", "aim_vignette", "dark_edges",
        "heat_haze", "motion_blur", "motion_blur_limit", "motion_blur_scale", "first_person", "sync_interval",
    ],
];

/// A change that resets the title's frame waits this long for the next press, so that stepping
/// past a choice does not reset the frame for it.
const SETTLE: Duration = Duration::from_millis(600);
/// The open menu looks this often whether what it says still holds (an upscaler that has
/// started, a mode the driver refused).
const LOOK_EVERY: Duration = Duration::from_millis(500);
/// Generated frames stutter on a card with so many gigabytes of memory. One with less is a part
/// of the processor and takes the PC's.
const LITTLE_MEMORY: std::ops::RangeInclusive<u64> = 2..=4;

/// AURA: the controls' section ends with two actions: export the menu's
/// settings and the controls to [`SHARE_FILE`] beside `settings.ini`, and import them from it.
const SHARE_FILE: &str = "tensor-settings-export.ini";
/// Its name before; one of that name is imported where there is none of the new.
const OLD_SHARE_FILE: &str = "larp-settings-export.ini";

fn share_path(s: &State) -> std::path::PathBuf {
    s.path.with_file_name(SHARE_FILE)
}

/// `text`, which names [`SHARE_FILE`] and the folder it is in.
fn with_file(s: &State, text: &str) -> String {
    let folder = s.path.parent().and_then(|p| p.file_name()).map(|name| name.to_string_lossy().into_owned());
    fill(text, &[SHARE_FILE, folder.as_deref().unwrap_or(".")])
}

/// What came of an action or of a change of the controls, said until the next press.
#[derive(Clone, Debug)]
struct Said {
    /// In place of the selected action's value: "Готово".
    value: Option<&'static str>,
    lead: String,
    about: String,
    tone: Tone,
}

impl Said {
    fn done(w: &Words, lead: String, about: String) -> Said {
        Said { value: Some(w.done), lead, about, tone: Tone::Plain }
    }

    fn failed(w: &Words, lead: &str, about: String) -> Said {
        Said { value: Some(w.failed), lead: lead.to_owned(), about, tone: Tone::Failure }
    }

    /// `bindings.ini` was not written: the log says why.
    fn not_saved(w: &Words, why: &str) -> Said {
        tracing::warn!("settings menu: bindings.ini not written ({why})");
        Said::failed(w, w.not_saved[0], w.not_saved[1].to_owned())
    }
}

/// Writes the options' values that are not the default and the controls to [`SHARE_FILE`].
fn export(s: &State, w: &Words) -> Said {
    let mut out = String::from(
        "; F10 settings and controls, exported. F10 > Controls > Import settings reads this file\n\
         ; when it lies beside settings.ini.\n[larp-settings]\nformat = larp-settings\nversion = 1\n\n[settings]\n",
    );
    let mut settings = 0;
    for opt in &s.opts {
        if let Some(i) = opt.wanted {
            out.push_str(&format!("{} = {}\n", opt.def.key, opt.def.choices[i].text));
            settings += 1;
        }
    }
    out.push_str("\n[controls]\n");
    let mut controls = 0;
    if let Some(text) = mnk::bindings_path().and_then(|p| std::fs::read_to_string(p).ok()) {
        for line in text.lines().map(str::trim) {
            if line.is_empty() || line.starts_with('#') || line.starts_with(';') || line.starts_with('[') || !line.contains('=') {
                continue;
            }
            out.push_str(line);
            out.push('\n');
            controls += 1;
        }
    }
    let path = share_path(s);
    match save(&path, &out) {
        Ok(()) => {
            println!("settings       menu: {settings} settings and {controls} controls exported to {}", path.display());
            Said::done(w, (w.exported)(settings, controls), with_file(s, w.exported_to))
        }
        Err(e) => {
            tracing::warn!("settings menu: {} not written ({e})", path.display());
            let full = e.kind() == std::io::ErrorKind::StorageFull;
            Said::failed(w, w.not_written, fill(if full { w.disk_full } else { w.denied }, &[enter(s.menu.pad)]))
        }
    }
}

/// Reads [`SHARE_FILE`]: each setting through the menu's own change, the controls in one write.
fn import(s: &mut State, w: &Words) -> Said {
    let read = |name| std::fs::read_to_string(s.path.with_file_name(name)).ok().map(|text| (name, text));
    let Some((file, text)) = [SHARE_FILE, OLD_SHARE_FILE].into_iter().find_map(read) else {
        return Said::failed(w, w.no_file, with_file(s, w.no_file_about));
    };
    let (mut section, mut settings, mut skipped) = (String::new(), 0, 0);
    let mut controls = Vec::new();
    for line in text.lines().map(str::trim) {
        if line.is_empty() || line.starts_with(';') || line.starts_with('#') {
            continue;
        }
        if let Some(name) = line.strip_prefix('[').and_then(|l| l.strip_suffix(']')) {
            section = name.trim().to_ascii_lowercase();
            continue;
        }
        let Some((key, value)) = line.split_once('=') else { continue };
        let (key, value) = (key.trim(), value.trim());
        match section.as_str() {
            "settings" => {
                let Some(o) = s.opts.iter().position(|o| o.def.key.eq_ignore_ascii_case(key)) else {
                    skipped += 1;
                    continue;
                };
                let def = s.opts[o].def;
                let to = if value.eq_ignore_ascii_case("default") {
                    Some(None)
                } else {
                    def.choices.iter().position(|c| c.text.eq_ignore_ascii_case(value)).map(Some)
                };
                match to {
                    Some(to) if s.opts[o].env.is_none() && !hidden(def, index(to)) => {
                        change(s, o, to);
                        settings += 1;
                    }
                    _ => skipped += 1,
                }
            }
            "controls" => controls.push((key.to_owned(), value.to_owned())),
            _ => {}
        }
    }
    let mut refused = false;
    let controls = if controls.is_empty() {
        0
    } else {
        mnk::import_bindings(&controls).unwrap_or_else(|e| {
            tracing::warn!("settings menu: the controls of {file} not taken ({e})");
            refused = true;
            0
        })
    };
    println!("settings       menu: {settings} settings and {controls} controls imported, {skipped} left out");
    let left_out = if skipped == 0 { String::new() } else { fill(w.skipped, &[&skipped.to_string()]) };
    if !refused {
        return Said::done(w, (w.imported)(settings, controls), left_out);
    }
    // The settings may have been taken all the same: how many, the text says.
    let about = [w.keys_not_imported[1], &(w.imported)(settings, 0), &left_out].join(" ");
    Said::failed(w, w.keys_not_imported[0], about.trim_end().to_owned())
}

const AIM_SENS_STEPS: &[f32] = &[
    0.0004, 0.0006, 0.0008, 0.0010, 0.0012, 0.0015, 0.0018, 0.0022, 0.0026, 0.0030, 0.0040, 0.0050,
    0.0060,
];

const STICK_SENS_STEPS: &[f32] = &[0.045, 0.075, 0.100, 0.135, 0.175, 0.220, 0.280, 0.350];

/// The rows of the controls' section.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum ControlRow {
    AimSensitivity,
    StickSensitivity,
    InvertY,
    SprintMode,
    KeyboardDriving,
    VehicleAutoCenter,
    NativeActions,
    WheelWeaponSwitch,
    PromptStyle,
    ResetDefaults,
    Export,
    Import,
}

impl ControlRow {
    pub(super) const ALL: [Self; 12] = [
        Self::AimSensitivity,
        Self::StickSensitivity,
        Self::InvertY,
        Self::SprintMode,
        Self::KeyboardDriving,
        Self::VehicleAutoCenter,
        Self::NativeActions,
        Self::WheelWeaponSwitch,
        Self::PromptStyle,
        Self::ResetDefaults,
        Self::Export,
        Self::Import,
    ];

    /// Its key in [`Words::rows`].
    pub(super) const fn key(self) -> &'static str {
        match self {
            Self::AimSensitivity => "AimSensitivity",
            Self::StickSensitivity => "Sensitivity",
            Self::InvertY => "InvertY",
            Self::SprintMode => "SprintMode",
            Self::KeyboardDriving => "KeyboardDriving",
            Self::VehicleAutoCenter => "VehicleAutoCenter",
            Self::NativeActions => "NativeActions",
            Self::WheelWeaponSwitch => "WheelWeaponSwitch",
            Self::PromptStyle => "PromptStyle",
            Self::ResetDefaults => "Reset",
            Self::Export => "Export",
            Self::Import => "Import",
        }
    }

    const fn icon(self) -> &'static str {
        match self {
            Self::AimSensitivity => "crosshair",
            Self::StickSensitivity | Self::InvertY | Self::WheelWeaponSwitch => "mouse",
            Self::SprintMode => "zap",
            Self::KeyboardDriving | Self::VehicleAutoCenter => "car",
            Self::NativeActions | Self::PromptStyle => "gamepad-2",
            Self::ResetDefaults => "rotate-ccw",
            Self::Export => "upload",
            Self::Import => "download",
        }
    }

    const fn is_action(self) -> bool {
        matches!(self, Self::ResetDefaults | Self::Export | Self::Import)
    }

    /// It replaces what the player has set, and asks for a second Enter.
    const fn asks(self) -> bool {
        matches!(self, Self::ResetDefaults | Self::Import)
    }

    /// Whether it needs mouse and keyboard to be on.
    const fn needs_keys(self) -> bool {
        !matches!(self, Self::Export | Self::Import)
    }
}

fn nearest_idx(steps: &[f32], cur: f32) -> usize {
    steps
        .iter()
        .enumerate()
        .min_by(|(_, a), (_, b)| (*a - cur).abs().total_cmp(&(*b - cur).abs()))
        .map_or(0, |(i, _)| i)
}

#[derive(Clone, Copy, Debug)]
struct Rebind {
    control_idx: usize,
    /// Wait for the Enter/A press that started rebinding to be released first.
    wait_release: bool,
}

/// Where the cursor is in a section: on `item`, wherever that stands as rows above it appear and
/// vanish, or at row `at` while it is not there.
#[derive(Clone, Copy, Debug, Default)]
struct Cursor {
    item: Option<Item>,
    at: usize,
}

#[derive(Default)]
pub(super) struct Menu {
    open: bool,
    page: usize,
    cursor: [Cursor; SECTIONS],
    /// A value chosen but not yet given ([`SETTLE`]): the option, its index in the option's
    /// picks (0 the default), and since when.
    chosen: Option<(usize, usize, Instant)>,
    /// While listening for a key or Mouse1..Mouse5 click to rebind.
    rebind: Option<Rebind>,
    /// Swallow keys until all keys are released after a rebind finishes.
    rebind_swallow: bool,
    /// What was held at the last poll.
    held: u32,
    /// The direction repeating and when it repeats next.
    repeat: Option<(u32, Instant)>,
    /// Closed, and the title gets nothing until all is let go.
    swallow: bool,
    /// When it closed: the swallow lasts at most [`SWALLOW_MOST`] (AURA).
    closed_at: Option<Instant>,
    said: Option<Said>,
    /// The selected action waits for its second Enter ([`ControlRow::asks`]).
    asked: bool,
    /// The last press came from a pad: the help names its buttons.
    pad: bool,
    /// What is drawn, and when it was looked at last ([`LOOK_EVERY`]).
    shown: Option<(SettingsView, Instant)>,
}

/// A row the cursor can be on.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Item {
    /// By index into the state's options.
    Option(usize),
    Control(ControlRow),
    /// By index into `mnk::CONTROLS`.
    Key(usize),
}

/// The number option `key` stands at, by the launcher or the file, else the title's own.
fn number_of(s: &State, key: &str) -> Option<f64> {
    let opt = s.opts.iter().find(|o| o.def.key == key)?;
    let ours = opt.env.as_ref().map(|e| e.1).or_else(|| opt.wanted.map(|i| opt.def.choices[i].value));
    ours.or(opt.title)
}

#[cfg(not(test))]
use larp_gpu::dlss::can_answer;
/// In a test all can, but the one [`tests::BROKEN`] names.
#[cfg(test)]
fn can_answer(upscaler: u32) -> bool {
    tests::BROKEN.with(|broken| broken.get() != Some(upscaler))
}

/// What upscales: the one asked for, or TENSOR's where that one cannot start, or the title's own where
/// neither can; else the one the layer took ([`larp_gpu::dlss`]'s numbers).
fn upscaler(s: &State) -> u32 {
    match number_of(s, "upscaler") {
        Some(v) if can_answer(v as u32) => v as u32,
        Some(_) if can_answer(larp_gpu::dlss::LIGHT) => larp_gpu::dlss::LIGHT,
        Some(_) => larp_gpu::dlss::OWN,
        None => larp_gpu::dlss::upscaler(),
    }
}

/// Whether option `key` has anything to act on as the others stand. A value still waiting
/// ([`Menu::chosen`]) does not count: rows do not come and go while stepping past it.
fn applies(s: &State, key: &str) -> bool {
    match key {
        "scaling_mode" => upscaler(s) == larp_gpu::dlss::OWN,
        "upscaler_mode" | "upscaler_sharpening" => upscaler(s) != larp_gpu::dlss::OWN,
        "upscaler_sharpener" | "ray_reconstruction" => upscaler(s) == larp_gpu::dlss::DLSS,
        "frame_generator" => number_of(s, "frame_generation").is_some_and(|v| v != 0.0),
        // The title's own value may not be known yet: then they are there.
        "motion_blur_limit" | "motion_blur_scale" => number_of(s, "motion_blur") != Some(0.0),
        _ => true,
    }
}

/// The rows of section `page`.
fn items(s: &State, page: usize) -> Vec<Item> {
    let shown = |of: Page| {
        s.opts
            .iter()
            .enumerate()
            .filter(move |(_, o)| o.def.page == of && !o.def.at_launch() && !o.def.ini_only())
    };
    match page {
        CONTROLS => ControlRow::ALL.map(Item::Control).into(),
        KEYS => (0..mnk::CONTROLS.len()).map(Item::Key).collect(),
        UNTESTED => shown(Page::Untested).map(|(i, _)| Item::Option(i)).collect(),
        _ => {
            let find = |key: &&str| shown(Page::Picture).find(|(_, o)| o.def.key == *key);
            let mut list: Vec<Item> =
                ORDER[page].iter().filter(|key| applies(s, key)).filter_map(find).map(|(i, _)| Item::Option(i)).collect();
            if page == PICTURE {
                let named = |key: &str| ORDER.iter().any(|keys| keys.contains(&key));
                list.extend(shown(Page::Picture).filter(|(_, o)| !named(o.def.key)).map(|(i, _)| Item::Option(i)));
            }
            list
        }
    }
}

/// The row of `list`, section `page`'s, the cursor is on.
fn standing_at(s: &State, page: usize, list: &[Item]) -> usize {
    let cursor = s.menu.cursor[page];
    let at = cursor.item.and_then(|item| list.iter().position(|&i| i == item));
    at.unwrap_or(cursor.at.min(list.len().saturating_sub(1)))
}

fn index(pick: Pick) -> usize {
    pick.map_or(0, |i| i + 1)
}

fn pick(index: usize) -> Pick {
    index.checked_sub(1)
}

/// Hide Native when the active profile, output or backend cannot use it.
/// Recheck on confirmation too, in case the backend changed while editing.
fn hidden(def: &larp_game::settings::Setting, index: usize) -> bool {
    matches!(def.target, Target::UpscalerScale)
        && pick(index).is_some_and(|i| def.choices[i].value == 1.0)
        && !larp_gpu::dlss::native_available()
}

/// The choice beside `from` (forwards or back), past those the menu leaves out; `from` itself
/// at an end.
fn step_choice(def: &larp_game::settings::Setting, from: usize, forwards: bool) -> usize {
    let mut at = from;
    loop {
        at = match (forwards, at) {
            (true, at) if at < def.choices.len() => at + 1,
            (false, at) if at > 0 => at - 1,
            _ => return from,
        };
        if !hidden(def, at) {
            return at;
        }
    }
}

/// The page keys of the keyboard as [`JUMP_UP`] and [`JUMP_DOWN`]; Tab and a pad's shoulders,
/// which come as the same actions, stay as they are.
fn page_keys(pressed: u32, raw_vks: &[u8]) -> u32 {
    let mut act = pressed;
    for (vk, from, to) in [(0x21, PREV_PAGE, JUMP_UP), (0x22, NEXT_PAGE, JUMP_DOWN)] {
        if pressed & from != 0 && raw_vks.contains(&vk) {
            act = act & !from | to;
        }
    }
    act
}

/// The menu's share of a poll of the input (without raw keyboard keys).
pub fn input(held: u32, anything: bool) -> bool {
    input_with_keys(held, anything, &[])
}

/// The menu's share of a poll of the input: `held` actions, `anything` pressed,
/// and `raw_vks` (currently held keyboard virtual keys for live key rebinding).
/// Returns true if the title is to get no input from this poll.
pub fn input_with_keys(held: u32, anything: bool, raw_vks: &[u8]) -> bool {
    let mut guard = state();
    let Some(s) = guard.as_mut() else {
        return false;
    };

    // While listening for a rebind, capture the next keyboard key or Mouse1..Mouse5 click.
    if s.menu.open
        && let Some(mut rb) = s.menu.rebind
    {
        if rb.wait_release {
            mnk::set_capturing_rebind(false);
            let _ = mnk::take_rebind_mouse_vk();
            if (held & CONFIRM) == 0 && raw_vks.is_empty() {
                rb.wait_release = false;
                s.menu.rebind = Some(rb);
                mnk::set_capturing_rebind(true);
            }
            s.menu.held = held;
            return true;
        }
        // A pad has no key to give: its B is the way out.
        if raw_vks.is_empty() && held & !s.menu.held & BACK != 0 {
            mnk::set_capturing_rebind(false);
            s.menu.rebind = None;
            s.menu.rebind_swallow = true;
            s.menu.held = held;
            show(s);
            return true;
        }
        let is_modifier = |vk: u8| matches!(vk, 0x10..=0x12 | 0xA0..=0xA5);
        let key_vk = mnk::take_rebind_mouse_vk()
            .or_else(|| raw_vks.iter().copied().find(|&vk| vk != 0 && !is_modifier(vk)))
            .or_else(|| raw_vks.iter().copied().find(|&vk| vk != 0));
        if let Some(vk) = key_vk {
            mnk::set_capturing_rebind(false);
            if vk == 0x79 /* VK_F10 */ {
                close(s);
                s.menu.held = held;
                return true;
            }
            s.menu.rebind = None;
            s.menu.rebind_swallow = true;
            let meta = mnk::CONTROLS[rb.control_idx];
            // Escape leaves the key as it was, Delete takes it away.
            if vk != 0x1B {
                let to = (vk != 0x2E).then_some(vk);
                s.menu.said = mnk::set_binding(meta.key, to).err().map(|e| Said::not_saved(words(), &e));
            }
            show(s);
        }
        s.menu.held = held;
        return true;
    }

    if s.menu.open && s.menu.rebind_swallow {
        let _ = mnk::take_rebind_mouse_vk();
        if raw_vks.is_empty() && held == 0 {
            s.menu.rebind_swallow = false;
        }
        s.menu.held = held;
        return true;
    }

    if s.menu.chosen.is_some_and(|(_, _, at)| at.elapsed() >= SETTLE) {
        settle(s);
        if s.menu.open {
            show(s);
        }
    }
    let pressed = held & !s.menu.held;
    s.menu.held = held;
    if pressed != 0 {
        s.menu.pad = raw_vks.is_empty();
    }
    if pressed & FIRST_PERSON != 0
        && let Some(o) = s.opts.iter().position(|o| o.def.target == Target::FirstPerson)
    {
        change(s, o, Some(usize::from(!crate::firstperson::on())));
        if s.menu.open {
            show(s);
        }
    }
    if pressed & TOGGLE != 0 {
        if s.menu.open {
            close(s);
        } else {
            s.menu.open = true;
            s.menu.swallow = false;
            show(s);
        }
        return true;
    }
    if !s.menu.open {
        if s.menu.swallow && anything {
            if s.menu.closed_at.is_none_or(|at| at.elapsed() < SWALLOW_MOST) {
                return true;
            }
            static SAID: std::sync::Once = std::sync::Once::new();
            SAID.call_once(|| {
                tracing::warn!(
                    keys = ?raw_vks,
                    "settings menu: something was still held a second after it closed; the title gets the input again"
                )
            });
        }
        s.menu.swallow = false;
        return false;
    }
    let now = Instant::now();
    let mut act = page_keys(pressed, raw_vks);
    match s.menu.repeat {
        _ if pressed & DIRECTIONS != 0 => {
            let d = pressed & DIRECTIONS;
            s.menu.repeat = Some((d & d.wrapping_neg(), now + REPEAT_AFTER));
        }
        Some((d, _)) if held & d == 0 => s.menu.repeat = None,
        Some((d, at)) if now >= at => {
            act |= d;
            s.menu.repeat = Some((d, now + REPEAT_EVERY));
        }
        _ => {}
    }
    if act != 0 {
        act_on(s, act);
    }
    let old = s.menu.shown.as_ref().is_none_or(|(_, at)| at.elapsed() >= LOOK_EVERY);
    if s.menu.open && (act != 0 || old) {
        show(s);
    }
    true
}

/// The longest the title is kept from the input after the menu closes, waiting for the key
/// that closed it to be let go: a key or button that never reads as let go (a pad's stuck
/// button, a key another program holds down) kept it from all input until the window lost the
/// focus (AURA).
const SWALLOW_MOST: Duration = Duration::from_millis(1000);
fn close(s: &mut State) {
    mnk::set_capturing_rebind(false);
    settle(s);
    s.menu.open = false;
    s.menu.rebind = None;
    s.menu.rebind_swallow = false;
    s.menu.repeat = None;
    s.menu.said = None;
    s.menu.asked = false;
    s.menu.shown = None;
    s.menu.swallow = true;
    s.menu.closed_at = Some(Instant::now());
    overlay::hide();
}

fn control_choice_count(row: ControlRow) -> usize {
    match row {
        ControlRow::AimSensitivity => AIM_SENS_STEPS.len(),
        ControlRow::StickSensitivity => STICK_SENS_STEPS.len(),
        ControlRow::InvertY
        | ControlRow::KeyboardDriving
        | ControlRow::NativeActions
        | ControlRow::WheelWeaponSwitch => 2,
        ControlRow::SprintMode => mnk::SprintMode::ALL.len(),
        ControlRow::VehicleAutoCenter => 3,
        ControlRow::PromptStyle => mnk::PromptMode::ALL.len(),
        ControlRow::ResetDefaults | ControlRow::Export | ControlRow::Import => 0,
    }
}

fn control_current_idx(row: ControlRow) -> usize {
    match row {
        ControlRow::AimSensitivity => nearest_idx(AIM_SENS_STEPS, mnk::aim_sensitivity()),
        ControlRow::StickSensitivity => nearest_idx(STICK_SENS_STEPS, mnk::stick_sensitivity()),
        ControlRow::InvertY => usize::from(mnk::invert_y()),
        ControlRow::SprintMode => mnk::SprintMode::ALL
            .iter()
            .position(|&m| m == mnk::sprint_mode())
            .unwrap_or(0),
        ControlRow::KeyboardDriving => usize::from(mnk::keyboard_driving_setting()),
        ControlRow::VehicleAutoCenter => match mnk::vehicle_auto_center_mode() {
            AutoCenterMode::Off => 0,
            AutoCenterMode::Auto => 1,
            AutoCenterMode::On => 2,
        },
        ControlRow::NativeActions => usize::from(mnk::native_actions_enabled()),
        ControlRow::WheelWeaponSwitch => usize::from(mnk::wheel_weapon_switch_enabled()),
        ControlRow::PromptStyle => mnk::PromptMode::ALL
            .iter()
            .position(|&m| m == mnk::prompt_mode())
            .unwrap_or(0),
        ControlRow::ResetDefaults | ControlRow::Export | ControlRow::Import => 0,
    }
}

/// A choice's text, as [`Words::value`] takes it.
fn control_choice_text(row: ControlRow, idx: usize) -> String {
    match row {
        ControlRow::AimSensitivity => {
            format!("{:.4}", AIM_SENS_STEPS[idx.min(AIM_SENS_STEPS.len() - 1)])
        }
        ControlRow::StickSensitivity => {
            format!("{:.3}", STICK_SENS_STEPS[idx.min(STICK_SENS_STEPS.len() - 1)])
        }
        ControlRow::InvertY
        | ControlRow::KeyboardDriving
        | ControlRow::NativeActions
        | ControlRow::WheelWeaponSwitch => {
            if idx != 0 { "on" } else { "off" }.to_owned()
        }
        ControlRow::SprintMode => mnk::SprintMode::ALL
            .get(idx)
            .copied()
            .unwrap_or_default()
            .as_str()
            .to_owned(),
        ControlRow::VehicleAutoCenter => match idx {
            0 => "off",
            1 => "auto",
            _ => "stock",
        }
        .to_owned(),
        ControlRow::PromptStyle => mnk::PromptMode::ALL
            .get(idx)
            .copied()
            .unwrap_or_default()
            .as_str()
            .to_owned(),
        ControlRow::ResetDefaults | ControlRow::Export | ControlRow::Import => String::new(),
    }
}

fn apply_control_choice(s: &mut State, row: ControlRow, idx: usize) {
    let on = idx != 0;
    let saved = match row {
        ControlRow::AimSensitivity => mnk::set_aim_sensitivity(AIM_SENS_STEPS[idx.min(AIM_SENS_STEPS.len() - 1)]),
        ControlRow::StickSensitivity => mnk::set_stick_sensitivity(STICK_SENS_STEPS[idx.min(STICK_SENS_STEPS.len() - 1)]),
        ControlRow::InvertY => mnk::set_invert_y(on),
        ControlRow::SprintMode => mnk::set_sprint_mode(mnk::SprintMode::ALL.get(idx).copied().unwrap_or_default()),
        ControlRow::KeyboardDriving => mnk::set_keyboard_driving(on),
        ControlRow::VehicleAutoCenter => mnk::set_vehicle_auto_center_mode(match idx {
            0 => AutoCenterMode::Off,
            1 => AutoCenterMode::Auto,
            _ => AutoCenterMode::On,
        }),
        ControlRow::NativeActions => mnk::set_native_actions_enabled(on),
        ControlRow::WheelWeaponSwitch => mnk::set_wheel_weapon_switch_enabled(on),
        ControlRow::PromptStyle => mnk::set_prompt_mode(mnk::PromptMode::ALL.get(idx).copied().unwrap_or_default()),
        ControlRow::ResetDefaults | ControlRow::Export | ControlRow::Import => return,
    };
    s.menu.said = saved.err().map(|e| Said::not_saved(words(), &e));
}

/// Gives the value chosen last, if one still waits.
fn settle(s: &mut State) {
    if let Some((o, at, _)) = s.menu.chosen.take()
        && !hidden(s.opts[o].def, at)
    {
        change(s, o, pick(at));
    }
}

/// Where option `o` stands in its picks: the value chosen last, else the file's. A saved Native
/// may have come from a different profile: it stands at the effective choice.
fn standing(s: &State, o: usize) -> usize {
    if let Some((_, at, _)) = s.menu.chosen.filter(|c| c.0 == o) {
        return at;
    }
    let opt = &s.opts[o];
    let current = index(opt.wanted);
    if hidden(opt.def, current) {
        index(opt.def.choices.iter().position(|c| c.text == "quality"))
    } else {
        current
    }
}
fn step_option(s: &mut State, o: usize, act: u32) {
    if s.opts[o].env.is_some() {
        return;
    }
    let def = s.opts[o].def;
    let from = standing(s, o);
    let mut to = step_choice(def, from, act & LEFT == 0);
    if act & CONFIRM != 0 && to == from {
        to = 0;
    }
    if to == from {
        return;
    }
    if matches!(s.opts[o].when(s.live), When::Reset) {
        s.menu.chosen = Some((o, to, Instant::now()));
    } else {
        change(s, o, pick(to));
    }
}

fn step_control(s: &mut State, row: ControlRow, act: u32, asked: bool) {
    if row.needs_keys() && !mnk::enabled() {
        return;
    }
    if row.is_action() {
        if act & CONFIRM == 0 {
            return;
        }
        // Nothing to load: said at once, not after the question.
        let nothing = row == ControlRow::Import && !share_path(s).exists();
        if row.asks() && !asked && !nothing {
            s.menu.asked = true;
            return;
        }
        let w = words();
        s.menu.said = Some(match row {
            ControlRow::Export => export(s, w),
            ControlRow::Import => import(s, w),
            _ => match mnk::reset_defaults() {
                Ok(_) => Said::done(w, w.controls_reset.to_owned(), String::new()),
                Err(e) => Said::not_saved(w, &e),
            },
        });
        return;
    }
    let (from, n) = (control_current_idx(row), control_choice_count(row));
    let to = if act & LEFT != 0 {
        from.saturating_sub(1)
    } else if from + 1 < n {
        from + 1
    } else if act & CONFIRM != 0 {
        0
    } else {
        from
    };
    if to != from {
        apply_control_choice(s, row, to);
    }
}

fn act_on(s: &mut State, act: u32) {
    let page = s.menu.page;
    let list = items(s, page);
    let at = standing_at(s, page, &list);
    s.menu.said = None;
    let asked = std::mem::take(&mut s.menu.asked);
    if act & (LEFT | RIGHT | CONFIRM) == 0 {
        settle(s);
    }
    if act & BACK != 0 {
        close(s);
        return;
    }
    if act & PREV_PAGE != 0 {
        s.menu.page = (page + SECTIONS - 1) % SECTIONS;
        return;
    }
    if act & NEXT_PAGE != 0 {
        s.menu.page = (page + 1) % SECTIONS;
        return;
    }
    let Some(&item) = list.get(at) else {
        return;
    };
    let last = list.len() - 1;
    let to = match act {
        _ if act & UP != 0 => at.checked_sub(1).unwrap_or(last),
        _ if act & DOWN != 0 => if at == last { 0 } else { at + 1 },
        _ if act & JUMP_UP != 0 => at.saturating_sub(look::JUMP),
        _ if act & JUMP_DOWN != 0 => (at + look::JUMP).min(last),
        _ => at,
    };
    s.menu.cursor[page] = Cursor { item: Some(list[to]), at: to };
    if to == at && act & (LEFT | RIGHT | CONFIRM) != 0 {
        match item {
            Item::Option(o) => step_option(s, o, act),
            Item::Control(row) => step_control(s, row, act, asked),
            Item::Key(i) if act & CONFIRM != 0 && mnk::enabled() => {
                s.menu.rebind = Some(Rebind { control_idx: i, wait_release: true });
            }
            Item::Key(_) => {}
        }
    }
}

/// TENSOR: for the bench's levers (`larp_gpu::cadence`): the option `key` becomes `text`, as by the
/// menu. Its text before; `None` if there is no such option or no such choice.
pub fn lever(key: &str, text: &str) -> Option<String> {
    let mut guard = state();
    let s = guard.as_mut()?;
    let o = s.opts.iter().position(|opt| opt.def.key == key)?;
    let to = super::parse(s.opts[o].def, text)?;
    let was = s.opts[o].wanted.map_or("default", |i| s.opts[o].def.choices[i].text);
    change(s, o, to);
    Some(was.to_owned())
}

/// The file's value of option `o` becomes `to`: written to the file at
/// once, and given to the title at once or at the next start.
fn change(s: &mut State, o: usize, to: Pick) {
    let opt = &mut s.opts[o];
    if opt.wanted == to {
        return;
    }
    let (was, def) = (opt.text(opt.wanted), opt.def);
    opt.wanted = to;
    let text = to.map_or("default", |i| def.choices[i].text);
    // What the launcher wrote meanwhile stays: only this option's line is the menu's.
    if let Ok(now) = std::fs::read_to_string(&s.path)
        && !now.trim().is_empty()
    {
        s.file = super::file::File::parse(&now);
    }
    s.file.set(def.key, text, def.page);
    let saved = match save(&s.path, &s.file.text()) {
        Ok(()) => format!("written to {}", s.path.display()),
        Err(e) => format!("not written to {} ({e})", s.path.display()),
    };
    let opt = &mut s.opts[o];
    let when = match opt.when(s.live) {
        w @ (When::Now | When::Reset) if !def.target.in_block() => {
            opt.running = to;
            super::ours(def.target, to.map(|i| def.choices[i].value));
            if w == When::Now { "at once, by the layer" } else { "at the title's frame reset, which the layer asks for" }
                .to_owned()
        }
        w @ (When::Now | When::Reset) => {
            opt.queued = Some(to);
            QUEUED.store(true, std::sync::atomic::Ordering::Release);
            if w == When::Now { "at once" } else { "at once, by the title's frame reset" }.to_owned()
        }
        When::Start(why) => format!("at the next start ({why})"),
    };
    println!(
        "settings       menu: {} {} -> {}, {when}; {saved}",
        def.key,
        was,
        opt.text(to)
    );
}

/// The text of option `o`'s number `v` in the menu's words.
fn value_text(s: &State, o: usize, v: f64, w: &Words) -> String {
    let opt = &s.opts[o];
    match opt.number(v).as_str() {
        // No upscaler of ours: the title's own.
        "off" if opt.def.target == Target::Upscaler => (w.value)("taau"),
        text => (w.value)(text),
    }
}

/// The text of option `o` at `pick`.
fn pick_text(s: &State, o: usize, pick: Pick, w: &Words) -> String {
    let def = s.opts[o].def;
    match pick {
        Some(i) => value_text(s, o, def.choices[i].value, w),
        None if def.target.layer_default().is_some() => w.auto.to_owned(),
        None => w.own.to_owned(),
    }
}

/// A value inside a sentence: "Сейчас вкл.", but "Сейчас FSR.".
fn inside(value: &str) -> String {
    let mut letters = value.chars();
    match letters.next() {
        Some(first) if !letters.clone().any(char::is_uppercase) => first.to_lowercase().chain(letters).collect(),
        _ => value.to_owned(),
    }
}

/// What option `o` stands at while it is left at default: a sentence, where that is known.
fn default_now(s: &State, o: usize, w: &Words) -> Option<String> {
    let opt = &s.opts[o];
    let text = match opt.def.target {
        Target::Upscaler => match larp_gpu::dlss::upscaler() {
            larp_gpu::dlss::DLSS => "dlss",
            larp_gpu::dlss::FSR => "fsr",
            larp_gpu::dlss::XESS => "xess",
            larp_gpu::dlss::LIGHT => "tensor",
            _ => return None,
        },
        // It depends on what the card can do.
        Target::FrameGenerator => return None,
        target => match target.layer_default() {
            Some(text) => text,
            None => return opt.title.map(|v| fill(w.own_now, &[&inside(&value_text(s, o, v, w))])),
        },
    };
    Some(fill(w.auto_now, &[&inside(&(w.value)(text))]))
}

/// Whether option `o`'s value is taken at the title's next start.
fn waits(s: &State, o: usize) -> bool {
    let opt = &s.opts[o];
    opt.env.is_none() && opt.wanted != opt.running && matches!(opt.when(s.live), When::Start(_))
}

/// Why option `o`, set to do something, does nothing. The layer's reports
/// ([`super::ours_status`]) are for the log's reader; what they say of normal work is left out.
fn trouble(s: &State, o: usize) -> Option<Trouble> {
    let opt = &s.opts[o];
    let target = opt.def.target;
    if s.menu.chosen.is_some_and(|c| c.0 == o) {
        return None;
    }
    // Left alone, or turned off: nothing is expected of it.
    let v = opt.env.as_ref().map(|e| e.1).or_else(|| opt.wanted.map(|i| opt.def.choices[i].value))?;
    if target.in_block() {
        return s.manager.is_none().then_some(Trouble::ThisBuild);
    }
    let idle = if matches!(target, Target::CrowdDensity | Target::TrafficDensity) { 1.0 } else { 0.0 };
    if v == idle || waits(s, o) {
        return None;
    }
    let status = super::ours_status(target);
    let says = |text: &str| status.contains(text);
    match target {
        Target::Upscaler if says("ot there:") => Some(Trouble::NoUpscaler),
        Target::UpscalerScale if v == 1.0 && says("native mode unavailable") => Some(Trouble::NoNative),
        Target::Reflex if says("Paused") => Some(Trouble::ReflexPaused),
        Target::Reflex if says("Not there:") || says("refused") => Some(Trouble::NoReflex),
        Target::FrameGeneration if says("Needs the layer's upscaler") => Some(Trouble::NeedsUpscaler),
        Target::FrameGeneration | Target::FrameGenerator if says("Not there:") => Some(no_frames(&status)),
        Target::Sharpening if says("failed:") => Some(Trouble::NoSharpening),
        Target::RayReconstruction if says("Unavailable") || says("Fell back") => Some(Trouble::NoRayReconstruction),
        Target::Hdr if says("Windows HDR is off") => Some(Trouble::HdrOff),
        Target::TextureDetail if says("not in effect") => Some(Trouble::ThisBuild),
        Target::CrowdDensity | Target::TrafficDensity if says("unavailable") => Some(Trouble::ThisBuild),
        _ => None,
    }
}

/// What the report of [`larp_gpu::dlssfg::status`] says where no frames are generated, and what that means for the
/// player; the first that is there counts.
const NO_FRAMES: [(&str, Trouble); 9] = [
    ("given up for the rest of the run", Trouble::GeneratorStopped),
    ("OptiScaler has the window", Trouble::OptiScalerGenerates),
    ("has the window in this run", Trouble::FromTheStart),
    ("does not answer the title's upscaler", Trouble::NeedsUpscaler),
    ("no hook for this build", Trouble::ThisBuild),
    // Streamline's (`sl_result.h`).
    ("slIsFeatureSupported result 2 ", Trouble::OldDriver),
    ("slIsFeatureSupported result 4 ", Trouble::NoGpuScheduling),
    // Nothing was named, and neither DLSS nor FSR is there.
    ("; FSR: ", Trouble::NoFrameGeneration),
    ("DLSS: ", Trouble::NoDlssFrames),
];

fn no_frames(status: &str) -> Trouble {
    NO_FRAMES.iter().find(|(words, _)| status.contains(words)).map_or(Trouble::NoFrameGeneration, |&(_, trouble)| trouble)
}

/// The size the title draws at and the output's, with the upscaler's mode as it stands.
fn sizes(s: &State, o: usize, w: &Words) -> Option<String> {
    let opt = &s.opts[o];
    let scale = match (&opt.env, pick(standing(s, o))) {
        (Some(env), _) => env.1,
        (None, Some(i)) => opt.def.choices[i].value,
        // The layer's default, as `super::ours` gives it.
        (None, None) => 0.5,
    };
    // This run's output: another chosen waits for the next start.
    let output = s.opts.iter().find(|o| matches!(o.def.target, Target::OutputSize { .. }))?;
    let (width, height) = size_of(output.written().or(output.title)?);
    if scale >= 1.0 || width == 0 || height == 0 {
        return None;
    }
    // As the title is told: F9 says the same.
    let (drawn_width, drawn_height) = larp_gpu::dlss::scaled_size(width as i32, height as i32, scale as f32, upscaler(s));
    let size = |width: i32, height: i32| (w.value)(&format!("{width}x{height}"));
    Some(fill(w.sizes, &[&size(drawn_width, drawn_height), &size(width as i32, height as i32)]))
}

/// The most the generator makes ("2x"), where more is asked for.
fn most_generated(s: &State, o: usize, w: &Words) -> Option<String> {
    let opt = &s.opts[o];
    if opt.def.target != Target::FrameGeneration || number_of(s, "frame_generation").unwrap_or(0.0) < 2.0 {
        return None;
    }
    let status = super::ours_status(opt.def.target);
    let (_, rest) = status.split_once("Its most is ")?;
    Some(fill(w.most_generated, &[&(w.value)(rest.trim_end_matches('.'))]))
}

/// The generator of the layer's own ("tensor"), as the setting names it.
const LIGHT_GENERATOR: f64 = 4.0;

/// The card's memory in gigabytes, where generated frames are too much for it. Not those of the layer's own generator:
/// it takes some thirty megabytes.
fn little_memory(s: &State, o: usize) -> Option<u64> {
    if s.opts[o].def.target != Target::FrameGeneration
        || number_of(s, "frame_generation").unwrap_or(0.0) == 0.0
        || number_of(s, "frame_generator") == Some(LIGHT_GENERATOR)
    {
        return None;
    }
    let gigabytes = overlay::card_memory().div_ceil(1 << 30);
    LITTLE_MEMORY.contains(&gigabytes).then_some(gigabytes)
}

/// The text under the list: what matters most, then what the setting does.
struct Top {
    lead: Option<Lead>,
    about: String,
}

impl Top {
    fn new(tone: Tone, lead: impl Into<String>, about: impl Into<String>) -> Top {
        Top { lead: Some(Lead { text: lead.into(), tone }), about: about.into() }
    }

    /// `more` after the rest, if each sentence still has a line of its own.
    fn add(mut self, more: &str) -> Top {
        let longer = format!("{} {more}", self.about);
        if look::lines(self.lead_text(), &longer) <= 3 {
            self.about = longer;
        }
        self
    }

    /// `more` after the rest in any case: without the first sentence where there is no room.
    fn must(mut self, more: &str) -> Top {
        self.about = format!("{} {more}", self.about);
        if look::lines(self.lead_text(), &self.about) > 3 {
            self.lead = None;
        }
        self
    }

    fn lead_text(&self) -> &str {
        self.lead.as_ref().map_or("", |lead| &lead.text)
    }
}

fn option_top(s: &State, o: usize, w: &Words) -> Top {
    let opt = &s.opts[o];
    let mut about = Words::find(w.options, opt.def.key).map_or(opt.def.about, |text| text.1).to_owned();
    if opt.def.target == Target::UpscalerScale {
        about = sizes(s, o, w).unwrap_or(about);
    }
    if let Some(trouble) = trouble(s, o) {
        return Top::new(Tone::Warning, w.broken, (w.trouble)(trouble));
    }
    if opt.lowered(super::shadows_held()) {
        return Top::new(Tone::Warning, w.no_rays, about);
    }
    if opt.env.is_some() {
        return Top::new(Tone::Plain, w.fixed, about);
    }
    if waits(s, o) {
        let running = opt.running.map(|i| value_text(s, o, opt.def.choices[i].value, w));
        // Left at default, it runs at the title's own value or at the layer's.
        let own = || match opt.def.target.layer_default() {
            Some(_) if matches!(opt.def.target, Target::Upscaler | Target::FrameGenerator) => None,
            Some(text) => Some((w.value)(text)),
            None => opt.title.map(|v| value_text(s, o, v, w)),
        };
        let lead = running.or_else(own).map_or(w.waits_lead.to_owned(), |now| fill(w.waits_now, &[&inside(&now)]));
        return Top::new(Tone::Plain, lead, about);
    }
    let little = little_memory(s, o).map(|gigabytes| fill(w.little_memory, &[&gigabytes.to_string()]));
    if let Some(most) = most_generated(s, o, w) {
        return Top::new(Tone::Warning, most, little.unwrap_or(about));
    }
    if let Some(little) = little {
        return Top::new(Tone::Warning, little, about);
    }
    let lead = if standing(s, o) == 0 { default_now(s, o, w) } else { None };
    let top = Top { lead: lead.map(|text| Lead { text, tone: Tone::Plain }), about };
    match opt.when(s.live) {
        When::Now | When::Reset => top,
        When::Start(_) => top.must(w.restart),
    }
}

/// Keys as `mnk` writes them ("Q, Mouse5"), in the menu's words.
fn key_names(keys: &str, w: &Words) -> String {
    match keys {
        "(off)" | "(unbound)" => w.no_key.to_owned(),
        keys => keys.split(", ").map(w.value).collect::<Vec<_>>().join(", "),
    }
}

/// The keys of control `i`.
fn key_text(i: usize, w: &Words) -> String {
    key_names(&mnk::format_binding(mnk::CONTROLS[i].key), w)
}

fn top(s: &State, item: Item, w: &Words) -> Top {
    if let Some(said) = &s.menu.said {
        return Top::new(said.tone, said.lead.clone(), said.about.clone());
    }
    match item {
        Item::Option(o) => option_top(s, o, w),
        Item::Control(row) if row.needs_keys() && !mnk::enabled() => Top::new(Tone::Warning, w.keys_off[0], w.keys_off[1]),
        Item::Key(_) if !mnk::enabled() => Top::new(Tone::Warning, w.keys_off[0], w.keys_off[1]),
        Item::Control(row) => {
            let about = Words::find(w.rows, row.key()).map_or("", |text| text.1).to_owned();
            let top = Top { lead: None, about };
            match row {
                _ if s.menu.asked => Top::new(Tone::Plain, fill(w.sure_lead, &[enter(s.menu.pad)]), top.about),
                ControlRow::PromptStyle => top.must(w.restart),
                ControlRow::VehicleAutoCenter if !crate::vehicle::auto_center_hook_active() => top.must(w.restart),
                _ => top,
            }
        }
        Item::Key(i) => {
            let meta = mnk::CONTROLS[i];
            let about = Words::find(w.controls, meta.key).map_or(meta.about, |text| text.1);
            let bound = key_text(i, w);
            if s.menu.rebind.is_some() && bound != w.no_key {
                Top::new(Tone::Plain, fill(w.instead, &[&bound]), about)
            } else {
                let top = Top { lead: None, about: about.to_owned() };
                let first = key_names(meta.default_text, w);
                if bound == first { top } else { top.add(&fill(w.first_key, &[&first])) }
            }
        }
    }
}

fn setting(s: &State, item: Item, selected: bool, w: &Words) -> Setting {
    // Without mouse and keyboard what is set for them is not known either: no value in the list.
    let off = || Control::Fixed(w.not_there.into());
    match item {
        Item::Option(o) => {
            let opt = &s.opts[o];
            let at = standing(s, o);
            let control = match &opt.env {
                Some((_, v)) => Control::Fixed(value_text(s, o, *v, w)),
                None => Control::Choice {
                    text: pick_text(s, o, pick(at), w),
                    less: step_choice(opt.def, at, false) != at,
                    more: step_choice(opt.def, at, true) != at,
                },
            };
            Setting {
                label: Words::find(w.options, opt.def.key).map_or(opt.def.label, |text| text.0).into(),
                control,
                note: waits(s, o).then(|| w.waits.into()),
                quiet: opt.def.page == Page::Untested && opt.env.is_none() && at == 0,
                icon: option_icon(opt.def.key),
            }
        }
        Item::Control(row) => {
            let control = if row.needs_keys() && !mnk::enabled() {
                off()
            } else if row.is_action() {
                let said = s.menu.said.as_ref().and_then(|said| said.value);
                Control::Action(match said {
                    Some(value) if selected => value.into(),
                    _ if selected && s.menu.asked => w.sure.into(),
                    _ => fill(w.press_enter, &[enter(s.menu.pad)]),
                })
            } else {
                let (at, count) = (control_current_idx(row), control_choice_count(row));
                Control::Choice { text: (w.value)(&control_choice_text(row, at)), less: at > 0, more: at + 1 < count }
            };
            let label = Words::find(w.rows, row.key()).map_or(row.key(), |text| text.0);
            Setting { label: label.into(), control, note: None, quiet: row.needs_keys() && !mnk::enabled(), icon: row.icon() }
        }
        Item::Key(i) => {
            let meta = mnk::CONTROLS[i];
            let control = if selected && s.menu.rebind.is_some() {
                Control::Key { text: w.press_key.into(), listening: true }
            } else if mnk::enabled() {
                Control::Key { text: key_text(i, w), listening: false }
            } else {
                off()
            };
            let label = Words::find(w.controls, meta.key).map_or(meta.label, |text| text.0);
            Setting { label: label.into(), control, note: None, quiet: !mnk::enabled(), icon: "keyboard" }
        }
    }
}

/// The icon of an option: its own, or that of what its name speaks of.
fn option_icon(key: &str) -> &'static str {
    match key {
        "upscaler" => "maximize-2",
        "upscaler_mode" => "gauge",
        "scaling_mode" => "scaling",
        "upscaler_sharpening" | "sharpen_intensity" => "sparkles",
        "upscaler_sharpener" => "wand-sparkles",
        "ray_reconstruction" => "sun",
        "frame_rate" | "desired_fps" => "timer",
        "frame_generation" => "layers",
        "frame_generator" => "cpu",
        "reflex" => "zap",
        "frame_warp" => "move",
        "draw_scale" => "mountain",
        "crowd_density" => "users",
        "resolution" => "monitor",
        "display_mode" => "app-window",
        "hdr" => "sun-medium",
        "gamma" => "contrast",
        "taa" | "map_msaa" => "grid-3x3",
        "depth_of_field" => "aperture",
        "vignette" => "circle-dot",
        "dark_edges" => "square-dashed",
        "heat_haze" => "flame",
        "first_person" => "eye",
        "sync_interval" => "refresh-cw",
        _ => {
            let about = [
                ("shadow", "blend"), ("motion_blur", "wind"), ("water", "waves"), ("tree", "trees"), ("grass", "trees"),
                ("vehicle", "car"), ("traffic", "car"), ("ped_", "user"), ("hair", "user"), ("fur_", "user"),
                ("weapon", "crosshair"), ("aim", "crosshair"), ("reflection", "flip-horizontal-2"),
                ("mirror", "flip-horizontal-2"), ("tex", "image"), ("mip", "image"), ("volumetrics", "cloud"),
                ("light", "lightbulb"), ("illumination", "lightbulb"),
            ];
            about.iter().find(|(part, _)| key.contains(part)).map_or("flask-conical", |(_, icon)| icon)
        }
    }
}

/// What confirms: the key's name, or the pad's button.
fn enter(pad: bool) -> &'static str {
    if pad { "A" } else { "Enter" }
}

/// What the keys do with the selected row and with the window, on the pad if that is in use.
fn hints(control: Option<&Control>, pad: bool, w: &Words) -> [Vec<KeyHint>; 2] {
    let hint = |key: &str, action: &str| KeyHint { keys: vec![key.into()], action: action.into() };
    let enter = enter(pad);
    let mut row = vec![hint("↑↓", w.choose)];
    match control {
        Some(Control::Key { listening: true, .. }) if pad => return [vec![hint("B", w.cancel)], Vec::new()],
        Some(Control::Key { listening: true, .. }) => return [vec![hint("Esc", w.cancel), hint("Del", w.clear)], Vec::new()],
        Some(Control::Choice { .. }) => row.push(hint("←→", w.change)),
        Some(Control::Key { .. }) => row.push(hint(enter, w.change)),
        Some(Control::Action(_)) => row.push(hint(enter, w.run)),
        Some(Control::Fixed(_)) | None => {}
    }
    let sheet = if pad { [("LB RB", w.section), ("B", w.close)] } else { [("Tab", w.section), ("F10", w.close)] };
    [row, sheet.map(|(key, action)| hint(key, action)).into()]
}

/// The menu as it stands, in the words `w`.
fn view(s: &State, w: &Words) -> SettingsView {
    let page = s.menu.page;
    let list = items(s, page);
    let at = standing_at(s, page, &list);
    let mut rows = Vec::with_capacity(list.len() + 1);
    if page == UNTESTED {
        rows.push(Row::Note(w.untested.into()));
    }
    let selected = rows.len() + at;
    rows.extend(list.iter().enumerate().map(|(n, &item)| Row::Setting(setting(s, item, n == at, w))));
    let top = list.get(at).map_or(Top { lead: None, about: String::new() }, |&item| top(s, item, w));
    let control = match rows.get(selected) {
        Some(Row::Setting(setting)) => Some(&setting.control),
        _ => None,
    };
    let [row_keys, sheet_keys] = hints(control, s.menu.pad, w);
    SettingsView {
        sections: w.sections.map(String::from).into(),
        icons: SECTION_ICONS.into(),
        section: page,
        selected,
        lead: top.lead,
        about: top.about,
        row_keys,
        sheet_keys,
        rows,
    }
}

/// The panel for the menu as it stands, shown from the next present if it is not the one shown.
fn show(s: &mut State) {
    let view = view(s, words());
    if s.menu.shown.as_ref().is_none_or(|(shown, _)| *shown != view) {
        overlay::show(view.clone());
    }
    s.menu.shown = Some((view, Instant::now()));
}

#[cfg(test)]
mod tests {
    use super::super::{en, file, ru};
    use super::*;
    use larp_game::settings::SETTINGS;

    fn state_of(dir: &std::path::Path) -> State {
        State {
            path: dir.join("settings.ini"),
            file: file::File::parse(&file::default_text()),
            opts: SETTINGS
                .iter()
                .map(|def| super::super::Opt { def, wanted: None, running: None, queued: None, title: None, env: None })
                .collect(),
            menu: Menu::default(),
            manager: None,
            live: true,
            applied: false,
        }
    }

    fn option(s: &State, key: &str) -> usize {
        s.opts.iter().position(|o| o.def.key == key).unwrap()
    }

    #[test]
    fn why_no_frames_are_generated() {
        let streamline = |result: u32| {
            format!(
                "Not there: DLSS: DLSS frame generation is not supported here: slIsFeatureSupported result {result} \
                 (sl_result.h: 2 the driver is too old, 4 hardware-accelerated GPU scheduling is off)"
            )
        };
        for (status, trouble) in [
            (streamline(31) + ".", Trouble::NoDlssFrames),
            (streamline(2) + ".", Trouble::OldDriver),
            (streamline(4) + ".", Trouble::NoGpuScheduling),
            (streamline(31) + "; FSR: no runtime.", Trouble::NoFrameGeneration),
            ("Not there: DLSS: Streamline is not set up.".to_owned(), Trouble::NoDlssFrames),
            ("Not there: FSR: AMD's FidelityFX runtime offers no frame generation on this card.".to_owned(), Trouble::NoFrameGeneration),
            ("Not there: TENSOR: NVIDIA Streamline has the window in this run: ...".to_owned(), Trouble::FromTheStart),
            ("Not there: TENSOR: OptiScaler has the window for its own frame generation (dlssg)".to_owned(), Trouble::OptiScalerGenerates),
            ("Not there: TENSOR: given up for the rest of the run: ...".to_owned(), Trouble::GeneratorStopped),
        ] {
            assert_eq!(no_frames(&status), trouble, "{status}");
        }
        // What is looked for is what the layer says; the number is filled in there.
        let said = concat!(include_str!("../../../larp-gpu/src/dlssfg.rs"), include_str!("../../../larp-gpu/src/streamline.rs"));
        for (words, _) in NO_FRAMES {
            let words = words.replace("result 2", "result {result}").replace("result 4", "result {result}").replace("DLSS: ", "{}: {why}");
            assert!(said.contains(&words), "{words}");
        }
    }

    /// Chooses `text` for the option `key` as the file or the bench does.
    fn set(s: &mut State, key: &str, text: &str) {
        let o = option(s, key);
        s.opts[o].wanted = super::super::parse(s.opts[o].def, text).unwrap();
    }

    fn keys(s: &State, page: usize) -> Vec<&'static str> {
        let key = |item: &Item| match *item {
            Item::Option(o) => s.opts[o].def.key,
            Item::Control(row) => row.key(),
            Item::Key(i) => mnk::CONTROLS[i].key,
        };
        items(s, page).iter().map(key).collect()
    }

    /// Puts the cursor on the option `key`.
    fn go_to(s: &mut State, key: &str) {
        let page = (0..SECTIONS).find(|&p| keys(s, p).contains(&key)).unwrap();
        let at = keys(s, page).iter().position(|k| *k == key).unwrap();
        s.menu.page = page;
        s.menu.cursor[page] = Cursor { item: Some(items(s, page)[at]), at };
    }

    thread_local! {
        /// The upscaler that cannot start.
        pub(super) static BROKEN: std::cell::Cell<Option<u32>> = const { std::cell::Cell::new(None) };
    }

    /// The key of the row the cursor is on.
    fn on(s: &State) -> &'static str {
        let page = s.menu.page;
        keys(s, page)[standing_at(s, page, &items(s, page))]
    }

    fn folder(name: &str) -> std::path::PathBuf {
        let dir = std::env::temp_dir().join(format!("tensor-menu-{name}-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    /// Every option is in one section once, or hidden by [`applies`] as the others stand.
    #[test]
    fn every_option_is_in_one_section_once_or_does_nothing_now() {
        let mut s = state_of(std::path::Path::new("."));
        for (upscaler, generation, blur) in [("dlss", "2x", "on"), ("fsr", "off", "off"), ("off", "off", "on"), ("xess", "4x", "off")] {
            set(&mut s, "upscaler", upscaler);
            set(&mut s, "frame_generation", generation);
            set(&mut s, "motion_blur", blur);
            let mut seen: Vec<&str> = (0..SECTIONS).flat_map(|p| keys(&s, p)).collect();
            let all = seen.len();
            seen.sort_unstable();
            seen.dedup();
            // "Sprint" is a key and not the row "SprintMode": no two rows share a key.
            assert_eq!(seen.len(), all);
            for def in SETTINGS {
                let there = !def.at_launch() && !def.ini_only() && applies(&s, def.key);
                assert_eq!(seen.contains(&def.key), there, "{} with {upscaler}, {generation}, {blur}", def.key);
            }
        }
        for key in ORDER.iter().flat_map(|keys| keys.iter()) {
            assert!(SETTINGS.iter().any(|d| d.key == *key && d.page == Page::Picture), "{key}");
        }
    }

    #[test]
    fn rows_that_do_nothing_are_left_out() {
        let mut s = state_of(std::path::Path::new("."));
        let there = |s: &State, key: &str| (0..SECTIONS).any(|p| keys(s, p).contains(&key));
        for (upscaler, own, dlss) in [("off", true, false), ("dlss", false, true), ("fsr", false, false), ("xess", false, false), ("tensor", false, false)] {
            set(&mut s, "upscaler", upscaler);
            assert_eq!(there(&s, "scaling_mode"), own, "{upscaler}");
            assert_eq!(there(&s, "upscaler_mode"), !own, "{upscaler}");
            assert_eq!(there(&s, "upscaler_sharpening"), !own, "{upscaler}");
            assert_eq!(there(&s, "upscaler_sharpener"), dlss, "{upscaler}");
            assert_eq!(there(&s, "ray_reconstruction"), dlss, "{upscaler}");
        }
        // For one that cannot start TENSOR's runs, and has its rows.
        BROKEN.set(Some(larp_gpu::dlss::DLSS));
        set(&mut s, "upscaler", "dlss");
        for key in ["upscaler_mode", "upscaler_sharpening"] {
            assert!(there(&s, key), "{key}");
        }
        for key in ["scaling_mode", "upscaler_sharpener", "ray_reconstruction"] {
            assert!(!there(&s, key), "{key}");
        }
        // Where that one cannot either, the game's own is left.
        BROKEN.set(Some(larp_gpu::dlss::LIGHT));
        set(&mut s, "upscaler", "tensor");
        assert!(there(&s, "scaling_mode"));
        for key in ["upscaler_mode", "upscaler_sharpening", "upscaler_sharpener", "ray_reconstruction"] {
            assert!(!there(&s, key), "{key}");
        }
        BROKEN.set(None);
        assert!(!there(&s, "frame_generator"));
        set(&mut s, "frame_generation", "2x");
        assert!(there(&s, "frame_generator"));
        // What the launcher fixes counts as what the file says.
        let o = option(&s, "frame_generation");
        s.opts[o].env = Some(("off".into(), 0.0));
        assert!(!there(&s, "frame_generator"));
        // The title's own blur is not known, then known to be off.
        assert!(there(&s, "motion_blur_limit"));
        let o = option(&s, "motion_blur");
        s.opts[o].title = Some(0.0);
        assert!(!there(&s, "motion_blur_limit") && !there(&s, "motion_blur_scale"));
        set(&mut s, "motion_blur", "on");
        assert!(there(&s, "motion_blur_limit") && there(&s, "motion_blur_scale"));
    }

    #[test]
    fn the_cursor_stays_on_its_setting_as_rows_come_and_go() {
        let mut s = state_of(std::path::Path::new("."));
        set(&mut s, "upscaler", "fsr");
        go_to(&mut s, "frame_rate");
        let before = standing_at(&s, 0, &items(&s, 0));
        for upscaler in ["dlss", "off", "xess", "dlss"] {
            set(&mut s, "upscaler", upscaler);
            assert_eq!(on(&s), "frame_rate", "{upscaler}");
            let v = view(&s, &ru::WORDS);
            assert!(matches!(&v.rows[v.selected], Row::Setting(row) if row.label == "Предел кадров"));
        }
        assert_eq!(standing_at(&s, 0, &items(&s, 0)), before + 2);
        // The selected row itself goes: another is selected, and it is back when the row is.
        go_to(&mut s, "ray_reconstruction");
        set(&mut s, "upscaler", "fsr");
        assert!(keys(&s, 0).contains(&on(&s)) && on(&s) != "ray_reconstruction");
        set(&mut s, "upscaler", "dlss");
        assert_eq!(on(&s), "ray_reconstruction");
    }

    /// For the eye: every section as the file `LARP_TEST_SETTINGS` has it, into the folder `LARP_TEST_OUT`, each
    /// pixel as four bytes with its cover last.
    #[test]
    #[ignore = "writes pictures"]
    fn pictures_of_every_section() {
        let to = std::env::var("LARP_TEST_OUT").unwrap();
        let file = file::File::parse(&std::fs::read_to_string(std::env::var("LARP_TEST_SETTINGS").unwrap()).unwrap());
        let mut s = state_of(std::path::Path::new("."));
        for entry in file.entries() {
            if s.opts.iter().any(|o| o.def.key == entry.key && super::super::parse(o.def, entry.value).is_some()) {
                set(&mut s, entry.key, entry.value);
            }
        }
        // As in the running title, which took them all.
        for opt in &mut s.opts {
            opt.title = Some(opt.def.choices[0].value);
            opt.running = opt.wanted;
        }
        for page in 0..SECTIONS {
            s.menu.page = page;
            let list = items(&s, page);
            let at = 4.min(list.len() - 1);
            s.menu.cursor[page] = Cursor { item: Some(list[at]), at };
            let picture = view(&s, &ru::WORDS).draw(&larp_overlay::Theme::GLASS, 1.5, 720.0);
            let bytes: Vec<u8> = picture.pixels.iter().zip(&picture.alpha).flat_map(|(&[r, g, b], &a)| [r, g, b, a]).collect();
            std::fs::write(format!("{to}/menu{page}-{}x{}.rgba", picture.width, picture.height), bytes).unwrap();
        }
    }

    /// In both languages every row can be selected and drawn, and its text is not cut.
    #[test]
    fn every_row_is_shown_with_its_whole_text() {
        let mut s = state_of(std::path::Path::new("."));
        for o in 0..s.opts.len() {
            s.opts[o].title = Some(s.opts[o].def.choices[0].value);
        }
        for w in [&ru::WORDS, &en::WORDS] {
            for pad in [false, true] {
                s.menu.pad = pad;
                for page in 0..SECTIONS {
                    s.menu.page = page;
                    let list = items(&s, page);
                    assert!(!list.is_empty());
                    for (at, &item) in list.iter().enumerate() {
                        s.menu.cursor[page] = Cursor { item: Some(item), at };
                        let v = view(&s, w);
                        let Row::Setting(row) = &v.rows[v.selected] else { panic!("no row") };
                        assert_eq!(v.section, page);
                        assert!(look::name_fits(&row.label), "{}", row.label);
                        assert!(look::value_fits(row.control.text()), "{}: {}", row.label, row.control.text());
                        let lead = v.lead.as_ref().map_or("", |lead| &lead.text);
                        assert!(look::about_fits(lead, &v.about), "{}: {lead} {}", row.label, v.about);
                        let said = [lead, &v.about, row.control.text()].concat();
                        assert!(!said.contains(['{', '}']), "{}: {said}", row.label);
                    }
                }
            }
        }
    }

    /// The arrows change a value at once; one that resets the frame waits for the last press.
    #[test]
    fn arrows_change_values_and_resets_wait() {
        let dir = folder("arrows");
        let mut s = state_of(&dir);
        go_to(&mut s, "frame_rate");
        let o = option(&s, "frame_rate");
        for _ in 0..20 {
            act_on(&mut s, RIGHT);
        }
        assert_eq!(s.opts[o].text(s.opts[o].wanted), "240");
        assert!(std::fs::read_to_string(dir.join("settings.ini")).unwrap().contains("frame_rate = 240"));
        // A line the launcher changed meanwhile is kept.
        let path = dir.join("settings.ini");
        let text = std::fs::read_to_string(&path).unwrap().replace("motion_blur = default", "motion_blur = off");
        assert!(text.contains("motion_blur = off"));
        std::fs::write(&path, text).unwrap();
        act_on(&mut s, LEFT);
        let text = std::fs::read_to_string(&path).unwrap();
        assert!(text.contains("motion_blur = off") && text.contains("frame_rate = 165"));
        assert_eq!(s.opts[o].text(s.opts[o].wanted), "165");
        // A value the launcher fixes is not changed.
        s.opts[o].env = Some(("60".into(), 60.0));
        act_on(&mut s, LEFT);
        assert_eq!(s.opts[o].text(s.opts[o].wanted), "165");
        let v = view(&s, &ru::WORDS);
        assert!(matches!(&v.rows[v.selected], Row::Setting(row) if row.control == Control::Fixed("60".into())));
        s.opts[o].env = None;

        let reset = s.opts.iter().position(|o| matches!(o.when(true), When::Reset) && o.def.page == Page::Untested).unwrap();
        let key = s.opts[reset].def.key;
        go_to(&mut s, key);
        act_on(&mut s, RIGHT);
        assert!(s.opts[reset].wanted.is_none() && s.menu.chosen.is_some());
        act_on(&mut s, DOWN);
        assert!(s.opts[reset].wanted.is_some() && s.menu.chosen.is_none());
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn the_arrows_of_a_value_say_where_its_scale_ends() {
        let mut s = state_of(std::path::Path::new("."));
        go_to(&mut s, "frame_rate");
        for (text, ends) in [("default", (false, true)), ("120", (true, true)), ("240", (true, false))] {
            set(&mut s, "frame_rate", text);
            let v = view(&s, &ru::WORDS);
            let Row::Setting(Setting { control: Control::Choice { less, more, .. }, .. }) = &v.rows[v.selected] else { panic!() };
            assert_eq!((*less, *more), ends, "{text}");
        }
    }

    #[test]
    fn the_page_keys_move_along_the_list_and_tab_and_the_shoulders_between_sections() {
        assert_eq!(page_keys(NEXT_PAGE, &[0x22]), JUMP_DOWN);
        assert_eq!(page_keys(PREV_PAGE, &[0x21]), JUMP_UP);
        assert_eq!(page_keys(NEXT_PAGE, &[0x09]), NEXT_PAGE);
        assert_eq!(page_keys(PREV_PAGE, &[]), PREV_PAGE);
        assert_eq!(page_keys(DOWN, &[0x28, 0x22]), DOWN);

        let mut s = state_of(std::path::Path::new("."));
        s.menu.page = UNTESTED;
        let at = |s: &State| standing_at(s, UNTESTED, &items(s, UNTESTED));
        let last = items(&s, UNTESTED).len() - 1;
        act_on(&mut s, JUMP_DOWN);
        assert_eq!(at(&s), look::JUMP);
        for _ in 0..20 {
            act_on(&mut s, JUMP_DOWN);
        }
        assert_eq!(at(&s), last);
        act_on(&mut s, DOWN);
        assert_eq!(at(&s), 0);
        act_on(&mut s, UP);
        assert_eq!(at(&s), last);
        act_on(&mut s, NEXT_PAGE);
        assert_eq!(s.menu.page, 0);
        act_on(&mut s, PREV_PAGE);
        assert_eq!((s.menu.page, at(&s)), (UNTESTED, last));
    }

    /// What replaces the player's settings asks first, and any other key takes the question back.
    #[test]
    fn loading_asks_first_and_says_what_it_took() {
        let dir = folder("share");
        let mut s = state_of(&dir);
        go_to(&mut s, "Import");
        // No file: said at once.
        act_on(&mut s, CONFIRM);
        assert!(!s.menu.asked && s.menu.said.as_ref().is_some_and(|said| said.tone == Tone::Failure));
        // No folder: the text names the key or the button to try again with.
        for (pad, button) in [(false, "Enter"), (true, "A")] {
            let mut lost = state_of(&dir.join("none"));
            lost.menu.pad = pad;
            let said = export(&lost, &ru::WORDS);
            assert!(said.tone == Tone::Failure && said.about.contains(&format!("нажми {button} ещё")), "{}", said.about);
        }

        set(&mut s, "frame_rate", "60");
        go_to(&mut s, "Export");
        act_on(&mut s, CONFIRM);
        assert!(s.menu.said.as_ref().is_some_and(|said| said.tone == Tone::Plain && said.value.is_some()));
        assert!(std::fs::read_to_string(dir.join(SHARE_FILE)).unwrap().contains("frame_rate = 60"));

        set(&mut s, "frame_rate", "30");
        go_to(&mut s, "Import");
        act_on(&mut s, CONFIRM);
        assert!(s.menu.asked && s.menu.said.is_none());
        let v = view(&s, &ru::WORDS);
        assert!(matches!(&v.rows[v.selected], Row::Setting(row) if row.control == Control::Action("Точно?".into())));
        act_on(&mut s, UP);
        act_on(&mut s, DOWN);
        assert!(!s.menu.asked);
        let o = option(&s, "frame_rate");
        assert_eq!(s.opts[o].text(s.opts[o].wanted), "30");
        act_on(&mut s, CONFIRM);
        act_on(&mut s, CONFIRM);
        assert_eq!(s.opts[o].text(s.opts[o].wanted), "60");
        // One with the file's name from before is taken as well.
        std::fs::rename(dir.join(SHARE_FILE), dir.join(OLD_SHARE_FILE)).unwrap();
        set(&mut s, "frame_rate", "30");
        go_to(&mut s, "Import");
        act_on(&mut s, CONFIRM);
        act_on(&mut s, CONFIRM);
        assert_eq!(s.opts[o].text(s.opts[o].wanted), "60");
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn a_value_for_the_next_start_is_marked_and_says_what_runs() {
        let mut s = state_of(std::path::Path::new("."));
        for key in ["hdr", "depth_of_field", "vignette"] {
            go_to(&mut s, key);
            let v = view(&s, &ru::WORDS);
            assert!(v.about.ends_with(ru::WORDS.restart), "{key}: {}", v.about);
        }
        set(&mut s, "vignette", "off");
        let v = view(&s, &ru::WORDS);
        assert!(matches!(&v.rows[v.selected], Row::Setting(row) if row.note.as_deref() == Some("ждёт перезапуска")));
        assert_eq!(v.lead.unwrap().text, "Ждёт перезапуска, сейчас вкл.");
    }

    #[test]
    fn the_mode_says_the_sizes_of_this_run() {
        let mut s = state_of(std::path::Path::new("."));
        let o = option(&s, "resolution");
        s.opts[o].title = Some(larp_game::settings::size(1920, 1080));
        set(&mut s, "upscaler", "fsr");
        // Sides of whole tiles of 16, as the title draws them.
        for (mode, size) in [("quality", "1280×720"), ("performance", "960×544"), ("ultra performance", "640×368")] {
            set(&mut s, "upscaler_mode", mode);
            let text = option_top(&s, option(&s, "upscaler_mode"), &ru::WORDS).about;
            assert!(text.starts_with(&format!("Игра рисует {size} и растягивает до 1920×1080.")), "{text}");
        }
    }

    /// On the pad the help and the texts name its buttons, and a key awaited can be given up.
    #[test]
    fn a_pad_reads_its_own_buttons() {
        let mut s = state_of(std::path::Path::new("."));
        s.menu.pad = true;
        go_to(&mut s, "Export");
        let v = view(&s, &ru::WORDS);
        assert!(matches!(&v.rows[v.selected], Row::Setting(row) if row.control == Control::Action("Нажми A".into())));
        // The keyboard's own key keeps its name: "Alt+Enter".
        go_to(&mut s, "display_mode");
        assert!(view(&s, &ru::WORDS).about.contains("Alt+Enter"));
        go_to(&mut s, "Export");
        let keys = |hints: &[KeyHint]| hints.iter().map(|hint| hint.keys.concat()).collect::<Vec<_>>();
        assert_eq!((keys(&v.row_keys), keys(&v.sheet_keys)), (vec!["↑↓".into(), "A".into()], vec!["LB RB".into(), "B".into()]));
        let listening = Control::Key { text: String::new(), listening: true };
        assert_eq!(keys(&hints(Some(&listening), true, &ru::WORDS).concat()), ["B"]);
        assert_eq!(keys(&hints(Some(&listening), false, &ru::WORDS).concat()), ["Esc", "Del"]);
    }
}
