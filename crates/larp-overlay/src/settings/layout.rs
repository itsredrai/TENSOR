//! Where everything stands, in design units, measured from the texts. The
//! list takes the whole rows that fit between the sections and the text.

use super::{Control, Row, Setting, SettingsView};
use crate::Rect;
use crate::text::{Face, TextStyle, fit, measure};

/// All texts stand between two lines so far from the sides.
pub(super) const SIDE: f32 = 66.0;
/// The list, and the bar beside it, reach further out.
pub(super) const OUT: f32 = 24.0;

/// The names and values of the list. No figure here ticks.
pub(super) const LABEL: TextStyle = TextStyle::new(Face::Regular, 17.0).still();
/// Those of the selected row.
pub(super) const NAME: TextStyle = TextStyle::new(Face::SemiBold, 17.0).still();
/// The text at the foot, and what matters most of it.
pub(super) const BODY: TextStyle = TextStyle::new(Face::Regular, 16.0).still();
pub(super) const LEAD: TextStyle = TextStyle::new(Face::SemiBold, 16.0).still();
/// Beside a name, and the help.
pub(super) const SMALL: TextStyle = TextStyle::new(Face::Regular, 14.0).still();
pub(super) const CAP: TextStyle = TextStyle::new(Face::SemiBold, 13.0).still();

/// The name of the section shown, over its rows, and its middle.
pub(super) const TITLE: TextStyle = TextStyle::new(Face::SemiBold, 28.0).still();
pub(super) const HEAD: f32 = 50.0;
/// The launcher's dock: its height, how far from the lower edge, a section's box in it, and between two of them.
const DOCK: f32 = 76.0;
const DOCK_FOOT: f32 = 20.0;
const DOCK_PAD: f32 = 8.0;
pub(super) const DOCK_CORNER: f32 = 26.0;
const SECTION: f32 = 98.0;
const SECTION_GAP: f32 = 5.0;
pub(super) const SECTION_CORNER: f32 = 18.0;
pub(super) const SECTION_NAME: TextStyle = TextStyle::new(Face::Regular, 12.5).still();
pub(super) const SECTION_CHOSEN: TextStyle = TextStyle::new(Face::SemiBold, 12.5).still();
/// The launcher's name at the right.
pub(super) const BRAND: TextStyle = TextStyle::new(Face::Figure, 17.0);

const LIST_TOP: f32 = 84.0;
pub(super) const ROW: f32 = 48.0;
/// Under the list: the text on the selected setting, the help line and the dock.
const BOTTOM: f32 = 192.0;
/// The middle of the help line and of the text's last line, from the picture's lower edge.
const FOOT: f32 = 122.0;
pub(super) const TEXT_LINES: usize = 3;
pub(super) const LINE: f32 = 23.0;
/// What the help keeps of the foot's width.
const HELP: f32 = 480.0;
const ABOUT_MOST: f32 = 720.0;

const HINT_GAP: f32 = 22.0;
const CAP_PAD: f32 = 7.0;
const CAP_GAP: f32 = 7.0;
pub(super) const CAP_HEIGHT: f32 = 24.0;
const NOTE_GAP: f32 = 12.0;
/// From a value to the middle of the arrow beside it.
const ARROW: f32 = 15.0;
/// Between a label and what stands after it.
const VALUE_GAP: f32 = 24.0;

/// The height of a picture with so many rows.
pub(super) const fn height_of(rows: usize) -> f32 {
    LIST_TOP + rows as f32 * ROW + BOTTOM
}

/// The whole rows seen in a picture `height` high, one at least.
pub(super) const fn rows_in(height: f32) -> usize {
    let rows = ((height - height_of(0) + 0.01) / ROW) as usize;
    if rows > 1 { rows } else { 1 }
}

