//! The menu's words in English. An option or key not named here goes by its
//! own label and text (`larp_game::settings`, `mnk::CONTROLS`): here are the
//! ones the window has no room for as they are.

use super::lang::{Text, Trouble, Words};

pub(super) const WORDS: Words = Words {
    sections: ["Main", "Picture", "Controls", "Keys", "Experimental"],
    untested: "The game's own settings, effect not verified.\n\
        Some change nothing, some can spoil the picture.\n\
        Where there is no value, the game has its own.",
    options: OPTIONS,
    controls: CONTROLS,
    rows: ROWS,
    value,
    own: "As in the game",
    auto: "Auto",
    own_now: "Now {} in the game.",
    auto_now: "Now {}.",

    press_enter: "Press {}",
    press_key: "Press a key",
    instead: "In place of {}.",
    no_key: "None",
    first_key: "At first it was {}.",
    not_there: "Not available",
    sure: "Sure?",
    sure_lead: "Press {} again.",
    done: "Done",
    failed: "Failed",

    fixed: "Set in the launcher.",
    waits: "waits for a restart",
    waits_lead: "Waits for a restart of the game.",
    waits_now: "Waits for a restart, now {}.",
    restart: "Applies after a restart of the game.",
    broken: "On, but not working.",
    no_rays: "Rays are off, so low is used. Your choice is kept.",
    trouble,
    most_generated: "No more than {} works here.",
    little_memory: "Stutters with {}\u{a0}GB of video memory.",
    sizes: "The game draws {}, stretched to {}. A lower mode gives more FPS and a softer picture.",

    keys_off: ["Mouse and keyboard are off.", "bindings.ini has Enabled=0 or a mistake."],
    not_saved: ["Not saved.", "bindings.ini was not written. The log says why."],
    controls_reset: "Keys and mouse are as at first.",
    exported,
    exported_to: "The file is {} in the folder {}.",
    imported,
    skipped: "Lines left out: {}.",
    keys_not_imported: ["The file's keys did not fit.", "They stay as they were."],
    no_file: "There is no file with settings.",
    no_file_about: "Put {} into the folder {}.",
    not_written: "The file was not written.",
    disk_full: "The disk is full. Make room and press {} again.",
    denied: "Windows does not let it be written. Check the folder and press {} again.",

    choose: "choose",
    change: "change",
    run: "run",
    section: "section",
    close: "close",
    cancel: "cancel",
    clear: "clear the key",
};

fn both(settings: usize, keys: usize) -> String {
    let many = if settings == 1 { "" } else { "s" };
    format!("{settings}\u{a0}setting{many}{}", if keys == 0 { "" } else { " and the keys" })
}

fn exported(settings: usize, keys: usize) -> String {
    format!("Saved {}.", both(settings, keys))
}

fn imported(settings: usize, keys: usize) -> String {
    format!("Loaded {}.", both(settings, keys))
}

fn trouble(trouble: Trouble) -> &'static str {
    match trouble {
        Trouble::NoUpscaler => "It did not start here, TENSOR's upscaler runs in its place.",
        Trouble::NoNative => "This mode is not available here, Quality is used.",
        Trouble::NoReflex => "It needs an NVIDIA card and a recent driver.",
        Trouble::ReflexPaused => "Paused while XeSS generates frames.",
        Trouble::NoFrameGeneration => "It does not start with this card and driver. Choose TENSOR under Frame generator: it runs on any card.",
        Trouble::NoDlssFrames => "DLSS makes frames only on RTX 40 and 50, and starts with the game. On another card choose TENSOR under Frame generator.",
        Trouble::OldDriver => "The NVIDIA driver is too old for it. Update it, or choose TENSOR under Frame generator.",
        Trouble::NoGpuScheduling => "Hardware-accelerated GPU scheduling is off in Windows. Turn it on, or choose TENSOR under Frame generator.",
        Trouble::FromTheStart => "Another generator has the window now. Restart the game, and this one starts.",
        Trouble::OptiScalerGenerates => "OptiScaler's own generator has the window. Set FG Output to No FG there, save, and restart the game.",
        Trouble::GeneratorStopped => "It stopped after several errors. Restart the game, or choose another one under Frame generator.",
        Trouble::NeedsUpscaler => "It needs an upscaler: DLSS, FSR, XeSS or TENSOR.",
        Trouble::NoSharpening => "The filter did not start. Try another upscaler.",
        Trouble::NoRayReconstruction => "It needs an RTX card and nvngx_dlssd.dll.",
        Trouble::HdrOff => "HDR is off in Windows. Turn it on in the display settings.",
        Trouble::ThisBuild => "It does not work with this version of the game.",
    }
}

