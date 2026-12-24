//! Render the F9 panel, the F10 window and the notices to their own PNGs, without the glass they lie on in the game;
//! where its panes are is printed (left, top, width, height, radius).
//! Run `cargo run -p larp-overlay --example preview -- ember 1.25 output`.
//! A theme may also be a full launcher theme string. The same scale applies to every view.

use larp_overlay::perf::{Cpu, FrameGeneration, FrameWarp, Full, Lows, Pipelines};
use larp_overlay::settings::{Control, Lead, Row, Setting, Tone};
use larp_overlay::{KeyHint, Limiter, Notice, PerfView, Picture, Pool, SettingsView, Theme, Vram};
use std::error::Error;
use std::fs::{self, File};
use std::io::{self, Write};
use std::path::Path;

fn main() -> Result<(), Box<dyn Error>> {
    let args: Vec<_> = std::env::args_os().skip(1).collect();
    let [theme, scale, folder] = args.as_slice() else {
        return Err("Usage: preview <theme> <scale> <output-folder>".into());
    };
    let theme = Theme::parse(&theme.to_string_lossy());
    let scale: f32 = scale.to_string_lossy().parse()?;
    if !scale.is_finite() || scale <= 0.0 {
        return Err("Scale must be finite and positive".into());
    }
    let folder = Path::new(folder);
    fs::create_dir_all(folder)?;
    let save = |name: &str, picture: Picture| {
        let panes: Vec<_> = picture.panes.iter().map(|p| [p.x, p.y, p.width, p.height, p.radius]).collect();
        println!("{name} {} {} {panes:?}", picture.width, picture.height);
        png(&folder.join(format!("{name}.png")), &picture)
    };

    let warning = Notice::Warning {
        headline: "VRAM nearly full, 7.1 of 7.2 GB".into(),
        detail: "FPS drops, stutters and blurry textures are likely. \
                 Lower the texture quality or upscaling mode.".into(),
        keys: vec![hint(&["F10"], "Settings"), hint(&["F11"], "Dismiss")],
    };
    save("warning", warning.draw(&theme, scale, 1280.0))?;
    save("warning-narrow", warning.draw(&theme, scale, 400.0))?;
    save("limiter", Notice::Limiter(limiter()).draw(&theme, scale, 1280.0))?;
    let progress = Notice::Progress {
        headline: "Preparing shaders".into(),
        detail: None,
        done: Some((5_607, 18_204)),
        warning: None,
    };
    save("progress", progress.draw(&theme, scale, 1280.0))?;
    let checking = Notice::Progress {
        headline: "Checking the shader cache".into(),
        detail: None,
        done: None,
        warning: None,
    };
    save("progress-checking", checking.draw(&theme, scale, 1280.0))?;
    let compiling = Notice::Progress {
        headline: "Loading shaders from the cache".into(),
        detail: Some("Compiling missing shaders".into()),
        done: Some((17_992, 18_204)),
        warning: Some("Low on virtual memory, up to 2 workers".into()),
    };
    save("progress-warning", compiling.draw(&theme, scale, 1280.0))?;

    let mut perf = PerfView {
        russian: true,
        version: "1.7.7".into(),
        fps: Some(62.0),
        frames_ms: frames(480, &[
            (68, &[41.7]), (222, &[32.4, 35.1, 38.5, 39.2, 38.0, 35.2, 32.0]), (368, &[36.6]),
        ]),
        frame_ms: Some(16.1),
        render: Some(([1280, 720], [1920, 1080])),
        lows: Some(Lows { one_percent_ms: 38.8, tenth_percent_ms: 41.7, longest_ms: 41.7 }),
        ..Default::default()
    };
    let mut full = full();
    let cluster = PerfView {
        frames_ms: frames(480, &[
            (0, &[37.2]), (138, &[33.2, 35.1, 38.0, 41.7, 41.7, 39.5, 36.5, 36.5, 34.2, 32.0]),
            (165, &[38.3]), (322, &[40.0]), (479, &[35.6]),
        ]),
        full: Some(Box::new(full.clone())),
        ..perf.clone()
    };
    save("f9-cluster", cluster.draw(&theme, scale))?;
    for (count, one_percent_ms) in [(480, 30.0), (960, 18.2)] {
        let dense = PerfView {
            fps: Some(count as f32 / 8.0), frame_ms: Some(8000.0 / count as f32),
            frames_ms: frames(count, &[(count / 24, &[41.7]), (count / 2, &[34.5]), (count * 9 / 10, &[37.2])]),
            lows: Some(Lows { one_percent_ms, tenth_percent_ms: 41.7, longest_ms: 41.7 }),
            full: Some(Box::new(full.clone())),
            ..perf.clone()
        };
        save(&format!("f9-dense-{count}"), dense.draw(&theme, scale))?;
    }
    for (suffix, ratio) in [("", 1.0), ("-2x", 2.0), ("-4x", 4.0)] {
        perf.frame_generation = (ratio > 1.0).then(|| FrameGeneration {
            backend: "DLSS".into(), ratio, fps: 62.0 * ratio,
        });
        perf.full = None;
        perf.limiter = None;
        save(&format!("f9-compact{suffix}"), perf.draw(&theme, scale))?;
        perf.limiter = Some(Limiter { tip: Some("Lower the upscaling mode or draw distance".into()), ..limiter() });
        perf.full = Some(Box::new(full.clone()));
        save(&format!("f9-full{suffix}"), perf.draw(&theme, scale))?;
    }
    perf.full = None;
    let fast = PerfView {
        fps: Some(312.0), frame_ms: Some(3.2), frames_ms: vec![3.2; 2048], lows: None, render: None,
        frame_generation: Some(FrameGeneration { backend: String::new(), ratio: 4.0, fps: 1248.0 }),
        version: perf.version.clone(), ..Default::default()
    };
    save("f9-compact-four-digits", fast.draw(&theme, scale))?;
    perf.limiter = Some(Limiter {
        headline: "VRAM nearly full".into(), figure: Some("7.1 of 7.2 GB".into()),
        tip: Some("Lower the texture quality or upscaling mode".into()), urgent: true,
    });
    save("f9-compact-4x-vram", perf.draw(&theme, scale))?;
    perf.frame_generation = Some(FrameGeneration { backend: "DLSS".into(), ratio: 2.0, fps: 124.0 });
    full.vram = Some(vram());
    perf.limiter = Some(Limiter { tip: Some("Lower the upscaling mode".into()), ..limiter() });
    full.cpu = Some(Cpu { own: 46.0, pc: 93.0, busiest_thread: Some(71.0) });
    full.copied_mb = Some(18.4);
    full.shared = Some((mb(480), mb(16_384)));
    full.frame_warp = Some(FrameWarp::Active { input_age_ms: 4.7, gpu_ms: 0.8, degrees: 1.2 });
    full.pipelines = Pipelines { ready: 18_204, making: 4, queued: 37 };
    perf.full = Some(Box::new(full));
    save("f9-everything", perf.draw(&theme, scale))?;
    for (name, view) in settings_views() {
        save(name, view.draw(&theme, scale, 720.0))?;
    }

    Ok(())
}

