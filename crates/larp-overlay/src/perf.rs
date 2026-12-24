//! The F9 performance panel: the rate in the corner over a soft shade, or a window with everything.

use crate::canvas::Picture;
use crate::geometry::Size;
use crate::theme::Theme;
use crate::{Limiter, Vram};

mod draw;
mod graph;
mod layout;

use layout::Layout;

#[derive(Debug, Clone, PartialEq, Default)]
pub struct PerfView {
    /// In Russian, else in English.
    pub russian: bool,
    /// The version of the `vodka.exe` that runs.
    pub version: String,
    /// The title's own frames a second, over the last second.
    pub fps: Option<f32>,
    pub frame_ms: Option<f32>,
    /// The last frames' times in milliseconds, oldest first.
    pub frames_ms: Vec<f32>,
    /// What reaches the screen while frame generation runs.
    pub frame_generation: Option<FrameGeneration>,
    /// The size rendered at and the size put out.
    pub render: Option<([u32; 2], [u32; 2])>,
    pub lows: Option<Lows>,
    /// The card's memory in use, and all of it.
    pub memory: Option<(u64, u64)>,
    /// In the compact panel only memory problems are handed over.
    pub limiter: Option<Limiter>,
    /// Everything else; `None` draws the compact panel.
    pub full: Option<Box<Full>>,
}

/// The last minute's slowest frames, as frame times.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Lows {
    pub one_percent_ms: f32,
    pub tenth_percent_ms: f32,
    pub longest_ms: f32,
}

/// Estimated from the presents.
#[derive(Debug, Clone, PartialEq)]
pub struct FrameGeneration {
    pub backend: String,
    pub ratio: f32,
    pub fps: f32,
}

#[derive(Debug, Clone, PartialEq, Default)]
pub struct Full {
    pub gpu_percent: Option<f32>,
    pub copied_mb: Option<f32>,
    pub cpu: Option<Cpu>,
    pub ram: u64,
    /// Physical memory of the PC, for the RAM bar; 0 if not known.
    pub ram_total: u64,
    pub vram: Option<Vram>,
    /// The PC's memory shared with the card: used and budget.
    pub shared: Option<(u64, u64)>,
    pub frame_warp: Option<FrameWarp>,
    pub pipelines: Pipelines,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Cpu {
    /// Of all processors, in percent: this process and the whole PC.
    pub own: f32,
    pub pc: f32,
    /// Of one processor.
    pub busiest_thread: Option<f32>,
}

#[derive(Debug, Clone, PartialEq)]
pub enum FrameWarp {
    Active { input_age_ms: f32, gpu_ms: f32, degrees: f32 },
    /// "Ready", or why it does not run.
    Note { text: String, problem: bool },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct Pipelines {
    pub ready: u64,
    pub making: u64,
    pub queued: u64,
}

impl PerfView {
    pub fn size(&self) -> Size {
        Layout::new(self).size
    }

