use super::layout::{CARD, CORNER, Item, Layout, TRACE, Tone};
use super::{PerfView, graph};
use crate::settings::DARK;
use crate::{Canvas, Picture, Rect, Rgb, Theme, widgets};

pub(super) fn draw(view: &PerfView, t: &Theme, scale: f32) -> Picture {
    let layout = Layout::new(view);
    let mut canvas = Canvas::glass(layout.size, scale);
    let c = &mut canvas;
    // The line reaches the edges of the card, whose corners are cut after it.
    let card = pane(c, CARD, 0.0);
    graph::draw(c, t, Rect { y: TRACE, height: card.bottom() - TRACE, ..card }, view);
    c.cut();
    if let Some(window) = layout.window {
        pane(c, window, CORNER);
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
            Item::Bar { rect, fraction, tone } => {
                let (y, height) = (c.snap(rect.y), c.snap(rect.height));
                widgets::meter(c, &Theme { fg: colour(tone), ..*t }, Rect { y, height, ..rect }, fraction, false);
            }
        }
    }
    canvas.finish(0.0)
}

/// Glass as the menu's, on whole pixels, its darkness drawn with corners of `radius`; where it lies.
fn pane(c: &mut Canvas, rect: Rect, radius: f32) -> Rect {
    let (x, y) = (c.snap(rect.x), c.snap(rect.y));
    let rect = Rect::new(x, y, c.snap(rect.right()) - x, c.snap(rect.bottom()) - y);
    c.pane(rect, CORNER);
    c.wash(rect, radius, Rgb::hex(0), DARK);
    rect
}
