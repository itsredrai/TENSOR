//! The panels' typefaces: measuring, wrapping and drawing.

use crate::canvas::Canvas;
use crate::geometry::Point;
use crate::theme::Rgb;
use ab_glyph::{Font, FontRef, GlyphId, point};
use std::cell::RefCell;
use std::collections::{HashMap, VecDeque};
use std::sync::LazyLock;

/// The weights of Geist the overlays use.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Face {
    /// 500: running text.
    Regular,
    /// 600: values, tabs and headings.
    SemiBold,
    /// 700: group titles.
    Bold,
    /// The launcher's own for its name and large figures (Unbounded, its capitals, digits and marks alone).
    Figure,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct TextStyle {
    pub face: Face,
    /// The em size, in design units.
    pub size: f32,
    /// Every digit gets the room of the widest, so that a changing figure
    /// does not move what stands beside it.
    pub ticks: bool,
}

impl TextStyle {
    pub const fn new(face: Face, size: f32) -> Self {
        Self { face, size, ticks: true }
    }

    /// For text whose figures do not tick: each digit gets its own room.
    pub const fn still(self) -> Self {
        Self { ticks: false, ..self }
    }
}

const EM: f32 = 1000.0;

impl Face {
    fn font(self) -> &'static FontRef<'static> {
        static FONTS: LazyLock<[FontRef<'static>; 4]> = LazyLock::new(|| {
            let files: [&[u8]; 4] = [
                include_bytes!("../assets/Medium.ttf"),
                include_bytes!("../assets/SemiBold.ttf"),
                include_bytes!("../assets/Bold.ttf"),
                include_bytes!("../assets/Figure.otf"),
            ];
            files.map(|bytes| FontRef::try_from_slice(bytes).expect("embedded overlay font"))
        });
        &FONTS[self as usize]
    }

    /// The height of its capitals and digits, in thousandths of the em.
    const fn capitals(self) -> f32 {
        if matches!(self, Face::Figure) { 750.0 } else { 710.0 }
    }

    /// The widest digit.
    fn digit(self) -> f32 {
        static WIDTHS: LazyLock<[f32; 4]> = LazyLock::new(|| {
            [Face::Regular, Face::SemiBold, Face::Bold, Face::Figure].map(|face| {
                let font = face.font();
                ('0'..='9').map(|c| font.h_advance_unscaled(font.glyph_id(c))).fold(0.0, f32::max)
            })
        });
        WIDTHS[self as usize]
    }
}

// Accumulate advances in font units. Rounding to output pixels only happens
// at paint time, so changing the output scale cannot change a line break.
#[derive(Clone, Copy)]
struct Pen {
    font: &'static FontRef<'static>,
    /// The room every digit gets, if not its own.
    digit: Option<f32>,
    unit: f32,
    previous: Option<GlyphId>,
    advance: f32,
}

impl Pen {
    fn new(style: TextStyle) -> Self {
        Self {
            font: style.face.font(),
            digit: style.ticks.then(|| style.face.digit()),
            unit: style.size.max(0.0) / EM,
            previous: None,
            advance: 0.0,
        }
    }

    fn width(&self) -> f32 {
        self.advance * self.unit
    }

    fn push(&mut self, c: char) -> (GlyphId, f32) {
        let mut id = self.font.glyph_id(c);
        if id.0 == 0 {
            id = self.font.glyph_id('?');
        }
        if let Some(previous) = self.previous.replace(id) {
            self.advance += self.font.kern_unscaled(previous, id);
        }
        let advance = self.font.h_advance_unscaled(id);
        if let Some(digit) = self.digit.filter(|_| c.is_ascii_digit()) {
            let x = (self.advance + (digit - advance) / 2.0) * self.unit;
            self.advance += digit;
            return (id, x);
        }
        let x = self.width();
        self.advance += advance;
        (id, x)
    }
}

/// The width `text` takes, in design units.
pub fn measure(text: &str, style: TextStyle) -> f32 {
    let mut pen = Pen::new(style);
    for c in text.chars() {
        pen.push(c);
    }
    pen.width()
}

