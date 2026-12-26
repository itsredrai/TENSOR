//! What stands where: the card with the rate, and of the large one the window under it. Lengths are in pixels of a
//! picture 1080 high.

use super::{Full, PerfView};
use crate::text::{self, Face, TextStyle, baseline, measure};
use crate::{Point, Rect, Size};

pub(super) const CARD: Rect = Rect { x: 0.0, y: 0.0, width: 336.0, height: 134.0 };
/// Of the card, from here to its foot and from side to side: the line of the frames' times.
pub(super) const TRACE: f32 = 84.0;
pub(super) const CORNER: f32 = 26.0;
/// Between the card and the window.
const GAP: f32 = 12.0;
/// The room at the sides of both.
const PAD: f32 = 24.0;
const RIGHT: f32 = CARD.width - PAD;

const FIGURE: TextStyle = TextStyle::new(Face::Figure, 58.0);
const SIDE: TextStyle = TextStyle::new(Face::Regular, 17.0);
const SIDE_STRONG: TextStyle = TextStyle::new(Face::SemiBold, 17.0);
const HEAD: TextStyle = TextStyle::new(Face::SemiBold, 18.0);
const LABEL: TextStyle = TextStyle::new(Face::Regular, 15.5);
const VALUE: TextStyle = TextStyle::new(Face::SemiBold, 15.5);

const ROW: f32 = 28.0;
/// A row with a bar, and the bar: its distance from the middle of the row's words, and its height.
const LOAD: f32 = 41.0;
const BAR: f32 = 15.0;
const BAR_HEIGHT: f32 = 3.0;

#[derive(Debug, Clone, Copy, PartialEq)]
pub(super) enum Tone {
    Plain,
    Muted,
    Warning,
}

#[derive(Debug, Clone, PartialEq)]
pub(super) enum Item {
    Text { at: Point, text: String, style: TextStyle, tone: Tone },
    Bar { rect: Rect, fraction: f32, tone: Tone },
}

/// A row of the window: what is counted and how much of it there is.
struct Row {
    label: &'static str,
    value: String,
    /// How much of the bar under it is filled, where it has one.
    bar: Option<f32>,
    tone: Tone,
}

impl Row {
    fn new(label: &'static str, value: String) -> Self {
        Self { label, value, bar: None, tone: Tone::Plain }
    }
}

pub(super) struct Layout {
    pub size: Size,
    /// The large one's box under the card.
    pub window: Option<Rect>,
    pub items: Vec<Item>,
}

/// A number with so many places after the point, as the language writes it.
fn number(value: f64, places: usize, ru: bool) -> String {
    let text = format!("{value:.places$}");
    if ru { text.replace('.', ",") } else { text }
}

fn gb(bytes: u64) -> f64 {
    bytes as f64 / (1u64 << 30) as f64
}

fn rate(fps: f32) -> String {
    format!("{:.0}", fps.clamp(0.0, 9999.0))
}

fn milliseconds(ms: f32, places: usize, ru: bool) -> String {
    let ms = f64::from(ms.clamp(0.0, 9999.0));
    format!("{} {}", number(ms, places, ru), if ru { "мс" } else { "ms" })
}

fn percent(value: f32, ru: bool) -> String {
    format!("{:.0}{}", value.clamp(0.0, 100.0), if ru { " %" } else { "%" })
}

/// "3,4 из 4 ГБ".
fn of_memory(used: u64, total: u64, ru: bool) -> String {
    let (unit, among) = if ru { ("ГБ", "из") } else { ("GB", "of") };
    let used = number(gb(used).min(9999.0), 1, ru);
    if total > 0 { format!("{used} {among} {:.0} {unit}", gb(total).min(9999.0)) } else { format!("{used} {unit}") }
}

impl Layout {
    pub fn new(view: &PerfView) -> Self {
        let mut layout = Self { size: Size::new(CARD.width, CARD.height), window: None, items: Vec::new() };
        layout.card(view);
        if let Some(full) = view.full.as_deref() {
            layout.window(view, full);
        }
        layout
    }

    /// `text` with its middle at `middle`, cut to end at `right` at the latest; where it ends.
    fn text(&mut self, x: f32, right: f32, middle: f32, text: &str, style: TextStyle, tone: Tone) -> f32 {
        let text = text::fit(text, style, (right - x).max(0.0));
        let end = x + measure(&text, style);
        self.items.push(Item::Text { at: Point::new(x, baseline(middle, style)), text, style, tone });
        end
    }

