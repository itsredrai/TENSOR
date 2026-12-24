//! What shows at the top of the picture, a warning and the limiter bar, and at its foot: the shaders' progress.

use crate::canvas::{Canvas, Picture, SLANT};
use crate::geometry::{Point, Rect, Size};
use crate::text::{self, Face, TextStyle};
use crate::theme::Theme;
use crate::{KeyHint, Limiter, widgets};

#[derive(Debug, Clone, PartialEq)]
pub enum Notice {
    /// Something hurts the frame rate, and what helps.
    Warning { headline: String, detail: String, keys: Vec<KeyHint> },
    /// What limits the frame rate, on one line.
    Limiter(Limiter),
    /// Work before or during play, as a gauge in the middle of the picture's foot: how far all of it is (0 to 1), its
    /// step in words and, under it, a count or (`held`) what slows it down. In pixels of a picture 1080 high.
    Progress { part: f32, headline: String, detail: Option<String>, held: bool },
}

impl Notice {
    /// The size of the progress, and how far it stands over the picture's lower edge: as far as the menu.
    pub const PROGRESS: Size = Size::new(408.0, 104.0);
    pub const FOOT: f32 = 45.0;

    /// The size with room for a panel at most `most` wide. A warning that
    /// does not fit on its usual width wraps.
    pub fn size(&self, most: f32) -> Size {
        self.layout(most).size
    }

    pub fn draw(&self, theme: &Theme, scale: f32, most: f32) -> Picture {
        if let Self::Progress { part, headline, detail, held } = self {
            return progress(theme, scale, *part, headline, detail.as_deref(), *held);
        }
        let layout = self.layout(most);
        let Size { width, height } = layout.size;
        let mut canvas = Canvas::glass(layout.size, scale);
        canvas.pane(Rect::new(0.0, 0.0, width, height), 18.0);
        if matches!(self, Self::Warning { .. }) {
            warning_icon(&mut canvas, theme, height);
        }
        for line in layout.lines {
            let colour = match line.tone {
                Tone::Normal => theme.fg,
                Tone::Muted => theme.muted,
                Tone::Warning => theme.warn,
            };
            canvas.text(line.at, &line.text, line.style, colour);
        }
        for (at, hint) in layout.hints {
            widgets::key_hint(&mut canvas, theme, at, hint);
        }
        canvas.finish(0.0)
    }

    fn layout(&self, most: f32) -> Layout<'_> {
        let most = most.max(1.0);
        match self {
            Self::Warning { headline, detail, keys } => warning(headline, detail, keys, most),
            Self::Limiter(limit) => limiter(limit, most),
            Self::Progress { .. } => Layout { size: Notice::PROGRESS, ..Layout::default() },
        }
    }
}

/// Whether a progress has room for its step and for what is under it.
pub fn progress_fits(headline: &str, detail: &str) -> bool {
    text::measure(headline, STEP) <= STEP_ROOM && text::measure(detail, COUNT) <= STEP_ROOM
}

#[derive(Clone, Copy)]
enum Tone {
    Normal,
    Muted,
    Warning,
}

struct Line {
    at: Point,
    text: String,
    style: TextStyle,
    tone: Tone,
}

#[derive(Default)]
struct Layout<'a> {
    size: Size,
    lines: Vec<Line>,
    hints: Vec<(Point, &'a KeyHint)>,
}

impl Layout<'_> {
    fn line(&mut self, x: f32, middle: f32, text: String, style: TextStyle, tone: Tone) {
        let at = Point::new(x, text::baseline(middle, style));
        self.lines.push(Line { at, text, style, tone });
    }
}

const ICON_WIDTH: f32 = 56.0;
const BODY: TextStyle = TextStyle::new(Face::Regular, 14.5);

fn warning_icon(canvas: &mut Canvas, theme: &Theme, height: f32) {
    let middle = height / 2.0;
    // On taller, wrapped notices keep the tip clear of the headline.
    let lean = (middle * SLANT).min(10.0);
    canvas.polygon(&[
        Point::new(0.0, 0.0), Point::new(ICON_WIDTH + lean, 0.0),
        Point::new(ICON_WIDTH - lean, height), Point::new(0.0, height),
    ], theme.warn);

    let unit = 28.0 / 24.0;
    let point = |x: f32, y: f32| Point::new(ICON_WIDTH / 2.0 + (x - 12.0) * unit, middle + (y - 12.0) * unit);
    let top = point(12.0, 4.0);
    canvas.line(&[top, point(2.8, 20.0), point(21.2, 20.0), top], 2.6 * unit, theme.on_warn);
    canvas.line(&[point(12.0, 10.5), point(12.0, 14.5)], 2.6 * unit, theme.on_warn);
    canvas.circle(point(12.0, 17.25), 1.3 * unit, theme.on_warn);
}

