//! The F9 performance panel: a card with the rate and the last frames' times, and of the large one a window with
//! everything else under it.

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
    /// The version of the `tensor.exe` that runs.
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
    /// What holds the rate back, where it is not what the figures say.
    pub limiter: Option<Limiter>,
    /// Everything else; `None` draws the card alone.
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
    /// Of a frame's time, in percent: what it stood waiting for its turn (a frame cap, Reflex, the screen).
    pub held_percent: Option<f32>,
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
    use super::layout::{CARD, Item, Tone};
    use crate::{Pool, Rect};

    fn check_size(view: &PerfView, scale: f32) -> Picture {
        let size = view.size();
        let picture = view.draw(&Theme::GLASS, scale);
        assert_eq!(picture.width, (size.width * scale).round() as u32);
        assert_eq!(picture.height, (size.height * scale).round() as u32);
        assert_eq!(picture.pixels.len(), (picture.width * picture.height) as usize);
        // On glass, each pane on rows of its own.
        assert!(!picture.sheer && (1..=2).contains(&picture.panes.len()));
        assert!(picture.panes.windows(2).all(|two| two[0].y + two[0].height < two[1].y));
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

    /// Where each text begins and ends, for those that are not `but`.
    fn places(view: &PerfView, but: &[&str]) -> Vec<(f32, f32)> {
        Layout::new(view).items.into_iter().filter_map(|item| match item {
            Item::Text { at, text, style, .. } if !but.contains(&text.as_str()) => {
                Some((at.x, at.x + crate::text::measure(&text, style)))
            }
            _ => None,
        }).collect()
    }

    /// Nothing is cut short, and all of it stays inside its pane.
    fn check_inside(view: &PerfView) {
        let layout = Layout::new(view);
        for item in &layout.items {
            let rect = match item {
                Item::Text { at, text, style, .. } => {
                    assert!(!text.ends_with('…'), "{text}");
                    let height = style.size * 0.75;
                    Rect::new(at.x, at.y - height, crate::text::measure(text, *style), height)
                }
                Item::Bar { rect, .. } => *rect,
            };
            let pane = if rect.y < CARD.bottom() { CARD } else { layout.window.unwrap() };
            assert!(rect.x >= pane.x + 23.9 && rect.right() <= pane.right() - 23.9, "{item:?}");
            assert!(rect.y >= pane.y + 20.0 && rect.bottom() <= pane.bottom() - 20.0, "{item:?}");
        }
    }

    fn whole() -> PerfView {
        PerfView {
            russian: true,
            fps: Some(24.0),
            frame_ms: Some(41.6),
            frames_ms: (0..240).map(|i| if i % 90 == 50 { 88.0 } else { 40.0 + (i % 7) as f32 }).collect(),
            frame_generation: Some(FrameGeneration { backend: "TENSOR".into(), ratio: 6.0, fps: 144.0 }),
            render: Some(([1120, 624], [1920, 1080])),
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
    fn the_card_says_the_title_s_rate_and_what_the_screen_shows() {
        let mut v = PerfView { full: None, ..whole() };
        assert_eq!(texts(&v), ["24", "144", "на экране", "41,6 мс"]);
        assert_eq!(v.size(), Size::new(336.0, 134.0));
        check_inside(&v);
        let picture = check_size(&v, 1.5);
        let alpha = |x: u32, y: u32| picture.alpha[(y * picture.width + x) as usize];
        // The line of the times goes from edge to edge, but for the round corners.
        let (right, foot) = (picture.width - 1, picture.height - 1);
        assert_eq!([alpha(0, 0), alpha(right, 0), alpha(0, foot), alpha(right, foot)], [0; 4]);
        assert!(alpha(60, foot) > alpha(60, 0));
        assert!([1, right - 1].iter().all(|&x| (0..foot).any(|y| alpha(x, y) == 255)));
        v.frame_generation = None;
        assert_eq!(texts(&v), ["24", "FPS", "41,6 мс"]);
        v = PerfView { russian: false, frame_generation: whole().frame_generation, ..v };
        assert_eq!(texts(&v), ["24", "144", "on screen", "41.6 ms"]);
    }

    #[test]
    fn the_window_lies_under_the_same_card_and_holds_everything() {
        let v = whole();
        let (card, layout) = (Layout::new(&PerfView { full: None, ..v.clone() }), Layout::new(&v));
        assert_eq!(layout.items[..card.items.len()], card.items);
        assert_eq!(layout.window, Some(Rect::new(0.0, 146.0, 336.0, 396.0)));
        assert_eq!(texts(&v)[card.items.len()..], [
            "Упирается в видеокарту", "Видеокарта", "97 %", "Процессор", "62 %", "Видеопамять", "3,4 из 4 ГБ",
            "Память", "9,0 из 32 ГБ", "1 % худших", "19", "0,1 % худших", "14", "Дольше всех", "88 мс",
            "Дорисовывает", "TENSOR 6×", "Картинка", "1120×624 в 1920×1080",
        ]);
        check_inside(&v);
        assert_eq!(check_size(&v, 1.0).panes.len(), 2);
    }

    #[test]
    fn what_is_not_known_has_no_row() {
        let verdict = |card, held, thread| {
            let mut v = whole();
            let full = v.full.as_mut().unwrap();
            (full.gpu_percent, full.held_percent) = (card, held);
            full.cpu.as_mut().unwrap().busiest_thread = thread;
            texts(&v)[4].clone()
        };
        // The game's frame is a chain of threads, each of which rests at times: none need be at its end.
        assert_eq!(verdict(Some(40.0), None, None), "Упирается в процессор");
        assert_eq!(verdict(Some(40.0), Some(10.0), Some(95.0)), "Упирается в процессор");
        assert_eq!(verdict(Some(40.0), Some(35.0), Some(54.0)), "Держит предел кадров");
        assert_eq!(verdict(Some(93.0), Some(6.0), Some(95.0)), "Упирается в видеокарту");
        assert_eq!(verdict(None, None, Some(95.0)), "Упирается в процессор");
        assert_eq!(verdict(None, None, None), "Процессор");
        let v = PerfView { full: Some(Box::default()), ..PerfView::default() };
        let layout = Layout::new(&v);
        assert!(layout.items.is_empty() && layout.window.is_none());
        check_size(&v, 1.0);
    }

    #[test]
    fn a_trouble_has_a_line_at_the_foot_while_it_lasts() {
        let mut v = whole();
        let (rows, height) = (texts(&v).len(), v.size().height);
        v.full.as_mut().unwrap().pipelines.queued = 12;
        assert_eq!(texts(&v)[rows..], ["Осталось собрать шейдеров", "12"]);
        assert_eq!(v.size().height, height + 36.0);
        let full = v.full.as_mut().unwrap();
        full.pipelines.queued = 0;
        full.vram.as_mut().unwrap().budget = 3_500_000_000;
        assert_eq!(texts(&v)[rows..], ["Не хватает видеопамяти", "143 МБ"]);
        assert_eq!(v.size().height, height + 36.0);
        let warned = Layout::new(&v).items.into_iter().filter_map(|item| match item {
            Item::Text { text, tone: Tone::Warning, .. } => Some(text),
            _ => None,
        });
        assert_eq!(warned.collect::<Vec<_>>(), ["3,4 из 4 ГБ", "Не хватает видеопамяти", "143 МБ"]);
        check_inside(&v);
    }

    #[test]
    fn figures_that_change_move_nothing_beside_them() {
        let with = |fps, ms, shown, card, used, low| {
            let mut v = whole();
            (v.fps, v.frame_ms, v.frame_generation.as_mut().unwrap().fps) = (Some(fps), Some(ms), shown);
            v.lows = Some(Lows { one_percent_ms: low, tenth_percent_ms: low, longest_ms: low });
            let full = v.full.as_mut().unwrap();
            (full.gpu_percent, full.vram.as_mut().unwrap().used, full.ram) = (Some(card), used, used);
            v
        };
        let (a, b) = (with(24.0, 41.6, 144.0, 97.0, 3_650_000_000, 88.0), with(17.0, 58.3, 101.0, 91.0, 1_190_000_000, 91.0));
        assert_ne!(texts(&a), texts(&b));
        assert_eq!(places(&a, &["24"]), places(&b, &["17"]));
    }

    #[test]
    fn the_longest_words_and_values_fit_in_both_languages() {
        for russian in [true, false] {
            for fps in [999.0, 9999.0] {
                let v = PerfView {
                    russian,
                    fps: Some(fps),
                    frame_ms: Some(9999.0),
                    frame_generation: Some(FrameGeneration { backend: "TENSOR".into(), ratio: 2.5, fps: 9999.0 }),
                    render: Some(([3840, 2160], [7680, 4320])),
                    lows: Some(Lows { one_percent_ms: 0.1, tenth_percent_ms: 0.1, longest_ms: 9999.0 }),
                    memory: Some((0, 128 << 30)),
                    full: Some(Box::new(Full {
                        gpu_percent: Some(100.0),
                        cpu: Some(Cpu { own: 100.0, pc: 100.0, busiest_thread: Some(100.0) }),
                        ram: 1023 << 30,
                        ram_total: 1024 << 30,
                        vram: Some(Vram { used: 127 << 30, budget: 1 << 30, ..Vram::default() }),
                        pipelines: Pipelines { ready: 0, making: 8, queued: 99_991 },
                        ..Full::default()
                    })),
                    ..PerfView::default()
                };
                check_inside(&v);
                assert_eq!(texts(&v).len(), 27, "{:?}", texts(&v));
            }
        }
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
        assert!(texts(&v).iter().all(|text| !text.contains("NaN") && !text.contains("inf")), "{:?}", texts(&v));
        v.full = None;
        check_size(&v, 1.0);
        for n in [0, 1, 5, 120] {
            check_size(&PerfView { frames_ms: vec![5.0; n], ..whole() }, 1.17);
        }
        check_size(&PerfView::default(), 1.0);
    }

    /// Pictures of both for the eye, in a picture 1080 high and in one of 768: `LARP_TEST_OUT`, a folder.
    #[test]
    #[ignore = "writes pictures"]
    fn pictures() {
        let to = std::env::var("LARP_TEST_OUT").unwrap();
        let mut warning = whole();
        warning.full.as_mut().unwrap().vram.as_mut().unwrap().budget = 3_500_000_000;
        for (name, view) in [
            ("small", PerfView { full: None, ..whole() }),
            ("seventeen", PerfView { full: None, fps: Some(17.0), ..whole() }),
            ("large", whole()),
            ("warning", warning.clone()),
            ("english", PerfView { russian: false, ..warning }),
        ] {
            for height in [1080.0, 768.0] {
                let started = std::time::Instant::now();
                let picture = view.draw(&Theme::GLASS, height / 1080.0);
                eprintln!("{name} at {height}: {:.2} ms", started.elapsed().as_secs_f64() * 1000.0);
                crate::canvas::write(&picture, &format!("{to}/f9-{name}-{height}.rgba"));
            }
        }
    }
}