    fn card(&mut self, view: &PerfView) {
        const TOP: f32 = 30.5;
        const UNDER: f32 = 61.5;
        // More than two digits take: with three and more they are smaller, and the words beside them stay whole.
        const ROOM: f32 = 134.0;
        let ru = view.russian;
        let known = |v: &f32| v.is_finite();
        let Some(fps) = view.fps.filter(known).map(rate) else { return };
        let figure = TextStyle { size: FIGURE.size * (ROOM / measure(&fps, FIGURE)).min(1.0), ..FIGURE };
        // Drawn as closely as they are, its digits have the room of the widest: what stands beside them stays.
        self.text(PAD, RIGHT, 46.0, &fps, figure.still(), Tone::Plain);
        let x = PAD + measure(&fps, figure) + 18.0;
        match &view.frame_generation {
            Some(fg) => {
                let end = self.text(x, RIGHT, TOP, &rate(fg.fps), SIDE_STRONG, Tone::Plain);
                self.text(end + 5.0, RIGHT, TOP, if ru { "на экране" } else { "on screen" }, SIDE, Tone::Muted);
            }
            None => {
                self.text(x, RIGHT, TOP, "FPS", SIDE_STRONG, Tone::Plain);
            }
        }
        if let Some(ms) = view.frame_ms.filter(known) {
            self.text(x, RIGHT, UNDER, &milliseconds(ms, usize::from(ms < 99.95), ru), SIDE, Tone::Muted);
        }
    }

    fn window(&mut self, view: &PerfView, full: &Full) {
        const AFTER_VERDICT: f32 = 12.0;
        let top = CARD.bottom() + GAP;
        let before = self.items.len();
        // The top of the next row.
        let mut y = top + 20.0;
        if let Some((verdict, tone)) = verdict(view, full) {
            self.text(PAD, RIGHT, y + ROW / 2.0, verdict, HEAD, tone);
            y += ROW + AFTER_VERDICT;
        }
        let groups = [(0.0, loads(view, full)), (5.0, slowest(view)), (8.0, picture(view)), (8.0, troubles(view, full))];
        for (gap, rows) in groups.into_iter().filter(|(_, rows)| !rows.is_empty()) {
            y += gap;
            for Row { label, value, bar, tone } in rows {
                let middle = y + ROW / 2.0;
                let named = if tone == Tone::Warning && bar.is_none() { tone } else { Tone::Muted };
                let end = self.text(PAD, RIGHT, middle, label, LABEL, named);
                let value = text::fit(&value, VALUE, (RIGHT - end - 12.0).max(0.0));
                self.text(RIGHT - measure(&value, VALUE), RIGHT + 1.0, middle, &value, VALUE, tone);
                if let Some(fraction) = bar {
                    let rect = Rect::new(PAD, middle + BAR, RIGHT - PAD, BAR_HEIGHT);
                    self.items.push(Item::Bar { rect, fraction, tone });
                }
                y += if bar.is_some() { LOAD } else { ROW };
            }
        }
        if self.items.len() > before {
            let window = Rect::new(CARD.x, top, CARD.width, y + 19.0 - top);
            self.window = Some(window);
            self.size.height = window.bottom();
        }
    }
}

/// What holds the rate back; nothing while the card's load is not known.
fn verdict<'a>(view: &'a PerfView, full: &Full) -> Option<(&'a str, Tone)> {
    if let Some(limit) = &view.limiter {
        return Some((limit.headline.as_str(), if limit.urgent { Tone::Warning } else { Tone::Plain }));
    }
    let busy = full.cpu.is_some_and(|cpu| cpu.pc >= 90.0 || cpu.busiest_thread.is_some_and(|v| v >= 90.0));
    // At least half of the time the card had nothing to do went by in waiting for the frame's turn.
    let held = |card: f32| full.held_percent.is_some_and(|held| held >= (100.0 - card) / 2.0);
    let (english, russian) = match full.gpu_percent.filter(|v| v.is_finite()) {
        Some(card) if card >= 90.0 => ("The card is the limit", "Упирается в видеокарту"),
        Some(card) if held(card) => ("The frame cap holds it", "Держит предел кадров"),
        // (Whatever the processor's load: the busiest thread of the game's took half of a core where the frame was theirs.)
        Some(_) => ("The processor is the limit", "Упирается в процессор"),
        None if busy => ("The processor is the limit", "Упирается в процессор"),
        None => return None,
    };
    Some((if view.russian { russian } else { english }, Tone::Plain))
}

