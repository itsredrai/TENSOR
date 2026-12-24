//! The launcher's look over the darkened game: the section's name, its rows with their values at the right, and the dock
//! with the sections below. The section chosen is white, and the selected row has letters of another colour.

use super::layout::*;
use super::{Control, Row, Setting, SettingsView, Tone};
use crate::text::{TextStyle, baseline, measure};
use crate::{Canvas, Picture, Point, Rect, Rgb, Size, Theme, icons};

/// How much of the game the menu covers.
const DARK: f32 = 0.8;
/// The selected row: the pink of the launcher's sunset, like neither a warning nor a failure.
pub(super) const CHOSEN: Rgb = Rgb::hex(0xff86c8);
/// How much the line under a row lightens the picture.
const HAIR: f32 = 0.11;
/// The dock's.
const DOCK: f32 = 0.12;

pub(super) fn screen(view: &SettingsView, theme: &Theme, scale: f32, size: Size) -> Picture {
    let Size { width, height } = size;
    let mut canvas = Canvas::sheer(size, scale);
    let c = &mut canvas;
    c.dim(DARK);
    let list = List::new(view, width, height);
    let chosen = match view.rows.get(view.selected) {
        Some(Row::Setting(setting)) => Some(setting),
        _ => None,
    };
    // While a key is awaited nothing else answers, and nothing else is bright.
    let listening = chosen.is_some_and(|s| matches!(s.control, Control::Key { listening: true, .. }));
    if !view.sections.is_empty() {
        c.wash(dock(view, width, height), DOCK_CORNER, theme.fg, DOCK);
    }
    for (i, (frame, name)) in sections(view, width, height).into_iter().enumerate() {
        let shown = i == view.section && !listening;
        if shown {
            c.rounded(frame, SECTION_CORNER, theme.accent);
        }
        let colour = if shown { theme.on_accent } else if listening { theme.subtle } else { theme.fg };
        let style = if shown { SECTION_CHOSEN } else { SECTION_NAME };
        let middle = frame.center().x;
        icons::draw(c, view.icons.get(i).copied().unwrap_or(""), Point::new(middle, frame.y + 21.0), 21.0, colour);
        text(c, middle - measure(&name, style) / 2.0, frame.y + 45.0, &name, style, colour);
    }
    if let Some(name) = view.sections.get(view.section) {
        text(c, SIDE, HEAD, &fit_words(name, TITLE, brand(width) - 40.0 - SIDE), TITLE, theme.fg);
    }
    text(c, brand(width), HEAD, "TENSOR", BRAND, theme.fg);
    rows(c, theme, view, &list, listening, width);
    if let Some(bar) = list.bar() {
        c.wash(bar, bar.width / 2.0, theme.fg, 0.4);
    }
    if chosen.is_some() {
        let strong = match tone(view) {
            Tone::Warning => theme.warn,
            Tone::Failure => theme.danger,
            Tone::Plain => theme.fg,
        };
        let about = about(view, width);
        lines(c, SIDE, &about, |line| about_line(height, line, about.len()), strong, theme.muted);
    }
    // Then the two keys of the help are the only way out.
    let colour = if listening { theme.fg } else { theme.subtle };
    for (cap, key, x, words) in help(view, width, height) {
        c.faded(0.5, |c| c.outline(cap, 6.0, 1.2, theme.fg));
        text(c, cap.center().x - measure(&key, CAP) / 2.0, foot(height), &key, CAP, theme.fg);
        text(c, x, foot(height), &words, SMALL, colour);
    }
    canvas.finish(0.0)
}

fn tone(view: &SettingsView) -> Tone {
    view.lead.as_ref().map_or(Tone::Plain, |lead| lead.tone)
}

fn text(c: &mut Canvas, x: f32, middle: f32, s: &str, style: TextStyle, colour: Rgb) {
    c.text(Point::new(x, baseline(middle, style)), s, style, colour);
}

fn lines(c: &mut Canvas, x: f32, lines: &[Line], middle: impl Fn(usize) -> f32, strong: Rgb, rest: Rgb) {
    for (i, line) in lines.iter().enumerate() {
        text(c, x, middle(i), &line.strong, TEXT.0, strong);
        text(c, x + line.rest_x(TEXT), middle(i), &line.rest, TEXT.1, rest);
    }
}

fn rows(c: &mut Canvas, t: &Theme, view: &SettingsView, list: &List, listening: bool, width: f32) {
    c.clipped(list.frame, |c| {
        for (i, rect) in list.visible() {
            match &view.rows[i] {
                Row::Note(s) => {
                    let note = note(s, width);
                    let top = rect.center().y - note.len() as f32 * LINE / 2.0;
                    lines(c, SIDE, &note, |line| top + (line as f32 + 0.5) * LINE, t.fg, t.subtle);
                }
                Row::Setting(setting) => row(c, t, rect, setting, i == view.selected, listening, tone(view), width),
            }
        }
    });
}

#[allow(clippy::too_many_arguments)]
fn row(c: &mut Canvas, t: &Theme, rect: Rect, setting: &Setting, chosen: bool, listening: bool, tone: Tone, width: f32) {
    let fixed = matches!(setting.control, Control::Fixed(_));
    let (label, value) = match () {
        // What was asked for did not happen.
        _ if chosen && tone == Tone::Failure && matches!(setting.control, Control::Action(_)) => (CHOSEN, t.danger),
        _ if chosen => (CHOSEN, if fixed { t.muted } else { CHOSEN }),
        _ if listening || fixed => (t.subtle, t.subtle),
        _ => (t.fg, t.fg),
    };
    c.wash(Rect::new(SIDE, rect.bottom() - 1.0, width - 2.0 * SIDE, 1.0), 0.0, t.fg, HAIR);
    let middle = rect.center().y - 0.5;
    let entry = entry(setting, chosen, width);
    let style = if chosen { NAME } else { LABEL };
    text(c, SIDE, middle, &entry.label, style, label);
    text(c, entry.value_x, middle, &entry.value, style, value);
    if let Some((x, note)) = entry.note {
        c.text(Point::new(x, baseline(middle, LABEL)), &note, SMALL, t.subtle);
    }
    // An arrow is clear only where a press finds another value: they say where the choices end.
    if let Control::Choice { less, more, .. } = setting.control
        && !entry.value.is_empty()
    {
        for (x, way, open) in [(entry.less, -1.0, less), (entry.more, 1.0, more)] {
            c.faded(if open && !listening { 1.0 } else { 0.25 }, |c| {
                let at = |along: f32, up: f32| Point::new(x + way * along, middle + up);
                c.line(&[at(-2.5, -5.5), at(3.0, 0.0), at(-2.5, 5.5)], 1.8, value);
            });
        }
    }
}
