//! What weak cards need around the game: who holds the video memory, and Windows' power plan
//! while the game runs.

use std::{
    collections::BTreeMap,
    fs,
    path::{Path, PathBuf},
};

use anyhow::{Context, Result, ensure};
use serde::Serialize;

use crate::process::command;

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct App {
    /// The program's file name, without `.exe`.
    name: String,
    bytes: u64,
}

#[derive(Debug, Serialize)]
pub struct VideoMemory {
    used: u64,
    apps: Vec<App>,
}

/// Windows' own, ours and the engine: never offered for closing. `msedgewebview2` is a part of
/// many programs (this one too) and is closed with them.
const KEEP: &[&str] = &[
    "applicationframehost", "aura", "csrss", "ctfmon", "dwm", "explorer", "lockapp", "msedgewebview2",
    "searchapp", "searchhost", "shellexperiencehost", "shellhost", "startmenuexperiencehost", "svchost",
    "system", "systemsettings", "taskmgr", "tensor", "tensor launcher", "tensor-launcher", "textinputhost",
    "widgetboard", "widgets", "winlogon",
];
const LEAST: u64 = 40 << 20;

/// Adds up the processes of each program, the largest first.
fn group(processes: impl IntoIterator<Item = (String, u64)>) -> Vec<App> {
    let mut names: BTreeMap<String, App> = BTreeMap::new();
    for (name, bytes) in processes {
        let key = name.to_lowercase();
        if KEEP.contains(&key.as_str()) {
            continue;
        }
        names.entry(key).or_insert(App { name, bytes: 0 }).bytes += bytes;
    }
    let mut apps: Vec<App> = names.into_values().filter(|app| app.bytes >= LEAST).collect();
    apps.sort_by(|a, b| b.bytes.cmp(&a.bytes));
    apps
}

/// The process in a counter instance such as `pid_1560_luid_0x0_0xB8F3_phys_0`.
fn pid(instance: &str) -> Option<u32> {
    instance.strip_prefix("pid_")?.split('_').next()?.parse().ok()
}

#[cfg(windows)]
fn counter(path: windows::core::PCWSTR) -> Result<Vec<(String, u64)>> {
    use windows::{
        Win32::System::Performance::{
            PDH_FMT_COUNTERVALUE_ITEM_W, PDH_FMT_LARGE, PDH_HCOUNTER, PDH_HQUERY, PdhAddEnglishCounterW,
            PdhCloseQuery, PdhCollectQueryData, PdhGetFormattedCounterArrayW, PdhOpenQueryW,
        },
        core::PCWSTR,
    };
    const MORE_DATA: u32 = 0x8000_07D2;
    let mut query = PDH_HQUERY::default();
    // SAFETY: each call gets the handles the one before it made; the buffer is as large (and as
    // aligned) as PDH asks, and its strings point into it while it is read here.
    unsafe {
        ensure!(PdhOpenQueryW(PCWSTR::null(), 0, &mut query) == 0, "Windows gives no video memory counters");
        let read = (|| {
            let mut counter = PDH_HCOUNTER::default();
            ensure!(PdhAddEnglishCounterW(query, path, 0, &mut counter) == 0, "Windows gives no video memory counters");
            ensure!(PdhCollectQueryData(query) == 0, "Windows gives no video memory counters");
            let (mut size, mut count) = (0u32, 0u32);
            let first = PdhGetFormattedCounterArrayW(counter, PDH_FMT_LARGE, &mut size, &mut count, None);
            ensure!(first == MORE_DATA, "Windows gives no video memory counters");
            let each = std::mem::size_of::<PDH_FMT_COUNTERVALUE_ITEM_W>();
            let mut items = vec![PDH_FMT_COUNTERVALUE_ITEM_W::default(); (size as usize).div_ceil(each)];
            let done =
                PdhGetFormattedCounterArrayW(counter, PDH_FMT_LARGE, &mut size, &mut count, Some(items.as_mut_ptr()));
            ensure!(done == 0, "Windows gives no video memory counters");
            Ok(items[..count as usize]
                .iter()
                .filter_map(|item| Some((item.szName.to_string().ok()?, item.FmtValue.Anonymous.largeValue.max(0) as u64)))
                .collect())
        })();
        PdhCloseQuery(query);
        read
    }
}

/// The file a running program was started from.
#[cfg(windows)]
pub fn program(pid: u32) -> Option<PathBuf> {
    use windows::{
        Win32::{
            Foundation::CloseHandle,
            System::Threading::{
                OpenProcess, PROCESS_NAME_WIN32, PROCESS_QUERY_LIMITED_INFORMATION, QueryFullProcessImageNameW,
            },
        },
        core::PWSTR,
    };
    let mut path = [0u16; 1024];
    let mut len = path.len() as u32;
    // SAFETY: the handle is closed here; the buffer's length is given and updated.
    let named = unsafe {
        let process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid).ok()?;
        let named = QueryFullProcessImageNameW(process, PROCESS_NAME_WIN32, PWSTR(path.as_mut_ptr()), &mut len);
        let _ = CloseHandle(process);
        named
    };
    named.ok()?;
    Some(String::from_utf16_lossy(&path[..len as usize]).into())
}

#[cfg(not(windows))]
pub fn program(_pid: u32) -> Option<PathBuf> {
    None
}

#[cfg(windows)]
pub fn video_memory() -> Result<VideoMemory> {
    use windows::core::w;
    // With two adapters the one in use is the one with more in it.
    let used = counter(w!(r"\GPU Adapter Memory(*)\Dedicated Usage"))?.into_iter().map(|(_, b)| b).max().unwrap_or(0);
    let processes = counter(w!(r"\GPU Process Memory(*)\Dedicated Usage"))?;
    let apps = group(
        processes
            .into_iter()
            .filter(|(_, bytes)| *bytes > 0)
            .filter_map(|(instance, bytes)| {
                Some((program(pid(&instance)?)?.file_stem()?.to_string_lossy().into_owned(), bytes))
            }),
    );
    Ok(VideoMemory { used, apps })
}

