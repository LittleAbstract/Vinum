# Vinum

Vinum runs Windows programs, games as well as desktop apps, on Apple Silicon Macs. It is a native SwiftUI app and command-line tool built around [Wine](https://www.winehq.org).

## Download

**[Download Vinum for Mac (.dmg)](https://github.com/LittleAbstract/Vinum/releases/latest)**: free, for Apple Silicon Macs on macOS 13 or later.

Open the .dmg and drag Vinum into Applications. This build isn't notarized by Apple yet, so the first time you open it macOS says it can't verify the app. Click **Done**, then go to **System Settings → Privacy & Security** and click **Open Anyway**. You only need to do this once.

![Vinum's main window, listing five bottles with their graphics backends and Wine runtimes](docs/screenshots/main-window.png)

![Notepad++, a Windows app, running in its own Mac window through Vinum](docs/screenshots/notepad-plus-plus.png)

Each program lives in a **bottle**: a Wine prefix with its own settings. A bottle picks a Wine **runtime** and a **graphics backend**:

| Backend | What it does |
|---|---|
| WineD3D | Wine's own Direct3D-to-OpenGL translation. Works with the most programs, including 32-bit games. |
| DXVK | Direct3D 9-11 to Vulkan, which MoltenVK then runs on Metal. |
| D3DMetal | Apple's Direct3D-to-Metal layer from the Game Porting Toolkit. |
| DXMT | Direct3D 11 straight to Metal. |

Vinum downloads runtimes, DXVK, DXMT and helpers such as core fonts, Visual C++ and Wine Mono for you. It checks every download against a pinned SHA-256 before using it.

## How Vinum differs from Parallels Desktop

Parallels runs a complete copy of Windows in a virtual machine. Vinum runs no Windows at all: Wine translates each program's Windows API calls into macOS calls, so the program runs as an ordinary Mac process.

| | Vinum | Parallels Desktop |
|---|---|---|
| Approach | Compatibility layer (Wine). Windows programs run directly on macOS. | Virtual machine running a full copy of Windows 11 for ARM. |
| Windows license | Not needed. | Required. |
| Cost | Free and open source (MIT). | Paid subscription. |
| Overhead | Only the program and a small Wine server. Nothing to boot, and no RAM or disk set aside for a guest OS. | A whole operating system: gigabytes of disk, a fixed RAM allocation, and a boot before anything runs. |
| x86 programs | Run through Rosetta 2, Apple's own translator. | Run through Windows' x86 emulation inside the VM. |
| Graphics | Your choice of four backends per bottle, including Apple's D3DMetal and DXMT, which go straight to Metal. | Parallels' virtual GPU. |
| Windows and files | Each program gets its own Mac window, with a Dock icon, Cmd-Tab and Finder "Open With". Programs can be saved as Mac app shortcuts. Bottles are plain folders on your Mac. | Programs live in a separate Windows desktop (Coherence mode can blend them in). Files cross a shared-folder boundary. |
| Compatibility | Whatever Wine supports. Many games and apps run well, but some don't. | Nearly anything that runs on Windows 11 for ARM. |

**Choose Parallels when** you need a full Windows install: kernel-level anti-cheat, drivers, Windows-only development tools, or software that Wine can't run.

**Choose Vinum when** you want a particular program or game to run with as little overhead as possible, without buying Windows or managing a VM.

## Requirements

- An Apple Silicon Mac with macOS 13 or later. Development and testing use macOS 27.
- Rosetta 2. Vinum offers to install it if it's missing.
- Swift 5.9 or later to build it (the Command Line Tools are enough).
- For D3DMetal: Apple's [Game Porting Toolkit](https://developer.apple.com/games/game-porting-toolkit/), installed at `/Applications/Game Porting Toolkit.app`.

## Building

```sh
swift build                 # library, CLI and app
scripts/make-app.sh         # packages build/Vinum.app
```

See [`scripts/README.md`](scripts/README.md) for the bundle id, signing and notarization settings.

## Command line

```sh
vinum doctor                          # check Rosetta, the Wine runtime and settings
vinum bottle create Games
vinum backend Games dxmt              # wined3d | dxvk | d3dMetal | dxmt
vinum run Games ~/Downloads/setup.exe
vinum status                          # what is running
vinum logs Games
vinum shortcut Games ~/Library/Application\ Support/Vinum/Bottles/Games/prefix/drive_c/Game/game.exe
                                      # makes a Mac app in ~/Applications/Vinum
```

Run `vinum` with no arguments for usage. `vinum helpers <bottle>` and `vinum helper <bottle> <id>` install fonts, Visual C++ and Wine Mono.

## License

MIT. See [LICENSE](LICENSE). Wine, DXVK, DXMT, the Game Porting Toolkit and the helpers keep their own licenses; the app's Licenses window lists them.
