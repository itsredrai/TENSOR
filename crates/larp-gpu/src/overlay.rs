//! What the layer draws over the frame it presents: the settings menu (`larp_hle::settings`) at
//! the foot of the picture, the performance panel ([`perf`]) in the top left
//! corner, and the shaders' progress (`crate::pipeline`) where the menu stands, each shown and hidden on its own.
//! Their look is `larp_overlay`'s; this is what brings it into the picture.
//!
//! A panel darkens the frame under it or lies on glass ([`glass`]). It is drawn into pixels on the processor once per change of its
//! content, into an upload buffer of its own, and each present while it shows blurs the frame under
//! it and draws that buffer over (where it cannot, on a dark ground, by `CopyTextureRegion`), on either path a picture reaches the swap chain by
//! (`Host::present`, and frame generation's own presents). With none shown, the present reads
//! one flag and nothing else is done; nothing runs on the recording threads. The performance
//! panel is rasterized and uploaded by its own worker, so a present only records the draw.

mod glass;
pub mod perf;

use std::sync::{Mutex, OnceLock};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

pub use larp_overlay::{KeyHint, Notice, PerfView, SettingsView, settings};
use larp_overlay::{Picture, Pool, Rgb, Size, Theme, Vram};

/// TENSOR's version (`TENSOR_VERSION` at the build).
pub const VERSION: &str = match option_env!("TENSOR_VERSION") {
    Some(version) => version,
    None => "dev",
};

/// The queue a list with panels runs on: the title's graphics queue, or the one that shows generated pictures
/// (`crate::lightshow`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Lane {
    Graphics,
    Pictures,
}

/// A panel as its owner filled it in.
#[derive(Debug, Clone, PartialEq)]
pub enum Panel {
    Settings(Box<SettingsView>),
    Perf(Box<PerfView>),
    Notice(Notice),
}

impl From<SettingsView> for Panel {
    fn from(view: SettingsView) -> Self {
        Panel::Settings(Box::new(view))
    }
}

impl From<PerfView> for Panel {
    fn from(view: PerfView) -> Self {
        Panel::Perf(Box::new(view))
    }
}

impl From<Notice> for Panel {
    fn from(notice: Notice) -> Self {
        Panel::Notice(notice)
    }
}

/// The widest a notice gets, in design units.
const NOTICE_MOST: f32 = 600.0;

/// The panel's size in design units, where it does not follow the picture's.
fn size(panel: &Panel) -> Size {
    match panel {
        Panel::Settings(_) => Size::new(settings::WIDTH, settings::HEIGHT),
        Panel::Perf(view) => view.size(),
        Panel::Notice(notice) => notice.size(NOTICE_MOST),
    }
}

/// `panel` at `scale`, for an output of `width` x `height` pixels.
fn draw(panel: &Panel, scale: f32, [_, height]: [u32; 2]) -> Picture {
    let theme = &Theme::GLASS;
    match panel {
        Panel::Settings(view) => view.draw(theme, scale, height as f32 / scale),
        Panel::Perf(view) => view.draw(theme, scale),
        Panel::Notice(notice) => notice.draw(theme, scale, NOTICE_MOST),
    }
}

/// What a panel lies on where there is no glass.
const GROUND: Rgb = Theme::GLASS.bg;
const DARK: Rgb = Rgb::hex(0);

/// Whether the panels speak Russian, else English: `LARP_OVERLAY_LANG` (`ru`, `en`), else as Windows does.
pub fn russian() -> bool {
    static RUSSIAN: OnceLock<bool> = OnceLock::new();
    *RUSSIAN.get_or_init(|| {
        let name = std::env::var("LARP_OVERLAY_LANG").ok();
        // SAFETY: a plain query.
        is_russian(name.as_deref(), || unsafe { windows_sys::Win32::Globalization::GetUserDefaultUILanguage() })
    })
}

/// Whether `name`, a variable's value, or else Windows' language `ui` is Russian.
fn is_russian(name: Option<&str>, ui: impl FnOnce() -> u16) -> bool {
    const LANG_RUSSIAN: u16 = 0x19;
    match name.map(|name| name.trim().to_ascii_lowercase()).as_deref() {
        Some("ru") => true,
        Some("en") => false,
        // The low ten bits are the language, the rest the country.
        _ => ui() & 0x3FF == LANG_RUSSIAN,
    }
}

