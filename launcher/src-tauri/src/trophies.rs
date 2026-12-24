//! Trophies: what the game said of its achievements, kept beside the play time, and the notice
//! over the game. The TENSOR engine tells each step in its log (`larp-hle`, `trophies.rs`).

use std::{collections::BTreeMap, fs, path::Path, sync::atomic::{AtomicU64, Ordering::SeqCst}, time::Duration};

use anyhow::Result;
use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Manager, PhysicalPosition, WebviewUrl, WebviewWindowBuilder};

use crate::{extras::now, settings::atomic_write};

#[derive(Clone, Debug, Default, Deserialize, PartialEq, Serialize)]
pub struct Step {
    pub percent: u32,
    /// When it reached 100; 0 before.
    pub at: u64,
}

#[derive(Debug, Default, Deserialize, Serialize)]
#[serde(default)]
pub struct Trophies {
    /// By the game's own number.
    pub steps: BTreeMap<u32, Step>,
    /// Preserve legacy labels on disk. The UI resolves IDs from its own catalogue.
    pub names: BTreeMap<u32, String>,
}

/// `trophy progress: id=7 percent=100` at the end of an engine line.
pub fn progress(line: &str) -> Option<(u32, u32)> {
    let rest = line.split_once("trophy progress: id=")?.1;
    let (id, percent) = rest.split_once(" percent=")?;
    Some((id.parse().ok()?, percent.trim().parse::<u32>().ok()?.min(100)))
}

pub fn load(base: &Path) -> Trophies {
    fs::read(base.join("trophies.json")).ok().and_then(|b| serde_json::from_slice(&b).ok()).unwrap_or_default()
}

fn save(base: &Path, all: &Trophies) -> Result<()> {
    atomic_write(&base.join("trophies.json"), &serde_json::to_vec(all)?)
}

/// Keeps a step. Whether it is new: progress never goes back.
pub fn note(base: &Path, id: u32, percent: u32) -> Result<bool> {
    let mut all = load(base);
    let step = all.steps.entry(id).or_default();
    if step.percent >= percent {
        return Ok(false);
    }
    *step = Step { percent, at: if percent == 100 { now() } else { 0 } };
    save(base, &all)?;
    Ok(true)
}

#[derive(Debug, Deserialize, Serialize)]
pub struct Notice {
    pub title: String,
    pub label: String,
    pub tier: String,
}

const SIZE: (f64, f64) = (600.0, 174.0);
const SHOWN: Duration = Duration::from_millis(6500);

/// A small window over the game, in the corner of the main screen, that takes no focus and no
/// clicks and goes by itself.
pub fn show(app: &AppHandle, webview_data: std::path::PathBuf, notice: &Notice) -> Result<()> {
    static COUNT: AtomicU64 = AtomicU64::new(0);
    let label = format!("trophy-{}", COUNT.fetch_add(1, SeqCst));
    let mut builder = WebviewWindowBuilder::new(app, label, WebviewUrl::App("index.html".into()))
        .initialization_script(format!("window.__NOTICE__ = {}", serde_json::to_string(notice)?))
        .data_directory(webview_data)
        .title("TENSOR")
        .inner_size(SIZE.0, SIZE.1)
        .decorations(false)
        .resizable(false)
        .always_on_top(true)
        .skip_taskbar(true)
        .focused(false)
        .visible(false)
        .transparent(true)
        .shadow(false)
        .background_color(tauri::window::Color(0, 0, 0, 0));
    // One browser serves every window of a profile, and only with the same arguments.
    if let Some(args) = app.config().app.windows[0].additional_browser_args.as_deref() {
        builder = builder.additional_browser_args(args);
    }
    let window = builder.build()?;
    window.set_ignore_cursor_events(true)?;
    if let Some(screen) = window.primary_monitor()? {
        let scale = screen.scale_factor();
        let (at, size) = (screen.position(), screen.size());
        let stacked = app.webview_windows().keys().filter(|l| l.starts_with("trophy-")).count().saturating_sub(1) as f64;
        window.set_position(PhysicalPosition::new(
            at.x + size.width as i32 - (SIZE.0 * scale) as i32,
            at.y + size.height as i32 - ((SIZE.1 + stacked * 92.0) * scale) as i32,
        ))?;
    }
    window.show()?;
    std::thread::spawn(move || {
        std::thread::sleep(SHOWN);
        let _ = window.destroy();
    });
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn steps_are_read_from_the_log_and_only_go_up() {
        assert_eq!(progress("[x] 2026-12-20 12:00:00  INFO larp_hle::modules::trophies: trophy progress: id=7 percent=100"), Some((7, 100)));
        assert_eq!(progress("trophy progress: id=x percent=1"), None);
        assert_eq!(progress("30.0 fps"), None);
        let temp = tempfile::tempdir().unwrap();
        let base = temp.path();
        assert!(note(base, 7, 40).unwrap());
        assert_eq!(load(base).steps[&7], Step { percent: 40, at: 0 });
        assert!(note(base, 7, 100).unwrap());
        assert!(!note(base, 7, 100).unwrap() && !note(base, 7, 10).unwrap());
        assert!(load(base).steps[&7].at > 0);
        assert!(load(base).names.is_empty());
    }
}