fn warning<'a>(headline: &str, detail: &str, keys: &'a [KeyHint], most: f32) -> Layout<'a> {
    const TITLE: TextStyle = TextStyle::new(Face::SemiBold, 17.0);
    const LEFT: f32 = ICON_WIDTH + 15.0;
    const GAP: f32 = 15.0;
    let mut layout = Layout::default();
    let text_width = text::measure(headline, TITLE).max(text::measure(detail, BODY));
    let hints_width = keys.iter().map(|key| GAP + widgets::key_hint_width(key)).sum::<f32>();
    let extra = if keys.is_empty() { 0.0 } else { 12.0 + hints_width };
    let width = LEFT + text_width + extra + 18.0;
    let right = width.min(most) - 18.0;
    let available = (right - LEFT).max(0.0);
    let below = width > most;
    let lines = text::wrap(detail, BODY, available, 3);
    let mut height = 54.0 + 20.0 * lines.len() as f32;
    layout.line(LEFT, 27.0, text::fit(headline, TITLE, available), TITLE, Tone::Normal);
    for (i, line) in lines.into_iter().enumerate() {
        layout.line(LEFT, 49.0 + 20.0 * i as f32, line, BODY, Tone::Muted);
    }
    let (mut x, mut y) = (LEFT + text_width + GAP + 12.0, height / 2.0);
    if below && !keys.is_empty() {
        x = LEFT;
        height += 28.0;
        y = height - 25.0;
    }
    for key in keys {
        let w = widgets::key_hint_width(key);
        if below && x > LEFT && x + w > right {
            x = LEFT;
            y += 26.0;
            height += 26.0;
        }
        layout.hints.push((Point::new(x, y), key));
        x += w + GAP;
    }
    layout.size = Size::new(width.min(most), height);
    layout
}

fn limiter(limit: &Limiter, most: f32) -> Layout<'_> {
    let mut layout = Layout::default();
    let mut x = 16.0;
    let title = if limit.urgent { Tone::Warning } else { Tone::Normal };
    for (part, style, tone) in [
        (Some(limit.headline.as_str()), TextStyle::new(Face::Bold, 14.5), title),
        (limit.figure.as_deref(), BODY, Tone::Muted),
        (limit.tip.as_deref(), BODY, Tone::Muted),
    ] {
        let Some(part) = part.filter(|s| !s.is_empty()) else { continue };
        if !layout.lines.is_empty() {
            x += 11.0;
        }
        let fitted = text::fit(part, style, (most - 16.0 - x).max(0.0));
        let cut = fitted != part;
        let width = text::measure(&fitted, style);
        layout.line(x, 19.0, fitted, style, tone);
        x += width;
        if cut {
            break;
        }
    }
    layout.size = Size::new((x + 16.0).min(most), 38.0);
    layout
}

/// The progress: the middle of its ring, across and down, how large and how thick it is, and where its three arcs
/// end: the check, what the cache has, what is compiled.
const RING: f32 = 52.0;
const RADIUS: f32 = 34.0;
const STROKE: f32 = 6.5;
const ARCS: [f32; 3] = [0.1, 0.45, 1.0];
/// Between two arcs, in turns, their round ends included.
const BREAK: f32 = 0.042;
/// How much of an arc's empty part is seen.
const TRACK: f32 = 0.2;
/// Beside the ring.
const STEP_LEFT: f32 = 106.0;
const STEP_ROOM: f32 = Notice::PROGRESS.width - STEP_LEFT - 24.0;
const STEP: TextStyle = TextStyle::new(Face::SemiBold, 16.0).still();
const COUNT: TextStyle = TextStyle::new(Face::Regular, 14.0);

