//! TENSOR's frame generation on the card, without the title: the passes on a picture that moves, and the pictures shown in a
//! small window through [`crate::host::Host::present`], as the title's are. Run by hand, with nothing else on the card:
//! `LARP_DISPLAY_MODE=windowed cargo test -p larp-gpu --lib lightshow::hardware -- --ignored --nocapture --test-threads 1`.
//! With `LARP_TEST_EACH` over 1 `LARP_LIGHT_ALL=1` as well: a screen of 60 Hz has room for one at the pace of this title.

use std::sync::Arc;
use std::time::{Duration, Instant};

use windows::Win32::Foundation::HWND;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::Win32::UI::WindowsAndMessaging::*;
use windows::core::w;

use crate::host::{Host, transition};
use crate::lightfg::{self, MADE_REST, PAST_REST, Textures, Told, Which};
use crate::resource::HostTexture;

const COMMON: D3D12_RESOURCE_STATES = D3D12_RESOURCE_STATE_COMMON;
const DRAWN: [u32; 2] = [1120, 624];
/// The way of everything in the picture from one frame to the next, in pixels of 1920.
const STEP: u32 = 32;

/// Says the layer's own log lines on standard error.
struct Said;

impl tracing::Subscriber for Said {
    fn enabled(&self, of: &tracing::Metadata<'_>) -> bool {
        *of.level() <= tracing::Level::INFO
    }
    fn new_span(&self, _: &tracing::span::Attributes<'_>) -> tracing::span::Id {
        tracing::span::Id::from_u64(1)
    }
    fn record(&self, _: &tracing::span::Id, _: &tracing::span::Record<'_>) {}
    fn record_follows_from(&self, _: &tracing::span::Id, _: &tracing::span::Id) {}
    fn event(&self, event: &tracing::Event<'_>) {
        struct Text(String);
        impl tracing::field::Visit for Text {
            fn record_debug(&mut self, field: &tracing::field::Field, value: &dyn std::fmt::Debug) {
                let name = if field.name() == "message" { String::new() } else { format!("{}=", field.name()) };
                self.0.push_str(&format!("{name}{value:?} "));
            }
        }
        let mut text = Text(String::new());
        event.record(&mut text);
        eprintln!("  {} {}", event.metadata().level(), text.0);
    }
    fn enter(&self, _: &tracing::span::Id) {}
    fn exit(&self, _: &tracing::span::Id) {}
}

fn texture(host: &Host, [width, height]: [u32; 2], format: DXGI_FORMAT) -> ID3D12Resource {
    let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
        Width: u64::from(width),
        Height: height,
        DepthOrArraySize: 1,
        MipLevels: 1,
        Format: format,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Flags: D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET,
        ..Default::default()
    };
    let mut made = None;
    // SAFETY: plain creation.
    unsafe { host.device.CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &desc, COMMON, None, &mut made) }.unwrap();
    made.unwrap()
}

/// What stands for the title: its lists on the graphics queue, two frames deep.
struct Title {
    host: &'static Host,
    targets: ID3D12DescriptorHeap,
    lists: Vec<super::OwnList>,
    fence: ID3D12Fence,
    sent: u64,
    /// Work for the card: copied from the one to the other.
    load: [ID3D12Resource; 2],
    event: super::Event,
}

/// The lists a frame of its is sent in.
const PIECES: usize = 24;

impl Title {
    fn new(host: &'static Host) -> Title {
        let desc = D3D12_DESCRIPTOR_HEAP_DESC { Type: D3D12_DESCRIPTOR_HEAP_TYPE_RTV, NumDescriptors: 1, ..Default::default() };
        // SAFETY: plain creation.
        let (targets, fence) =
            unsafe { (host.device.CreateDescriptorHeap(&desc).unwrap(), host.device.CreateFence(0, D3D12_FENCE_FLAG_NONE).unwrap()) };
        let big = || texture(host, [1920, 1080], DXGI_FORMAT_R8G8B8A8_UNORM);
        let lists = (0..3 * PIECES).map(|_| super::OwnList::new(&host.device).unwrap()).collect();
        Title { host, targets, lists, fence, sent: 0, load: [big(), big()], event: super::Event::new().unwrap() }
    }

