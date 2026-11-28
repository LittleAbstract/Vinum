# Vinum checkpoint

Last updated: 2026-11-28. Project: `~/Projects/Vinum` (git, latest commit `9466e7f`). License: MIT ("The Vinum authors").

Vinum is a Swift/SwiftUI front-end around Wine for running Windows programs (games and desktop apps) on Apple Silicon Macs. Each program lives in a *bottle* (a Wine prefix plus settings) that picks a Wine *runtime* and a *graphics backend*.

## Status at a glance

- **Works:** the app, CLI, bottles, per-bottle runtimes, runtime downloads, four graphics backends, run logs and the log viewer, Settings with light/dark, and the Licenses page.
- **Games confirmed by the user on screen:**
  - Vagante (32-bit, WineD3D).
  - House of the Dying Sun (32-bit Unity 5.4):
    - CrossOver Wine + WineD3D: playable.
    - DXMT on Direct3D 11: "runs nice".
- **Desktop apps:**
  - Notepad++ 8.9.9.1 and 7-Zip 26.06 install silently and run in the `Apps` bottle.
  - Notepad++ has a cosmetic Wine glitch: its menu bar wraps, and its MDI buttons show as □.
- **D3D11 test sample:** renders on DXVK (blue clear confirmed by the user) and on D3DMetal.

## Environment

- Apple Silicon M3, macOS 27.2.
- Swift 6.4 from the Command Line Tools. Xcode 27.2 is installed, but the build uses SwiftPM.
- Rosetta 2 is installed. Every Wine process runs as `arch -x86_64 <wine>`.
- mingw-w64 (Homebrew, `/opt/homebrew/bin`) builds `samples/d3d11-clear`.
- MacPorts 2.12.7 is installed in `/opt/local`. The user is keeping it for later. The `/opt/macports-wine` overlay is still registered unless the user removed it.
- Game Porting Toolkit 3.0 (Wine 7.7) comes from the cask `gcenx/wine/game-porting-toolkit` and lives at `/Applications/Game Porting Toolkit.app`.

## Data on disk (`~/Library/Application Support/Vinum/`)

| Folder | Contents |
|---|---|
| `Runtimes/11.21-staging` | Gcenx Wine Staging 11.21. Default runtime. |
| `Runtimes/crossover-24.0.7-oss` | Open-source CrossOver Wine 24.0.7 (Wine 9.0, Sikarugir engine) with support dylibs copied in. |
| `Runtimes/crossover-24.0.7-dxmt` | APFS clone of the above, with DXMT 0.80 builtins laid over it. |
| `Graphics/dxvk-1.10.3` | DXVK-macOS 1.10.3 (`x64/`, `x32/`). The app's DXVK folder setting points here. |
| `Downloads/` | Cached runtime archives and the Notepad++/7-Zip installers (`installers/`). |
| `Bottles/<name>/` | `vinum.json`, `prefix/` and `logs/` for each bottle. |

**Bottles:**

| Bottle | Backend | Runtime | Notes |
|---|---|---|---|
| Apps | WineD3D | default | Notepad++, 7-Zip |
| Dying Sun DXMT | DXMT | default (the DXMT runtime) | Best for House of the Dying Sun |
| Dying Sun OSS | WineD3D | crossover-24.0.7-oss | Also works (D3D9 over OpenGL) |
| House of the Dying Sun | DXVK | default | Crashes. This is the original failed bottle. |
| Vagante | WineD3D | default | Works |
| gptk | D3DMetal | default (GPTK) | D3D11 sample |
| test | DXVK | default | D3D11 sample |

## Code layout

```
Package.swift                      VinumCore (lib), vinum (CLI), VinumApp (SwiftUI). No test target.
Sources/VinumCore/
  Bottle.swift                     Bottle (+ optional runtime), Backend enum, BottleStore
  RuntimeManager.swift             runtime discovery, per-bottle resolution, GPTK/DXMT rules
  RuntimeInstaller.swift           RuntimeCatalog + installer (selfContained / wineskinEngine / builtinOverlay)
  WineLauncher.swift               env + extraEnvironment, run (logs, onExit), wineboot, wineserver -k
  GraphicsBackend.swift            backend DLL install/restore, DLL overrides
  RecentPrograms.swift             RecentProgram + RunLog (parse run-log headers, exit status)
  RosettaCheck.swift               Rosetta check/install, VinumError
Sources/vinum/main.swift           CLI (see below) + selftest
Sources/VinumApp/
  VinumApp.swift                   scenes: main window, Settings, Licenses window, menu command
  AppModel.swift                   app state, bottles, running processes, installs, log viewer
  AppSettings.swift                Settings values (UserDefaults vinum.*)
  ContentView.swift                split view, sidebar rows, empty state, banners, sheets
  BottleDetailView.swift           wine-label header, recent programs, settings, files
  SettingsView.swift               General / New bottles / Graphics & runtimes / Advanced
  RuntimesSheet.swift              runtime download list (RuntimeList, RuntimeRows)
  LogViewerSheet.swift             run list + live NSTextView log
  LicensesView.swift               Vinum + third-party licenses
  Theme.swift                      Palette, backend tints, BottleLabel
scripts/make-app.sh                builds build/Vinum.app (icon, LICENSE, ad-hoc signed)
scripts/make-icon.swift            draws Resources/AppIcon-1024.png (grape cluster)
samples/d3d11-clear/               D3D11 test program
```