/// A value's text as the menu writes it.
fn value(text: &str) -> String {
    match text {
        "dlss" | "fsr" | "rcas" | "cas" | "tensor" => return text.to_uppercase(),
        "xess" => return "XeSS".to_owned(),
        "taau" => return "The game's (TAAU)".to_owned(),
        "stock" => return "As in the game".to_owned(),
        "holda" => return "Hold A".to_owned(),
        "tap" => return "Tap A".to_owned(),
        "click" => return "Click the stick".to_owned(),
        "hold" => return "Hold the stick".to_owned(),
        "playstation" => return "PlayStation".to_owned(),
        _ => {}
    }
    // A key without a name: "0xE2".
    if text.starts_with("0x") {
        return text.to_owned();
    }
    if text.starts_with(|c: char| c.is_ascii_digit()) && !text.contains(' ') {
        return text.replace('x', "×");
    }
    let mut letters = text.chars();
    letters.next().map_or(String::new(), |first| first.to_uppercase().chain(letters).collect())
}

const ROWS: &[Text] = &[
    ("AimSensitivity", "Aim sensitivity", "How fast the mouse moves the aim. The keys [ and ] change it while playing."),
    ("Sensitivity", "Mouse in the wheel and hotwiring", "How fast the mouse moves the choice in the weapon wheel and the pick when hotwiring."),
    ("InvertY", "Invert vertical look", "Mouse forward looks down, as in a plane."),
    ("SprintMode", "Sprint mode", "How the game takes the sprint key held down. If the hero runs slowly, try another."),
    ("KeyboardDriving", "Keyboard driving", "W and S are gas and brake, Space is the handbrake. F5 switches it while playing."),
    ("VehicleAutoCenter", "Camera return in vehicles", "Auto puts the camera behind the car after 1.5 seconds. F8 switches it while playing."),
    ("NativeActions", "Keys as on PC", "Keys of their own for headlights, grenades, the shoulder and diving."),
    ("WheelWeaponSwitch", "Wheel switches weapons", "The mouse wheel goes through the weapons. On the map and in menus it works as usual."),
    ("PromptStyle", "Button prompts", "What the prompts show: keys, Xbox or PlayStation."),
    ("Reset", "Reset controls", "Puts every key and sensitivity back as it was at first."),
    ("Export", "Save settings to a file", "Writes this menu and the keys to a file, to move them or to give them to a friend."),
    ("Import", "Load settings from a file", "Takes this menu and the keys from the file. The present settings are replaced."),
];