    /// Fills `texture` with `colour`, and with `over` in a bar from `x` on.
    fn fill(&self, list: &ID3D12GraphicsCommandList, texture: &ID3D12Resource, colour: [f32; 4], bar: Option<([i32; 2], [f32; 4])>) {
        // SAFETY: an open list; the view is read as each clear is recorded.
        unsafe {
            let view = self.targets.GetCPUDescriptorHandleForHeapStart();
            self.host.device.CreateRenderTargetView(texture, None, view);
            list.ResourceBarrier(&[transition(texture, COMMON, D3D12_RESOURCE_STATE_RENDER_TARGET)]);
            list.ClearRenderTargetView(view, &colour, None);
            if let Some(([x, wide], colour)) = bar {
                let bottom = texture.GetDesc().Height as i32;
                let rect = windows::Win32::Foundation::RECT { left: x, top: 0, right: x + wide, bottom };
                list.ClearRenderTargetView(view, &colour, Some(&[rect]));
            }
            list.ResourceBarrier(&[transition(texture, D3D12_RESOURCE_STATE_RENDER_TARGET, COMMON)]);
        }
    }

    /// Boxes over what is in `texture`: from the left, from the top, wide and high.
    fn boxes(&self, list: &ID3D12GraphicsCommandList, texture: &ID3D12Resource, boxes: &[([i32; 4], [f32; 4])]) {
        // SAFETY: as in [`Title::fill`].
        unsafe {
            let view = self.targets.GetCPUDescriptorHandleForHeapStart();
            self.host.device.CreateRenderTargetView(texture, None, view);
            list.ResourceBarrier(&[transition(texture, COMMON, D3D12_RESOURCE_STATE_RENDER_TARGET)]);
            for ([left, top, wide, high], colour) in boxes {
                let rect = windows::Win32::Foundation::RECT { left: *left, top: *top, right: left + wide, bottom: top + high };
                list.ClearRenderTargetView(view, colour, Some(&[rect]));
            }
            list.ResourceBarrier(&[transition(texture, D3D12_RESOURCE_STATE_RENDER_TARGET, COMMON)]);
        }
    }

    fn wait(&self, value: u64) {
        assert!(super::reached(&self.fence, value, &self.event), "the card did not come to frame {value}");
    }

    /// A frame: `copies` of work in [`PIECES`] lists, the last of which draws.
    fn frame(&mut self, copies: usize, draw: impl FnOnce(&Title, &ID3D12GraphicsCommandList)) {
        self.wait(self.sent.saturating_sub(2) * PIECES as u64);
        let mut draw = Some(draw);
        for piece in 0..PIECES {
            let list = &self.lists[self.sent as usize % 3 * PIECES + piece];
            list.record(|list| {
                let [to, from] = &self.load;
                for _ in 0..copies / PIECES {
                    // SAFETY: an open list and two textures of a kind; copies promote them from the common state.
                    unsafe { list.CopyResource(to, from) };
                }
                if piece + 1 == PIECES
                    && let Some(draw) = draw.take()
                {
                    draw(self, list);
                }
            })
            .unwrap();
            self.host.run_own(&list.list, &self.fence, self.sent * PIECES as u64 + piece as u64 + 1).unwrap();
        }
        self.sent += 1;
    }
}

fn told(shown: [u32; 2]) -> Told {
    Told {
        drawn: DRAWN,
        shown,
        vectors_size: DRAWN,
        vectors_scale: [DRAWN[0] as f32, DRAWN[1] as f32],
        jitter: [0.0; 2],
        planes: [10000.0, 0.05],
        inverted: true,
        view: None,
    }
}

/// Metres to everything in the picture.
const AWAY: f32 = 10.0;

/// The camera of a frame that goes to the left so that everything goes [`STEP`] pixels to the right from one to the next.
fn view(frame: u32) -> crate::dlssfg::View {
    let fov = 0.9f32;
    let step = STEP as f32 / 1920.0 * 2.0 * AWAY * (fov / 2.0).tan() * 16.0 / 9.0;
    let matrix = [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0], [-step * frame as f32, 0.0, 0.0, 1.0]];
    let camera = crate::dlssfg::Camera { matrix, near: 0.05, far: 10000.0, fov_degrees: fov.to_degrees(), aspect: 16.0 / 9.0 };
    crate::dlssfg::View::new(&camera, [10000.0, 0.05], fov, true).unwrap()
}

const GREY: [f32; 4] = [0.2, 0.2, 0.2, 1.0];
const WHITE: [f32; 4] = [1.0; 4];