fn hint(keys: &[&str], action: &str) -> KeyHint {
    KeyHint { keys: keys.iter().map(|key| key.to_string()).collect(), action: action.into() }
}

fn settings_views() -> [(&'static str, SettingsView); 2] {
    let choice = |label: &str, value: &str| {
        let control = Control::Choice { text: value.into(), less: true, more: true };
        let icon = match label {
            "Апскейлер" => "maximize-2",
            "Режим апскейлера" => "gauge",
            "Резкость" => "sparkles",
            "Генерация кадров" => "layers",
            "Чем дорисовывать" => "cpu",
            "NVIDIA Reflex" => "zap",
            "Предел кадров" => "timer",
            "Качество теней" => "blend",
            "Дальность прорисовки" => "mountain",
            "Плотность людей" => "users",
            "Плотность машин" => "car",
            "Глубина резкости" => "aperture",
            "Отражения" => "flip-horizontal-2",
            _ => "trees",
        };
        Row::Setting(Setting { label: label.into(), control, note: None, quiet: false, icon })
    };
    let mut rows = vec![
        choice("Апскейлер", "TENSOR"), choice("Режим апскейлера", "Ультрапроизводительность"), choice("Резкость", "30\u{a0}%"),
        choice("Генерация кадров", "3×"), choice("Чем дорисовывать", "TENSOR"), choice("NVIDIA Reflex", "Выкл"),
        choice("Предел кадров", "Как в игре"), choice("Качество теней", "Низкое"),
    ];
    let page = SettingsView {
        sections: ["Главное", "Картинка", "Управление", "Клавиши", "Опыты"].map(String::from).into(),
        icons: vec!["sliders-horizontal", "image", "gamepad-2", "keyboard", "flask-conical"],
        section: 0,
        rows: rows.clone(),
        selected: 3,
        lead: None,
        about: "Дорисовывает кадры между настоящими. Нужен апскейлер.".into(),
        row_keys: vec![hint(&["↑", "↓"], "выбор"), hint(&["←", "→"], "изменить")],
        sheet_keys: vec![hint(&["Tab"], "раздел"), hint(&["F10"], "закрыть")],
    };
    rows.extend(["Дальность прорисовки", "Плотность людей", "Плотность машин", "Глубина резкости", "Отражения", "Трава"].map(|l| choice(l, "Как в игре")));
    if let Row::Setting(s) = &mut rows[7] {
        s.note = Some("ждёт перезапуска".into());
    }
    let long = SettingsView {
        section: 1, rows, selected: 6,
        lead: Some(Lead { text: "Задано в лаунчере.".into(), tone: Tone::Warning }),
        about: "Больше кадров в секунду игра не покажет. С пределом ход ровнее, а карта тише.".into(),
        ..page.clone()
    };
    [("f10", page), ("f10-long", long)]
}

fn limiter() -> Limiter {
    Limiter {
        headline: "GPU is the limit".into(),
        figure: Some("97% busy".into()),
        tip: Some("Turn on frame generation or lower the upscaling mode".into()),
        urgent: false,
    }
}

fn mb(value: u64) -> u64 {
    value << 20
}

fn vram() -> Vram {
    let pools: Vec<_> = [
        ("Streamed", 2662), ("Textures", 1536), ("Geometry", 922),
        ("Ray tracing", 717), ("Copies", 410), ("Other", 307),
    ].into_iter().map(|(name, size)| Pool { name: name.into(), bytes: mb(size) }).collect();
    Vram { used: pools.iter().map(|p| p.bytes).sum(), target: Some(mb(7373)), budget: mb(8192), pools }
}

// Eight repeatable seconds of frame pacing, including the time spent in hitches.
fn frames(count: usize, spikes: &[(usize, &[f32])]) -> Vec<f32> {
    let mut frames: Vec<_> = (0..count).map(|i| {
        let t = i as f32;
        8000.0 / count as f32 + 0.8 * (t / 9.0).sin() + 1.1 * (t * 2.6).sin()
    }).collect();
    for &(start, values) in spikes {
        frames[start..start + values.len()].copy_from_slice(values);
    }
    let normal = frames.iter().filter(|&&ms| ms < 30.0).count();
    let correction = (8000.0 - frames.iter().sum::<f32>()) / normal as f32;
    for ms in &mut frames {
        if *ms < 30.0 {
            *ms += correction;
        }
    }
    frames
}

fn full() -> Full {
    let pools: Vec<_> = [
        ("Streamed", 2458), ("Textures", 1536), ("Ray tracing", 1126),
        ("Geometry", 717), ("Frame gen", 410), ("Other", 307),
    ].into_iter().map(|(name, size)| Pool { name: name.into(), bytes: mb(size) }).collect();
    Full {
        gpu_percent: Some(97.0),
        cpu: Some(Cpu { own: 46.0, pc: 52.0, busiest_thread: Some(71.0) }),
        ram: mb(11469),
        ram_total: mb(32768),
        vram: Some(Vram { used: pools.iter().map(|p| p.bytes).sum(), target: None, budget: mb(7373), pools }),
        pipelines: Pipelines { ready: 18_204, ..Default::default() },
        ..Default::default()
    }
}

// PNG with unfiltered RGBA rows and stored DEFLATE blocks, for this example only.
fn png(path: &Path, picture: &Picture) -> io::Result<()> {
    let mut file = File::create(path)?;
    file.write_all(b"\x89PNG\r\n\x1a\n")?;
    let mut header = picture.width.to_be_bytes().to_vec();
    header.extend(picture.height.to_be_bytes());
    header.extend([8, 6, 0, 0, 0]);
    chunk(&mut file, b"IHDR", &header)?;

    let mut data = vec![0x78, 0x01]; // zlib, no compression
    let mut row = Vec::with_capacity(1 + picture.width as usize * 4);
    let (mut a, mut b) = (1u32, 0u32);
    for (y, pixels) in picture.pixels.chunks_exact(picture.width as usize).enumerate() {
        row.clear();
        row.push(0);
        let covers = &picture.alpha[y * picture.width as usize..];
        for (rgb, &cover) in pixels.iter().zip(covers) {
            // (PNG's colours are not premultiplied.)
            row.extend(rgb.map(|v| (u32::from(v) * 255 / u32::from(cover.max(1))).min(255) as u8));
            row.push(cover);
        }
        for &byte in &row {
            a = (a + u32::from(byte)) % 65521;
            b = (b + a) % 65521;
        }
        let mut blocks = row.chunks(u16::MAX as usize);
        while let Some(block) = blocks.next() {
            let len = block.len() as u16;
            data.push(u8::from(y + 1 == picture.height as usize && blocks.len() == 0));
            data.extend(len.to_le_bytes());
            data.extend((!len).to_le_bytes());
            data.extend_from_slice(block);
        }
    }
    data.extend(((b << 16) | a).to_be_bytes()); // Adler-32
    chunk(&mut file, b"IDAT", &data)?;
    chunk(&mut file, b"IEND", &[])
}

fn chunk(file: &mut File, kind: &[u8; 4], bytes: &[u8]) -> io::Result<()> {
    let table = std::array::from_fn::<_, 256, _>(|i| {
        let mut c = i as u32;
        for _ in 0..8 {
            c = (c >> 1) ^ if c & 1 == 1 { 0xedb8_8320 } else { 0 };
        }
        c
    });
    let mut crc = !0u32;
    for &byte in kind.iter().chain(bytes) {
        crc = table[usize::from(crc as u8 ^ byte)] ^ (crc >> 8);
    }
    file.write_all(&(bytes.len() as u32).to_be_bytes())?;
    file.write_all(kind)?;
    file.write_all(bytes)?;
    file.write_all(&(!crc).to_be_bytes())
}
