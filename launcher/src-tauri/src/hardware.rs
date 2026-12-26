use serde::Serialize;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Hardware {
    pub gpu: Option<String>,
    vram_bytes: Option<usize>,
    /// How fast the card draws, a GTX 1650 being 100 ([`CARDS`]); `None`: not a card known here.
    pub power: Option<u32>,
    pub rays: Rays,
    /// The processor by the name it gives itself.
    cpu: Option<String>,
    logical_cores: usize,
    /// The processor in threads of a Core i5-10400F, which has 12 ([`threads_worth`]).
    pub cpu_power: u32,
    ram_bytes: Option<u64>,
    screen: Option<Screen>,
    os: String,
}

/// How exactly the card can trace rays beside everything else.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Rays {
    /// It has no cores for them.
    None,
    /// As the game does it on a console: a light card, or one under 7 GB.
    Console,
    Full,
}

/// How fast the known cards draw.
const CARDS: &str = include_str!("cards.txt");
/// From here on (an RTX 3070) a card has time for the rays in full.
const STRONG: u32 = 295;

/// `name` in small letters and without its signs: "Intel(R) Arc(TM) B580" is "intel arc b580".
fn plain(name: &str) -> String {
    name.to_ascii_lowercase().replace("(r)", "").replace("(tm)", "")
}

/// What the card called `name` is worth by [`CARDS`].
fn power_of(name: &str) -> Option<u32> {
    let name = plain(name);
    // ("RTX 4070 Ti SUPER" is not an "RTX 4070", nor a "GTX 10600" a "GTX 1060".)
    let there = |card: &str| {
        name.match_indices(card).any(|(at, _)| !name[at + card.len()..].starts_with(|next: char| next.is_ascii_digit()))
    };
    let (_, power) = CARDS
        .lines()
        .filter(|line| !line.starts_with(';'))
        .filter_map(|line| line.split_once('='))
        .map(|(card, power)| (plain(card.trim()), power.trim()))
        .filter(|(card, _)| there(card))
        .max_by_key(|(card, _)| card.len())?;
    let power: u32 = power.parse().ok()?;
    Some(if ["laptop", "max-q", "mobile"].iter().any(|word| name.contains(word)) { power * 3 / 4 } else { power })
}

/// `threads` threads of the processor called `name` in threads of a Core i5-10400F, by what a thread of its generation does.
fn threads_worth(name: &str, threads: usize) -> u32 {
    let name = plain(name);
    // The first number of four digits or more: the model.
    let model = name
        .split(|c: char| !c.is_ascii_digit())
        .find(|digits| (4..=5).contains(&digits.len()))
        .and_then(|digits| digits.parse::<u32>().ok())
        .unwrap_or(0);
    let each = if name.contains("ryzen ai") || name.contains("core ultra") {
        1.5
    } else if name.contains("ryzen") {
        let each = match model / 1000 {
            1 => 0.75,
            2 => 0.8,
            5 | 6 => 1.2,
            7 | 8 => 1.45,
            9 => 1.6,
            _ => 1.0,
        };
        if name.contains("x3d") { each * 1.15 } else { each }
    } else if ["i3-", "i5-", "i7-", "i9-"].iter().any(|kind| name.contains(kind)) {
        // (An i7-1165G7 is of the 11th generation, an i7-8700 of the 8th.)
        match if (1000..1500).contains(&model) { model / 100 } else { model / 1000 } {
            0..=3 => 0.7,
            4 | 5 => 0.8,
            6 | 7 => 0.9,
            8..=10 => 1.0,
            11 => 1.15,
            12 => 1.35,
            _ => 1.45,
        }
    } else if ["xeon", "amd fx", "athlon", "pentium", "celeron"].iter().any(|kind| name.contains(kind)) {
        0.75
    } else {
        1.0
    };
    (threads as f64 * each).round() as u32
}

/// The main screen as Windows runs it.
#[derive(Clone, Copy, Debug, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Screen {
    width: u32,
    height: u32,
    hz: u32,
    /// The most it does at this size.
    most_hz: u32,
}

impl Hardware {
    pub fn vram_gb(&self) -> Option<f64> {
        self.vram_bytes.map(|bytes| bytes as f64 / (1u64 << 30) as f64)
    }

    pub fn is_nvidia(&self) -> bool {
        self.gpu_has("nvidia")
    }

    /// Whether the card has no cores for rays: a GeForce before RTX, a Radeon before the RX 6000, an Intel that is no Arc.
    pub fn needs_software_rt(&self) -> bool {
        self.rays == Rays::None
    }