/// Everything goes [`STEP`] pixels to the right from the one frame to the next: in the picture made it has gone half of it.
#[test]
#[ignore = "requires a D3D12 device"]
fn the_picture_made_is_half_way() {
    for which in [Which::Together, Which::Lean, Which::Before] {
        // (And on a grid of fewer pixels than the title draws.)
        for (camera, grid) in [(false, DRAWN), (true, DRAWN), (false, [862, 480]), (true, [862, 480])] {
            made_at(which, &[0.5], camera, grid, false, false);
        }
    }
}

/// A picture made in the texture it waits in is the one made in the passes' own, to the bit.
#[test]
#[ignore = "requires a D3D12 device"]
fn a_picture_can_be_made_where_it_waits() {
    let shares = [0.75, 0.5, 0.25];
    for which in [Which::Together, Which::Lean] {
        // (By those that make all at once: one after the other, and all at once.)
        let [one, two] = [false, true].map(|in_place| made_at(which, &shares, true, DRAWN, false, in_place));
        assert_eq!(one.len(), 2 * shares.len());
        assert!(one == two, "{which:?}: the pictures are not the same");
    }
}

/// The first pass in a list ahead of the others', as it is recorded where the title dispatches its upscaler, makes the same
/// pictures to the bit as all in one.
#[test]
#[ignore = "requires a D3D12 device"]
fn the_first_pass_may_run_in_another_list() {
    for (camera, grid) in [(false, DRAWN), (true, DRAWN), (true, [862, 480])] {
        let shares = [2.0 / 3.0, 1.0 / 3.0];
        for which in [Which::Together, Which::Lean] {
            let [one, two] = [false, true].map(|apart| made_at(which, &shares, camera, grid, apart, which == Which::Together));
            assert_eq!(one.len(), 2 * shares.len());
            assert!(one == two, "{which:?}, camera {camera}, grid {grid:?}: the pictures are not the same");
        }
    }
}

/// Of two pictures the first is two thirds of the way back, the second one third: made one behind the other in one list.
#[test]
#[ignore = "requires a D3D12 device"]
fn the_two_pictures_made_are_a_third_apart() {
    for which in [Which::Together, Which::Lean, Which::Before] {
        made_at(which, &[2.0 / 3.0, 1.0 / 3.0], false, DRAWN, false, false);
        made_at(which, &[2.0 / 3.0, 1.0 / 3.0], true, DRAWN, false, false);
    }
    // And as many as go into one frame of the title's, at once.
    made_at(Which::Together, &[1, 2, 3, 4, 5].map(|n| (6 - n) as f32 / 6.0), true, [862, 480], false, true);
}

/// Where another number of pictures wants another set of textures, the one in use goes on until that is there.
#[test]
#[ignore = "requires a D3D12 device"]
fn a_set_goes_on_until_the_next_is_there() {
    let picture = ([1920, 1080], DXGI_FORMAT_R8G8B8A8_UNORM);
    let began = Instant::now();
    let wait = || {
        assert!(began.elapsed() < Duration::from_secs(60), "it does not come");
        std::thread::sleep(Duration::from_millis(1));
    };
    while lightfg::which() != Which::Together || lightfg::ready().is_none() {
        wait();
    }
    let asked = |each| super::ahead_of(Some(DRAWN), picture, picture.0, false, each);
    let now = || super::set_of(super::key_of(DRAWN, picture), true);
    asked(5);
    let first = loop {
        match now() {
            Some(set) => break set,
            None => wait(),
        }
    };
    assert_eq!(first.textures.at_once, Which::Together.at_once(5));
    let mut set = first.clone();
    for each in [1, 5, 2, 1, 3] {
        // (The thread that makes them has something else to do for a while.)
        super::ahead::run(Box::new(|| std::thread::sleep(Duration::from_millis(50))));
        asked(each);
        let mut went_on = 0;
        let next = loop {
            let there = now().expect("nothing makes the pictures meanwhile");
            if there.textures.at_once == Which::Together.at_once(each) {
                break there;
            }
            assert!(Arc::ptr_eq(&there, &set), "another one than was in use");
            went_on += 1;
            wait();
        };
        eprintln!("{each} to a frame: {} at once, the set before was taken {went_on} times until then", next.textures.at_once);
        assert!(went_on > 0);
        set = next;
    }
    // And back before the thread came to it: the one in use is the one asked for.
    super::ahead::run(Box::new(|| std::thread::sleep(Duration::from_millis(20))));
    asked(1);
    asked(3);
    assert!(now().is_some_and(|there| Arc::ptr_eq(&there, &set)));
    super::forget();
    assert!(now().is_none());
}