**CLI:**
- `vinum doctor | selftest | runtimes | install-runtime <id>`
- `vinum bottle create <name> | bottle init <bottle>`
- `vinum runtime <bottle> <id|default>`
- `vinum backend <bottle> <wined3d|dxvk|d3dMetal|dxmt> [--dxvk DIR]`
- `vinum run <bottle> <exe> [args…]`
- `vinum logs <bottle> [lines]`

## Key design rules

- **Runtime choice:**
  - A runtime the bottle names wins.
  - Otherwise D3DMetal uses GPTK's Wine, and DXMT uses `crossover-24.0.7-dxmt`.
  - Everything else uses the newest version-named runtime (folder name starts with a digit), so CrossOver runtimes never become the default by accident.
- **DXMT:**
  - It ships as Wine *builtins*, so it lives in its own runtime: a clone of CrossOver 24 with DXMT laid over it. A runtime counts as DXMT-capable if it has `lib/wine/x86_64-unix/winemetal.so`.
  - Picking DXMT without that runtime downloads it first.
  - Leaving DXMT drops a pinned DXMT runtime.
- **Backend switches:** a switch restores the runtime's builtins, then copies the backend's DLLs. It re-runs `wineboot` if the Wine runtime changes.
- **Environment precedence:** process env, then built-in defaults (`WINEDEBUG=err+all,fixme-all`, `WINEDLLOVERRIDES=mscoree,mshtml=` plus the backend overrides), then the Settings env, then the bottle env. One exception: turning sync off in Settings forces `WINEESYNC`/`WINEMSYNC=0`.
- **Launch:** programs run as `wine <exe> [args]` from the exe's own folder. Each run writes `logs/<yyyyMMdd-HHmmss>-<exe>.log` with a header (bottle, backend, runtime, exe, args) and an `exited with status N` line at the end.
- **Downloads:** every download is checked against the SHA-256 of its GitHub release before it is used. Runtimes are unpacked aside and moved into `Runtimes/` in one step.
- **Toolchain constraint:** the Command Line Tools lack the SwiftUI macro plugin, so the code uses no `@State` or `@AppStorage`. State lives in `ObservableObject`s with `@Published`.

## Verification

- `swift build` passes. `vinum selftest` passes; it covers the bottle round-trip, legacy `vinum.json`, sha256, env precedence and DXMT runtime resolution.
- Runtime installers tested:
  - Wine Staging 11.21 was installed by hand earlier; its catalog entry hasn't been installed through the app yet.
  - CrossOver Wine 24.0.7 (open source) installs through the app's installer from a fresh download, and the result is byte-identical to the hand-made copy.
  - The DXMT runtime installs through the app's installer, and the result is byte-identical to the hand-made copy.
- Tested by clicking through the app with UI scripting:
  - Settings tabs and the Dark/Light switch
  - log viewer
  - run in the correct bottle after switching bottles
  - Stop all
  - new-bottle defaults
  - Licenses window

## Known issues

- **Notepad++ menu bar:** wraps into several rows and shows □ MDI buttons under Wine. This is cosmetic.
- **Running indicator:** only tracks programs started by the current app session. Programs started from the CLI, or before a relaunch, don't show as running.
- **Recent programs:** arguments are stored space-joined in the log header, so an argument that contains spaces is split when re-run.
- **Mouse capture:** games capture the mouse. Cmd-Tab releases it.
- **Wine windows across Spaces:** when the user's terminal is full-screen in another Space, Wine windows shrink while they are off-screen.
- **DXVK 1.10.3:** the repack has no `dxgi.dll`/`d3d9.dll`. Upstream DXVK 2+ needs geometry shaders, which MoltenVK lacks.
- **D3DMetal:** 32-bit games crash on GPTK Wine 7.7 (`alloc_pages_vprot`). Use WineD3D or DXMT instead.
- **Editor noise:** SourceKit reports stale "cannot find …" errors in the editor. Ignore them; `swift build` is the source of truth.
- **Placeholder identity:** git author is "Vinum Developer", and the bundle ID is `com.example.vinum`.

## Next steps (ideas)

1. **Winetricks-style helpers:** vcredist, .NET and core fonts for desktop apps. Fonts may fix the Notepad++ menu glitch.
2. **Finder integration:** test "Open with Vinum" for `.exe`, and pick a bottle on open.
3. **DXVK download:** add DXVK to the download catalog, so the folder doesn't have to be chosen by hand.
4. **App shortcuts:** per-program launchers (a `.app` stub or a Dock shortcut), with icons extracted from the exe.
5. **Run tracking:** track running programs across relaunches (`wineserver` or process scan).
6. **Recent programs:** store launch arguments as JSON in the log header.
7. **Distribution:** a real bundle ID, signing and notarization if Vinum is shared.
8. **Cleanup:** delete the failed `House of the Dying Sun` bottle once DXMT is the keeper. Ask the user first.