    /// Whether the card's memory is known and under `gb`.
    pub fn under(&self, gb: f64) -> bool {
        self.vram_gb().is_some_and(|has| has < gb)
    }

    /// The size the game draws for this screen and card: the largest of `choices` that both take, of the shape nearest to
    /// the screen's.
    pub fn size<'a>(&self, choices: impl Iterator<Item = &'a str>) -> Option<&'a str> {
        let screen = self.screen?;
        let most = match self.power {
            Some(power) if power >= 550 => 3840,
            Some(power) if power >= 380 => 2560,
            _ => 1920,
        };
        let shape = |width: u32, height: u32| f64::from(width) / f64::from(height);
        choices
            .filter_map(|text| {
                let (width, height) = text.split_once('x')?;
                let (width, height) = (width.parse::<u32>().ok()?, height.parse::<u32>().ok()?);
                let off = (shape(width, height) - shape(screen.width, screen.height)).abs();
                (width <= screen.width.min(most) && height <= screen.height).then_some((text, (off * 10.0).round() as u32, width * height))
            })
            .min_by_key(|&(_, off, pixels)| (off, std::cmp::Reverse(pixels)))
            .map(|(text, ..)| text)
    }

    /// Fills in what follows from the rest.
    fn judged(mut self) -> Self {
        self.power = self.gpu.as_deref().and_then(power_of);
        self.cpu_power = threads_worth(self.cpu.as_deref().unwrap_or_default(), self.logical_cores);
        let radeon = ["rx 6", "rx 7", "rx 9", " 610m", " 660m", " 680m", " 740m", " 760m", " 780m", " 840m", " 860m", " 880m", " 890m"];
        let cores = if self.is_nvidia() { self.gpu_has("rtx") } else { self.gpu_has("arc") || radeon.iter().any(|name| self.gpu_has(name)) };
        // (A Radeon before the RX 9000 takes about twice as long for a ray.)
        let quick = self.is_nvidia() || self.gpu_has("rx 9");
        self.rays = match &self.gpu {
            Some(_) if !cores => Rays::None,
            Some(_) if quick && self.power.is_some_and(|power| power >= STRONG) && !self.under(7.0) => Rays::Full,
            _ => Rays::Console,
        };
        self
    }

    fn gpu_has(&self, name: &str) -> bool {
        self.gpu.as_ref().is_some_and(|gpu| gpu.to_ascii_lowercase().contains(name))
    }
}

#[cfg(test)]
impl Hardware {
    /// A PC with this card, for what depends on the card.
    pub fn with_card(gpu: &str, gb: usize) -> Self {
        Self {
            gpu: Some(gpu.into()),
            vram_bytes: Some(gb << 30),
            power: None,
            rays: Rays::Console,
            cpu: Some("Intel(R) Core(TM) i5-10400F CPU @ 2.90GHz".into()),
            logical_cores: 12,
            cpu_power: 0,
            ram_bytes: None,
            screen: None,
            os: "Windows".into(),
        }
        .judged()
    }

    pub fn with_processor(mut self, cpu: &str, threads: usize) -> Self {
        (self.cpu, self.logical_cores) = (Some(cpu.into()), threads);
        self.judged()
    }

