use super::layout::{CORNER, Item, Layout, Tone};
use super::{PerfView, graph};
use crate::{Canvas, Picture, Rgb, Theme, widgets};

/// How much of the frame the window covers, and the shade where it is darkest.
const WINDOW: f32 = 0.92;
const SHADE: f32 = 0.85;

pub(super) fn draw(view: &PerfView, t: &Theme, scale: f32) -> Picture {
    let layout = Layout::new(view);
    let mut canvas = Canvas::sheer(layout.size, scale);
    let c = &mut canvas;
    match layout.window {
        Some(window) => {
            c.pane(window, CORNER);
            c.wash(window, CORNER, Rgb::hex(0), WINDOW);
            c.faded(0.2, |c| c.outline(window, CORNER, 1.0, t.fg));
        }
        None => {
            // Darkest in the corner, and gone before the picture ends.
            let reach = std::f32::consts::SQRT_2 * 0.7;
            let (across, down) = (1.0 / (layout.size.width * reach), 1.0 / (layout.size.height * reach));
            c.shade(|x, y| SHADE * (1.0 - (x * across).hypot(y * down)));
        }
    }
    let colour = |tone| match tone {
        Tone::Plain => t.fg,
        Tone::Muted => t.muted,
        Tone::Warning => t.warn,
    };
    for item in layout.items {
        match item {
            Item::Text { at, text, style, tone } => {
                c.text(at, &text, style, colour(tone));
            }
            Item::Bar { rect, fraction, tone } => widgets::meter(c, &Theme { fg: colour(tone), ..*t }, rect, fraction, false),
            Item::Graph(rect) => graph::draw(c, t, rect, view),
            Item::Rule(rect) => c.wash(rect, 0.0, t.fg, 0.18),
        }
    }
    canvas.finish(0.0)
}