/// `wanted`, or the largest scale in eighths at which `panel` with `inset` around it fits the
/// picture; none under a half.
fn fit(panel: &Panel, wanted: f32, inset: f32, width: u32, height: u32) -> Option<f32> {
    let s = size(panel);
    let most = (width as f32 / (s.width + 2.0 * inset)).min(height as f32 / (s.height + 2.0 * inset));
    let scale = (wanted.min(most) * 8.0).floor() / 8.0;
    (scale >= 0.5).then_some(scale)
}

/// The memory of the card itself in bytes, all of it; 0 where that is not known.
pub fn card_memory() -> u64 {
    crate::host::host().map_or(0, |host| host.adapter_memory())
}

/// The card's memory as the layer's pools hold it: the F9 panel's.
pub fn vram() -> Option<Vram> {
    use crate::hostmem::{Place, Pool as Held};
    let [[budget, used, ..], _] = crate::host::host()?.video_memory_groups()?;
    let amounts = crate::hostmem::now();
    let names = if russian() {
        ["Подгрузка", "Текстуры", "Геометрия", "Лучи", "Копии", "Прочее"]
    } else {
        ["Streamed", "Textures", "Geometry", "Ray tracing", "Copies", "Other"]
    };
    let [named @ .., other] = names;
    let mut pools: Vec<Pool> = named
        .map(|name| Pool { name: name.into(), bytes: 0 })
        .into();
    for (held, bytes) in amounts.largest(Place::Card) {
        let at = match held {
            Held::Streamed => 0,
            Held::Textures | Held::AliasPool => 1,
            Held::Geometry => 2,
            Held::RayTracing => 3,
            Held::Copies => 4,
            _ => continue,
        };
        pools[at].bytes += bytes;
    }
    pools.retain(|p| p.bytes > 0);
    pools.sort_by_key(|p| std::cmp::Reverse(p.bytes));
    let named: u64 = pools.iter().map(|p| p.bytes).sum();
    if used > named {
        pools.push(Pool { name: other.into(), bytes: used - named });
    }
    Some(Vram { used, target: crate::cardmem::figures().map(|f| f.target()), budget, pools })
}

/// A place a panel is drawn at, each with a panel of its own: the
/// foot of the output (the menu's, [`show`]), its top left corner
/// ([`show_in_corner`]) and a notice's ([`show_at_top`]): the middle of
/// the top, or the foot for the progress of work.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Place {
    Foot = 0,
    Corner = 1,
    Top = 2,
}

const PLACES: [Place; 3] = [Place::Foot, Place::Corner, Place::Top];

/// A place's panel: whether it shows, and the panel with its number (one
/// more at each show, over all places).
struct Slot {
    shown: AtomicBool,
    panel: Mutex<Option<(u64, Panel)>>,
}

static SLOTS: [Slot; 3] = [const { Slot { shown: AtomicBool::new(false), panel: Mutex::new(None) } }; 3];
/// Whether any panel shows: the one thing the present reads while none does.
static SHOWN: AtomicBool = AtomicBool::new(false);
/// Held while a place's flag and [`SHOWN`] change together, so that one
/// place hiding does not clear [`SHOWN`] while the other is being shown.
static CHANGING: Mutex<()> = Mutex::new(());
static NUMBER: AtomicU64 = AtomicU64::new(0);

fn put(place: Place, panel: Panel) {
    let slot = &SLOTS[place as usize];
    let number = NUMBER.fetch_add(1, Ordering::Relaxed) + 1;
    *slot.panel.lock().unwrap_or_else(|e| e.into_inner()) = Some((number, panel));
    mark_shown(place);
}

fn mark_shown(place: Place) {
    let slot = &SLOTS[place as usize];
    let _changing = CHANGING.lock().unwrap_or_else(|e| e.into_inner());
    slot.shown.store(true, Ordering::Release);
    SHOWN.store(true, Ordering::Release);
}