/// Where the bar is in the pictures made at `shares` of the way: the title's vectors tell of it alone, or its camera too.
/// `apart`: the first pass runs in a list ahead of the others'. `in_place`: the pictures are made in a texture such as they
/// wait in. A line of each picture made.
fn made_at(which: Which, shares: &[f32], camera: bool, grid: [u32; 2], apart: bool, in_place: bool) -> Vec<Vec<u8>> {
    let host = crate::host::host().unwrap();
    while lightfg::programs(which).is_none() {
        std::thread::sleep(Duration::from_millis(5));
    }
    assert!(lightfg::programs(which).unwrap().is_ok());
    let mut title = Title::new(host);
    let shown = [1920, 1080];
    let (depth, vectors) = (texture(host, DRAWN, DXGI_FORMAT_R32_FLOAT), texture(host, DRAWN, DXGI_FORMAT_R16G16_FLOAT));
    let pictures = [texture(host, shown, DXGI_FORMAT_R8G8B8A8_UNORM), texture(host, shown, DXGI_FORMAT_R8G8B8A8_UNORM)];
    let at_once = if in_place { which.at_once(shares.len() as u32) } else { 1 };
    let ours = Textures::new(&host.device, which, grid, shown, DXGI_FORMAT_R8G8B8A8_UNORM, at_once).unwrap();
    let waiting: Vec<_> =
        (0..at_once).map(|_| lightfg::waiting(&host.device, shown, DXGI_FORMAT_R8G8B8A8_UNORM).unwrap()).collect();
    let places: Vec<&ID3D12Resource> = if in_place { waiting.iter().collect() } else { vec![&ours.made] };
    let rest = if in_place { D3D12_RESOURCE_STATE_COMMON } else { MADE_REST };
    // A line of each picture made.
    let read = Lines::new(host, shares.len());
    let clock = super::Clock::new(&host.device, host.graphics_queue()).unwrap();
    let mut made = Vec::new();
    for frame in 0..3u32 {
        let (picture, turn) = (&pictures[frame as usize % 2], frame as usize);
        let told = |frame| Told { view: camera.then(|| view(frame)), ..told(shown) };
        let (now, was) = (told(frame), (frame > 0).then(|| told(frame - 1)));
        let both = Some((&depth, &vectors));
        let draw = |title: &Title, list: &ID3D12GraphicsCommandList| {
            title.fill(list, &depth, [0.05 / AWAY; 4], None);
            title.fill(list, &vectors, [-(STEP as f32) / 1920.0, 0.0, 0.0, 0.0], None);
            title.fill(list, picture, GREY, Some(([(600 + STEP * frame) as i32, 200], WHITE)));
        };
        if apart {
            title.frame(0, |title, list| {
                draw(title, list);
                assert!(lightfg::record(&host.device, list, &ours, both, None, &now, was.as_ref(), &[0.0], turn, false, &[&ours.made]));
            });
        }
        title.frame(0, |title, list| {
            if !apart {
                draw(title, list);
            }
            let both = both.filter(|_| !apart);
            if frame > 0 {
                clock.mark(list, 0, false);
            }
            for (at, shares) in shares.chunks(at_once).enumerate() {
                let (picture, was, into) = (Some(picture), was.as_ref(), &places[..shares.len()]);
                // SAFETY (of both): an open list; the textures in the state they were left in.
                if in_place {
                    into.iter().for_each(|into| unsafe { list.ResourceBarrier(&[transition(into, rest, MADE_REST)]) });
                }
                assert!(lightfg::record(&host.device, list, &ours, both, picture, &now, was, shares, turn, at > 0, into));
                for (number, into) in into.iter().enumerate() {
                    read.copy(list, at * at_once + number, into, MADE_REST, 540);
                }
                if in_place {
                    into.iter().for_each(|into| unsafe { list.ResourceBarrier(&[transition(into, MADE_REST, rest)]) });
                }
            }
            if frame > 0 {
                clock.mark(list, 0, true);
            }
            // SAFETY: an open list; our older picture in its state of rest, and left in it.
            unsafe {
                list.ResourceBarrier(&[transition(&ours.past, PAST_REST, D3D12_RESOURCE_STATE_COPY_DEST)]);
                list.CopyResource(&ours.past, picture);
                list.ResourceBarrier(&[transition(&ours.past, D3D12_RESOURCE_STATE_COPY_DEST, PAST_REST)]);
            }
        });
        title.wait(title.sent * PIECES as u64);
        if frame == 0 {
            continue;
        }
        eprintln!("{which:?}: frame {frame}, camera {camera}, grid {grid:?}: the passes {:.3} ms", clock.took(0).unwrap() / 1e3);
        let lines = read.lines();
        for (line, share) in lines.iter().zip(shares) {
            let bright = |x: usize| line[x * 4] > 153;
            let left = (0..1920).find(|&x| bright(x)).expect("no bar in the picture made");
            let right = (0..1920).rfind(|&x| bright(x)).unwrap();
            eprintln!("  {share:.2} of the way back: the bar from {left} to {right}");
            let there = ((600 + STEP * frame) as f32 - STEP as f32 * share).round() as i64;
            assert!((left as i64 - there).abs() <= 1, "from {left}, not {there}");
            assert!((right as i64 - (there + 199)).abs() <= 1, "to {right}, not {}", there + 199);
        }
        made.extend(lines);
    }
    made
}