/// The empty room left of the first glyph's ink and right of the last one's,
/// inside the width [`measure`] gives, in design units. It grows with the
/// size and with what the glyph is: what is to stand on a line is moved by it.
pub fn bearings(text: &str, style: TextStyle) -> (f32, f32) {
    let mut pen = Pen::new(style);
    let mut ink = None;
    for c in text.chars() {
        let (id, x) = pen.push(c);
        if let Some(outline) = pen.font.outline(id) {
            let (from, to) = (x + outline.bounds.min.x * pen.unit, x + outline.bounds.max.x * pen.unit);
            ink = Some((ink.map_or(from, |(first, _)| first), to));
        }
    }
    ink.map_or((0.0, 0.0), |(from, to)| (from, pen.width() - to))
}

/// `text` in lines no wider than `width`, broken at spaces. At most
/// `most` lines; the last ends in an ellipsis when text is left over.
pub fn wrap(text: &str, style: TextStyle, width: f32, most: usize) -> Vec<String> {
    let mut lines = Vec::new();
    let mut rest = text.trim();
    while !rest.is_empty() && lines.len() < most && width > 0.0 {
        if lines.len() + 1 == most {
            let line = fit(rest, style, width);
            if !line.is_empty() {
                lines.push(line);
            }
            break;
        }

        let mut pen = Pen::new(style);
        let mut end = rest.len();
        let mut space = None;
        for (i, c) in rest.char_indices() {
            if c.is_whitespace() {
                space = Some(i);
            }
            pen.push(c);
            if pen.width() > width {
                // A single long word can span lines. Never split a UTF-8 character.
                end = space.unwrap_or(i);
                break;
            }
        }
        if end == 0 {
            if measure("…", style) <= width {
                lines.push("…".to_owned());
            }
            break;
        }
        lines.push(rest[..end].trim_end().to_owned());
        rest = rest[end..].trim_start();
    }
    lines
}

/// `text`, cut with an ellipsis to fit `width`.
pub fn fit(text: &str, style: TextStyle, width: f32) -> String {
    if measure(text, style) <= width {
        return text.to_owned();
    }
    let mut pen = Pen::new(style);
    let mut cut = None;
    for (i, c) in text.char_indices() {
        let mut ending = pen;
        ending.push('…');
        if ending.width() > width {
            break;
        }
        cut = Some(i);
        pen.push(c);
    }
    cut.map(|end| format!("{}…", text[..end].trim_end())).unwrap_or_default()
}

/// The baseline that centres capitals and digits of `style` on `middle`.
pub fn baseline(middle: f32, style: TextStyle) -> f32 {
    middle + style.size * (style.face.capitals() / EM * 0.5)
}

#[derive(Clone, Copy, PartialEq, Eq, Hash)]
struct Key {
    face: Face,
    size_bits: u32,
    glyph: GlyphId,
    quarter: u8,
}

#[derive(Default)]
struct Mask {
    left: i32,
    top: i32,
    width: usize,
    coverage: Vec<u8>,
}

impl Mask {
    fn rasterize(key: Key) -> Self {
        let font = key.face.font();
        // ab_glyph's scale is ascent minus descent, not the em size.
        let scale = f32::from_bits(key.size_bits) * font.height_unscaled() / EM;
        let glyph = key.glyph.with_scale_and_position(scale, point(f32::from(key.quarter) * 0.25, 0.0));
        let Some(outline) = font.outline_glyph(glyph) else {
            return Self::default(); // Spaces.
        };
        let bounds = outline.px_bounds();
        let width = bounds.width() as usize;
        let mut coverage = vec![0; width * bounds.height() as usize];
        outline.draw(|x, y, alpha| {
            coverage[y as usize * width + x as usize] = (alpha * 255.0).round() as u8;
        });
        Self { left: bounds.min.x as i32, top: bounds.min.y as i32, width, coverage }
    }