fn take_away(place: Place) {
    let _changing = CHANGING.lock().unwrap_or_else(|e| e.into_inner());
    SLOTS[place as usize].shown.store(false, Ordering::Release);
    SHOWN.store(SLOTS.iter().any(|s| s.shown.load(Ordering::Acquire)), Ordering::Release);
}

/// Shows `panel` at the foot from the next present on, in place of
/// the one shown there.
pub fn show(panel: impl Into<Panel>) {
    put(Place::Foot, panel.into());
}

/// Shows no panel at the foot from the next present on.
pub fn hide() {
    take_away(Place::Foot);
}

/// Shows `panel` in the top left corner from the next present on, in place
/// of the one shown there.
pub(crate) fn show_in_corner(panel: impl Into<Panel>) {
    put(Place::Corner, panel.into());
}

/// Shows no panel in the corner from the next present on.
pub(crate) fn hide_corner() {
    take_away(Place::Corner);
}

/// Shows `panel` in the middle of the top from the next present on, in
/// place of the one shown there.
pub(crate) fn show_at_top(panel: impl Into<Panel>) {
    put(Place::Top, panel.into());
}

/// Shows no panel at the top from the next present on.
pub(crate) fn hide_top() {
    take_away(Place::Top);
}

/// Whether a panel is to be drawn.
pub(crate) fn shown() -> bool {
    SHOWN.load(Ordering::Acquire)
}

/// How a back buffer's texel is laid out.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Texel {
    Rgba8,
    Bgra8,
    Rgb10a2,
    /// Four half floats; the colours are made linear.
    Rgba16f,
}

impl Texel {
    pub(crate) fn bytes(self) -> usize {
        if self == Texel::Rgba16f { 8 } else { 4 }
    }
}

/// An f32 in [0, 1] as an IEEE half (normal values and zero only).
fn half(v: f32) -> u16 {
    if v <= 0.0 {
        return 0;
    }
    let bits = v.to_bits();
    let exp = ((bits >> 23) & 0xFF) as i32 - 127 + 15;
    if exp <= 0 {
        return 0;
    }
    ((exp as u16) << 10) | ((bits >> 13) & 0x3FF) as u16
}

/// Writes `picture` into `to`, rows `pitch` bytes apart, as `texel`s.
/// The colours are display values: stored as they are in the eight- and
/// ten-bit formats (which the title's frame fills with display values),
/// made linear for the float one.
///
/// # Safety
/// `to` must be writable for `pitch * picture.height` bytes, and `pitch`
/// at least `picture.width * texel.bytes()`.
pub(crate) unsafe fn encode(picture: &Picture, texel: Texel, to: *mut u8, pitch: usize) {
    if texel == Texel::Rgba8 {
        let width = picture.width as usize;
        for (y, (row, cover)) in picture.pixels.chunks_exact(width).zip(picture.alpha.chunks_exact(width)).enumerate() {
            // SAFETY: inside the caller's rows, four bytes a pixel.
            let out = unsafe { std::slice::from_raw_parts_mut(to.add(y * pitch), width * 4) };
            for ((out, &[r, g, b]), &a) in out.as_chunks_mut::<4>().0.iter_mut().zip(row).zip(cover) {
                // (The alpha is the cover: 255 in a picture that is not seen through.)
                *out = [r, g, b, a];
            }
        }
        return;
    }
    let pq = (texel == Texel::Rgb10a2 && crate::hdr::hdr_active()).then(crate::hdr::paper_white);
    let mut pq_cache: std::collections::HashMap<[u8; 3], u32> = std::collections::HashMap::new();
    let linear = |v: u8| {
        let c = f32::from(v) / 255.0;
        if c <= 0.04045 {
            c / 12.92
        } else {
            ((c + 0.055) / 1.055).powf(2.4)
        }
    };
    for y in 0..picture.height as usize {
        let row = &picture.pixels[y * picture.width as usize..(y + 1) * picture.width as usize];
        // SAFETY: inside the caller's rows.
        let out = unsafe { to.add(y * pitch) };
        for (x, &[r, g, b]) in row.iter().enumerate() {
            // SAFETY: as above; `x` is below the width.
            unsafe {
                match texel {
                    Texel::Rgba8 => out.add(4 * x).cast::<[u8; 4]>().write_unaligned([r, g, b, 255]),
                    Texel::Bgra8 => out
                        .add(4 * x)
                        .cast::<[u8; 4]>()
                        .write_unaligned([b, g, r, 255]),
                    Texel::Rgb10a2 => {
                        let ten = |v: u8| u32::from(v) * 1023 / 255;
                        let v = match pq {
                            Some(white) => *pq_cache
                                .entry([r, g, b])
                                .or_insert_with(|| crate::hdr::pq_word([r, g, b], white)),
                            None => ten(r) | ten(g) << 10 | ten(b) << 20 | 3 << 30,
                        };
                        out.add(4 * x).cast::<u32>().write_unaligned(v);
                    }
                    Texel::Rgba16f => {
                        let v = [half(linear(r)), half(linear(g)), half(linear(b)), half(1.0)];
                        out.add(8 * x).cast::<[u16; 4]>().write_unaligned(v);
                    }
                }
            }
        }
    }
}

