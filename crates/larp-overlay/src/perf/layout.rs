//! What stands where: the small figures in the corner, and the window with everything. Lengths are in pixels of a
//! picture 1080 high.

use super::{Full, PerfView};
use crate::text::{self, Face, TextStyle, baseline, measure};
use crate::{Point, Rect, Size};

/// The small one: how far its shade reaches, and where its figures begin.
const SMALL: Size = Size { width: 620.0, height: 260.0 };
const SMALL_AT: Point = Point { x: 44.0, y: 32.0 };

/// The window: from the picture's corner, its width, and the room inside it.
const INSET: f32 = 32.0;
const WIDTH: f32 = 356.0;
const PAD: f32 = 22.0;
pub(super) const CORNER: f32 = 14.0;
const LABEL: TextStyle = TextStyle::new(Face::Regular, 15.0);
const VALUE: TextStyle = TextStyle::new(Face::SemiBold, 15.0);
const ROW: f32 = 28.0;
/// In a row with a bar: where the bar stands, and the room for the value after it.
const BAR_X: f32 = 116.0;
const VALUES: f32 = 102.0;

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
    Graph(Rect),
    Rule(Rect),
}

pub(super) struct Layout {
    pub size: Size,
    /// The window's box; none for the small one, which has a shade.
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

/// The rate of frames that take `ms`.
fn low(ms: f32) -> String {
    if ms.is_finite() && ms > 0.0 { rate(1000.0 / ms) } else { "-".to_owned() }
}

fn milliseconds(ms: f32, ru: bool) -> String {
    let ms = f64::from(ms.clamp(0.0, 9999.0));
    format!("{} {}", number(ms, usize::from(ms < 99.95), ru), if ru { "мс" } else { "ms" })
}

/// "3,4 из 4 ГБ".
fn of_memory(used: u64, total: u64, ru: bool) -> String {
    let (unit, among) = if ru { ("ГБ", "из") } else { ("GB", "of") };
    let used = number(gb(used).min(9999.0), 1, ru);
    if total > 0 { format!("{used} {among} {:.0} {unit}", gb(total).min(9999.0)) } else { format!("{used} {unit}") }
}

/// What stands beside the large figure: how many pictures the screen shows, where some are generated.
fn beside(view: &PerfView) -> String {
    match &view.frame_generation {
        Some(fg) => format!("{} {}", rate(fg.fps), if view.russian { "на экране" } else { "on screen" }),
        None => "FPS".to_owned(),
    }
}

impl Layout {
    pub fn new(view: &PerfView) -> Self {
        match view.full.as_deref() {
            Some(full) => Self::window(view, full),
            None => Self::small(view),
        }
    }

    fn text(&mut self, x: f32, base: f32, text: String, style: TextStyle, tone: Tone) -> f32 {
        let width = measure(&text, style);
        self.items.push(Item::Text { at: Point::new(x, base), text, style, tone });
        x + width
    }

    /// `text`, cut to end at `right` at the latest, with its middle at `middle`.
    fn fitted(&mut self, x: f32, right: f32, middle: f32, text: &str, style: TextStyle, tone: Tone) -> f32 {
        let text = text::fit(text, style, (right - x).max(0.0));
        self.text(x, baseline(middle, style), text, style, tone)
    }

    /// `text` ending at `right`, no wider than `most`; where it begins.
    fn ending(&mut self, right: f32, most: f32, middle: f32, text: &str, style: TextStyle, tone: Tone) -> f32 {
        let text = text::fit(text, style, most.max(0.0));
        let x = right - measure(&text, style);
        self.text(x, baseline(middle, style), text, style, tone);
        x
    }