    fn paint(&self, canvas: &mut Canvas, x: i32, y: i32, colour: Rgb) {
        if self.width == 0 {
            return;
        }
        if canvas.translucent() {
            for (dy, row) in self.coverage.chunks_exact(self.width).enumerate() {
                let row_y = y.saturating_add(self.top + dy as i32);
                for (dx, &alpha) in row.iter().enumerate() {
                    if alpha != 0 {
                        canvas.back_glyph(x + self.left + dx as i32, row_y, alpha);
                    }
                }
            }
        }
        for (dy, row) in self.coverage.chunks_exact(self.width).enumerate() {
            let row_y = y.saturating_add(self.top + dy as i32);
            for (dx, &alpha) in row.iter().enumerate() {
                if alpha != 0 {
                    canvas.blend(x + self.left + dx as i32, row_y, colour, f32::from(alpha) / 255.0);
                }
            }
        }
    }
}

// The drawing worker reuses masks across panels and colours. Bound both
// memory at high resolutions and the number of tiny masks after resizes.
#[derive(Default)]
struct Cache {
    masks: HashMap<Key, Mask>,
    order: VecDeque<Key>,
    bytes: usize,
}

impl Cache {
    fn paint(&mut self, key: Key, canvas: &mut Canvas, x: i32, y: i32, colour: Rgb) {
        if let Some(mask) = self.masks.get(&key) {
            mask.paint(canvas, x, y, colour);
            return;
        }
        let mask = Mask::rasterize(key);
        mask.paint(canvas, x, y, colour);
        while self.order.len() >= 4096 || self.bytes + mask.coverage.len() > 4 * 1024 * 1024 {
            let Some(old) = self.order.pop_front() else { return };
            self.bytes -= self.masks.remove(&old).unwrap().coverage.len();
        }
        self.bytes += mask.coverage.len();
        self.order.push_back(key);
        self.masks.insert(key, mask);
    }
}

thread_local! {
    static CACHE: RefCell<Cache> = RefCell::default();
}