/// The panel to draw at `place`: its number, its picture and the scale it was drawn at
/// (`scale_of` gives it, or none if the panel does not fit an output `height` pixels high),
/// unless it is the one numbered `drawn`. Drawn outside the place's lock, which [`show`] takes.
fn picture(
    place: Place,
    drawn: u64,
    output: [u32; 2],
    scale_of: impl FnOnce(&Panel) -> Option<f32>,
) -> Option<(u64, Picture, f32)> {
    let (number, panel) = {
        let panel = SLOTS[place as usize].panel.lock().unwrap_or_else(|e| e.into_inner());
        let (number, panel) = panel.as_ref()?;
        if *number == drawn {
            return None;
        }
        (*number, panel.clone())
    };
    let scale = scale_of(&panel)?;
    Some((number, draw(&panel, scale, output), scale))
}

pub(crate) use copy::record;

/// TENSOR: what the panels hold and none of them needs any more goes back. Once a second.
pub(crate) fn second() {
    glass::give_back();
}

use copy::{CornerOutput, Prepared, prepare_corner};

/// The way of the drawn panel into the back buffer (D3D12).
mod copy {
    use std::sync::Mutex;

    use windows::Win32::Graphics::Direct3D12::*;
    use windows::Win32::Graphics::Dxgi::Common::*;

    use super::{DARK, GROUND, Lane, Notice, PLACES, Panel, Picture, Place, SLOTS, Texel, draw, encode, fit, glass, perf, picture, settings};

    /// A place's drawn panel, for one output, and the number of the panel in
    /// it. A changed panel is drawn into a new upload buffer; the one before
    /// lives on with the lists that read it.
    struct Drawn {
        output: (u32, u32, i32),
        panel: Option<Prepared>,
        number: u64,
    }

    pub(super) type CornerOutput = (u32, u32, DXGI_FORMAT);

    #[derive(Clone)]
    pub(super) struct Prepared {
        buffer: ID3D12Resource,
        footprint: D3D12_PLACED_SUBRESOURCE_FOOTPRINT,
        inset: u32,
        /// In the middle of the picture's foot, `inset` over its edge.
        foot: bool,
        way: Way,
    }

    /// How a drawn panel gets into the frame.
    #[derive(Clone)]
    enum Way {
        /// Over glass: the panes, and the scale it was drawn at.
        Glass(Vec<larp_overlay::Pane>, f32),
        /// Over the frame as it is.
        Sheer,
        /// Copied: the buffer is laid out as a texture of the frame's format, and these are the
        /// parts of the picture that are the panel's ([`parts`]).
        Copy(Vec<(u32, u32, u32, u32)>),
    }

