#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod boost;
mod bindings;
mod character;
mod config;
mod engine;
mod extras;
mod game_window;
mod hardware;
mod optiscaler;
mod pcsetup;
mod process;
mod runtimes;
mod save_import;
mod settings;
mod trophies;
mod versions;
mod updates;

use std::{
    fs,
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
};

use anyhow::{Context, Result, ensure};
use config::{Config, LaunchOptions, validate_path};
use serde::Serialize;
use settings::Values;
use tauri::{AppHandle, Emitter, Manager, State, WindowEvent, async_runtime};

#[derive(Clone)]
struct Launcher {
    base: PathBuf,
    operations: Arc<Mutex<()>>,
    settings_io: Arc<Mutex<()>>,
    runner: process::Runner,
}

impl Launcher {
    /// F10 rewrites settings.ini and bindings.ini while the game runs.
    fn editable(&self) -> Reply<()> {
        if self.runner.playing() {
            return Err("The game is running: change this in its F10 menu, or close the game first.".into());
        }
        Ok(())
    }

    /// Runs `action` on the engine's folder with nothing else under way.
    fn exclusive<T>(&self, action: impl FnOnce() -> Result<T>) -> Result<T> {
        let _operation = self
            .operations
            .try_lock()
            .map_err(|_| anyhow::anyhow!("An installation is already in progress"))?;
        ensure!(!self.runner.busy(), "Close the game first");
        action()
    }

    /// TENSOR: runs `action` on the saves: with nothing else under way, and while no engine, whoever
    /// started it, holds them open. `game_running` is asked last.
    fn with_saves<T>(
        &self,
        game_running: impl FnOnce() -> Result<bool>,
        action: impl FnOnce() -> Result<T>,
    ) -> Result<T> {
        // Match start_process's lock order and hold both locks through the swap.
        let _operation = self
            .operations
            .try_lock()
            .map_err(|_| anyhow::anyhow!("An installation is already in progress"))?;
        let _settings = self.settings_io.lock().unwrap();
        ensure!(!self.runner.busy(), "Close the game first");
        ensure!(!game_running()?, "Close the game before moving saves.");
        action()
    }
}

async fn blocking<T: Send + 'static>(action: impl FnOnce() -> Result<T> + Send + 'static) -> Reply<T> {
    reply(async_runtime::spawn_blocking(action).await.map_err(|error| error.to_string())?)
}

type Reply<T> = std::result::Result<T, String>;