/// Lines of pictures 1920 wide with four bytes to a pixel, read back.
struct Lines {
    read: ID3D12Resource,
    count: usize,
}

const ROW: usize = 1920 * 4;

impl Lines {
    fn new(host: &Host, count: usize) -> Lines {
        let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_READBACK, ..Default::default() };
        let desc = D3D12_RESOURCE_DESC {
            Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
            Width: (ROW * count) as u64,
            Height: 1,
            DepthOrArraySize: 1,
            MipLevels: 1,
            SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
            Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
            ..Default::default()
        };
        let mut read: Option<ID3D12Resource> = None;
        // SAFETY: plain creation.
        unsafe {
            host.device
                .CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &desc, D3D12_RESOURCE_STATE_COPY_DEST, None, &mut read)
                .unwrap();
        }
        Lines { read: read.unwrap(), count }
    }

    /// Records the copying of line `y` of `picture`, which is in `state` and is left in it, as the line of `number`.
    fn copy(&self, list: &ID3D12GraphicsCommandList, number: usize, picture: &ID3D12Resource, state: D3D12_RESOURCE_STATES, y: u32) {
        // SAFETY: an open list and live textures; the footprint is a line of our buffer's.
        unsafe {
            list.ResourceBarrier(&[transition(picture, state, D3D12_RESOURCE_STATE_COPY_SOURCE)]);
            let to = D3D12_TEXTURE_COPY_LOCATION {
                pResource: std::mem::transmute_copy(&self.read),
                Type: D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT,
                Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 {
                    PlacedFootprint: D3D12_PLACED_SUBRESOURCE_FOOTPRINT {
                        Offset: (ROW * number) as u64,
                        Footprint: D3D12_SUBRESOURCE_FOOTPRINT {
                            Format: DXGI_FORMAT_R8G8B8A8_UNORM,
                            Width: 1920,
                            Height: 1,
                            Depth: 1,
                            RowPitch: ROW as u32,
                        },
                    },
                },
            };
            let from = D3D12_TEXTURE_COPY_LOCATION {
                pResource: std::mem::transmute_copy(picture),
                Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
                Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: 0 },
            };
            let line = D3D12_BOX { left: 0, top: y, front: 0, right: 1920, bottom: y + 1, back: 1 };
            list.CopyTextureRegion(&to, 0, 0, 0, &from, Some(&line));
            list.ResourceBarrier(&[transition(picture, D3D12_RESOURCE_STATE_COPY_SOURCE, state)]);
        }
    }

    /// What the card has written: it is through with the lists.
    fn lines(&self) -> Vec<Vec<u8>> {
        let mut data = std::ptr::null_mut();
        // SAFETY: our buffer, which the card has written.
        unsafe {
            self.read.Map(0, None, Some(&mut data)).unwrap();
            let lines = std::slice::from_raw_parts(data.cast::<u8>(), ROW * self.count).to_vec();
            self.read.Unmap(0, None);
            lines.chunks(ROW).map(<[u8]>::to_vec).collect()
        }
    }
}