    /// The picture without its round corners, as boxes (left, top, right, bottom): a copy
    /// cannot blend, so each row of a corner is copied on its own.
    pub(super) fn parts(picture: &Picture) -> Vec<(u32, u32, u32, u32)> {
        let mut parts: Vec<(u32, u32, u32, u32)> = Vec::new();
        for y in 0..picture.height {
            let row = picture.span(y);
            match parts.last_mut() {
                Some(last) if (last.0, last.2) == (row.start, row.end) => last.3 = y + 1,
                _ if row.is_empty() => {}
                _ => parts.push((row.start, y, row.end, y + 1)),
            }
        }
        parts
    }

    /// Between the counter in the corner or a notice and the output's edges, before scaling.
    const CORNER_INSET: f32 = 32.0;
    const TOP_INSET: f32 = 14.0;

    /// The scale a notice is drawn at: the monitor's scale for
    /// text (its DPI over 96) times how much the picture is stretched into
    /// the window, so that the panel is as large on the screen as the
    /// system's setting asks of text. In eighths, so
    /// that the panel's edges fall the same from one drawing to the next.
    fn corner_scale(back_height: u32) -> f32 {
        const AT_96_DPI: f32 = 1.0;
        let (dpi, client_height) = crate::host::shown_dpi().unwrap_or((96, back_height));
        let stretch = if client_height > 0 { back_height as f32 / client_height as f32 } else { 1.0 };
        ((dpi as f32 / 96.0 * AT_96_DPI * stretch * 8.0).round() / 8.0).clamp(0.5, 4.0)
    }

    static DRAWN: [Mutex<Option<Drawn>>; 3] = [const { Mutex::new(None) }; 3];

    fn texel(format: DXGI_FORMAT) -> Option<Texel> {
        Some(match format {
            DXGI_FORMAT_R8G8B8A8_UNORM => Texel::Rgba8,
            DXGI_FORMAT_B8G8R8A8_UNORM => Texel::Bgra8,
            DXGI_FORMAT_R10G10B10A2_UNORM => Texel::Rgb10a2,
            DXGI_FORMAT_R16G16B16A16_FLOAT => Texel::Rgba16f,
            _ => return None,
        })
    }

    /// The scale of a panel other than the menu. The counter and the progress are as large in the picture as in one
    /// 1080 high, the progress no smaller than its words can be read at.
    pub(super) fn corner_fit(panel: &Panel, width: u32, height: u32) -> Option<f32> {
        let share = (height as f32 / 1080.0).clamp(0.5, 4.0);
        match panel {
            Panel::Perf(view) => {
                let [across, down] = [view.size().width, view.size().height].map(|side| side + 2.0 * CORNER_INSET);
                let most = (width as f32 / across).min(height as f32 / down);
                (most >= 0.5).then_some(share.min(most))
            }
            Panel::Notice(Notice::Progress { .. }) => fit(panel, share.max(0.875), Notice::FOOT, width, height),
            _ => fit(panel, corner_scale(height), TOP_INSET, width, height),
        }
    }

    pub(super) fn inset(place: Place, scale: f32) -> u32 {
        let inset = match place {
            Place::Foot => settings::FOOT,
            Place::Corner => CORNER_INSET,
            Place::Top => TOP_INSET,
        };
        (inset * scale).round() as u32
    }

    fn prepare(
        host: &crate::host::Host,
        picture: Picture,
        format: DXGI_FORMAT,
        texel: Texel,
        inset: u32,
        scale: f32,
    ) -> Option<Prepared> {
        let sheer = picture.sheer;
        let over = (sheer || (1..=glass::PANES).contains(&picture.panes.len())) && glass::can(host, format);
        let ground = if sheer { DARK } else { GROUND };
        let (picture, texel) = if over { (picture, Texel::Rgba8) } else { (picture.solid(ground), texel) };
        // What is seen through has its own room around it.
        let inset = if sheer { 0 } else { inset };
        let pitch = (u64::from(picture.width) * texel.bytes() as u64)
            .next_multiple_of(u64::from(D3D12_TEXTURE_DATA_PITCH_ALIGNMENT));
        let (buffer, data) = host.upload_buffer(crate::hostmem::Pool::Upload, pitch * u64::from(picture.height))?;
        let footprint = D3D12_PLACED_SUBRESOURCE_FOOTPRINT {
            Offset: 0,
            Footprint: D3D12_SUBRESOURCE_FOOTPRINT {
                Format: format,
                Width: picture.width,
                Height: picture.height,
                Depth: 1,
                RowPitch: pitch as u32,
            },
        };
        // SAFETY: the new mapped buffer holds pitch bytes for each row.
        unsafe { encode(&picture, texel, data, pitch as usize) };
        let way = match (over, sheer) {
            (true, true) => Way::Sheer,
            (true, false) => Way::Glass(picture.panes, scale),
            _ => Way::Copy(parts(&picture)),
        };
        Some(Prepared { buffer, footprint, inset, foot: false, way })
    }

