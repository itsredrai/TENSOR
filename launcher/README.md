# TENSOR Launcher

A black and white launcher for the AURA engine: Rust and Tauri 2 behind, React, Tailwind and
Radix (the parts shadcn/ui is made of) in front.

- `src-tauri/src` starts the engine, reads and writes the same `settings.ini` and `bindings.ini`
  as the in-game F10 menu, downloads AURA releases.
- `src/pages` has one file per page. The F10 options are not listed by hand: they come from
  `crates/larp-game/src/settings.rs` of both engines, so a new engine option shows up by itself.
- `versions.rs` puts the TENSOR engine (the folder "TENSOR Engine" beside the exe) next to the
  player's AURA; `trophies.rs` keeps what that engine tells about achievements.

## Build

    npm install
    npx vite build
    cd src-tauri
    cargo build --release

An empty `tensor-portable.txt` beside the exe keeps the launcher's own files in that folder.

## Licence

GPL-3.0-or-later, as the projects it comes from: AURA, VODKA and larp. OptiScaler is a separate
GPL-3.0 project; it is downloaded on request and not part of this source. Geist is under the OFL.
