//! White on darkened glass. The section chosen is a white button in the dock. The selected row differs by the colour of
//! its letters alone, and has the arrows.

use super::layout::*;
use super::{Control, Row, Setting, SettingsView, Tone};
use crate::text::{TextStyle, baseline, measure};
use crate::{Canvas, Picture, Point, Rect, Rgb, Size, Theme, icons};

/// How much darker than the glass itself the panes are: on that alone the selected row is lost before a bright sky.
pub(crate) const DARK: f32 = 0.42;
/// The selected row: the pink of the launcher's sunset, like neither a warning nor a failure.
pub(super) const CHOSEN: Rgb = Rgb::hex(0xff86c8);

pub(super) fn window(view: &SettingsView, theme: &Theme, scale: f32, size: Size) -> Picture {
    let mut canvas = Canvas::glass(size, scale);
    let c = &mut canvas;
    let sheet = sheet(size.height);
    for pane in [sheet, dock(view, size.height)] {
        // (On whole pixels, as the glass is: no lighter line is left along its edge.)
        let (x, y) = (c.snap(pane.x), c.snap(pane.y));
        let pane = Rect::new(x, y, c.snap(pane.right()) - x, c.snap(pane.bottom()) - y);
        c.pane(pane, CORNER);
        c.wash(pane, CORNER, Rgb::hex(0), DARK);
    }
    let list = List::new(view, sheet.height);
    let chosen = match view.rows.get(view.selected) {
        Some(Row::Setting(setting)) => Some(setting),
        _ => None,
    };
    // While a key is awaited nothing else answers, and nothing else is bright.
    let listening = chosen.is_some_and(|s| matches!(s.control, Control::Key { listening: true, .. }));
    for (i, (frame, name)) in sections(view, size.height).into_iter().enumerate() {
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
    rows(c, theme, view, &list, listening);
    if let Some(bar) = list.bar() {
        c.wash(bar, bar.width / 2.0, theme.fg, 0.4);
    }
    if chosen.is_some() {
        let strong = match tone(view) {
            Tone::Warning => theme.warn,
            Tone::Failure => theme.danger,
            Tone::Plain => theme.fg,
        };
        lines(c, LEFT, &about(view), TEXT, |line| about_line(sheet.height, line), strong, theme.muted);
    }
    // Then the two keys of the help are the only way out.
    let colour = if listening { theme.fg } else { theme.subtle };
    for (x, hint) in help(view) {
        text(c, x, foot(sheet.height), &hint, SMALL, colour);
    }
    canvas.finish(0.0)
}

fn tone(view: &SettingsView) -> Tone {
    view.lead.as_ref().map_or(Tone::Plain, |lead| lead.tone)
}

fn text(c: &mut Canvas, x: f32, middle: f32, s: &str, style: TextStyle, colour: Rgb) {
    c.text(Point::new(x, baseline(middle, style)), s, style, colour);
}

fn lines(c: &mut Canvas, x: f32, lines: &[Line], styles: Pair, middle: impl Fn(usize) -> f32, strong: Rgb, rest: Rgb) {
    for (i, line) in lines.iter().enumerate() {
        text(c, x, middle(i), &line.strong, styles.0, strong);
        text(c, x + line.rest_x(styles), middle(i), &line.rest, styles.1, rest);
    }
}

fn rows(c: &mut Canvas, t: &Theme, view: &SettingsView, list: &List, listening: bool) {
    c.clipped(list.frame, |c| {
        for (i, rect) in list.visible() {
            match &view.rows[i] {
                Row::Note(s) => {
                    let note = note(s);
                    let top = rect.center().y - note.len() as f32 * LINE / 2.0;
                    lines(c, LEFT, &note, NOTE, |line| top + (line as f32 + 0.5) * LINE, t.fg, t.muted);
                }
                Row::Setting(setting) => {
                    let frame = Rect::new(rect.x, rect.y, rect.width, rect.height - ROW_GAP);
                    row(c, t, frame, setting, i == view.selected, listening, tone(view));
                }
            }
        }
    });
}

fn row(c: &mut Canvas, t: &Theme, rect: Rect, setting: &Setting, chosen: bool, listening: bool, tone: Tone) {
    let fixed = matches!(setting.control, Control::Fixed(_));
    let (label, value) = match () {
        // What was asked for did not happen.
        _ if chosen && tone == Tone::Failure && matches!(setting.control, Control::Action(_)) => (CHOSEN, t.danger),
        _ if chosen => (CHOSEN, if fixed { t.muted } else { CHOSEN }),
        _ if listening || fixed => (t.subtle, t.subtle),
        _ => (t.fg, t.fg),
    };
    let middle = rect.center().y;
    icons::draw(c, setting.icon, Point::new(ICONS, middle), 18.0, label);
    let entry = entry(setting, chosen);
    let style = if chosen { NAME } else { LABEL };
    text(c, NAMES, middle, &entry.label, style, label);
    text(c, entry.value_x, middle, &entry.value, style, value);
    if let Some((x, note)) = entry.note {
        c.text(Point::new(x, baseline(middle, LABEL)), &note, SMALL, t.subtle);
    }
    // An arrow is clear only where a press finds another value: they say where the choices end.
    if let Control::Choice { less, more, .. } = setting.control
        && chosen
    {
        for (x, way, open) in [(entry.less, -1.0, less), (entry.more, 1.0, more)] {
            c.faded(if open { 1.0 } else { 0.25 }, |c| {
                let at = |along: f32, up: f32| Point::new(x + way * along, middle + up);
                c.line(&[at(-2.2, -5.0), at(2.7, 0.0), at(-2.2, 5.0)], 1.7, value);
            });
        }
    }
}