#[cfg(not(windows))]
pub fn video_memory() -> Result<VideoMemory> {
    anyhow::bail!("Windows only")
}

/// Asks the program's windows to close, as their close button does: it can still offer to save.
pub fn close_app(name: &str) -> Result<()> {
    ensure!(video_memory()?.apps.iter().any(|app| app.name == name), "{name} is no longer running");
    command("taskkill.exe").args(["/IM", &format!("{name}.exe")]).output().context("Starting taskkill")?;
    Ok(())
}

// --- Power plan -------------------------------------------------------------

const HIGH_PERFORMANCE: &str = "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c";

fn record(base: &Path) -> PathBuf {
    base.join("power-plan.txt")
}

/// The plan's GUID in what `powercfg /getactivescheme` prints, in any language.
fn plan_guid(text: &str) -> Option<&str> {
    text.split_whitespace().find(|word| is_guid(word))
}

fn is_guid(word: &str) -> bool {
    word.len() == 36
        && word.bytes().enumerate().all(|(i, b)| if matches!(i, 8 | 13 | 18 | 23) { b == b'-' } else { b.is_ascii_hexdigit() })
}

fn active_plan() -> Result<String> {
    let out = command("powercfg.exe").arg("/getactivescheme").output().context("Starting powercfg")?;
    plan_guid(&String::from_utf8_lossy(&out.stdout)).map(str::to_owned).context("Reading the power plan")
}

fn set_plan(guid: &str) -> Result<()> {
    let out = command("powercfg.exe").args(["/setactive", guid]).output().context("Starting powercfg")?;
    ensure!(out.status.success(), "This PC has no High performance power plan");
    Ok(())
}

/// Turns High performance on; the plan before it is written down first.
pub fn raise_power(base: &Path) -> Result<()> {
    restore_power(base)?;
    let before = active_plan()?;
    if before.eq_ignore_ascii_case(HIGH_PERFORMANCE) {
        return Ok(());
    }
    fs::write(record(base), &before)?;
    set_plan(HIGH_PERFORMANCE).inspect_err(|_| {
        let _ = fs::remove_file(record(base));
    })
}

/// Puts the player's plan back, also after a launcher that was killed. A plan chosen by hand
/// in the meantime stays.
pub fn restore_power(base: &Path) -> Result<()> {
    let Ok(before) = fs::read_to_string(record(base)) else {
        return Ok(());
    };
    if is_guid(before.trim()) && active_plan()?.eq_ignore_ascii_case(HIGH_PERFORMANCE) {
        set_plan(before.trim())?;
    }
    fs::remove_file(record(base))?;
    Ok(())
}

// --- Frame rate -------------------------------------------------------------

/// Fewer draws than this are a menu or a loading screen, which run at the cap.
const WORLD_DRAWS: u32 = 200;

/// The frame rate in the engine's line, when it was drawing the world.
pub fn world_fps(line: &str) -> Option<f32> {
    let number = |end: usize| line[..end].rsplit(|c: char| !c.is_ascii_digit() && c != '.').next();
    let fps = number(line.find(" fps, ")?)?.parse().ok()?;
    let draws: u32 = number(line.find(" draws/frame")?)?.parse().ok()?;
    (draws >= WORLD_DRAWS).then_some(fps)
}

/// The average of the samples and the level a twentieth of them is under.
pub fn summary(samples: &[f32]) -> Option<(f32, f32)> {
    if samples.len() < 20 {
        return None;
    }
    let mut sorted = samples.to_vec();
    sorted.sort_by(f32::total_cmp);
    Some((samples.iter().sum::<f32>() / samples.len() as f32, sorted[samples.len() / 20]))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn programs_are_added_up_and_system_ones_left_out() {
        let mb = |n: u64| n << 20;
        let apps = group([
            ("Discord".into(), mb(165)),
            ("dwm".into(), mb(3000)),
            ("discord".into(), mb(134)),
            ("msedge".into(), mb(306)),
            ("Tiny".into(), mb(3)),
            ("aura".into(), mb(1400)),
            ("tensor".into(), mb(1500)),
        ]);
        assert_eq!(apps, [App { name: "msedge".into(), bytes: mb(306) }, App { name: "Discord".into(), bytes: mb(299) }]);
        assert_eq!(pid("pid_1560_luid_0x00000000_0x0000B8F3_phys_0"), Some(1560));
    }

    #[test]
    fn the_plan_is_found_in_any_language() {
        let text = "GUID схемы питания: 381b4222-f694-41f0-9685-ff5bb260df2e  (Сбалансированная)";
        assert_eq!(plan_guid(text), Some("381b4222-f694-41f0-9685-ff5bb260df2e"));
        assert_eq!(plan_guid("no plan"), None);
    }

    #[test]
    fn only_frames_of_the_world_count() {
        let line = |fps: &str, draws: u32| {
            format!("2026-12-20 10:28:22  INFO larp_gpu::host: {fps} fps, 16.7 ms/frame (0.3 ms preparing: copies 0.0 ms 0.0 MB), {draws} draws/frame; dropped per frame: 0")
        };
        assert_eq!(world_fps(&line("60.0", 3)), None);
        assert_eq!(world_fps(&line("27.4", 2914)), Some(27.4));
        assert_eq!(world_fps("nothing"), None);
        let samples: Vec<f32> = (1..=40).map(|n| n as f32).collect();
        assert_eq!(summary(&samples), Some((20.5, 3.0)));
        assert_eq!(summary(&samples[..5]), None);
    }
}
