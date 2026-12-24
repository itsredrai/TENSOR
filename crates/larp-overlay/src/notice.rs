//! What shows at the top of the picture, a warning and the limiter bar, and along its foot: the shaders' progress.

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
    /// Work before or during play, with a bar while its length is known: from side to side of the picture, in pixels
    /// of one 1080 high.
    Progress { headline: String, detail: Option<String>, done: Option<(u64, u64)>, warning: Option<String> },
}

impl Notice {
    /// The height of the progress with its shade.
    pub const PROGRESS: f32 = 260.0;

    /// The size with room for a panel at most `most` wide. A warning that
    /// does not fit on its usual width wraps.
    pub fn size(&self, most: f32) -> Size {
        self.layout(most).size
    }

    pub fn draw(&self, theme: &Theme, scale: f32, most: f32) -> Picture {
        if let Self::Progress { headline, detail, done, warning } = self {
            return progress(theme, scale, most, headline, [detail.as_deref(), warning.as_deref()], *done);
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
            Self::Progress { .. } => Layout { size: Size::new(most, Notice::PROGRESS), ..Layout::default() },
        }
    }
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

fn progress(theme: &Theme, scale: f32, width: f32, headline: &str, more: [Option<&str>; 2], done: Option<(u64, u64)>) -> Picture {
    const SIDE: f32 = 60.0;
    const TITLE: TextStyle = TextStyle::new(Face::SemiBold, 27.0);
    const PERCENT: TextStyle = TextStyle::new(Face::Regular, 27.0);
    const SMALL: TextStyle = TextStyle::new(Face::Regular, 21.0);
    let mut canvas = Canvas::sheer(Size::new(width, Notice::PROGRESS), scale);
    let c = &mut canvas;
    c.shade(|_, y| 0.92 * y / Notice::PROGRESS);
    let bar = Rect::new(SIDE, Notice::PROGRESS - 58.0, (width - 2.0 * SIDE).max(1.0), 6.0);
    let mut middle = bar.y - 33.0;
    let mut right = bar.right();
    if let Some((ready, total)) = done.filter(|&(_, total)| total > 0) {
        let ready = ready.min(total);
        let percent = format!("{} %", u128::from(ready) * 100 / u128::from(total));
        right -= text::measure(&percent, PERCENT);
        c.text(Point::new(right, text::baseline(middle, PERCENT)), &percent, PERCENT, theme.fg);
        widgets::meter(c, theme, bar, ready as f32 / total as f32, true);
    }
    let title = text::fit(headline, TITLE, (right - SIDE - 20.0).max(0.0));
    c.text(Point::new(SIDE, text::baseline(middle, TITLE)), &title, TITLE, theme.fg);
    for (line, colour) in more.into_iter().zip([theme.muted, theme.warn]) {
        let Some(line) = line else { continue };
        middle -= 34.0;
        c.text(Point::new(SIDE, text::baseline(middle, SMALL)), &text::fit(line, SMALL, bar.width), SMALL, colour);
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

    #[test]
    fn progress_handles_unknown_and_large_totals() {
        let notice = |done| Notice::Progress {
            headline: "Собираем шейдеры".into(),
            detail: Some("Недостающие".into()),
            done,
            warning: Some("Мало памяти".into()),
        };
        let bar = |done| {
            let picture = notice(done).draw(&Theme::GLASS, 1.0, 1280.0);
            assert!(picture.sheer && (picture.width, picture.height) == (1280, 260));
            // It begins softly.
            assert!(picture.alpha[0] == 0 && *picture.alpha.last().unwrap() > 230);
            let row = (Notice::PROGRESS as usize - 55) * 1280;
            picture.pixels[row..row + 1280].iter().filter(|p| p[0] == 255).count()
        };
        for done in [None, Some((0, 0)), Some((10, 0)), Some((0, 10))] {
            assert_eq!(bar(done), 0);
        }
        assert!(bar(Some((5_607, 18_204))).abs_diff(1160 * 30 / 100) < 12);
        for done in [(u64::MAX - 1, u64::MAX), (u64::MAX, 1)] {
            assert!(bar(Some(done)).abs_diff(1160) < 4);
        }
        check_picture(&notice(Some((1, 2))), 320.0);
        check_picture(&notice(None), 40.0);
    }

    /// For the eye: `LARP_TEST_OUT`, a folder.
    #[test]
    #[ignore = "writes a picture"]
    fn picture() {
        let to = std::env::var("LARP_TEST_OUT").unwrap();
        let notice = Notice::Progress { headline: "Собираем шейдеры".into(), detail: None, done: Some((1240, 3100)), warning: None };
        crate::canvas::write(&notice.draw(&Theme::GLASS, 1.0, 1920.0), &format!("{to}/progress.rgba"));
    }
}