    pub fn with_screen(mut self, width: u32, height: u32, hz: u32) -> Self {
        self.screen = Some(Screen { width, height, hz, most_hz: hz });
        self
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_card_is_known_by_the_longest_name() {
        for (name, power) in [
            ("NVIDIA GeForce GTX 1650", Some(100)),
            ("NVIDIA GeForce GTX 1650 SUPER", Some(132)),
            ("NVIDIA GeForce GTX 1060 3GB", Some(108)),
            ("NVIDIA GeForce GTX 1060 6GB", Some(118)),
            ("NVIDIA GeForce RTX 4070 Ti SUPER", Some(500)),
            ("NVIDIA GeForce RTX 4060 Laptop GPU", Some(174)),
            ("AMD Radeon RX 6600", Some(195)),
            ("AMD Radeon RX 6600 XT", Some(230)),
            ("Intel(R) Arc(TM) B580 Graphics", Some(260)),
            ("NVIDIA RTX A2000", None),
        ] {
            assert_eq!(power_of(name), power, "{name}");
        }
        for line in CARDS.lines().filter(|line| !line.starts_with(';')) {
            let (card, power) = line.split_once(" = ").expect(line);
            assert_eq!(power_of(card), Some(power.parse().unwrap()), "{card}");
        }
    }

    #[test]
    fn rays_are_as_exact_as_the_card_can_bear() {
        for (gpu, gb, rays) in [
            ("NVIDIA GeForce GTX 1650", 4, Rays::None),
            ("NVIDIA GeForce GTX 1080 Ti", 11, Rays::None),
            ("AMD Radeon RX 580", 8, Rays::None),
            ("AMD Radeon RX 5700 XT", 8, Rays::None),
            ("Intel(R) UHD Graphics 630", 1, Rays::None),
            ("NVIDIA GeForce RTX 2060", 6, Rays::Console),
            ("NVIDIA GeForce RTX 3060", 12, Rays::Console),
            ("NVIDIA GeForce RTX 4060", 8, Rays::Console),
            ("NVIDIA GeForce RTX 3070", 8, Rays::Full),
            ("NVIDIA GeForce RTX 4070", 12, Rays::Full),
            ("NVIDIA RTX A4000", 16, Rays::Console),
            ("AMD Radeon RX 6600", 8, Rays::Console),
            ("AMD Radeon RX 7900 XTX", 24, Rays::Console),
            ("AMD Radeon RX 9070 XT", 16, Rays::Full),
        ] {
            assert_eq!(Hardware::with_card(gpu, gb).rays, rays, "{gpu}");
        }
    }

    #[test]
    fn a_processor_is_worth_its_threads_by_its_generation() {
        for (cpu, threads, worth) in [
            ("Intel(R) Core(TM) i5-10400F CPU @ 2.90GHz", 12, 12),
            ("Intel(R) Core(TM) i3-10100F CPU @ 3.60GHz", 8, 8),
            ("12th Gen Intel(R) Core(TM) i5-12400F", 12, 16),
            ("11th Gen Intel(R) Core(TM) i7-1165G7 @ 2.80GHz", 8, 9),
            ("Intel(R) Core(TM) i7-4790 CPU @ 3.60GHz", 8, 6),
            ("AMD Ryzen 5 3600 6-Core Processor", 12, 12),
            ("AMD Ryzen 5 5600X 6-Core Processor", 12, 14),
            ("AMD Ryzen 7 7800X3D 8-Core Processor", 16, 27),
            ("", 4, 4),
        ] {
            assert_eq!(threads_worth(cpu, threads), worth, "{cpu}");
        }
    }

    #[test]
    fn the_picture_has_the_screen_s_shape_and_no_more_than_the_card_bears() {
        let choices = ["3840x2400", "3840x2160", "2560x1600", "2560x1440", "1920x1200", "1920x1080", "1680x1050", "1664x936", "1280x800", "1280x720"];
        for (gpu, screen, size) in [
            ("NVIDIA GeForce GTX 1650", (1920, 1080), "1920x1080"),
            ("NVIDIA GeForce GTX 1650", (2560, 1440), "1920x1080"),
            ("NVIDIA GeForce GTX 1650", (1366, 768), "1280x720"),
            ("NVIDIA GeForce RTX 3050 Laptop GPU", (1920, 1200), "1920x1200"),
            ("NVIDIA GeForce RTX 3070", (3840, 2160), "1920x1080"),
            ("NVIDIA GeForce RTX 4070", (2560, 1440), "2560x1440"),
            ("NVIDIA GeForce RTX 4070", (3440, 1440), "2560x1440"),
            ("NVIDIA GeForce RTX 4090", (3840, 2160), "3840x2160"),
        ] {
            let card = Hardware::with_card(gpu, 8).with_screen(screen.0, screen.1, 60);
            assert_eq!(card.size(choices.into_iter()), Some(size), "{gpu} {screen:?}");
        }
        assert_eq!(Hardware::with_card("NVIDIA GeForce GTX 1650", 4).size(choices.into_iter()), None);
    }
}

/// Leaves 0x80000002 to 0x80000004 of CPUID, 48 bytes of text.
#[cfg(target_arch = "x86_64")]
fn processor() -> Option<String> {
    #[allow(unused_unsafe)]
    let words = (0x8000_0002..=0x8000_0004u32).flat_map(|leaf| {
        // SAFETY: every processor 64-bit Windows runs on has these leaves.
        let part = unsafe { std::arch::x86_64::__cpuid(leaf) };
        [part.eax, part.ebx, part.ecx, part.edx]
    });
    let bytes: Vec<u8> = words.flat_map(u32::to_le_bytes).take_while(|&byte| byte != 0).collect();
    let name = String::from_utf8_lossy(&bytes).split_whitespace().collect::<Vec<_>>().join(" ");
    (!name.is_empty()).then_some(name)
}

#[cfg(not(target_arch = "x86_64"))]
fn processor() -> Option<String> {
    None
}

#[cfg(windows)]
fn screen() -> Option<Screen> {
    use windows::Win32::Graphics::Gdi::{DEVMODEW, ENUM_CURRENT_SETTINGS, ENUM_DISPLAY_SETTINGS_MODE, EnumDisplaySettingsW};
    let mode = |which| {
        let mut mode = DEVMODEW { dmSize: std::mem::size_of::<DEVMODEW>() as u16, ..Default::default() };
        // SAFETY: a structure of the size it names; no device named is the main screen's.
        unsafe { EnumDisplaySettingsW(None, which, &mut mode) }
            .as_bool()
            .then_some((mode.dmPelsWidth, mode.dmPelsHeight, mode.dmDisplayFrequency))
    };
    // (0 and 1 stand for "whatever the screen does".)
    let (width, height, hz) = mode(ENUM_CURRENT_SETTINGS).filter(|now| now.2 > 1)?;
    let most_hz = (0..)
        .map_while(|number| mode(ENUM_DISPLAY_SETTINGS_MODE(number)))
        .filter(|other| (other.0, other.1) == (width, height))
        .map(|other| other.2)
        .fold(hz, u32::max);
    Some(Screen { width, height, hz, most_hz })
}

#[cfg(windows)]
fn memory() -> Option<u64> {
    use windows::Win32::System::SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX};
    let mut memory = MEMORYSTATUSEX { dwLength: std::mem::size_of::<MEMORYSTATUSEX>() as u32, ..Default::default() };
    // SAFETY: a structure of the size it names.
    unsafe { GlobalMemoryStatusEx(&mut memory) }.ok().map(|()| memory.ullTotalPhys)
}