    fn small(view: &PerfView) -> Self {
        const FIGURE: TextStyle = TextStyle::new(Face::Figure, 72.0);
        const SIDE: TextStyle = TextStyle::new(Face::Regular, 30.0);
        const LINE: TextStyle = TextStyle::new(Face::Regular, 21.0);
        const STRONG: TextStyle = TextStyle::new(Face::SemiBold, 21.0);
        let ru = view.russian;
        let mut layout = Self { size: SMALL, window: None, items: Vec::new() };
        let Point { x, y } = SMALL_AT;
        if let Some(fps) = view.fps {
            let base = baseline(y + 36.0, FIGURE);
            let end = layout.text(x, base, rate(fps), FIGURE, Tone::Plain);
            layout.text(end + 18.0, base, beside(view), SIDE, Tone::Plain);
        }
        let time = view.frame_ms.filter(|ms| ms.is_finite()).map(|ms| milliseconds(ms, ru));
        let memory = view.memory.map(|(used, total)| {
            format!("{} {}", if ru { "память" } else { "memory" }, of_memory(used, total, ru))
        });
        let line = time.into_iter().chain(memory).collect::<Vec<_>>().join(", ");
        let mut middle = y + 72.0 + 24.0;
        layout.fitted(x, SMALL.width, middle, &line, LINE, Tone::Plain);
        if let Some(limit) = &view.limiter {
            let right = SMALL.width - x;
            let tone = if limit.urgent { Tone::Warning } else { Tone::Plain };
            let head = match &limit.figure {
                Some(figure) => format!("{}, {figure}", limit.headline),
                None => limit.headline.clone(),
            };
            middle += 36.0;
            layout.fitted(x, right, middle, &head, STRONG, tone);
            for line in text::wrap(limit.tip.as_deref().unwrap_or(""), LINE, right - x, 2) {
                middle += 28.0;
                layout.fitted(x, right, middle, &line, LINE, Tone::Plain);
            }
            // The shade is soft towards its end: there is no text there.
            layout.size.height = SMALL.height.max(middle * 1.6);
        }
        layout
    }

