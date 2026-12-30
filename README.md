# TENSOR

**English** | [Русский](README.ru.md)

A launcher and an engine that run your own copy of the game on Windows. Made for weak graphics cards:
it is built and tested on a GTX 1650 with 4 GB.

![The launcher's home page](docs/en/home.jpg)

> There are **no game files** here. You need your own copy. The project is not affiliated with Rockstar Games,
> Take-Two, Microsoft or Sony.

## Features

| Feature | What it does |
|---|---|
| **TENSOR upscaler** | The game is drawn smaller and brought up to your resolution. Lighter than FSR, no RTX card needed |
| **TENSOR frame generation** | 2x to 6x, no RTX card needed. On a 60 Hz screen 3x is enough. Shadows and moving cars are handled separately |
| **Made for 4 GB** | Less card memory used and less traffic between the card and the PC |
| **F10 in the game** | All the settings over the game. What you change there shows in the launcher too, and the other way round |
| **F9 in the game** | Real FPS in large figures, frames on the screen beside them. Press again for the details |
| **Shaders ahead of time** | "Prepare shaders" makes the shaders of the whole map before you play, so that they do not stop the game on the road. Takes about 12 GB of disk |
| **For my PC** | A page that looks at your card, processor, memory and screen and picks the settings: smoother, balanced or a better picture. Nothing changes until you press Apply |
| **Ready profiles** | From "Most FPS" to "As on PS5" |
| **Saves** | Finds your progress in other launchers and brings it over. The old saves stay where they are |
| **Trophies** | The launcher shows what you have earned |
| **Updates** | "Check for updates" downloads a new version and installs it. Only signed ones are accepted |

![The F10 menu](docs/en/f10.png)

| Graphics | Trophies |
|---|---|
| ![Graphics](docs/en/graphics.png) | ![Trophies](docs/en/trophies.png) |

## What you need

- Windows 10 or 11, 64-bit.
- A card with mesh shaders (DirectX 12 Ultimate): GTX 16, RTX 20 or newer. An RX 6000 or newer has them too, but AMD and
  Intel cards have not been tested.
- The RX 400, RX 500, Vega, RX 5000 and GTX 10 series and older **do not work yet**: they have no mesh shaders.
- A processor with AVX2.
- 32 GB of RAM and pagefile together, or the game may crash.

## Install

1. Download `TENSOR-<version>.zip` from [Releases](../../releases/latest) and unpack all of it into any folder.
2. Start `TENSOR Launcher.exe`. Windows may warn about an unknown publisher: the program has no certificate.
3. Wait while the engine's libraries are downloaded, about 290 MB, once.
4. Point the launcher to the folder with your game and press Play. The first start is slow: shaders are built
   for your card.

**Few FPS?** Close the browser and Discord, they take the card's memory. Then open Graphics > For my PC and choose
"Smoothness". Water and waves move only in real frames, so watch the large figure in F9.

## Contact

Telegram: [@unknwnyoshi](https://t.me/unknwnyoshi)

## Build

You need Visual Studio with C++, the Windows SDK, Rust and Node.js 24.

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

<sub>GPL-3.0-or-later. Based on [AURA](https://github.com/nogueiraaaabb/aura), VODKA and larp: see [NOTICE.txt](NOTICE.txt).</sub>