fn progress(theme: &Theme, scale: f32, part: f32, headline: &str, detail: Option<&str>, held: bool) -> Picture {
    let Size { width, height } = Notice::PROGRESS;
    let mut canvas = Canvas::glass(Notice::PROGRESS, scale);
    let c = &mut canvas;
    c.pane(Rect::new(0.0, 0.0, width, height), 24.0);

    let part = part.max(0.0).min(1.0);
    let ring = Point::new(RING, height / 2.0);
    // Closed once all is done.
    let half = if part < 1.0 { BREAK / 2.0 } else { 0.0 };
    let mut from = 0.0;
    for to in ARCS {
        let (start, end) = (from + half, to - half);
        c.faded(TRACK, |c| c.arc(ring, RADIUS, start..end, STROKE, theme.fg));
        let filled = ((part - from) / (to - from)).min(1.0);
        if filled > 0.0 {
            c.arc(ring, RADIUS, start..start + (end - start) * filled, STROKE, theme.fg);
        }
        from = to;
    }
    let figure = TextStyle::new(Face::Figure, if part < 1.0 { 20.0 } else { 17.0 });
    let percent = ((part * 100.0) as u32).to_string();
    let left = ring.x - text::measure(&percent, figure) / 2.0;
    c.text(Point::new(left, text::baseline(ring.y, figure)), &percent, figure, theme.fg);

    let mut line = |middle: f32, words: &str, style, colour| {
        let at = Point::new(STEP_LEFT, text::baseline(middle, style));
        c.text(at, &text::fit(words, style, STEP_ROOM), style, colour);
    };
    match detail {
        Some(detail) => {
            line(ring.y - 11.5, headline, STEP, theme.fg);
            line(ring.y + 12.5, detail, COUNT, if held { theme.warn } else { theme.muted });
        }
        None => line(ring.y, headline, STEP, theme.fg),
    }
    canvas.finish(0.0)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn check_picture(notice: &Notice, most: f32) {
        let size = notice.size(most);
        for scale in [0.82, 1.0, 1.375] {
            let picture = notice.draw(&Theme::EMBER, scale, most);
            assert_eq!(picture.width, (size.width * scale).round().max(1.0) as u32);
            assert_eq!(picture.height, (size.height * scale).round().max(1.0) as u32);
        }
    }

    #[test]
    fn warning_moves_hints_below_wrapped_text() {
        let notice = Notice::Warning {
            headline: "VRAM nearly full".into(),
            detail: "FPS drops, stutters and blurry textures are likely. Lower the texture quality.".into(),
            keys: vec![
                KeyHint { keys: vec!["F10".into()], action: "Settings".into() },
                KeyHint { keys: vec!["F11".into()], action: "Dismiss".into() },
            ],
        };
        let wide = notice.layout(1280.0);
        assert_eq!(wide.lines.len(), 2);
        assert!(wide.hints[0].0.x > wide.lines[1].at.x + text::measure(&wide.lines[1].text, BODY));
        for most in [320.0, 200.0] {
            let narrow = notice.layout(most);
            assert!(narrow.size.width <= most && narrow.size.height > wide.size.height);
            assert!((3..=4).contains(&narrow.lines.len()));
            assert_eq!(narrow.hints.len(), 2);
            for (at, hint) in narrow.hints {
                assert!(at.y > narrow.lines.last().unwrap().at.y);
                assert!(at.x + widgets::key_hint_width(hint) <= most);
            }
            check_picture(&notice, most);
        }
        check_picture(&notice, 1280.0);
    }

    #[test]
    fn limiter_keeps_the_figure_and_cuts_the_tip_on_one_line() {
        let notice = Notice::Limiter(Limiter {
            headline: "GPU is the limit".into(),
            figure: Some("97% busy".into()),
            tip: Some("Turn on frame generation or lower the upscaling mode".into()),
            urgent: false,
        });
        let narrow = notice.layout(300.0);
        assert_eq!(narrow.size.height, notice.size(1280.0).height);
        assert_eq!(narrow.lines[1].text, "97% busy");
        assert!(narrow.lines[2].text.ends_with('…'));
        assert!(narrow.size.width <= 300.0);
        check_picture(&notice, 300.0);
    }

    fn gauge(part: f32, detail: Option<&str>, held: bool) -> Notice {
        Notice::Progress { part, headline: "Собираем недостающие шейдеры".into(), detail: detail.map(Into::into), held }
    }

    #[test]
    fn the_progress_fills_its_ring_and_closes_it_at_the_end() {
        const SCALE: f32 = 2.0;
        let lit = |part: f32| {
            let picture = gauge(part, None, false).draw(&Theme::GLASS, SCALE, 1280.0);
            assert_eq!((picture.panes.len(), picture.sheer), (1, false));
            // Along the middle of the ring, a degree at a time.
            let on = |turn: usize| {
                let (across, up) = (turn as f32).to_radians().sin_cos();
                let (x, y) = ((RING + RADIUS * across) * SCALE, (52.0 - RADIUS * up) * SCALE);
                picture.alpha[y as usize * picture.width as usize + x as usize]
            };
            let count = |least: u8| (0..360).filter(|&turn| on(turn) >= least).count();
            [count(250), count(40)]
        };
        let [none, track] = lit(0.0);
        // Three breaks in what is empty.
        assert!(none == 0 && (320..355).contains(&track), "{none} {track}");
        let mut before = 0;
        for percent in 1..100usize {
            let [full, all] = lit(percent as f32 / 100.0);
            // (Its round ends are ahead of it, and the breaks behind.)
            let (least, most) = ((percent * 36 / 10).saturating_sub(36), percent * 36 / 10 + 14);
            assert!(full >= before && (least..most).contains(&full), "{percent}: {full} after {before}");
            // (The breaks stay, round ends in full white reach into them a little further.)
            assert!((track..354).contains(&all), "{percent}: {all} after {track}");
            before = full;
        }
        for part in [1.0, 1.5] {
            assert_eq!(lit(part), [360, 360]);
        }
        assert_eq!(lit(f32::NAN), [0, track]);
        for notice in [gauge(0.4, Some("7 880 из 112 143"), false), gauge(1.0, None, false)] {
            check_picture(&notice, 320.0);
        }
    }

    #[test]
    fn what_slows_the_progress_stands_out_and_long_words_are_cut() {
        let count = |notice: Notice, colour: [u8; 3]| {
            let picture = notice.draw(&Theme::GLASS, 1.0, 1280.0);
            // What stands right of its room stays bare glass.
            let right = (STEP_LEFT + STEP_ROOM) as usize + 1;
            assert!(picture.alpha.chunks(picture.width as usize).all(|row| row[right..].iter().all(|&a| a == 0)));
            picture.pixels.iter().filter(|&&p| p == colour).count()
        };
        let warn = Theme::GLASS.warn.0;
        assert_eq!(count(gauge(0.5, Some("7 880 из 112 143"), false), warn), 0);
        assert!(count(gauge(0.5, Some("Мало памяти"), true), warn) > 20);
        let long = "Мало памяти ".repeat(20);
        assert!(!progress_fits(&long, "") && !progress_fits("", &long) && progress_fits("Собираем недостающие шейдеры", "7 880 из 112 143"));
        count(Notice::Progress { part: 0.5, headline: long.clone(), detail: Some(long), held: true }, warn);
    }

    /// For the eye: `LARP_TEST_OUT`, a folder.
    #[test]
    #[ignore = "writes pictures"]
    fn picture() {
        let to = std::env::var("LARP_TEST_OUT").unwrap();
        let view = |part: f32, headline: &str, detail: &str, held| Notice::Progress {
            part, headline: headline.into(), detail: (!detail.is_empty()).then(|| detail.into()), held,
        };
        for (name, notice) in [
            ("check", view(0.064, "Проверяем кеш шейдеров", "62 710 из 97 901", false)),
            ("cache", view(0.31, "Загружаем шейдеры из кеша", "26 063 из 111 668", false)),
            ("compile", view(0.72, "Собираем недостающие шейдеры", "76 926 из 111 668", false)),
            ("memory", view(0.58, "Собираем недостающие шейдеры", "Мало памяти, собираем в 2 потока", true)),
            ("ready", view(1.0, "Шейдеры готовы", "", false)),
            ("english", view(0.31, "Loading shaders from the cache", "26,063 of 111,668", false)),
            ("english-memory", view(0.72, "Compiling missing shaders", "Low memory, compiling on 2 threads", true)),
        ] {
            for scale in [1.0, 0.875] {
                crate::canvas::write(&notice.draw(&Theme::GLASS, scale, 1920.0), &format!("{to}/load-{name}-{scale}.rgba"));
            }
        }
    }
}