    fn window(view: &PerfView, full: &Full) -> Self {
        const FIGURE: TextStyle = TextStyle::new(Face::Figure, 46.0);
        const SIDE: TextStyle = TextStyle::new(Face::Regular, 19.0);
        let ru = view.russian;
        let say = |english: &'static str, russian: &'static str| if ru { russian } else { english };
        let mut l = Self { size: Size::default(), window: None, items: Vec::new() };
        let (left, right) = (INSET + PAD, INSET + WIDTH - PAD);
        let mut y = INSET + PAD;

        if let Some(fps) = view.fps {
            let base = baseline(y + 18.0, FIGURE);
            let end = l.text(left, base, rate(fps), FIGURE, Tone::Plain);
            let end = l.text(end + 12.0, base, beside(view), SIDE, Tone::Plain);
            if let Some(ms) = view.frame_ms.filter(|ms| ms.is_finite()) {
                let ms = milliseconds(ms, ru);
                if end + 12.0 + measure(&ms, SIDE) <= right {
                    l.text(right - measure(&ms, SIDE), base, ms, SIDE, Tone::Muted);
                }
            }
            y += 36.0;
        }
        if view.render.is_some() || view.frame_generation.is_some() {
            y += 12.0;
            let middle = y + 10.0;
            let mut end = right;
            if let Some(([w, h], [ow, oh])) = view.render {
                let sizes = format!("{w}×{h} {} {ow}×{oh}", say("to", "в"));
                end = l.ending(right, (right - left) * 0.68, middle, &sizes, LABEL, Tone::Muted) - 10.0;
            }
            if let Some(fg) = &view.frame_generation {
                let near = (fg.ratio - fg.ratio.round()).abs() < 0.15;
                let ratio = number(f64::from(fg.ratio), usize::from(!near), ru);
                l.fitted(left, end, middle, format!("{} {ratio}×", fg.backend).trim_start(), VALUE, Tone::Plain);
            }
            y += 20.0;
        }
        if !view.frames_ms.is_empty() {
            y += 14.0;
            l.items.push(Item::Graph(Rect::new(left, y, right - left, 56.0)));
            y += 56.0;
        }
        if let Some(lows) = view.lows {
            y += 14.0;
            let third = (right - left) / 3.0;
            for (i, (label, value)) in [
                (say("1% low", "1 % худших"), low(lows.one_percent_ms)),
                (say("0.1% low", "0,1 %"), low(lows.tenth_percent_ms)),
                (say("Longest", "Дольше всех"), milliseconds(if lows.longest_ms.is_finite() { lows.longest_ms } else { 0.0 }, ru)),
            ].into_iter().enumerate() {
                let x = left + i as f32 * third;
                l.fitted(x, x + third - 6.0, y + 9.0, label, TextStyle::new(Face::Regular, 13.5), Tone::Muted);
                l.fitted(x, x + third - 6.0, y + 31.0, &value, TextStyle::new(Face::SemiBold, 18.0), Tone::Plain);
            }
            y += 42.0;
        }
        y += 14.0;
        l.items.push(Item::Rule(Rect::new(left, y, right - left, 1.0)));
        y += 9.0;

        let share = |used: u64, total: u64| (total > 0).then(|| (used as f64 / total as f64) as f32);
        let percent = |v: f32| format!("{:.0} %", v.clamp(0.0, 100.0));
        let mut meters: Vec<(&str, String, Option<f32>, bool)> = Vec::with_capacity(4);
        if let Some(gpu) = full.gpu_percent {
            meters.push((say("Card", "Видеокарта"), percent(gpu), Some(gpu / 100.0), false));
        }
        if let Some(cpu) = full.cpu {
            meters.push((say("Processor", "Процессор"), percent(cpu.pc), Some(cpu.pc / 100.0), cpu.pc >= 90.0));
        }
        if let Some(vram) = &full.vram {
            let total = view.memory.map_or(vram.budget, |(_, total)| total);
            let over = vram.budget > 0 && vram.used > vram.budget;
            meters.push((say("Card memory", "Видеопамять"), of_memory(vram.used, total, ru), share(vram.used, total), over));
        }
        meters.push((say("Memory", "Память"), of_memory(full.ram, full.ram_total, ru), share(full.ram, full.ram_total), false));
        for (label, value, fraction, warn) in meters {
            let middle = y + ROW / 2.0;
            l.fitted(left, left + BAR_X - 8.0, middle, label, LABEL, Tone::Muted);
            let tone = if warn { Tone::Warning } else { Tone::Plain };
            l.ending(right, VALUES, middle, &value, VALUE, tone);
            if let Some(fraction) = fraction.filter(|f| f.is_finite()) {
                let bar = Rect::new(left + BAR_X, middle - 2.5, right - VALUES - 10.0 - left - BAR_X, 5.0);
                l.items.push(Item::Bar { rect: bar, fraction: fraction.clamp(0.0, 1.0), tone });
            }
            y += ROW;
        }
        let waiting = full.pipelines.making + full.pipelines.queued;
        if waiting > 0 {
            let middle = y + ROW / 2.0;
            let end = l.fitted(left, right, middle, say("Shaders still to make", "Осталось собрать шейдеров"), LABEL, Tone::Muted);
            l.ending(right, right - end - 10.0, middle, &waiting.to_string(), VALUE, Tone::Plain);
            y += ROW;
        }
        y += 9.0;
        l.items.push(Item::Rule(Rect::new(left, y, right - left, 1.0)));
        y += 12.0;
        let (verdict, tone) = match &view.limiter {
            Some(limit) => (limit.headline.as_str(), if limit.urgent { Tone::Warning } else { Tone::Plain }),
            None if full.gpu_percent.is_some_and(|v| v >= 90.0) => (say("The card is the limit", "Упирается в видеокарту"), Tone::Plain),
            None if full.cpu.is_some_and(|cpu| cpu.pc >= 90.0 || cpu.busiest_thread.is_some_and(|v| v >= 90.0)) => {
                (say("The processor is the limit", "Упирается в процессор"), Tone::Plain)
            }
            None => (say("There is room to spare", "Есть запас"), Tone::Plain),
        };
        l.fitted(left, right, y + 10.0, verdict, VALUE, tone);
        y += 20.0 + 18.0;
        l.window = Some(Rect::new(INSET, INSET, WIDTH, y - INSET));
        l.size = Size::new(INSET + WIDTH, y);
        l
    }
}