/// The interface between two frames: a marker that goes to the right and down is drawn on its way, a line of the display
/// that stays is drawn where it is, and nothing else is drawn. On the title's own frame the marker is where the title has it.
#[test]
#[ignore = "requires a D3D12 device"]
fn a_marker_is_on_its_way_between_two_frames() {
    let host = crate::host::host().unwrap();
    let mut title = Title::new(host);
    let shown = [1920, 1080];
    let format = DXGI_FORMAT_R8G8B8A8_UNORM;
    let planes = [0; 3].map(|_| Arc::new(HostTexture::for_test(texture(host, shown, format))));
    let back = texture(host, shown, format);
    let shares = [Some(0.75f32), Some(0.25), None];
    let read = Lines::new(host, shares.len() * 2);
    let clock = super::Clock::new(&host.device, host.graphics_queue()).unwrap();
    const GOES: [i32; 2] = [14, 6];
    let mut kept = None;
    let (mut frame, mut compared) = (0i32, 0);
    let began = Instant::now();
    while compared < 3 {
        assert!(began.elapsed() < Duration::from_secs(60), "its programs were not made");
        let plane = &planes[frame as usize % 3];
        let [x, y] = [0, 1].map(|side| [600, 500][side] + GOES[side] * (frame % 40));
        let mut drawn = Vec::new();
        // (Where it begins again at the left, or was not kept yet, there is no way.)
        let on_the_way = kept.is_some() && frame % 40 != 0;
        title.frame(0, |title, list| {
            title.fill(list, &plane.texture, [0.0; 4], None);
            title.boxes(list, &plane.texture, &[([x, y, 40, 40], [1.0, 0.6, 0.0, 1.0]), ([100, 100, 300, 24], WHITE)]);
            let over = [(&**plane, format)];
            // (Where it begins again at the left it is another frame's.)
            clock.mark(list, 1, false);
            crate::lightover::keep(host, list, &mut kept, &over, shown, format, frame % 40 != 0);
            clock.mark(list, 1, true);
            clock.mark(list, 0, false);
            for (number, &share) in shares.iter().enumerate() {
                title.fill(list, &back, GREY, None);
                // SAFETY: an open list; our texture, at rest in the common state and left in it.
                unsafe { list.ResourceBarrier(&[transition(&back, COMMON, D3D12_RESOURCE_STATE_RENDER_TARGET)]) };
                let between = kept.as_ref().map(|kept| (kept, share));
                drawn.push(crate::lightover::record(host, list, &back, shown, format, &plane.texture, format, between));
                // SAFETY: as above.
                unsafe { list.ResourceBarrier(&[transition(&back, D3D12_RESOURCE_STATE_RENDER_TARGET, COMMON)]) };
                let on_its_way = y as f32 + 20.0 - GOES[1] as f32 * share.unwrap_or(0.0);
                read.copy(list, number * 2, &back, COMMON, on_its_way as u32);
                read.copy(list, number * 2 + 1, &back, COMMON, 110);
            }
            clock.mark(list, 0, true);
        });
        title.wait(title.sent * PIECES as u64);
        // SAFETY: a plain query.
        unsafe { host.device.GetDeviceRemovedReason() }.expect("the device was removed");
        frame += 1;
        if !on_the_way || drawn != [true; 3] {
            std::thread::sleep(Duration::from_millis(20));
            continue;
        }
        compared += 1;
        let [draws, kept] = [0, 1].map(|slot| clock.took(slot).unwrap() / 1e3);
        eprintln!("frame {frame}: what moved found in {kept:.3} ms, three draws of the interface {draws:.3} ms");
        for (lines, share) in read.lines().chunks(2).zip(shares.map(|share| share.unwrap_or(0.0))) {
            let ends = |line: &[u8], lit: &dyn Fn(&[u8]) -> bool| {
                let lit: Vec<usize> = (0..1920).filter(|&x| lit(&line[x * 4..][..4])).collect();
                (lit.first().copied().unwrap_or(0) as i32, lit.last().copied().unwrap_or(0) as i32, lit.len() as i32)
            };
            let marker = ends(&lines[0], &|p| p[0] > 200 && p[2] < 60);
            let line = ends(&lines[1], &|p| p[0] > 230 && p[2] > 230);
            let there = (x as f32 - GOES[0] as f32 * share).round() as i32;
            eprintln!("  {share:.2} of the way back: the marker from {} to {}, it should be from {there}; the line from {} to {}", marker.0, marker.1, line.0, line.1);
            if (marker.0 - there).abs() > 2 || marker.2 < 36 {
                let said: Vec<_> = (there - 8..there + 48).map(|x| { let p = &lines[0][x as usize * 4..][..3]; format!("{}:{},{},{}", x - there, p[0], p[1], p[2]) }).collect();
                eprintln!("  {}", said.join(" "));
            }
            assert!((marker.0 - there).abs() <= 2 && (marker.1 - there - 39).abs() <= 2 && marker.2 >= 36, "{marker:?}, not from {there}");
            assert_eq!(line, (100, 399, 300));
            let grey = lines[0].chunks(4).filter(|p| p[0] == 51 && p[1] == 51 && p[2] == 51).count();
            assert!(grey >= 1920 - 48, "{grey} pixels of the picture are as they were");
        }
    }
}