#[cfg(windows)]
pub fn detect() -> Hardware {
    use windows::{
        Wdk::System::SystemServices::RtlGetVersion,
        Win32::{
            Graphics::Dxgi::{
                CreateDXGIFactory1, DXGI_ADAPTER_FLAG_SOFTWARE,
                DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE, IDXGIAdapter1, IDXGIFactory1, IDXGIFactory6,
            },
            System::SystemInformation::OSVERSIONINFOW,
        },
        core::Interface,
    };

    let mut version = OSVERSIONINFOW {
        dwOSVersionInfoSize: std::mem::size_of::<OSVERSIONINFOW>() as u32,
        ..Default::default()
    };
    // DXGI fills the adapter descriptor and ntdll fills the sized version structure.
    let adapter = unsafe {
        CreateDXGIFactory1::<IDXGIFactory1>()
            .ok()
            .and_then(|factory| {
                let preferred = factory.cast::<IDXGIFactory6>().ok();
                (0..)
                    .map_while(|index| {
                        preferred
                            .as_ref()
                            .map_or_else(
                                || factory.EnumAdapters1(index),
                                |factory| {
                                    factory.EnumAdapterByGpuPreference::<IDXGIAdapter1>(
                                        index,
                                        DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE,
                                    )
                                },
                            )
                            .ok()
                    })
                    .filter_map(|adapter| adapter.GetDesc1().ok())
                    .find(|desc| desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE.0 as u32 == 0)
            })
    };
    let os = if unsafe { RtlGetVersion(&mut version) }.is_ok() {
        let name = if version.dwBuildNumber >= 22000 {
            "Windows 11"
        } else {
            "Windows"
        };
        format!(
            "{name} · {}.{}.{}",
            version.dwMajorVersion, version.dwMinorVersion, version.dwBuildNumber
        )
    } else {
        "Windows".into()
    };
    Hardware {
        gpu: adapter.as_ref().map(|desc| {
            String::from_utf16_lossy(&desc.Description)
                .trim_end_matches('\0')
                .to_owned()
        }),
        vram_bytes: adapter.map(|desc| desc.DedicatedVideoMemory),
        power: None,
        rays: Rays::Console,
        cpu: processor(),
        logical_cores: std::thread::available_parallelism().map_or(1, usize::from),
        cpu_power: 0,
        ram_bytes: memory(),
        screen: screen(),
        os,
    }
    .judged()
}

#[cfg(not(windows))]
pub fn detect() -> Hardware {
    Hardware {
        gpu: None,
        vram_bytes: None,
        power: None,
        rays: Rays::Console,
        cpu: processor(),
        logical_cores: std::thread::available_parallelism().map_or(1, usize::from),
        cpu_power: 0,
        ram_bytes: None,
        screen: None,
        os: std::env::consts::OS.to_owned(),
    }
    .judged()
}