const CONTROLS: &[Text] = &[
    ("MoveUp", "Forward / gas", "Walk forward, in a car the gas."),
    ("MoveDown", "Back / brake", "Walk back, in a car the brake and reverse."),
    ("MoveLeft", "Left", "Step left, in a car steer left."),
    ("MoveRight", "Right", "Step right, in a car steer right."),
    ("Sprint", "Sprint", "Run, and swim fast."),
    ("RT", "Fire", "Shoot, in a plane more thrust."),
    ("LT", "Aim", "Aim, in a plane less thrust."),
    ("A", "Confirm", "Choose in menus, jog on foot."),
    ("B", "Reload / cancel", "Reload, in menus a step back."),
    ("X", "Jump / melee", "Jump, climb, hit."),
    ("Y", "Get in / out", "Get into a car and out of it."),
    ("LB", "Weapon wheel", "Hold it to choose a weapon."),
    ("RB", "Cover", "Take cover, from a car fire."),
    ("LS", "Crouch / horn", "Crouch, in a car the horn."),
    ("RS", "Look behind", "Look back while you hold it."),
    ("Focus", "Focus", "The hero's special ability."),
    ("Menu", "Pause", "The game's menu."),
    ("View", "Camera / map", "Changes the camera, in a plane opens the map."),
    ("DpadUp", "Phone", "Take out the phone."),
    ("DpadDown", "Quick menu", "Hold it to open the quick menu: markers, camera."),
    ("DpadLeft", "Vehicle menu", "Opens the menu of the car you are in."),
    ("DpadRight", "Interact", "Talk, pick up, open."),
    ("Handbrake", "Handbrake", "The car's handbrake."),
    ("AircraftYawLeft", "Plane, nose left", "Turns the nose left."),
    ("AircraftYawRight", "Plane, nose right", "Turns the nose right."),
    ("Headlights", "Headlights", "Turns the headlights on and off."),
    ("QuickThrow", "Throw / detonate", "Throw a grenade, set off a charge."),
    ("SwitchShoulder", "Switch shoulder", "The camera over the other shoulder while aiming."),
    ("Dive", "Dive", "Go under water."),
    ("VehicleAim", "Aim from a vehicle", "Aim from a car or boat without braking."),
    ("RightStickMouse", "Mouse as the right stick", "Hold it to move the stick with the mouse: when hotwiring, picking locks and fishing."),
    ("LookUp", "Right stick up", "For hotwiring without the mouse."),
    ("LookDown", "Right stick down", "For hotwiring without the mouse."),
    ("LookLeft", "Right stick left", "For hotwiring without the mouse."),
    ("LookRight", "Right stick right", "For hotwiring without the mouse."),
];

