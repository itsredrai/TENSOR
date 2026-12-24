//! TENSOR's frame generation on the card, without the title: the passes on a picture that moves, and the pictures shown in a
//! small window through [`crate::host::Host::present`], as the title's are. Run by hand, with nothing else on the card:
//! `LARP_DISPLAY_MODE=windowed cargo test -p larp-gpu --lib lightshow::hardware -- --ignored --nocapture --test-threads 1`.

use std::sync::Arc;
use std::time::{Duration, Instant};

use windows::Win32::Foundation::HWND;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::Win32::UI::WindowsAndMessaging::*;
use windows::core::w;

use crate::host::{Host, transition};
use crate::lightfg::{self, MADE_REST, PAST_REST, Textures, Told};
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
        planes: [f32::MAX, 0.05],
        inverted: true,
    }
}

const GREY: [f32; 4] = [0.2, 0.2, 0.2, 1.0];
const WHITE: [f32; 4] = [1.0; 4];

/// Everything goes [`STEP`] pixels to the right from the one frame to the next: in the picture made it has gone half of it.
#[test]
#[ignore = "requires a D3D12 device"]
fn the_picture_made_is_half_way() {
    made_at(0.5);
}

/// Of two pictures the first is two thirds of the way back, the second one third.
#[test]
#[ignore = "requires a D3D12 device"]
fn the_two_pictures_made_are_a_third_apart() {
    made_at(2.0 / 3.0);
    made_at(1.0 / 3.0);
}

fn made_at(share: f32) {
    let host = crate::host::host().unwrap();
    while lightfg::ready().is_none() {
        std::thread::sleep(Duration::from_millis(5));
    }
    lightfg::ready().unwrap().unwrap();
    let mut title = Title::new(host);
    let shown = [1920, 1080];
    let (depth, vectors) = (texture(host, DRAWN, DXGI_FORMAT_R32_FLOAT), texture(host, DRAWN, DXGI_FORMAT_R16G16_FLOAT));
    let pictures = [texture(host, shown, DXGI_FORMAT_R8G8B8A8_UNORM), texture(host, shown, DXGI_FORMAT_R8G8B8A8_UNORM)];
    let ours = Textures::new(&host.device, DRAWN, shown, DXGI_FORMAT_R8G8B8A8_UNORM, 0).unwrap();
    let row = 1920 * 4usize;
    let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_READBACK, ..Default::default() };
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
        Width: row as u64,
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
    let read = read.unwrap();
    let clock = super::Clock::new(&host.device, host.graphics_queue()).unwrap();
    for frame in 0..3u32 {
        title.frame(0, |title, list| {
            let picture = &pictures[frame as usize % 2];
            title.fill(list, &depth, [0.05 / 10.0; 4], None);
            title.fill(list, &vectors, [-(STEP as f32) / 1920.0, 0.0, 0.0, 0.0], None);
            title.fill(list, picture, GREY, Some(([(600 + STEP * frame) as i32, 200], WHITE)));
            if frame > 0 {
                clock.mark(list, 0, false);
            }
            let was = (frame > 0).then_some([0.0; 2]);
            assert!(lightfg::record(&host.device, list, &ours, &depth, &vectors, picture, &told(shown), was, share, frame as usize));
            if frame > 0 {
                clock.mark(list, 0, true);
            }
            // SAFETY: an open list; our textures in their states of rest, and left in them.
            unsafe {
                list.ResourceBarrier(&[transition(&ours.past, PAST_REST, D3D12_RESOURCE_STATE_COPY_DEST)]);
                list.CopyResource(&ours.past, picture);
                list.ResourceBarrier(&[
                    transition(&ours.past, D3D12_RESOURCE_STATE_COPY_DEST, PAST_REST),
                    transition(&ours.made, MADE_REST, D3D12_RESOURCE_STATE_COPY_SOURCE),
                ]);
                let to = D3D12_TEXTURE_COPY_LOCATION {
                    pResource: std::mem::transmute_copy(&read),
                    Type: D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT,
                    Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 {
                        PlacedFootprint: D3D12_PLACED_SUBRESOURCE_FOOTPRINT {
                            Offset: 0,
                            Footprint: D3D12_SUBRESOURCE_FOOTPRINT {
                                Format: DXGI_FORMAT_R8G8B8A8_UNORM,
                                Width: 1920,
                                Height: 1,
                                Depth: 1,
                                RowPitch: row as u32,
                            },
                        },
                    },
                };
                let from = D3D12_TEXTURE_COPY_LOCATION {
                    pResource: std::mem::transmute_copy(&ours.made),
                    Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
                    Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: 0 },
                };
                let line = D3D12_BOX { left: 0, top: 540, front: 0, right: 1920, bottom: 541, back: 1 };
                list.CopyTextureRegion(&to, 0, 0, 0, &from, Some(&line));
                list.ResourceBarrier(&[transition(&ours.made, D3D12_RESOURCE_STATE_COPY_SOURCE, MADE_REST)]);
            }
        });
        title.wait(title.sent * PIECES as u64);
        if frame == 0 {
            continue;
        }
        let mut data = std::ptr::null_mut();
        // SAFETY: our buffer, which the card has written.
        let line = unsafe {
            read.Map(0, None, Some(&mut data)).unwrap();
            let line = std::slice::from_raw_parts(data.cast::<u8>(), row).to_vec();
            read.Unmap(0, None);
            line
        };
        let bright = |x: usize| line[x * 4] > 153;
        let left = (0..1920).find(|&x| bright(x)).expect("no bar in the picture made");
        let right = (0..1920).rfind(|&x| bright(x)).unwrap();
        eprintln!("frame {frame}: the bar from {left} to {right}, the passes {:.3} ms", clock.took(0).unwrap() / 1e3);
        let half = ((600 + STEP * frame) as f32 - STEP as f32 * share).round() as i64;
        assert!((left as i64 - half).abs() <= 1, "from {left}, not {half}");
        assert!((right as i64 - (half + 199)).abs() <= 1, "to {right}, not {}", half + 199);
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
    run(4, 0, true, copies);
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
