//! Where everything stands, in design units, measured from the texts. The
//! list takes the whole rows that fit between the top and the text.

use super::{Control, FOOT, HEIGHT, MARGIN, Row, Setting, SettingsView, WIDTH};
use crate::text::{Face, TextStyle, fit, measure};
use crate::{KeyHint, Rect};

/// The boxes of the rows.
pub(super) const EDGE: f32 = 12.0;
pub(super) const BOX_RIGHT: f32 = WIDTH - EDGE;
/// The texts under the list stand between these two lines.
pub(super) const LEFT: f32 = EDGE + 15.0;
pub(super) const RIGHT: f32 = WIDTH - LEFT;
pub(super) const INNER: f32 = RIGHT - LEFT;
/// In a row: the middle of its icon, and where its name begins.
pub(super) const ICONS: f32 = EDGE + 25.0;
pub(super) const NAMES: f32 = EDGE + 48.0;
/// The values end here, and so far from the selected one stand the middles of the arrows beside it.
pub(super) const VALUES: f32 = RIGHT - 18.0;
const ARROW: f32 = 15.0;
/// The panes' round corners.
pub(super) const CORNER: f32 = 26.0;

/// The names and values of the list, and the text under it. No figure here ticks.
pub(super) const LABEL: TextStyle = TextStyle::new(Face::Regular, 15.0).still();
/// What matters most of that text, and the selected row.
pub(super) const NAME: TextStyle = TextStyle::new(Face::SemiBold, 15.0).still();
/// The section's note and the help.
pub(super) const SMALL: TextStyle = TextStyle::new(Face::Regular, 13.0).still();
pub(super) const STRONG: TextStyle = TextStyle::new(Face::SemiBold, 13.0).still();
/// The dock: under the rows by so much, its height, a section's box in it, and between two of them.
const GAP: f32 = 12.0;
const DOCK: f32 = 76.0;
const DOCK_PAD: f32 = 8.0;
const SECTION: f32 = 98.0;
const SECTION_GAP: f32 = 5.0;
pub(super) const SECTION_NAME: TextStyle = TextStyle::new(Face::Regular, 12.5).still();
pub(super) const SECTION_CHOSEN: TextStyle = TextStyle::new(Face::SemiBold, 12.5).still();
pub(super) const SECTION_CORNER: f32 = 18.0;

const LIST_TOP: f32 = 12.0;
/// Of which the last is a gap.
pub(super) const ROW: f32 = 40.0;
pub(super) const ROW_GAP: f32 = 2.0;
/// Of them where the picture has room.
pub(super) const ROWS: usize = 8;
/// Under the list: the text on the selected setting and the help line.
const BOTTOM: f32 = 108.0;
/// From the list to the text.
const TEXT_TOP: f32 = 9.0;
pub(super) const TEXT_LINES: usize = 3;
pub(super) const LINE: f32 = 20.0;
/// The middle of the help line, from the pane's lower edge.
const HELP: f32 = 23.0;

const HINT_GAP: f32 = 20.0;
const NOTE_GAP: f32 = 8.0;
/// Between a label and what stands after it.
const VALUE_GAP: f32 = 12.0;

/// The height of both panes with so many rows.
pub(super) const fn height_of(rows: usize) -> f32 {
    LIST_TOP + rows as f32 * ROW + BOTTOM + GAP + DOCK
}

/// Their height in a picture `picture` high: whole rows, one at least.
pub(super) fn height(picture: f32) -> f32 {
    let rows = ((picture - MARGIN - FOOT - height_of(0) + 0.01) / ROW).floor().max(1.0);
    height_of(rows as usize).min(HEIGHT)
}

/// The upper pane, of all that is `height` high.
pub(super) fn sheet(height: f32) -> Rect {
    Rect::new(0.0, 0.0, WIDTH, height - GAP - DOCK)
}

