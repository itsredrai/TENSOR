# TENSOR

**English** | [Русский](README.ru.md)

A launcher and an engine that run your own copy of the game on Windows, made with weak graphics cards in mind:
a GTX 1650 with 4 GB and the like.

- An upscaler and a frame generator (2x to 6x) of its own. They work on any graphics card.
- F10 in the game opens all the settings, the same ones as in the launcher. F9 shows the frame counter.
- The launcher checks for new versions and installs them.

**There are no game files here.** You need your own copy. The project is not affiliated with Rockstar Games,
Take-Two, Microsoft or Sony.

## Install

Download `TENSOR-<version>.zip` from [Releases](../../releases/latest), unpack all of it and start
`TENSOR Launcher.exe`.

## Build

You need Windows, Visual Studio with C++ and the Windows SDK, Rust and Node.js 24.

```powershell
cd launcher
npm ci
npx vite build
cd src-tauri
cargo +stable build --release
cd ..\..
$env:RUSTFLAGS = '-C target-cpu=x86-64-v3'
cargo build --release -p larp --target x86_64-pc-windows-msvc
```
