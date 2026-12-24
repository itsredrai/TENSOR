//! The F10 settings: two panes of darkened glass at the foot of the picture. The
//! lower is a dock with the sections and their icons, the upper holds the rows of
//! the one chosen, and under them what the selected setting does and what the keys
//! do. What a setting means and does is the owner's, and so are all the words.
//!
//! The view knows neither the picture's size nor how far the list is
//! scrolled: both follow from the picture it is drawn for and the row
//! selected, so its owner need not know them either.

use crate::KeyHint;
use crate::canvas::Picture;
use crate::geometry::Size;
use crate::icons::Icon;
use crate::theme::Theme;

mod draw;
mod layout;

pub(crate) use draw::DARK;
#[cfg(test)]
mod tests;

/// The width and height of both panes together. They do not follow the section's
/// length: nothing jumps from one section to the next.
pub const WIDTH: f32 = 700.0;
pub const HEIGHT: f32 = layout::height_of(layout::ROWS);
/// The least height it is drawn at: five rows.
const LEAST_HEIGHT: f32 = layout::height_of(5);
/// Under the dock, and around it all at least.
pub const FOOT: f32 = 30.0;
const MARGIN: f32 = 16.0;
/// The rows a page key moves by: one less than the window shows.
pub const JUMP: usize = layout::ROWS - 1;

#[derive(Debug, Clone, PartialEq)]
pub struct SettingsView {
    pub sections: Vec<String>,
    /// Beside their names, one for each.
    pub icons: Vec<Icon>,
    pub section: usize,
    pub rows: Vec<Row>,
    /// The index in `rows` of the selected setting.
    pub selected: usize,
    /// What matters more than the description, before it.
    pub lead: Option<Lead>,
    /// One or two short sentences on the selected setting.
    pub about: String,
    /// At the left of the bottom line: what the keys do with the selected row.
    pub row_keys: Vec<KeyHint>,
    /// At its right: what they do with the sheet.
    pub sheet_keys: Vec<KeyHint>,
}

#[derive(Debug, Clone, PartialEq)]
pub enum Row {
    /// What the player should know of the whole section, above its settings,
    /// a line of its own to each line.
    Note(String),
    Setting(Setting),
}

#[derive(Debug, Clone, PartialEq)]
pub struct Setting {
    pub label: String,
    pub control: Control,
    /// Beside the label while another row is selected: "ждёт перезапуска".
    pub note: Option<String>,
    /// The value is said only while the row is selected: among many settings
    /// left as they are, the changed ones stand out.
    pub quiet: bool,
    pub icon: Icon,
}

#[derive(Debug, Clone, PartialEq)]
pub enum Control {
    /// One of several choices, in words, and whether there is one before it
    /// and one after it.
    Choice { text: String, less: bool, more: bool },
    /// A key. While `listening`, `text` says what to do: "Нажми клавишу".
    Key { text: String, listening: bool },
    /// Something Enter does: "Нажми Enter", and "Готово" once it is done.
    /// Said only while the row is selected.
    Action(String),
    /// Shown, not changeable here.
    Fixed(String),
}

/// The first sentence of the text: "Задано в лаунчере.",
/// "Сохранено 18 настроек.", "Файл не записан."
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Lead {
    pub text: String,
    pub tone: Tone,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Tone {
    Plain,
    /// The choice can hurt, or does not work here.
    Warning,
    /// Something went wrong.
    Failure,
}

impl Control {
    /// What the setting stands at, in words.
    pub fn text(&self) -> &str {
        match self {
            Control::Choice { text, .. } | Control::Key { text, .. } | Control::Action(text) | Control::Fixed(text) => text,
        }
    }
}

impl SettingsView {
    /// Both panes for a picture `height` design units high.
    pub fn draw(&self, theme: &Theme, scale: f32, height: f32) -> Picture {
        draw::window(self, theme, scale, Size::new(WIDTH, layout::height(height)))
    }
}

/// The scale of both in a picture of `width` x `height` pixels: one of
/// 1280 x 720 grown until a side fits. In a small picture the letters stay
/// legible and the window takes more of it; none where it does not fit at all.
pub fn scale(width: u32, height: u32) -> Option<f32> {
    let (width, height) = (width as f32, height as f32);
    let wanted = (width / 1280.0).min(height / 720.0).max(0.75);
    let scale = wanted.min(width / (WIDTH + 2.0 * MARGIN)).min(height / (LEAST_HEIGHT + MARGIN + FOOT));
    (scale >= 0.5).then_some(scale)
}

/// Whether `name` stands whole in a row that has no value.
pub fn name_fits(name: &str) -> bool {
    crate::text::measure(name, layout::NAME) <= layout::VALUES - layout::NAMES
}

/// Whether `name` stands whole in the selected row beside `value`.
pub fn row_fits(name: &str, value: &str) -> bool {
    let control = Control::Choice { text: value.into(), less: true, more: true };
    layout::entry(&Setting { label: name.into(), control, note: None, quiet: false, icon: "" }, true).label == name
}

/// Whether `value` stands whole in its row.
pub fn value_fits(value: &str) -> bool {
    layout::fit_value(value) == value
}

/// The lines `lead` and `about` take where each sentence has its own.
pub fn lines(lead: &str, about: &str) -> usize {
    layout::paragraph(lead, about, layout::INNER, usize::MAX, layout::TEXT).len()
}

/// Whether `lead` and `about` stand whole under the list.
pub fn about_fits(lead: &str, about: &str) -> bool {
    layout::paragraph(lead, about, layout::INNER, layout::TEXT_LINES, layout::TEXT)
        .iter()
        .all(|line| !line.strong.ends_with('…') && !line.rest.ends_with('…'))
}