/// The dock, in the middle under it.
pub(super) fn dock(view: &SettingsView, height: f32) -> Rect {
    let count = view.sections.len().max(1) as f32;
    let width = (count * (SECTION + SECTION_GAP) - SECTION_GAP + 2.0 * DOCK_PAD).min(WIDTH);
    Rect::new((WIDTH - width) / 2.0, height - DOCK, width, DOCK)
}

/// `text`, cut after a whole word to fit `width`.
pub(super) fn fit_words(text: &str, style: TextStyle, width: f32) -> String {
    if measure(text, style) <= width {
        return text.to_owned();
    }
    let ends = text.match_indices(' ').map(|(at, _)| at).filter(|&at| at > 0);
    let cut = |at: usize| format!("{}…", text[..at].trim_end_matches([' ', ',', '.']));
    ends.map(cut).take_while(|cut| measure(cut, style) <= width).last().unwrap_or_else(|| fit(text, style, width))
}

/// The styles of a text's strong part and of the rest.
pub(super) type Pair = (TextStyle, TextStyle);
/// The text under the list.
pub(super) const TEXT: Pair = (NAME, LABEL);
/// A section's note.
pub(super) const NOTE: Pair = (STRONG, SMALL);

/// One line of the text under the list: the strong part, then the rest.
#[derive(Debug, Default, Clone, PartialEq)]
pub(super) struct Line {
    pub strong: String,
    pub rest: String,
}

impl Line {
    /// Where the rest begins, after the strong part.
    pub fn rest_x(&self, (strong, rest): Pair) -> f32 {
        if self.strong.is_empty() { 0.0 } else { measure(&self.strong, strong) + measure(" ", rest) }
    }

    fn push(&mut self, word: &Word) {
        let part = if word.strong { &mut self.strong } else { &mut self.rest };
        if !part.is_empty() {
            part.push(' ');
        }
        part.push_str(&word.text);
    }
}

struct Word {
    text: String,
    strong: bool,
    width: f32,
}

/// The words of `text`. One of one or two letters goes with the word after
/// it: Russian does not leave "и", "в" or "на" at the end of a line.
fn words(text: &str, strong: bool, style: TextStyle) -> Vec<Word> {
    let mut out: Vec<String> = Vec::new();
    let mut short = false;
    for word in text.split(' ').filter(|w| !w.is_empty()) {
        match out.last_mut() {
            Some(last) if short => {
                last.push('\u{a0}');
                last.push_str(word);
            }
            _ => out.push(word.to_owned()),
        }
        short = word.chars().count() <= 2 && word.chars().all(char::is_alphabetic);
    }
    out.into_iter().map(|text| Word { width: measure(&text, style), text, strong }).collect()
}

/// `lead` and `about` in at most `most` lines. Each sentence has lines of its
/// own, as equal as they can be; where that takes too many, the sentences
/// follow each other, and what is still left over is cut.
pub(super) fn paragraph(lead: &str, about: &str, width: f32, most: usize, styles: Pair) -> Vec<Line> {
    let (strong, rest) = styles;
    let mut words = words(lead, true, strong);
    words.extend(self::words(about, false, rest));
    let space = measure(" ", rest);
    let count = words.len();
    let last = |at: usize| words[at - 1].text.chars().last();
    // Whether a sentence ends before word `at`.
    let stop = |at: usize| at == 0 || at == count || matches!(last(at), Some('.' | '!' | '?'));
    let apart = |from: usize, to: usize, empty: f32| {
        let inside = (from + 1..to).filter(|&at| stop(at)).count() as f32;
        // What matters most stands alone where there is a line for it.
        let mixed = if words[from].strong && !words[to - 1].strong { 2.0 } else { 0.0 };
        mixed + inside * 0.4 + match (stop(from), stop(to)) {
            (true, true) => 0.0,
            (_, true) => 0.5 * empty * empty,
            _ if matches!(last(to), Some(',' | ':' | ';')) => 0.3 + empty * empty,
            _ => 0.5 + empty * empty,
        }
    };
    let mut ends = breaks(&words, width, space, apart);
    if ends.len() > most {
        ends = breaks(&words, width, space, |_, _, empty| 1.0 + 0.01 * empty * empty);
    }
    if ends.len() > most {
        ends.truncate(most);
        *ends.last_mut().unwrap() = count;
    }
    let mut from = 0;
    ends.into_iter().map(|to| {
        let mut line = Line::default();
        words[from..to].iter().for_each(|word| line.push(word));
        from = to;
        line.strong = fit_words(&line.strong, strong, width + 0.5);
        line.rest = fit_words(&line.rest, rest, width + 0.5 - line.rest_x(styles));
        line
    }).collect()
}

