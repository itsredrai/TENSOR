//! The language of the menu over the game: Russian ([`super::ru`]) or English
//! ([`super::en`]), each one table of words. `LARP_OVERLAY_LANG=ru|en`, which
//! the launcher sets where the player chose one, else the language of Windows.

use std::sync::OnceLock;

/// A setting: its key, its name, and what it does in one or two short sentences.
pub(super) type Text = (&'static str, &'static str, &'static str);

/// Why an option that is on does nothing.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Trouble {
    /// The upscaler chosen did not start: TENSOR's runs.
    NoUpscaler,
    /// The native mode is not to be had: "quality" runs.
    NoNative,
    NoReflex,
    ReflexPaused,
    /// No generator starts with this card and driver.
    NoFrameGeneration,
    /// DLSS makes frames on RTX 40 and 50, where it was there from the start of the game.
    NoDlssFrames,
    OldDriver,
    NoGpuScheduling,
    /// Another generator has the window until the game ends.
    FromTheStart,
    OptiScalerGenerates,
    /// It failed too often in this run.
    GeneratorStopped,
    NeedsUpscaler,
    /// The filter failed.
    NoSharpening,
    NoRayReconstruction,
    HdrOff,
    /// The layer does not know this version of the game well enough.
    ThisBuild,
}

impl Trouble {
    #[cfg(test)]
    pub(super) const ALL: [Self; 16] = [
        Self::NoUpscaler, Self::NoNative, Self::NoReflex, Self::ReflexPaused, Self::NoFrameGeneration,
        Self::NoDlssFrames, Self::OldDriver, Self::NoGpuScheduling, Self::FromTheStart, Self::OptiScalerGenerates,
        Self::GeneratorStopped, Self::NeedsUpscaler, Self::NoSharpening, Self::NoRayReconstruction, Self::HdrOff,
        Self::ThisBuild,
    ];
}