    pub fn draw(&self, theme: &Theme, scale: f32) -> Picture {
        draw::draw(self, theme, scale)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use super::layout::Item;
    use crate::{Pool, Rect};

    fn check_size(view: &PerfView, scale: f32) -> Picture {
        let size = view.size();
        let picture = view.draw(&Theme::GLASS, scale);
        assert_eq!(picture.width, (size.width * scale).round() as u32);
        assert_eq!(picture.height, (size.height * scale).round() as u32);
        assert_eq!(picture.pixels.len(), (picture.width * picture.height) as usize);
        assert!(picture.sheer);
        // Premultiplied: no colour brighter than its cover.
        assert!(picture.pixels.iter().zip(&picture.alpha).all(|(rgb, &a)| rgb.iter().all(|&v| v <= a.saturating_add(1))));
        picture
    }

    fn texts(view: &PerfView) -> Vec<String> {
        Layout::new(view).items.into_iter().filter_map(|item| match item {
            Item::Text { text, .. } => Some(text),
            _ => None,
        }).collect()
    }

    fn whole() -> PerfView {
        PerfView {
            russian: true,
            fps: Some(24.0),
            frame_ms: Some(41.6),
            frames_ms: (0..240).map(|i| if i % 90 == 50 { 88.0 } else { 40.0 + (i % 7) as f32 }).collect(),
            frame_generation: Some(FrameGeneration { backend: "TENSOR".into(), ratio: 3.0, fps: 72.0 }),
            render: Some(([1120, 630], [1920, 1080])),
            lows: Some(Lows { one_percent_ms: 52.6, tenth_percent_ms: 71.4, longest_ms: 88.0 }),
            memory: Some((3_650_000_000, 4 << 30)),
            limiter: None,
            full: Some(Box::new(Full {
                gpu_percent: Some(97.0),
                cpu: Some(Cpu { own: 50.0, pc: 62.0, busiest_thread: Some(80.0) }),
                ram: 9 << 30,
                ram_total: 32 << 30,
                vram: Some(Vram { used: 3_650_000_000, budget: 4 << 30, ..Vram::default() }),
                ..Full::default()
            })),
            ..PerfView::default()
        }
    }

    #[test]
    fn the_small_one_says_the_title_s_rate_and_what_the_screen_shows() {
        let mut v = PerfView { full: None, ..whole() };
        assert_eq!(texts(&v), ["24", "72 на экране", "41,6 мс, память 3,4 из 4 ГБ"]);
        let size = v.size();
        let picture = check_size(&v, 1.125);
        // Dark in its corner, and gone at its far edges: no box is seen.
        assert!(picture.alpha[0] > 200 && *picture.alpha.last().unwrap() == 0);
        assert!(picture.alpha[picture.width as usize - 1] == 0);
        v.frame_generation = None;
        assert_eq!(texts(&v)[1], "FPS");
        assert_eq!(v.size(), size);
        v.russian = false;
        assert_eq!(texts(&v)[2], "41.6 ms, memory 3.4 of 4 GB");
        v.limiter = Some(Limiter { headline: "VRAM nearly full".into(), figure: None, tip: Some("Lower texture quality".into()), urgent: true });
        check_size(&v, 0.875);
        assert_eq!(texts(&v)[3..], ["VRAM nearly full", "Lower texture quality"]);
    }

    #[test]
    fn the_window_holds_everything_and_stays_small() {
        let mut v = whole();
        let layout = Layout::new(&v);
        let window = layout.window.unwrap();
        assert!(layout.size.height < 480.0 && layout.size.width < 400.0, "{:?}", layout.size);
        for item in &layout.items {
            let rect = match item {
                Item::Text { at, text, style, .. } => {
                    Rect::new(at.x, at.y - style.size * 0.75, crate::text::measure(text, *style), style.size * 0.75)
                }
                Item::Bar { rect, .. } | Item::Graph(rect) | Item::Rule(rect) => *rect,
            };
            assert!(rect.x >= window.x + 20.0 && rect.right() <= window.right() - 20.0, "{item:?}");
            assert!(rect.y >= window.y + 10.0 && rect.bottom() <= window.bottom() - 10.0, "{item:?}");
        }
        for text in ["1120×630 в 1920×1080", "TENSOR 3×", "97 %", "62 %", "3,4 из 4 ГБ", "9,0 из 32 ГБ", "Упирается в видеокарту", "88,0 мс"] {
            assert!(texts(&v).iter().any(|t| t == text), "{text}: {:?}", texts(&v));
        }
        let picture = check_size(&v, 1.0);
        assert_eq!(picture.panes.len(), 1);
        assert_eq!(picture.alpha[0], 0);
        let full = v.full.as_mut().unwrap();
        full.gpu_percent = Some(40.0);
        assert!(texts(&v).contains(&"Есть запас".to_owned()));
        let before = v.size().height;
        v.full.as_mut().unwrap().pipelines.queued = 12;
        assert!(v.size().height > before);
    }

    #[test]
    fn extremes_and_long_text_render() {
        let long = "A very long name × ".repeat(20);
        let mut v = PerfView {
            russian: false,
            version: long.clone(),
            fps: Some(f32::MAX),
            frame_ms: Some(f32::INFINITY),
            frame_generation: Some(FrameGeneration { backend: long.clone(), ratio: 4.0, fps: 9999.0 }),
            render: Some(([u32::MAX; 2], [u32::MAX; 2])),
            lows: Some(Lows { one_percent_ms: 0.0, tenth_percent_ms: f32::NAN, longest_ms: f32::MAX }),
            memory: Some((u64::MAX, 0)),
            limiter: Some(Limiter { headline: long.clone(), figure: None, tip: Some(long.clone()), urgent: true }),
            frames_ms: vec![5.0, 5.0, f32::MAX, 500.0, f32::NAN, -1.0, f32::INFINITY],
            full: Some(Box::new(Full {
                gpu_percent: Some(f32::NAN),
                ram: u64::MAX,
                vram: Some(Vram {
                    used: u64::MAX, target: Some(1), budget: 0,
                    pools: vec![Pool { name: long.clone(), bytes: u64::MAX }; 3],
                }),
                shared: Some((u64::MAX, 0)),
                frame_warp: Some(FrameWarp::Note { text: long, problem: true }),
                pipelines: Pipelines { ready: u64::MAX, making: 7, queued: 1 << 60 },
                ..Full::default()
            })),
        };
        check_size(&v, 1.0);
        v.full = None;
        check_size(&v, 1.0);
        for n in [0, 1, 5, 120] {
            check_size(&PerfView { frames_ms: vec![5.0; n], ..whole() }, 1.17);
        }
        check_size(&PerfView::default(), 1.0);
    }

    /// Pictures of both for the eye: `LARP_TEST_OUT`, a folder.
    #[test]
    #[ignore = "writes pictures"]
    fn pictures() {
        let to = std::env::var("LARP_TEST_OUT").unwrap();
        crate::canvas::write(&whole().draw(&Theme::GLASS, 1.0), &format!("{to}/f9-large.rgba"));
        crate::canvas::write(&PerfView { full: None, ..whole() }.draw(&Theme::GLASS, 1.0), &format!("{to}/f9-small.rgba"));
    }
}