/// Draws `text` with its baseline's left end at `at`; its width.
pub(crate) fn draw(canvas: &mut Canvas, at: Point, text: &str, style: TextStyle, colour: Rgb) -> f32 {
    let scale = canvas.scale();
    let pixels = style.size * scale;
    // Reject invalid sizes before allocating raster buffers.
    if !(pixels > 0.0 && pixels <= 1024.0 && at.x.is_finite() && at.y.is_finite()) {
        return measure(text, style);
    }
    let y = (at.y * scale).round() as i32;
    let mut pen = Pen::new(style);
    CACHE.with_borrow_mut(|cache| {
        for c in text.chars() {
            let (glyph, offset) = pen.push(c);
            let quarters = ((at.x + offset) * scale * 4.0).round() as i32;
            let key = Key { face: style.face, size_bits: pixels.to_bits(), glyph, quarter: quarters.rem_euclid(4) as u8 };
            cache.paint(key, canvas, quarters.div_euclid(4), y, colour);
        }
    });
    pen.width()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Size;
    use Face::*;

    const FACES: [Face; 4] = [Regular, SemiBold, Bold, Figure];
    const BODY: TextStyle = TextStyle::new(Regular, 14.5);
    const WHITE: Rgb = Rgb([255; 3]);

    #[test]
    fn numbers_stay_put() {
        for face in FACES {
            let style = TextStyle::new(face, 15.5);
            for digit in 0..=9 {
                assert_eq!(measure(&format!("1{digit}.7 ms"), style), measure("10.7 ms", style));
            }
            let marks = if face == Figure { "TENSOR …" } else { "×°…’“”–↑↓" };
            for c in marks.chars() {
                assert_ne!(face.font().glyph_id(c).0, 0);
            }
        }
    }

    #[test]
    fn still_digits_keep_their_own_widths() {
        let ticking = TextStyle::new(Figure, 34.0);
        let still = ticking.still();
        assert!(measure("111", still) < measure("888", still));
        assert_eq!(measure("111", ticking), measure("888", ticking));
        assert_eq!(measure("Главное", still), measure("Главное", ticking));
    }

    #[test]
    fn bearings_are_the_room_beside_the_ink() {
        let style = TextStyle::new(Regular, 64.0).still();
        for text in ["1", "Как в игре", "60", "V", "Без рамки"] {
            let mut canvas = Canvas::new(Size::new(480.0, 90.0), 1.0, Rgb::default());
            canvas.text(Point::new(10.0, 60.0), text, style, WHITE);
            let picture = canvas.finish(0.0);
            let inked = |x: &usize| picture.pixels.chunks_exact(480).any(|row| row[*x][0] > 60);
            let (left, right) = bearings(text, style);
            let from = (0..480).find(inked).unwrap() as f32;
            let to = (0..480).rev().find(inked).unwrap() as f32 + 1.0;
            assert!((from - 10.0 - left).abs() < 1.2, "{text}: {from} {left}");
            assert!((10.0 + measure(text, style) - right - to).abs() < 1.2, "{text}: {to} {right}");
        }
        assert_eq!(bearings("", style), (0.0, 0.0));
        assert_eq!(bearings(" ", style), (0.0, 0.0));
    }

    #[test]
    fn draw_keeps_design_advances_at_every_scale() {
        let sample = "AV 61 FPS ↑↓←→ 1280×720 65° café…";
        for scale in [0.82, 1.0, 1.375, 3.0] {
            let mut canvas = Canvas::new(Size::new(320.0, 64.0), scale, Rgb::default());
            for face in FACES {
                for size in [0.25, 13.5, 50.0, 128.0] {
                    let style = TextStyle::new(face, size);
                    let at = Point::new(-0.25, baseline(24.0, style));
                    assert_eq!(canvas.text(at, sample, style, WHITE), measure(sample, style));
                }
            }
        }
    }

    #[test]
    fn capitals_and_digits_centre_on_the_requested_row() {
        for face in FACES {
            let style = TextStyle::new(face, 32.0);
            let mut canvas = Canvas::new(Size::new(80.0, 48.0), 1.0, Rgb::default());
            canvas.text(Point::new(5.0, baseline(24.0, style)), "H0", style, WHITE);
            let picture = canvas.finish(0.0);
            let mut ink = picture.pixels.chunks_exact(80).enumerate()
                .filter(|(_, row)| row.iter().any(|p| p[0] > 127));
            let top = ink.next().unwrap().0;
            let bottom = ink.next_back().unwrap().0 + 1;
            assert!((top + bottom).abs_diff(48) <= 2);
        }
    }

    #[test]
    fn wrap_and_fit_respect_both_limits() {
        let width = measure("GPU in use", BODY);
        assert_eq!(wrap("GPU in use now", BODY, width, 2), ["GPU in use", "now"]);
        let lines = wrap("GPU in use with frame generation enabled", BODY, width, 2);
        assert_eq!(lines.len(), 2);
        assert!(lines[1].ends_with('…'));
        assert!(lines.iter().all(|line| measure(line, BODY) <= width));
        let word = "résolution×résolution";
        let lines = wrap(word, BODY, width, 10);
        assert_eq!(lines.concat(), word);
        assert!(lines.iter().all(|line| measure(line, BODY) <= width));
        assert_eq!(fit("café now", BODY, measure("café…", BODY)), "café…");
        assert_eq!(fit(word, BODY, measure("…", BODY)), "…");
        assert_eq!(fit("GPU", BODY, 0.5), "");
        assert!(wrap("GPU", BODY, width, 0).is_empty());
    }

    #[test]
    fn empty_text_and_visible_fallbacks() {
        assert_eq!(measure("", BODY), 0.0);
        assert!(fit("", BODY, 20.0).is_empty());
        assert!(wrap("", BODY, 20.0, 1).is_empty());
        let render = |text| {
            let mut canvas = Canvas::new(Size::new(30.0, 30.0), 1.0, Rgb::default());
            canvas.text(Point::new(5.0, 20.0), text, BODY, WHITE);
            canvas.finish(0.0).pixels
        };
        assert_eq!(render("🐈"), render("?"));
        assert_ne!(render("🐈"), render(""));
        assert_ne!(render("←"), render("→"));
        assert_ne!(render("→"), render("?"));
    }
}