/// Everything the menu says. `{}` stands for what the menu fills in.
pub(super) struct Words {
    pub sections: [&'static str; 5],
    /// Above the untested settings, a line each.
    pub untested: &'static str,
    /// Options by their key; one not here goes by its own label and text.
    pub options: &'static [Text],
    /// The keys, by `mnk::CONTROLS`' key.
    pub controls: &'static [Text],
    /// The rows of the controls' section, by the key `menu::Row` gives.
    pub rows: &'static [Text],
    /// A value's text as the menu writes it.
    pub value: fn(&str) -> String,
    /// The game's own value, or the layer's choice where it depends on the card.
    pub own: &'static str,
    pub auto: &'static str,
    pub own_now: &'static str,
    pub auto_now: &'static str,

    /// "Нажми Enter", or the pad's button.
    pub press_enter: &'static str,
    pub press_key: &'static str,
    /// Before the key's new binding is known: what it replaces.
    pub instead: &'static str,
    pub no_key: &'static str,
    /// The key a control had at first, where it has another now.
    pub first_key: &'static str,
    /// In place of a value while mouse and keyboard are off.
    pub not_there: &'static str,
    /// An action that cannot be taken back asks for a second Enter.
    pub sure: &'static str,
    pub sure_lead: &'static str,
    pub done: &'static str,
    pub failed: &'static str,

    pub fixed: &'static str,
    /// In the list, and at the top without and with the value in force.
    pub waits: &'static str,
    pub waits_lead: &'static str,
    pub waits_now: &'static str,
    pub restart: &'static str,
    pub broken: &'static str,
    /// Above a setting for traced shadows that gets its least, as rays are off.
    pub no_rays: &'static str,
    pub trouble: fn(Trouble) -> &'static str,
    pub little_memory: &'static str,
    /// The generator makes fewer frames than asked for.
    pub most_generated: &'static str,
    /// The upscaler's mode with the size drawn and the output's.
    pub sizes: &'static str,

    pub keys_off: [&'static str; 2],
    pub not_saved: [&'static str; 2],
    pub controls_reset: &'static str,
    /// The settings and the keys written, and the file with its folder.
    pub exported: fn(usize, usize) -> String,
    pub exported_to: &'static str,
    pub imported: fn(usize, usize) -> String,
    pub skipped: &'static str,
    pub keys_not_imported: [&'static str; 2],
    pub no_file: &'static str,
    pub no_file_about: &'static str,
    pub not_written: &'static str,
    pub disk_full: &'static str,
    pub denied: &'static str,

    pub choose: &'static str,
    pub change: &'static str,
    pub run: &'static str,
    pub section: &'static str,
    pub close: &'static str,
    pub cancel: &'static str,
    pub clear: &'static str,
}

impl Words {
    /// `key`'s name and text in `table`.
    pub(super) fn find(table: &'static [Text], key: &str) -> Option<(&'static str, &'static str)> {
        table.iter().find(|text| text.0 == key).map(|&(_, name, about)| (name, about))
    }
}

/// `text` with `values` in place of its `{}`, in their order.
pub(super) fn fill(text: &str, values: &[&str]) -> String {
    let mut out = String::new();
    let mut values = values.iter();
    for (i, part) in text.split("{}").enumerate() {
        if i > 0 {
            out.push_str(values.next().unwrap_or(&""));
        }
        out.push_str(part);
    }
    out
}

/// The words of this run.
pub(super) fn words() -> &'static Words {
    static WORDS: OnceLock<&'static Words> = OnceLock::new();
    WORDS.get_or_init(|| if larp_gpu::overlay::russian() { &super::ru::WORDS } else { &super::en::WORDS })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::modules::gameinput::mnk;
    use crate::settings::menu::ControlRow;
    use larp_game::settings::{Page, SETTINGS, Target, When};
    use larp_overlay::settings as look;

    #[test]
    fn values_are_filled_in_in_their_order() {
        assert_eq!(fill("{} из {}", &["60", "81"]), "60 из 81");
        assert_eq!(fill("Вместо {}.", &["Q"]), "Вместо Q.");
        assert_eq!(fill("{}", &[]), "");
    }

    #[test]
    fn every_option_and_every_key_has_a_russian_name_and_text() {
        let ru = &super::super::ru::WORDS;
        let keys = |table: &[Text]| table.iter().map(|t| t.0).collect::<Vec<_>>();
        assert_eq!(keys(ru.options), SETTINGS.iter().map(|s| s.key).collect::<Vec<_>>());
        assert_eq!(keys(ru.controls), mnk::CONTROLS.iter().map(|c| c.key).collect::<Vec<_>>());
        assert_eq!(keys(ru.rows), ControlRow::ALL.map(ControlRow::key));
        assert_eq!(keys(super::super::en::WORDS.rows), ControlRow::ALL.map(ControlRow::key));
        for (key, name, about) in ru.options.iter().chain(ru.controls).chain(ru.rows) {
            let cyrillic = |text: &str| text.chars().any(|c| ('а'..='я').contains(&c));
            assert!((cyrillic(name) || matches!(*key, "hdr" | "reflex")) && cyrillic(about), "{key}");
            assert!(about.ends_with(['.', '!']) && !about.contains(" - "), "{key}: {about}");
        }
    }

    /// Every Russian name stands whole in its row beside each of its values, also while selected.
    #[test]
    fn no_russian_name_is_cut_in_its_row() {
        let w = &super::super::ru::WORDS;
        let mut cut = Vec::new();
        for def in SETTINGS {
            let name = Words::find(w.options, def.key).unwrap().0;
            let own = if def.target.layer_default().is_some() { w.auto } else { w.own };
            let values = def.choices.iter().map(|choice| (w.value)(choice.text)).chain([own.to_owned()]);
            cut.extend(values.filter(|value| !look::row_fits(name, value)).map(|value| format!("{name}: {value}")));
        }
        for control in mnk::CONTROLS {
            let name = Words::find(w.controls, control.key).unwrap().0;
            let keys = control.default_text.split(", ").map(w.value).collect::<Vec<_>>().join(", ");
            if !look::row_fits(name, &keys) {
                cut.push(format!("{name}: {keys}"));
            }
        }
        assert!(cut.is_empty(), "{cut:#?}");
    }

    /// No name is wider than its row, and no text longer than its three
    /// lines, with the sentences the menu adds.
    #[test]
    fn everything_fits_the_window() {
        for w in [&super::super::ru::WORDS, &super::super::en::WORDS] {
            let fits = |key: &str, name: &str, lead: &str, about: &str| {
                assert!(look::name_fits(name), "{key}: {name}");
                assert!(look::about_fits(lead, about), "{key}: {lead} {about}");
            };
            for def in SETTINGS {
                let (name, about) = Words::find(w.options, def.key).unwrap_or((def.label, def.about));
                fits(def.key, name, "", about);
                fits(def.key, name, w.fixed, about);
                if matches!(def.when, When::Start(_)) {
                    fits(def.key, name, "", &format!("{about} {}", w.restart));
                    fits(def.key, name, &fill(w.waits_now, &["1920×1080"]), about);
                }
                if matches!(def.target, Target::Field { .. }) {
                    fits(def.key, name, &fill(w.own_now, &["0,0625"]), about);
                }
                for choice in def.choices {
                    let value = (w.value)(choice.text);
                    assert!(look::value_fits(&value), "{}: {value}", def.key);
                    if def.page == Page::Picture {
                        assert!(!value.is_empty());
                    }
                }
            }
            for control in mnk::CONTROLS {
                let (name, about) = Words::find(w.controls, control.key).unwrap_or((control.label, control.about));
                fits(control.key, name, "", about);
                let first = fill(w.first_key, &["CapsLock, Mouse4"]);
                assert!(look::lines("", &format!("{about} {first}")) <= 3, "{}: {about} {first}", control.key);
                fits(control.key, name, &fill(w.instead, &["CapsLock, Mouse4"]), "");
            }
            for &(key, name, about) in w.rows {
                fits(key, name, "", &format!("{about} {}", if key == "PromptStyle" { w.restart } else { "" }));
            }
            let sizes = fill(w.sizes, &["2560×1440", "3840×2160"]);
            fits("sizes", "", "", &sizes);
            for def in SETTINGS.iter().filter(|def| super::super::TRACED_SHADOWS.contains(&def.key)) {
                let (name, about) = Words::find(w.options, def.key).unwrap_or((def.label, def.about));
                fits(def.key, name, w.no_rays, about);
            }
            for trouble in Trouble::ALL {
                fits("trouble", "", w.broken, (w.trouble)(trouble));
            }
            let file = ["tensor-settings-export.ini", "GTA VI"];
            fits("exported", "", &(w.exported)(18, 43), &fill(w.exported_to, &file));
            fits("imported", "", &(w.imported)(118, 43), &fill(w.skipped, &["12"]));
            let taken = [w.keys_not_imported[1], &(w.imported)(118, 0), &fill(w.skipped, &["12"])].join(" ");
            fits("keys not imported", "", w.keys_not_imported[0], &taken);
            fits("most generated", "", &fill(w.most_generated, &["2×"]), &fill(w.little_memory, &["4"]));
            fits("no file", "", w.no_file, &fill(w.no_file_about, &file));
            fits("not written", "", w.not_written, &fill(w.disk_full, &["Enter"]));
            fits("not written", "", w.not_written, &fill(w.denied, &["Enter"]));
            fits("keys off", "", w.keys_off[0], w.keys_off[1]);
            fits("not saved", "", w.not_saved[0], w.not_saved[1]);
            for value in [w.own, w.auto, &fill(w.press_enter, &["Enter"]), w.press_key, w.not_there, w.sure, w.done, w.failed, w.no_key] {
                assert!(look::value_fits(value), "{value}");
            }
        }
    }
}