    pub(super) fn prepare_corner(panel: &Panel, (width, height, format): CornerOutput) -> Option<Prepared> {
        let host = crate::host::host()?;
        let scale = corner_fit(panel, width, height)?;
        prepare(host, draw(panel, scale, [width, height]), format, texel(format)?, inset(Place::Corner, scale), scale)
    }

    /// Records into `list` the panels shown over `back` (in and left in the
    /// copy-destination state, `width` x `height` of `format`), drawing a
    /// panel first if it changed. Returns what the list reads of ours, which
    /// the caller keeps until it has run; `None` if nothing was recorded.
    /// The list's root signature, pipeline, targets and heaps are not put back.
    pub(crate) fn record(
        host: &crate::host::Host,
        list: &ID3D12GraphicsCommandList,
        back: &ID3D12Resource,
        format: DXGI_FORMAT,
        width: u32,
        height: u32,
        lane: Lane,
    ) -> Option<Vec<ID3D12Resource>> {
        let texel = texel(format)?;
        let shown = |place: Place| SLOTS[place as usize].shown.load(std::sync::atomic::Ordering::Acquire);
        let buffers: Vec<ID3D12Resource> = PLACES
            .iter()
            // The menu stands where the progress lies: a notice would lie across its words.
            .filter(|&&place| shown(place) && !(place == Place::Top && shown(Place::Foot)))
            .filter_map(|&place| record_one(host, list, back, format, texel, width, height, place, lane))
            .flatten()
            .collect();
        (!buffers.is_empty()).then_some(buffers)
    }

    /// [`record`] for the panel at `place`.
    #[allow(clippy::too_many_arguments)]
    fn record_one(
        host: &crate::host::Host,
        list: &ID3D12GraphicsCommandList,
        back: &ID3D12Resource,
        format: DXGI_FORMAT,
        texel: Texel,
        width: u32,
        height: u32,
        place: Place,
        lane: Lane,
    ) -> Option<Vec<ID3D12Resource>> {
        if place == Place::Corner && perf::off_present() {
            let ready = perf::drawn((width, height, format))?;
            return record_prepared(host, list, back, format, [width, height], place, &ready, lane);
        }
        let mut drawn = DRAWN[place as usize].lock().unwrap_or_else(|e| e.into_inner());
        let output = (width, height, format.0);
        if drawn.as_ref().is_some_and(|d| d.output != output) {
            *drawn = None;
        }
        let d = drawn.get_or_insert_with(|| Drawn { output, panel: None, number: 0 });
        let mut foot = (place == Place::Foot).then_some(settings::FOOT);
        let scale_of = |panel: &Panel| {
            if matches!(panel, Panel::Notice(Notice::Progress { .. })) {
                foot = Some(Notice::FOOT);
            }
            match place {
                Place::Foot => settings::scale(width, height),
                Place::Corner | Place::Top => corner_fit(panel, width, height),
            }
        };
        if let Some((number, picture, scale)) = picture(place, d.number, [width, height], scale_of) {
            let inset = foot.map_or_else(|| inset(place, scale), |foot| (foot * scale).round() as u32);
            d.panel = Some(Prepared { foot: foot.is_some(), ..prepare(host, picture, format, texel, inset, scale)? });
            d.number = number;
        }
        record_prepared(host, list, back, format, [width, height], place, d.panel.as_ref()?, lane)
    }