/// Where the lines of `words` end, for the least sum of `cost`: it takes a
/// line's first word, the word after its last and which part of it is empty.
fn breaks(words: &[Word], width: f32, space: f32, cost: impl Fn(usize, usize, f32) -> f32) -> Vec<usize> {
    let count = words.len();
    // From each word on: the cost, and where the line that begins there ends.
    let mut best = vec![(0.0, count); count + 1];
    for from in (0..count).rev() {
        let mut wide = -space;
        best[from] = (from + 1..=count).map(|to| {
            wide += space + words[to - 1].width;
            (to, 1.0 - wide / width)
        }).take_while(|&(to, empty)| to == from + 1 || empty >= 0.0)
            .map(|(to, empty)| (cost(from, to, empty) + best[to].0, to))
            .min_by(|a, b| a.0.total_cmp(&b.0)).unwrap();
    }
    std::iter::successors(Some(0), |&at| (at < count).then(|| best[at].1)).skip(1).collect()
}

/// The text under the list.
pub(super) fn about(view: &SettingsView) -> Vec<Line> {
    paragraph(view.lead.as_ref().map_or("", |lead| &lead.text), &view.about, INNER, TEXT_LINES, TEXT)
}

/// The middle of line `index` of that text in a sheet `height` high.
pub(super) fn about_line(height: f32, index: usize) -> f32 {
    height - BOTTOM + TEXT_TOP + (index as f32 + 0.5) * LINE
}

/// The sections in their dock: their boxes and names.
pub(super) fn sections(view: &SettingsView, height: f32) -> Vec<(Rect, String)> {
    let dock = dock(view, height);
    let place = |(i, name): (usize, &String)| {
        let x = dock.x + DOCK_PAD + i as f32 * (SECTION + SECTION_GAP);
        (Rect::new(x, dock.y + DOCK_PAD, SECTION, DOCK - 2.0 * DOCK_PAD), fit(name, SECTION_CHOSEN, SECTION - 10.0))
    };
    view.sections.iter().enumerate().map(place).collect()
}

/// The texts of the help line and where they begin. What the keys do with the
/// sheet stands at the right, always in the same place, whatever the row's
/// keys at the left are.
pub(super) fn help(view: &SettingsView) -> Vec<(f32, String)> {
    let text = |hint: &KeyHint| format!("{} {}", hint.keys.concat(), hint.action);
    let mut out = Vec::new();
    let mut right = RIGHT;
    for hint in view.sheet_keys.iter().rev() {
        let text = fit(&text(hint), SMALL, right - LEFT);
        right -= measure(&text, SMALL);
        out.push((right, text));
        right -= HINT_GAP;
    }
    let mut x = LEFT;
    for hint in &view.row_keys {
        let text = fit(&text(hint), SMALL, right - x);
        let at = x;
        x += measure(&text, SMALL) + HINT_GAP;
        out.push((at, text));
    }
    out
}

/// The middle of the help line of a sheet `height` high.
pub(super) fn foot(height: f32) -> f32 {
    height - HELP
}

pub(super) struct List {
    /// What the rows are seen through.
    pub frame: Rect,
    /// Each row's top and height, from the top of the list.
    rows: Vec<(f32, f32)>,
    /// The furthest it scrolls.
    pub most: f32,
    pub scroll: f32,
}