/// How much of the card's memory is wanted beyond what the system leaves the game, from a megabyte on.
fn short(full: &Full) -> Option<u64> {
    let vram = full.vram.as_ref().filter(|vram| vram.budget > 0)?;
    vram.used.checked_sub(vram.budget).filter(|&over| over >= 1 << 20)
}

/// What is in use, each with a bar.
fn loads(view: &PerfView, full: &Full) -> Vec<Row> {
    let ru = view.russian;
    let say = |english, russian| if ru { russian } else { english };
    let load = |label, value, fraction, warns: bool| {
        let tone = if warns { Tone::Warning } else { Tone::Plain };
        Row { bar: Some(fraction), tone, ..Row::new(label, value) }
    };
    let memory = |label, used: u64, total: u64, warns| {
        let row = load(label, of_memory(used, total, ru), (used as f64 / total as f64) as f32, warns);
        if total > 0 { row } else { Row { bar: None, ..row } }
    };
    let mut rows = Vec::with_capacity(4);
    if let Some(card) = full.gpu_percent.filter(|v| v.is_finite()) {
        rows.push(load(say("Card", "Видеокарта"), percent(card, ru), card / 100.0, false));
    }
    if let Some(cpu) = full.cpu.filter(|cpu| cpu.pc.is_finite()) {
        rows.push(load(say("Processor", "Процессор"), percent(cpu.pc, ru), cpu.pc / 100.0, cpu.pc >= 90.0));
    }
    if let Some(vram) = full.vram.as_ref().filter(|vram| vram.used > 0) {
        let total = view.memory.map_or(vram.budget, |(_, total)| total);
        rows.push(memory(say("Card memory", "Видеопамять"), vram.used, total, short(full).is_some()));
    }
    if full.ram > 0 {
        rows.push(memory(say("Memory", "Память"), full.ram, full.ram_total, false));
    }
    rows
}

/// The last minute's slowest frames.
fn slowest(view: &PerfView) -> Vec<Row> {
    let ru = view.russian;
    let say = |english, russian| if ru { russian } else { english };
    let Some(lows) = view.lows else { return Vec::new() };
    [
        (say("1% low", "1 % худших"), lows.one_percent_ms, true),
        (say("0.1% low", "0,1 % худших"), lows.tenth_percent_ms, true),
        (say("Longest", "Дольше всех"), lows.longest_ms, false),
    ]
    .into_iter()
    .filter(|(_, ms, _)| ms.is_finite() && *ms > 0.0)
    .map(|(label, ms, as_rate)| Row::new(label, if as_rate { rate(1000.0 / ms) } else { milliseconds(ms, 0, ru) }))
    .collect()
}

/// What generates frames, and what the picture is made from.
fn picture(view: &PerfView) -> Vec<Row> {
    let ru = view.russian;
    let say = |english, russian| if ru { russian } else { english };
    let generator = view.frame_generation.as_ref().map(|fg| {
        let near = (fg.ratio - fg.ratio.round()).abs() < 0.15;
        let ratio = number(f64::from(fg.ratio), usize::from(!near), ru);
        Row::new(say("Frame generation", "Дорисовывает"), format!("{} {ratio}×", fg.backend).trim_start().to_owned())
    });
    let sizes = view.render.map(|(from, to)| {
        let [from, to] = [from, to].map(|[width, height]| format!("{width}×{height}"));
        let sizes = if from == to { to } else { format!("{from} {} {to}", say("to", "в")) };
        Row::new(say("Picture", "Картинка"), sizes)
    });
    generator.into_iter().chain(sizes).collect()
}

/// What there is to say only at times.
fn troubles(view: &PerfView, full: &Full) -> Vec<Row> {
    let ru = view.russian;
    let say = |english, russian| if ru { russian } else { english };
    let short = short(full).map(|bytes| {
        let short = if bytes < 1 << 30 {
            format!("{} {}", bytes >> 20, say("MB", "МБ"))
        } else {
            of_memory(bytes, 0, ru)
        };
        Row { tone: Tone::Warning, ..Row::new(say("Card memory is short by", "Не хватает видеопамяти"), short) }
    });
    let waiting = full.pipelines.making.saturating_add(full.pipelines.queued);
    let shaders = (waiting > 0)
        .then(|| Row::new(say("Shaders still to make", "Осталось собрать шейдеров"), waiting.to_string()));
    short.into_iter().chain(shaders).collect()
}