    #[allow(clippy::too_many_arguments)]
    fn record_prepared(
        host: &crate::host::Host,
        list: &ID3D12GraphicsCommandList,
        back: &ID3D12Resource,
        format: DXGI_FORMAT,
        [width, height]: [u32; 2],
        place: Place,
        panel: &Prepared,
        lane: Lane,
    ) -> Option<Vec<ID3D12Resource>> {
        let Prepared { buffer, footprint, inset, foot, way } = panel;
        let inset = *inset;
        let f = footprint.Footprint;
        if f.Width + inset > width || f.Height + inset > height {
            return None;
        }
        let (x, y) = match place {
            _ if *foot => ((width - f.Width) / 2, height - f.Height - inset),
            Place::Corner => (inset, inset),
            Place::Foot | Place::Top => ((width - f.Width) / 2, inset),
        };
        let parts = match way {
            Way::Copy(parts) => parts,
            Way::Glass(panes, unit) => {
                let ink = glass::Ink { buffer, pitch: f.RowPitch, at: [x, y, f.Width, f.Height], panes, unit: *unit, sheer: false, lane };
                return glass::record(host, list, back, format, [width, height], &ink);
            }
            Way::Sheer => {
                let ink = glass::Ink { buffer, pitch: f.RowPitch, at: [x, y, f.Width, f.Height], panes: &[], unit: 1.0, sheer: true, lane };
                return glass::record(host, list, back, format, [width, height], &ink);
            }
        };
        let from = D3D12_TEXTURE_COPY_LOCATION {
            // SAFETY: a borrowed pointer the location never releases.
            pResource: unsafe { std::mem::transmute_copy(buffer) },
            Type: D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT,
            Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { PlacedFootprint: *footprint },
        };
        let to = D3D12_TEXTURE_COPY_LOCATION {
            // SAFETY: as above.
            pResource: unsafe { std::mem::transmute_copy(back) },
            Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
            Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: 0 },
        };
        for &(left, top, right, bottom) in parts {
            let part = D3D12_BOX { left, top, front: 0, right, bottom, back: 1 };
            // SAFETY: an open list; the back buffer is a copy destination and holds the
            // footprint at (x, y), which holds the part; the caller keeps the buffer until
            // the list has run.
            unsafe { list.CopyTextureRegion(&to, x + left, y + top, 0, &from, Some(&part)) };
        }
        Some(vec![buffer.clone()])
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn panels_fit_the_picture_or_are_left_out() {
        let panel = Panel::from(Notice::Warning { headline: "Low memory".into(), detail: "Lower the textures".into(), keys: Vec::new() });
        assert_eq!(fit(&panel, 1.5, 16.0, 1920, 1080), Some(1.5));
        let small = fit(&panel, 4.0, 16.0, 1280, 720).unwrap();
        assert!((size(&panel).width + 32.0) * small <= 1280.0);
        assert_eq!(fit(&panel, 1.0, 16.0, 100, 100), None);
    }

    #[test]
    fn the_settings_leave_the_picture_around_them_and_the_progress_is_no_wider_than_their_dock() {
        let view = SettingsView {
            sections: vec!["Main".into()],
            icons: vec!["image"],
            section: 0,
            rows: Vec::new(),
            selected: 0,
            lead: None,
            about: String::new(),
            row_keys: Vec::new(),
            sheet_keys: Vec::new(),
        };
        let panel = Panel::from(view);
        let progress = Panel::from(Notice::Progress { part: 0.5, headline: "x".into(), detail: None, held: false });
        for (width, height) in [(1280, 720), (1920, 1080), (1920, 1200), (1680, 1050), (1366, 768), (2560, 1080), (3840, 2400), (800, 600)] {
            let scale = settings::scale(width, height).unwrap();
            let picture = draw(&panel, scale, [width, height]);
            let foot = (settings::FOOT * scale).round() as u32;
            assert!(picture.width + 16 <= width && picture.height + foot + 7 <= height, "{width}x{height}");
            // On glass, which is read under the panes alone.
            assert_eq!((picture.panes.len(), picture.sheer), (2, false));
            assert_eq!(copy::parts(&picture).last().unwrap().3, picture.height);
            let scale = copy::corner_fit(&progress, width, height).unwrap();
            assert!((0.875..=(height as f32 / 1080.0).max(0.875)).contains(&scale), "{width}x{height}: {scale}");
            let picture = draw(&progress, scale, [width, height]);
            assert_eq!((picture.panes.len(), picture.sheer), (1, false));
            assert!(picture.width * 2 <= width && picture.height * 6 <= height, "{width}x{height}");
        }
    }