fn window() -> HWND {
    // SAFETY: a small window of a class of the system's that takes no focus, for this thread.
    unsafe {
        let style = WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST;
        CreateWindowExW(style, w!("STATIC"), w!("larp-light-test"), WS_POPUP | WS_VISIBLE, 16, 16, 480, 270, None, None, None, None)
    }
    .unwrap()
}

/// The window through the title's present: going on and off, frames without inputs, cuts, another size of picture, a stalled
/// title, and how even the pictures come. What was shown is said in the layer's own log lines.
#[test]
#[ignore = "requires a D3D12 device; shows a small window"]
fn it_shows_the_title_s_frames() {
    // (`LARP_TEST_EACH=2`: with two generated to each, 3x; up to 5, 6x.)
    let each: u32 = std::env::var("LARP_TEST_EACH").ok().and_then(|v| v.parse().ok()).unwrap_or(1);
    let of_them = |frames: u64, but: u64| (frames - but) * u64::from(each);
    let _ = tracing::subscriber::set_global_default(Said);
    assert!(std::env::var("LARP_DISPLAY_MODE").is_ok_and(|mode| mode == "windowed"), "the window would cover the screen");
    let window = window();
    let host = crate::host::host().unwrap();
    crate::dlssfg::ask_generator(Some(4));
    crate::dlssfg::prepare().iter().for_each(|line| eprintln!("  {line}"));
    let mut title = Title::new(host);
    let texture = |size, format| Arc::new(HostTexture::for_test(texture(host, size, format)));
    let plane = texture([3840, 2160], DXGI_FORMAT_R8G8B8A8_UNORM);
    let of = |size| [texture(size, DXGI_FORMAT_R8G8B8A8_UNORM), texture(size, DXGI_FORMAT_R8G8B8A8_UNORM)];
    let pictures = [of([1920, 1080]), of([1280, 720])];
    let inputs = |_| [self::texture(host, DRAWN, DXGI_FORMAT_R32_FLOAT), self::texture(host, DRAWN, DXGI_FORMAT_R16G16_FLOAT)];
    let inputs: [_; 4] = std::array::from_fn(inputs);
    let mut at = 0u64;
    // Frames of the title's: how many, of what picture, whether with inputs; the longest present call and the time they took.
    let mut run = |frames: u64, size: usize, with: bool, copies: usize| {
        let (began, mut longest) = (Instant::now(), Duration::ZERO);
        for _ in 0..frames {
            // SAFETY: this thread's messages.
            unsafe {
                let mut message = MSG::default();
                while PeekMessageW(&mut message, None, 0, 0, PM_REMOVE).as_bool() {
                    DispatchMessageW(&message);
                }
            }
            let picture = &pictures[size][at as usize % 2];
            let [depth, vectors] = &inputs[at as usize % 4];
            title.frame(copies, |title, list| {
                title.fill(list, depth, [0.05 / 10.0; 4], None);
                title.fill(list, vectors, [-(STEP as f32) / 1920.0, 0.0, 0.0, 0.0], None);
                title.fill(list, &plane.texture, [0.0; 4], None);
                title.boxes(list, &plane.texture, &[([(at * 10 % 3600) as i32, 900, 80, 80], [1.0, 0.6, 0.0, 1.0])]);
                title.fill(list, &picture.texture, GREY, Some(([(at * u64::from(STEP) % 1700) as i32, 200], WHITE)));
            });
            if with {
                crate::dlssfg::submitted_for_test(depth, vectors, DRAWN);
            }
            let called = Instant::now();
            let shown = host.present(picture, std::slice::from_ref(&plane), at);
            longest = longest.max(called.elapsed());
            assert!(shown.is_some(), "frame {at} was not shown");
            at += 1;
        }
        // SAFETY: a plain query.
        unsafe { host.device.GetDeviceRemovedReason() }.expect("the device was removed");
        (began.elapsed() / frames as u32, longest)
    };
    let on = || crate::dlssfg::running() == Some(crate::dlssfg::Generator::Light);
    let say = |what: &str, (each, longest): (Duration, Duration)| {
        let [generated, presented, late, dropped] = crate::dlssfg::counted_for_test();
        eprintln!(
            "{what}: {:.1} ms a frame, longest present {:.1} ms; {presented} shown, {generated} generated, {late} ahead, {dropped} let go",
            each.as_secs_f64() * 1e3,
            longest.as_secs_f64() * 1e3
        );
        [generated, presented, late, dropped]
    };
    // (About 40 ms a frame on a GTX 1650.)
    let copies = std::env::var("LARP_TEST_COPIES").ok().and_then(|v| v.parse().ok()).unwrap_or(288);
    say("off", run(60, 0, true, copies));
    assert!(!on());
    crate::dlssfg::ask(each);
    let asked = Instant::now();
    while !on() && asked.elapsed() < Duration::from_secs(10) {
        run(1, 0, true, copies);
    }
    eprintln!("on {:.0} ms after it was asked for", asked.elapsed().as_secs_f64() * 1e3);
    assert!(on(), "it did not go on: {}", crate::dlssfg::status());
    // (Its textures are made on a thread of their own meanwhile, those that wait one behind the other.)
    run(16, 0, true, copies);
    say("going on", (Duration::ZERO, Duration::ZERO));
    let [generated, presented, ..] = say("on", run(400, 0, true, copies));
    assert!(generated >= of_them(400, 2) && presented >= of_them(400, 2) + 400 - 2, "{generated} {presented}");
    // Somebody has the card come to rest again and again (`crate::room`): it does, whatever pair is on its way.
    let (stop, mut waits) = (std::sync::atomic::AtomicBool::new(false), Vec::new());
    std::thread::scope(|scope| {
        let rests = scope.spawn(|| {
            let mut waits = Vec::new();
            while !stop.load(std::sync::atomic::Ordering::Relaxed) {
                let asked = Instant::now();
                waits.push((host.at_rest(|| ()).is_some(), asked.elapsed()));
                std::thread::sleep(Duration::from_millis(7));
            }
            waits
        });
        say("with rests", run(200, 0, true, copies));
        stop.store(true, std::sync::atomic::Ordering::Relaxed);
        waits = rests.join().unwrap();
    });
    let (missed, longest) = (waits.iter().filter(|w| !w.0).count(), waits.iter().map(|w| w.1).max().unwrap());
    eprintln!("{} rests, {missed} missed, the longest wait {:.1} ms", waits.len(), longest.as_secs_f64() * 1e3);
    assert_eq!(missed, 0);
    // (Going off says how even these were.)
    crate::dlssfg::ask(0);
    run(4, 0, true, copies);
    crate::dlssfg::ask(each);
    run(8, 0, true, copies);
    say("off and on", (Duration::ZERO, Duration::ZERO));
    let [generated, presented, ..] = say("without inputs", run(60, 0, false, copies));
    // (Up to three pairs were still on their way at the last count, and with 3x and more one more may have been half shown.)
    assert!(generated <= 4 * u64::from(each) - 1 && (57..=66 + 4 * u64::from(each) - 1).contains(&presented), "{generated} {presented}");
    crate::overlay::perf::toggle();
    let [generated, presented, ..] = say("under the layer's panel", run(60, 0, true, copies));
    assert!(generated >= of_them(60, 6) && presented >= of_them(60, 6) + 56, "{generated} {presented}");
    crate::overlay::perf::toggle();
    say("fast", run(200, 0, true, 0));
    std::thread::sleep(Duration::from_secs(3));
    say("after a stall", run(20, 0, true, copies));
    let mut longest = Duration::ZERO;
    for n in 0..6 {
        longest = longest.max(run(4, (n + 1) % 2, true, copies).1);
    }
    say("sizes", (Duration::ZERO, longest));
    let mut longest = [Duration::ZERO; 2];
    for n in 0..40 {
        crate::dlssfg::ask(n % 2 * each);
        let took = &mut longest[n as usize % 2];
        *took = (*took).max(run(3, 0, true, copies).1);
        assert_eq!(on(), n % 2 == 1, "{}", crate::dlssfg::status());
    }
    say("20 times off and on", (longest[0], longest[1]));
    // Given up: this frame and those behind it go the plain way.
    assert!(on());
    super::held(&super::held(&super::SIDE).as_ref().unwrap().session.line).broken = Some("the test says so".to_owned());
    say("given up", run(8, 0, true, copies));
    assert!(!on() && crate::dlssfg::offered().is_err(), "{}", crate::dlssfg::status());
    crate::dlssfg::ask(0);
    say("off again", run(60, 0, true, copies));
    assert!(!on());
    title.wait(title.sent * PIECES as u64);
    // SAFETY: our window.
    let _ = unsafe { DestroyWindow(window) };
}