fn reply<T>(result: Result<T>) -> Reply<T> {
    result.map_err(|error| format!("{error:#}"))
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Bootstrap {
    app_version: String,
    system_language: Option<String>,
    config: Config,
    config_path: PathBuf,
    default_launch: LaunchOptions,
    definitions: Vec<settings::Definition>,
    notice: Option<String>,
}

#[tauri::command]
fn bootstrap(state: State<'_, Launcher>) -> Bootstrap {
    let (config, notice) = match Config::load(&state.base) {
        // The game holds its settings while it runs: the next start gives them then.
        Ok(mut config) if !pcsetup::game_running() => {
            let _lock = state.settings_io.lock().unwrap();
            // TENSOR: before anything reads the saves.
            let saves = match save_import::undo_interrupted(&config.paths.data_dir) {
                Ok(false) => None,
                Ok(true) => Some("The last swap of the saves was cut short. Those from before it are back.".to_owned()),
                Err(error) => Some(format!("{error:#}")),
            };
            let notice = config.start_with_preset(&state.base).err().map(|error| format!("{error:#}"));
            (config, saves.or(notice))
        }
        Ok(config) => (config, None),
        Err(error) => (Config::initial(&state.base), Some(format!("{error:#}"))),
    };
    Bootstrap {
        app_version: env!("CARGO_PKG_VERSION").to_owned(),
        system_language: config::system_language(),
        config,
        config_path: state.base.join("launcher-config.json"),
        default_launch: LaunchOptions::default(),
        definitions: settings::definitions(),
        notice,
    }
}

/// The PC, and what a new installation starts with on it.
#[derive(Serialize)]
struct Pc {
    #[serde(flatten)]
    hardware: hardware::Hardware,
    start: Start,
}

#[derive(Serialize)]
struct Start {
    values: settings::Values,
    launch: serde_json::Map<String, serde_json::Value>,
}

#[tauri::command]
fn hardware_info() -> Pc {
    let hardware = hardware::detect();
    let start = Start { values: settings::start(&hardware), launch: Config::start_launch(&hardware) };
    Pc { hardware, start }
}

#[tauri::command]
fn check_path(key: String, path: PathBuf) -> Reply<()> {
    reply(validate_path(&key, &path))
}

#[tauri::command]
fn save_config(state: State<'_, Launcher>, config: Config) -> Reply<()> {
    let _lock = state.settings_io.lock().unwrap();
    reply(config.save(&state.base))
}

#[tauri::command]
fn load_settings(state: State<'_, Launcher>, data_dir: PathBuf) -> Reply<Values> {
    let _lock = state.settings_io.lock().unwrap();
    reply(config::data_dir(&data_dir).and_then(|dir| settings::load(&dir)))
}

#[tauri::command]
fn save_settings(state: State<'_, Launcher>, data_dir: PathBuf, changes: Values) -> Reply<Values> {
    state.editable()?;
    let _lock = state.settings_io.lock().unwrap();
    reply(config::data_dir(&data_dir).and_then(|dir| settings::save(&dir, &changes)))
}

#[tauri::command]
fn load_bindings(
    state: State<'_, Launcher>,
    bindings_path: PathBuf,
    game_dir: PathBuf,
) -> Reply<bindings::BindingsPayload> {
    let _lock = state.settings_io.lock().unwrap();
    let target = bindings::resolve_path(&bindings_path, &game_dir, &state.base);
    reply(bindings::load(&target))
}

#[tauri::command]
fn save_bindings(
    state: State<'_, Launcher>,
    bindings_path: PathBuf,
    game_dir: PathBuf,
    bindings: bindings::Bindings,
) -> Reply<bindings::BindingsPayload> {
    state.editable()?;
    let _lock = state.settings_io.lock().unwrap();
    let target = bindings::resolve_path(&bindings_path, &game_dir, &state.base);
    reply(bindings::save(&target, bindings))
}

#[tauri::command]
fn reset_bindings(
    state: State<'_, Launcher>,
    bindings_path: PathBuf,
    game_dir: PathBuf,
) -> Reply<bindings::BindingsPayload> {
    state.editable()?;
    let _lock = state.settings_io.lock().unwrap();
    let target = bindings::resolve_path(&bindings_path, &game_dir, &state.base);
    reply(bindings::reset(&target))
}

#[tauri::command]
fn start_process(
    app: AppHandle,
    state: State<'_, Launcher>,
    mut config: Config,
    kind: process::Kind,
    changes: Values,
) -> Reply<()> {
    let _operation = state
        .operations
        .try_lock()
        .map_err(|_| "Runtime installation is in progress".to_owned())?;
    let _settings = state.settings_io.lock().unwrap();
    if !state.runner.busy() {
        reply(versions::refresh(&state.base, &mut config))?;
    }
    reply(state.runner.start(app, &state.base, config, kind, changes))
}

#[tauri::command]
fn stop_process(state: State<'_, Launcher>) -> Reply<()> {
    reply(state.runner.stop())
}

#[tauri::command]
async fn runtime_status(larp_exe: PathBuf) -> Reply<Vec<runtimes::Status>> {
    async_runtime::spawn_blocking(move || {
        let root = process::runtime_dir(&larp_exe).ok();
        runtimes::list(root.as_deref())
    })
    .await
    .map_err(|error| error.to_string())
}

fn runtime_operation(
    state: &Launcher,
    exe: &Path,
    action: impl FnOnce(&Path) -> Result<()>,
) -> Result<Vec<runtimes::Status>> {
    let _operation = state
        .operations
        .try_lock()
        .map_err(|_| anyhow::anyhow!("An installation is already in progress"))?;
    ensure!(
        !state.runner.busy(),
        "Stop the current LARP operation before installing runtimes"
    );
    let root = process::runtime_dir(exe)?;
    action(&root)?;
    Ok(runtimes::list(Some(&root)))
}

#[tauri::command]
async fn install_runtimes(
    app: AppHandle,
    state: State<'_, Launcher>,
    larp_exe: PathBuf,
    id: Option<String>,
) -> Reply<Vec<runtimes::Status>> {
    let state = state.inner().clone();
    async_runtime::spawn_blocking(move || {
        reply(runtime_operation(&state, &larp_exe, |root| {
            runtimes::install(&app, root, id.as_deref())
        }))
    })
    .await
    .map_err(|error| error.to_string())?
}

#[tauri::command]
async fn import_runtime(
    app: AppHandle,
    state: State<'_, Launcher>,
    larp_exe: PathBuf,
    id: String,
    files: Vec<PathBuf>,
) -> Reply<Vec<runtimes::Status>> {
    let state = state.inner().clone();
    async_runtime::spawn_blocking(move || {
        reply(runtime_operation(&state, &larp_exe, |root| {
            runtimes::import(&app, root, &id, &files)
        }))
    })
    .await
    .map_err(|error| error.to_string())?
}

#[tauri::command]
async fn engine_info(larp_exe: PathBuf) -> Reply<engine::Info> {
    blocking(move || {
        let root = process::runtime_dir(&larp_exe).ok();
        engine::info(root.as_deref(), needs_amd_build())
    })
    .await
}

#[tauri::command]
async fn engine_version(larp_exe: PathBuf) -> Option<String> {
    engine::installed(&process::runtime_dir(&larp_exe).ok()?)
}

fn needs_amd_build() -> bool {
    !hardware::detect().is_nvidia()
}

/// Installs into the folder the engine already lies in, or beside the launcher's own files.
#[tauri::command]
async fn install_engine(app: AppHandle, state: State<'_, Launcher>, larp_exe: PathBuf) -> Reply<PathBuf> {
    let state = state.inner().clone();
    blocking(move || {
        state.exclusive(|| {
            let current = process::runtime_dir(&larp_exe)
                .ok()
                .filter(|dir| dir.file_name().is_some_and(|name| name.eq_ignore_ascii_case("engine")))
                .and_then(|dir| dir.parent().map(Path::to_owned));
            let dir = current.unwrap_or_else(|| state.base.join("aura"));
            engine::install(&app, &dir, needs_amd_build())
        })
    })
    .await
}

#[tauri::command]
fn tensor_version(state: State<'_, Launcher>) -> Option<String> {
    versions::current(&state.base)
}

#[tauri::command]
async fn use_tensor(state: State<'_, Launcher>, config: Config) -> Reply<Config> {
    let state = state.inner().clone();
    blocking(move || state.exclusive(|| versions::choose(&state.base, config))).await
}

#[tauri::command]
fn trophies(state: State<'_, Launcher>) -> trophies::Trophies {
    trophies::load(&state.base)
}

/// TENSOR: the saves there are and what is known of the character in them. Only reads.
#[tauri::command]
async fn character(data_dir: PathBuf) -> Reply<character::Character> {
    blocking(move || Ok(character::character(&data_dir))).await
}

/// Async: on Windows a window cannot be made from a command that blocks the main thread.
#[tauri::command]
async fn show_trophy(app: AppHandle, state: State<'_, Launcher>, notice: trophies::Notice) -> Reply<()> {
    reply(trophies::show(&app, state.base.join("webview"), &notice))
}

#[tauri::command]
fn beside_engine(larp_exe: PathBuf) -> config::Paths {
    config::beside_engine(&larp_exe)
}

#[tauri::command]
fn optiscaler_status(larp_exe: PathBuf) -> Reply<optiscaler::Status> {
    reply(process::runtime_dir(&larp_exe).and_then(|root| optiscaler::status(&root)))
}

#[tauri::command]
async fn optiscaler_install(
    app: AppHandle,
    state: State<'_, Launcher>,
    larp_exe: PathBuf,
    proxy: String,
    asi: bool,
    archive: Option<PathBuf>,
) -> Reply<optiscaler::Status> {
    let state = state.inner().clone();
    blocking(move || {
        state.exclusive(|| optiscaler::install(&app, &process::runtime_dir(&larp_exe)?, &proxy, asi, archive.as_deref()))
    })
    .await
}

/// Installs OptiScaler by itself with the launcher's starting settings, once per engine.
#[tauri::command]
async fn optiscaler_setup(app: AppHandle, state: State<'_, Launcher>, larp_exe: PathBuf) -> Reply<bool> {
    let state = state.inner().clone();
    blocking(move || {
        state.exclusive(|| {
            ensure!(!pcsetup::game_running(), "Close the game first");
            optiscaler::setup(&app, &process::runtime_dir(&larp_exe)?)
        })
    })
    .await
}

#[tauri::command]
async fn optiscaler_remove(state: State<'_, Launcher>, larp_exe: PathBuf) -> Reply<optiscaler::Status> {
    let state = state.inner().clone();
    blocking(move || {
        state.exclusive(|| {
            let root = process::runtime_dir(&larp_exe)?;
            optiscaler::uninstall(&root)?;
            optiscaler::status(&root)
        })
    })
    .await
}

#[tauri::command]
fn optiscaler_set(state: State<'_, Launcher>, larp_exe: PathBuf, name: String, value: String) -> Reply<optiscaler::Status> {
    reply(state.exclusive(|| optiscaler::set_option(&process::runtime_dir(&larp_exe)?, &name, &value)))
}

#[tauri::command]
async fn video_memory() -> Reply<boost::VideoMemory> {
    blocking(boost::video_memory).await
}

#[tauri::command]
async fn close_app(name: String) -> Reply<()> {
    blocking(move || boost::close_app(&name)).await
}

#[tauri::command]
fn sessions(state: State<'_, Launcher>) -> extras::Sessions {
    extras::sessions(&state.base)
}

#[tauri::command]
async fn list_saves(data_dir: PathBuf) -> extras::Saves {
    extras::saves(&data_dir)
}

#[tauri::command]
async fn backup_saves(state: State<'_, Launcher>, data_dir: PathBuf) -> Reply<extras::Saves> {
    let state = state.inner().clone();
    blocking(move || {
        state.exclusive(|| extras::backup_saves(&data_dir, false))?;
        Ok(extras::saves(&data_dir))
    })
    .await
}

#[tauri::command]
async fn restore_saves(state: State<'_, Launcher>, data_dir: PathBuf, id: String) -> Reply<extras::Saves> {
    let state = state.inner().clone();
    blocking(move || {
        state.with_saves(pcsetup::game_surely_running, || extras::restore_saves(&data_dir, &id))?;
        Ok(extras::saves(&data_dir))
    })
    .await
}

#[tauri::command]
async fn delete_backup(data_dir: PathBuf, id: String) -> Reply<extras::Saves> {
    blocking(move || {
        extras::delete_backup(&data_dir, &id)?;
        Ok(extras::saves(&data_dir))
    })
    .await
}

#[tauri::command]
fn list_mods(larp_exe: PathBuf) -> Reply<Vec<extras::Mod>> {
    reply(process::runtime_dir(&larp_exe).map(|root| extras::mods(&root)))
}

#[tauri::command]
fn set_mod(state: State<'_, Launcher>, larp_exe: PathBuf, name: String, enabled: bool) -> Reply<Vec<extras::Mod>> {
    reply(state.exclusive(|| {
        let root = process::runtime_dir(&larp_exe)?;
        extras::set_mod(&root, &name, enabled)?;
        Ok(extras::mods(&root))
    }))
}

#[tauri::command]
fn add_mods(state: State<'_, Launcher>, larp_exe: PathBuf, files: Vec<PathBuf>) -> Reply<Vec<extras::Mod>> {
    reply(state.exclusive(|| {
        let root = process::runtime_dir(&larp_exe)?;
        extras::add_mods(&root, &files)?;
        Ok(extras::mods(&root))
    }))
}

/// Links the launcher may open. Only these fixed URLs are accepted.
const LINKS: &[(&str, &str)] = &[
    ("aura", "https://github.com/nogueiraaaabb/aura"),
    ("vodka", "https://github.com/skuza-oss/vodka"),
    ("optiscaler", "https://github.com/optiscaler/OptiScaler"),
    ("nvidia-driver", "https://www.nvidia.com/en-us/geforce/drivers/"),
    ("windows-screen", "ms-settings:display-advanced"),
];

/// The folder the engine runs from (its runtimes, the MFG ini), or the
/// launcher's own folder when it is not chosen yet.
fn runtime_root(state: &Launcher, config: &Config) -> PathBuf {
    process::runtime_dir(&config.paths.larp_exe).unwrap_or_else(|_| state.base.clone())
}

#[tauri::command]
async fn pc_checks(state: State<'_, Launcher>, config: Config, console: String, texture: String) -> Reply<Vec<pcsetup::Check>> {
    let root = runtime_root(&state, &config);
    async_runtime::spawn_blocking(move || pcsetup::run_checks(&config, &root, &console, &texture))
        .await
        .map_err(|error| error.to_string())
}

#[tauri::command]
async fn pc_fix(state: State<'_, Launcher>, config: Config, id: String) -> Reply<String> {
    let root = runtime_root(&state, &config);
    let result = async_runtime::spawn_blocking(move || pcsetup::apply(&id, &config, &root))
        .await
        .map_err(|error| error.to_string())?;
    reply(result)
}

#[tauri::command]
async fn find_saves(data_dir: PathBuf, extra: Option<PathBuf>) -> Vec<pcsetup::SaveSource> {
    pcsetup::find_saves(&data_dir, extra.as_deref())
}

#[tauri::command]
fn import_saves(state: State<'_, Launcher>, source: PathBuf, data_dir: PathBuf) -> Reply<String> {
    // Match start_process's lock order and hold both locks through the swap.
    let _operation = state
        .operations
        .try_lock()
        .map_err(|_| "Another launcher operation is in progress".to_owned())?;
    let _settings = state.settings_io.lock().unwrap();
    if state.runner.busy() {
        return Err("Stop the current operation before importing saves.".into());
    }
    if reply(pcsetup::game_surely_running())? {
        return Err("Close the game before moving saves.".into());
    }
    reply((|| {
        // The saves from before are then among the backups too.
        extras::backup_saves(&data_dir, true)?;
        save_import::import_saves(&source, &data_dir)
    })())
}

fn explorer(target: impl AsRef<std::ffi::OsStr>) -> Result<()> {
    let explorer = std::env::var_os("WINDIR")
        .map(PathBuf::from)
        .context("The Windows folder could not be located")?
        .join("explorer.exe");
    process::command(explorer).arg(target).spawn().context("Opening Explorer")?;
    Ok(())
}

#[tauri::command]
fn open_link(name: String) -> Reply<()> {
    let link = LINKS.iter().find(|(key, _)| *key == name).context("Unknown link");
    reply(link.and_then(|(_, url)| explorer(url)))
}

#[tauri::command]
fn open_folder(state: State<'_, Launcher>, name: String, paths: config::Paths) -> Reply<()> {
    reply((|| {
        let dir = match name.as_str() {
            "logs" => state.base.join("logs"),
            "mods" => extras::mods_dir(&process::runtime_dir(&paths.larp_exe)?),
            "engine" => process::runtime_dir(&paths.larp_exe)?,
            "data" => config::data_dir(&paths.data_dir)?.join(save_import::TITLE),
            "game" => {
                validate_path("gameDir", &paths.game_dir)?;
                paths.game_dir
            }
            _ => anyhow::bail!("Unknown folder"),
        };
        fs::create_dir_all(&dir).with_context(|| format!("Creating {}", dir.display()))?;
        explorer(dir)
    })())
}

/// Closes the launcher and the game with it: the game writes its log through the launcher.
#[tauri::command]
fn quit(app: AppHandle, state: State<'_, Launcher>) {
    let _ = state.runner.stop();
    app.exit(0);
}

#[tauri::command]
async fn update_launcher(app: AppHandle, state: State<'_, Launcher>) -> Reply<Option<String>> {
    let state = state.inner().clone();
    blocking(move || {
        let config = Config::load(&state.base)?;
        updates::check(&config, &state, &app)
    }).await
}

/// Starts the launcher anew, as the version just installed.
#[tauri::command]
fn restart(app: AppHandle, state: State<'_, Launcher>) -> Reply<()> {
    if state.runner.busy() {
        return Err("Close the game first".into());
    }
    app.request_restart();
    Ok(())
}

fn main() {
    tauri::Builder::default()
        .plugin(tauri_plugin_single_instance::init(|app, _, _| {
            // Opened a second time: show the window that is already there.
            if let Some(window) = app.get_webview_window("main") {
                let _ = window.unminimize();
                let _ = window.set_focus();
            }
        }))
        .plugin(tauri_plugin_dialog::init())
        .setup(|app| {
            let portable = std::env::current_exe()
                .ok()
                .and_then(|exe| exe.parent().map(Path::to_owned))
                .filter(|dir| portable_directory(dir));
            let base = if let Some(dir) = portable {
                dir
            } else {
                app.path().app_config_dir()?
            };
            let webview_data = base.join("webview");
            // A launcher that was killed during the game left its power plan on.
            let _ = boost::restore_power(&base);
            fs::create_dir_all(&webview_data)?;
            app.manage(Launcher {
                base,
                operations: Arc::default(),
                settings_io: Arc::default(),
                runner: process::Runner::default(),
            });
            let window = &app.config().app.windows[0];
            // Right after the last launcher closed, its browser still holds the profile for a moment.
            let mut tries = 0;
            while let Err(error) = tauri::WebviewWindowBuilder::from_config(app, window)?
                .data_directory(webview_data.clone())
                .build()
            {
                tries += 1;
                if tries == 20 {
                    return Err(error.into());
                }
                std::thread::sleep(std::time::Duration::from_millis(250));
            }
            Ok(())
        })
        .on_window_event(|window, event| {
            // A stray Alt+F4 must not take the game down: the interface asks first.
            if window.label() == "main"
                && let WindowEvent::CloseRequested { api, .. } = event
                && window.state::<Launcher>().runner.busy()
            {
                api.prevent_close();
                let _ = window.emit("close-requested", ());
            }
        })
        .invoke_handler(tauri::generate_handler![
            bootstrap,
            hardware_info,
            check_path,
            save_config,
            load_settings,
            save_settings,
            load_bindings,
            save_bindings,
            reset_bindings,
            start_process,
            stop_process,
            runtime_status,
            install_runtimes,
            import_runtime,
            engine_info,
            update_launcher,
            restart,
            engine_version,
            install_engine,
            beside_engine,
            tensor_version,
            use_tensor,
            trophies,
            character,
            show_trophy,
            optiscaler_status,
            optiscaler_install,
            optiscaler_setup,
            optiscaler_remove,
            optiscaler_set,
            video_memory,
            close_app,
            sessions,
            list_saves,
            backup_saves,
            restore_saves,
            delete_backup,
            list_mods,
            set_mod,
            add_mods,
            open_folder,
            quit,
            open_link,
            pc_checks,
            pc_fix,
            find_saves,
            import_saves,
        ])
        .run(tauri::generate_context!())
        .expect("TENSOR Launcher failed to start");
}

fn portable_directory(dir: &Path) -> bool {
    dir.join("launcher-config.json").is_file() || dir.join("tensor-portable.txt").is_file()
}

#[test]
fn portable_mode_accepts_a_marker_or_an_existing_configuration() {
    let temp = tempfile::tempdir().unwrap();
    let dir = temp.path();
    assert!(!portable_directory(dir));
    let marker = dir.join("tensor-portable.txt");
    fs::write(&marker, b"").unwrap();
    assert!(portable_directory(dir));
    assert!(!dir.join("launcher-config.json").exists());
    fs::remove_file(&marker).unwrap();
    fs::create_dir(&marker).unwrap();
    assert!(!portable_directory(dir));
    fs::write(dir.join("launcher-config.json"), b"{}").unwrap();
    assert!(portable_directory(dir));
}