    #[test]
    fn the_counter_stands_whole_in_its_corner() {
        use larp_overlay::perf::{Cpu, FrameGeneration, Full, Lows, Pipelines};
        // With all there is to say.
        let large = PerfView {
            fps: Some(24.0),
            frame_generation: Some(FrameGeneration { backend: "TENSOR".into(), ratio: 6.0, fps: 144.0 }),
            render: Some(([1120, 624], [1920, 1080])),
            lows: Some(Lows { one_percent_ms: 52.6, tenth_percent_ms: 71.4, longest_ms: 88.0 }),
            full: Some(Box::new(Full {
                gpu_percent: Some(97.0),
                cpu: Some(Cpu { own: 46.0, pc: 62.0, busiest_thread: None }),
                ram: 9 << 30,
                ram_total: 16 << 30,
                vram: Some(Vram { used: 4 << 30, budget: 3 << 30, ..Vram::default() }),
                pipelines: Pipelines { ready: 0, making: 1, queued: 0 },
                ..Full::default()
            })),
            ..PerfView::default()
        };
        for (width, height) in [(1280, 720), (1366, 768), (1920, 1080), (1680, 1050), (2560, 1080), (3840, 2400), (800, 600)] {
            for view in [PerfView { full: None, ..large.clone() }, large.clone()] {
                let panel = Panel::from(view);
                let scale = copy::corner_fit(&panel, width, height).unwrap();
                assert_eq!(scale, height as f32 / 1080.0);
                let (picture, inset) = (draw(&panel, scale, [width, height]), copy::inset(Place::Corner, scale));
                assert!(picture.width + 2 * inset <= width && picture.height + 2 * inset <= height, "{width}x{height}");
                assert!(!picture.sheer && copy::parts(&picture).last().unwrap().3 == picture.height);
            }
        }
    }

    #[test]
    fn a_covering_picture_is_encoded_with_its_cover() {
        let view = PerfView { fps: Some(24.0), ..PerfView::default() };
        let picture = draw(&view.into(), 1.0, [1920, 1080]);
        let pitch = picture.width as usize * 4 + 8;
        let mut bytes = vec![7u8; pitch * picture.height as usize];
        // SAFETY: that large.
        unsafe { encode(&picture, Texel::Rgba8, bytes.as_mut_ptr(), pitch) };
        for (i, (&[r, g, b], &a)) in picture.pixels.iter().zip(&picture.alpha).enumerate() {
            let at = i / picture.width as usize * pitch + i % picture.width as usize * 4;
            assert_eq!(bytes[at..at + 4], [r, g, b, a]);
        }
        assert_eq!(bytes[pitch - 8..pitch], [7; 8]);
    }

    #[test]
    fn the_language_is_the_variable_s_or_windows() {
        let ui = |v: u16| move || v;
        assert!(is_russian(Some(" RU "), ui(0x409)) && is_russian(None, ui(0x419)) && is_russian(Some("de"), ui(0x819)));
        assert!(!is_russian(Some("en"), ui(0x419)) && !is_russian(None, ui(0x409)));
    }

    #[test]
    fn a_picture_is_copied_whole_but_for_its_corners() {
        let notice = Notice::Warning { headline: "x".into(), detail: String::new(), keys: Vec::new() };
        let picture = draw(&notice.into(), 1.0, [1280, 720]);
        let parts = copy::parts(&picture);
        assert_eq!(parts.first().unwrap().1, 0);
        assert_eq!(parts.last().unwrap().3, picture.height);
        assert!(parts.windows(2).all(|p| p[0].3 == p[1].1), "rows follow one another");
        assert!(parts[0].0 > 0 && parts.iter().any(|p| p.0 == 0 && p.2 == picture.width));
    }
}