/// The width of the text at the foot of a picture `width` wide.
pub(super) fn about_width(width: f32) -> f32 {
    (width - 2.0 * SIDE - HELP).clamp(200.0, ABOUT_MOST)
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
/// The text at the foot.
pub(super) const TEXT: Pair = (LEAD, BODY);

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

/// The text at the foot.
pub(super) fn about(view: &SettingsView, width: f32) -> Vec<Line> {
    paragraph(view.lead.as_ref().map_or("", |lead| &lead.text), &view.about, about_width(width), TEXT_LINES, TEXT)
}

/// The middle of line `index` of `count` of that text in a picture `height` high: the last stands beside the help.
pub(super) fn about_line(height: f32, index: usize, count: usize) -> f32 {
    height - FOOT - (count - 1 - index) as f32 * LINE
}

/// The dock, in the middle of the lower edge.
pub(super) fn dock(view: &SettingsView, width: f32, height: f32) -> Rect {
    let count = view.sections.len().max(1) as f32;
    let wide = count * (SECTION + SECTION_GAP) - SECTION_GAP + 2.0 * DOCK_PAD;
    Rect::new((width - wide) / 2.0, height - DOCK_FOOT - DOCK, wide, DOCK)
}

/// The sections in their dock: their boxes and names.
pub(super) fn sections(view: &SettingsView, width: f32, height: f32) -> Vec<(Rect, String)> {
    let dock = dock(view, width, height);
    let place = |(i, name): (usize, &String)| {
        let x = dock.x + DOCK_PAD + i as f32 * (SECTION + SECTION_GAP);
        (Rect::new(x, dock.y + DOCK_PAD, SECTION, DOCK - 2.0 * DOCK_PAD), fit(name, SECTION_CHOSEN, SECTION - 10.0))
    };
    view.sections.iter().enumerate().map(place).collect()
}

/// Where the launcher's name begins.
pub(super) fn brand(width: f32) -> f32 {
    width - SIDE - measure("TENSOR", BRAND)
}

/// A key and what it does: the box of its cap, the key, where the words begin, and they.
pub(super) type Hint = (Rect, String, f32, String);

/// The help line, from the right: what the keys do with the menu is always in the same place, whatever the
/// row's keys before it are. What finds no room beside the text is left out.
pub(super) fn help(view: &SettingsView, width: f32, height: f32) -> Vec<Hint> {
    let mut out = Vec::new();
    let mut right = width - SIDE;
    let least = right - HELP + 10.0;
    for hint in view.row_keys.iter().chain(&view.sheet_keys).rev() {
        let key = hint.keys.concat();
        let cap = (measure(&key, CAP) + 2.0 * CAP_PAD).max(CAP_HEIGHT);
        let words = right - measure(&hint.action, SMALL);
        let left = words - CAP_GAP - cap;
        if left < least {
            break;
        }
        let frame = Rect::new(left, height - FOOT - CAP_HEIGHT / 2.0, cap, CAP_HEIGHT);
        out.push((frame, key, words, hint.action.clone()));
        right = left - HINT_GAP;
    }
    out
}

/// The middle of the help line of a picture `height` high.
pub(super) fn foot(height: f32) -> f32 {
    height - FOOT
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
    /// The list in a picture so large. One that fits stands still and the
    /// selection moves in it. A longer one keeps the selected row in the
    /// middle and whole rows move past it, but for its two ends.
    pub fn new(view: &SettingsView, width: f32, height: f32) -> Self {
        let room = rows_in(height) as f32 * ROW;
        let mut top = 0.0;
        let mut rows = Vec::with_capacity(view.rows.len());
        for row in &view.rows {
            let height = match row {
                Row::Setting(_) => ROW,
                // Whole rows, so that the list always scrolls by whole rows.
                Row::Note(text) => ((note(text, width).len() as f32 * LINE + 8.0) / ROW).ceil() * ROW,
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
        Self { frame: Rect::new(SIDE - OUT, LIST_TOP, width - 2.0 * (SIDE - OUT), room), rows, most, scroll }
    }

    /// The bar that says which part of a longer list is seen.
    pub fn bar(&self) -> Option<Rect> {
        let whole = self.frame.height + self.most;
        let part = |v: f32| v / whole * self.frame.height;
        (self.most > 0.0).then(|| Rect::new(self.frame.right() + 12.0, self.frame.y + part(self.scroll), 3.0, part(self.frame.height)))
    }

    /// The rows that are seen, and where.
    pub fn visible(&self) -> impl Iterator<Item = (usize, Rect)> {
        let place = |(i, &(top, height)): (usize, &(f32, f32))| {
            (i, Rect::new(self.frame.x, self.frame.y + top - self.scroll, self.frame.width, height))
        };
        self.rows.iter().enumerate().map(place)
            .filter(|(_, rect)| rect.bottom() > self.frame.y + 0.01 && rect.y < self.frame.bottom() - 0.01)
    }
}

pub(super) fn note(text: &str, width: f32) -> Vec<Line> {
    text.split('\n').flat_map(|text| paragraph("", text, (width - 2.0 * SIDE).min(900.0), 8, TEXT)).collect()
}

/// A value as its row has it.
pub(super) fn fit_value(value: &str) -> String {
    fit_words(value, NAME, 420.0)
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

pub(super) fn entry(setting: &Setting, chosen: bool, width: f32) -> Entry {
    let silent = !chosen && (setting.quiet || matches!(setting.control, Control::Action(_)));
    let value = fit_value(if silent { "" } else { setting.control.text() });
    let style = if chosen { NAME } else { LABEL };
    let arrows = matches!(setting.control, Control::Choice { .. });
    // The texts and arrows end where the line under the row does.
    let beside = if arrows { ARROW } else { 0.0 };
    let right = width - SIDE - beside;
    let value_x = right - measure(&value, style);
    let (less, more) = (value_x - ARROW, right + ARROW);
    // (The room is that of the selected row's stronger letters, so that selecting cuts nothing.)
    let end = if value.is_empty() { width - SIDE } else { right - measure(&value, NAME) - 2.0 * beside };
    let room = end - VALUE_GAP - SIDE;
    // What the selected row waits for stands in the text.
    let note = setting.note.as_deref().filter(|_| !chosen);
    let label = fit_words(&setting.label, style, room - note.map_or(0.0, |note| measure(note, SMALL) + NOTE_GAP));
    let note = note.map(|note| (SIDE + measure(&label, LABEL) + NOTE_GAP, note.to_owned()));
    Entry { label, note, value, value_x, less, more }
}