impl List {
    /// The list of a sheet `height` high. One that fits stands still and the
    /// selection moves in it. A longer one keeps the selected row in the
    /// middle and whole rows move past it, but for its two ends.
    pub fn new(view: &SettingsView, height: f32) -> Self {
        let room = ((height - LIST_TOP - BOTTOM + 0.01) / ROW).floor().max(1.0) * ROW;
        let mut top = 0.0;
        let mut rows = Vec::with_capacity(view.rows.len());
        for row in &view.rows {
            let height = match row {
                Row::Setting(_) => ROW,
                // Whole rows, so that the list always scrolls by whole rows.
                Row::Note(text) => ((note(text).len() as f32 * LINE + 8.0) / ROW).ceil() * ROW,
            };
            rows.push((top, height));
            top += height;
        }
        let most = (top - room).max(0.0);
        let mut scroll = 0.0;
        if let Some(&(top, height)) = rows.get(view.selected) {
            let middle = ((room / ROW - 1.0) / 2.0).floor() * ROW;
            scroll = (top - middle).clamp(0.0, most);
            // The note is seen whole or not at all.
            let note = rows.first().filter(|_| matches!(view.rows[0], Row::Note(_))).map_or(0.0, |row| row.1);
            if scroll < note && top + height <= room {
                scroll = 0.0;
            }
        }
        Self { frame: Rect::new(EDGE, LIST_TOP, BOX_RIGHT - EDGE, room), rows, most, scroll }
    }

    /// The bar that says which part of a longer list is seen.
    pub fn bar(&self) -> Option<Rect> {
        let whole = self.frame.height + self.most;
        let part = |v: f32| v / whole * self.frame.height;
        (self.most > 0.0).then(|| Rect::new(WIDTH - 7.5, self.frame.y + part(self.scroll), 3.0, part(self.frame.height)))
    }

    /// The rows that are seen, and where.
    pub fn visible(&self) -> impl Iterator<Item = (usize, Rect)> {
        let place = |(i, &(top, height)): (usize, &(f32, f32))| {
            (i, Rect::new(EDGE, self.frame.y + top - self.scroll, BOX_RIGHT - EDGE, height))
        };
        self.rows.iter().enumerate().map(place)
            .filter(|(_, rect)| rect.bottom() > self.frame.y + 0.01 && rect.y < self.frame.bottom() - 0.01)
    }
}

pub(super) fn note(text: &str) -> Vec<Line> {
    text.split('\n').flat_map(|text| paragraph("", text, INNER, 8, NOTE)).collect()
}

/// A value as its row has it.
pub(super) fn fit_value(value: &str) -> String {
    fit_words(value, NAME, 300.0)
}

/// A row's texts, cut where they do not fit. The label gives way to the value.
pub(super) struct Entry {
    pub label: String,
    /// The note and where it begins.
    pub note: Option<(f32, String)>,
    pub value: String,
    pub value_x: f32,
    /// The middles of the arrows beside the value.
    pub less: f32,
    pub more: f32,
}

pub(super) fn entry(setting: &Setting, chosen: bool) -> Entry {
    let silent = !chosen && (setting.quiet || matches!(setting.control, Control::Action(_)));
    let value = fit_value(if silent { "" } else { setting.control.text() });
    let style = if chosen { NAME } else { LABEL };
    let value_x = VALUES - measure(&value, style);
    let (less, more) = (value_x - ARROW, VALUES + ARROW);
    // (The value's room is that of the selected row's stronger letters and its arrow.)
    let beside = if matches!(setting.control, Control::Choice { .. }) { ARROW + 8.0 } else { 0.0 };
    let room = VALUES - measure(&value, NAME) - beside - VALUE_GAP - NAMES;
    // What the selected row waits for stands in the text.
    let note = setting.note.as_deref().filter(|_| !chosen);
    let label = fit_words(&setting.label, style, room - note.map_or(0.0, |note| measure(note, SMALL) + NOTE_GAP));
    let note = note.map(|note| (NAMES + measure(&label, LABEL) + NOTE_GAP, note.to_owned()));
    Entry { label, note, value, value_x, less, more }
}