const OPTIONS: &[Text] = &[
    ("resolution", "Resolution", "The size of the picture on the screen."),
    ("display_mode", "Window mode", "Borderless fills the whole screen. Alt+Enter switches it while playing."),
    ("hdr", "HDR", "Brighter light and deeper shadows, on an HDR display."),
    ("frame_rate", "Frame-rate cap", "The most real frames a second, generated ones come on top. With a cap it runs more evenly."),
    ("upscaler", "Upscaler", "Stretches a small picture to the screen. DLSS needs an RTX card, TENSOR is the lightest."),
    ("upscaler_mode", "Upscaler mode", "How much smaller than the screen the game draws. A lower mode gives more FPS."),
    ("upscaler_sharpening", "Sharpness", "Brings out edges after upscaling. Too much of it leaves halos."),
    ("upscaler_sharpener", "Sharpening filter", "RCAS is gentler and does not raise noise. CAS brings out fine detail more."),
    ("ray_reconstruction", "Ray Reconstruction", "DLSS cleans noise from ray-traced reflections and shadows. Needs an RTX card."),
    ("frame_generation", "Frame generation", "Draws frames between the real ones. Needs an upscaler."),
    ("frame_generator", "Frame generator", "DLSS for RTX 40 and 50 only, FSR for any card, TENSOR for weak ones. XeSS starts after a restart of the game."),
    ("reflex", "NVIDIA Reflex", "The picture answers the mouse sooner. Hardly changes the FPS."),
    ("frame_warp", "Reflex 2 Frame Warp", "Corrects a finished frame by the last move of the mouse."),
    ("texture_detail", "Textures", "How sharp surfaces are. A lower level needs less video memory."),
    ("depth_of_field", "Depth of field", "Blurs what is out of focus: in cutscenes and when aiming."),
    ("first_person", "First-person view", "The camera looks through the hero's eyes. F7 switches it while playing."),
    ("vignette", "Vignette", "Darkens the corners of the picture."),
    ("aim_vignette", "Aim and speed vignette", "Darkens the edges when you aim or go fast."),
    ("dark_edges", "Dark screen edges", "Without them squares can show at the edges."),
    ("heat_haze", "Heat haze", "The air shimmers over hot asphalt."),
    ("draw_scale", "Draw distance", "How far grass and small objects are seen. A shorter distance is less work for the processor."),
    ("crowd_density", "Pedestrians", "How many people are in the streets. Fewer people are less work for the processor."),
    ("traffic_density", "Traffic", "How many cars are on the roads and parked. Fewer cars are less work for the processor."),
    ("scaling_mode", "Render scale", "The game itself draws smaller than the screen. A smaller part gives more FPS."),
    ("taa", "Anti-aliasing", "Takes the steps off the edges of objects. 0 turns it off."),
    ("motion_blur", "Motion blur", "Smears the picture when the camera turns or a car speeds up."),
    ("motion_blur_limit", "Motion blur limit", "No trail gets longer than this."),
    ("motion_blur_scale", "Motion blur strength", "How much movement is smeared."),
    ("gamma", "Gamma", "The brightness of dark places. A larger number gives lighter shadows."),
    ("sync_interval", "Sync interval", "The screen refreshes a frame lasts. Has no effect while a frame-rate cap is set."),
    ("desired_fps", "Desired frame rate", "The game keeps it beside the cap. It seems to change nothing."),
    ("graphics_quality_preset", "Graphics quality preset", "The number of the game's own preset. It seems to change nothing."),
    ("subsurface_scatter_quality", "Skin in the light", "How light spreads inside skin."),
    ("tessellation", "Tessellation", "Fine relief of surfaces."),
    ("texture_quality", "Texture quality", "It seems to change nothing. Textures are set under Main."),
    ("async_compute_enabled", "Asynchronous compute", "Part of the work runs beside the drawing."),
    ("bvh_quality", "Ray precision", "How exact the shapes are that rays meet."),
    ("decal_quality", "Marks and signs", "Marks, stains and writing on walls."),
    ("decoration_resolution_shift", "Decoration texture reduction", "1 halves them, 2 makes them a quarter."),
    ("directional_screen_space_shadow_quality", "Small sun shadows", "Shadows close by: from grass, stones, folds."),
    ("max_tex_upgrades_per_frame", "Texture upgrades a frame", "How many textures can get sharper in one frame."),
    ("texture_streaming_quality", "Texture loading", "How the game loads textures as you go."),
    ("lens_flares_screen_res_div_exponent", "Lens flare reduction", "1 halves them, 2 makes them a quarter."),
    ("ped_prop_max_texture_quality", "Hat and bag texture limit", "The sharpest textures of hats, glasses and bags."),
    ("pom_quality", "Depth on flat walls", "Makes flat walls look as if they had depth."),
    ("sharpen_intensity", "Second sharpening", "Apart from the upscaler's. It seems to change nothing."),
    ("ssro_sample_count", "Reflection and shade precision", "How many times each point is checked."),
    ("transfer_queues_enabled", "Background texture loading", "Textures load without holding up the frame."),
    ("tree_tessellation_enabled", "Tree tessellation", "Smooths trunks and branches."),
    ("imposter_quality", "Distant objects", "Flat copies of things far away."),
    ("vehicle_lod_bias", "Distant car detail", "Moves the distance at which cars get coarser."),
    ("volumetrics_raymarch_resolution_unclamped", "Fog at full resolution", "Fog and light shafts at the picture's full size."),
    ("water_reflection_ssr", "Screen reflections on water", "Water mirrors what is on the screen."),
    ("world_height_shadow_quality", "Hill and mountain shadows", "How detailed the shadows far away are."),
    ("map_msaa", "Map anti-aliasing", "Takes the steps off the map's lines."),
    ("vrs_enabled", "Coarser where it matters less", "Parts of the frame you do not look at are drawn faster."),
    ("timecycle_quality", "Time-of-day quality", "The sky and the light through the day."),
    ("manual_mip_bias", "Distant texture sharpness", "Below 0 textures are sharper, above 0 softer."),
];
