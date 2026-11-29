# Vinum checkpoint

Last updated: 2026-11-29. Project: `~/Projects/Vinum` (git; see `git log` for the latest commit). License: MIT ("The Vinum authors").

Vinum is a Swift/SwiftUI front-end around Wine for running Windows programs (games and desktop apps) on Apple Silicon Macs. Each program lives in a *bottle* (a Wine prefix plus settings) that picks a Wine *runtime* and a *graphics backend*.

## Where we left off (2026-11-29)

- All work is committed; the working tree is clean. `swift build` has no warnings and `vinum selftest` passes.
- `build/Vinum.app` is current and registered with LaunchServices. Vinum is not running.
- **Open item: Vorssaint.** `com.example.vinum` was added to Vorssaint's saved Auto Quit exceptions (`defaults write com.vorssaint.utils autoQuitExceptions -array-add com.example.vinum`). It does not take effect until Vorssaint restarts: it keeps the list in memory, and an idle Vinum was still quit after closing its window. The user will quit and reopen Vorssaint. Vorssaint may write its old list back before then. The original list (Finder, Phone, Music) is backed up at `<scratchpad>/uicheck/vorssaint-autoQuitExceptions.backup.txt`; that scratch folder may be cleared on reboot.
- Distribution is on hold at the user's request.

## Status at a glance

- **Works:** the app, CLI, bottles, per-bottle runtimes, runtime downloads, four graphics backends, run logs and the log viewer, Settings with light/dark, and the Licenses page.
- **Added 2026-11-29 (next ideas 1-6):**
  - DXVK is in the download catalog and is fetched automatically the first time a bottle picks DXVK.
  - Run logs store exact arguments (`args-json:`), plus the pid and start time of each run.
  - Running programs are tracked across app relaunches and CLI runs (`vinum status`).
  - Finder "Open With > Vinum" for `.exe`/`.msi` asks which bottle to use. `.msi` runs through `msiexec /i`.
  - Programs show their real icons. "Create shortcut" makes `~/Applications/Vinum/<program>.app`.
  - Helpers: core fonts, Tahoma, Visual C++ 2015-2022 (14.44), Wine Mono 11.3.0.
  - Shortcuts run with the app's Settings (log level, esync/msync).
  - Bundle id, signing identity and notarization are build settings (`make-app.sh`, `notarize.sh`).
  - One main window that never quits Vinum when closed. Any quit asks first while a download, helper install or bottle setup runs.
- **Games confirmed by the user on screen:**
  - Vagante (32-bit, WineD3D).
  - House of the Dying Sun (32-bit Unity 5.4):
    - CrossOver Wine + WineD3D: playable.
    - DXMT on Direct3D 11: "runs nice".
- **Desktop apps:**
  - Notepad++ 8.9.9.1 and 7-Zip 26.06 install silently and run in the `Apps` bottle.
  - The Apps bottle has the corefonts and Tahoma helpers. Notepad++'s menu bar now fits on one row (see Known issues).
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
| `Graphics/dxvk-1.10.3` | DXVK-macOS 1.10.3 repack (`x64/`, `x32/`). Also the catalog entry `dxvk-1.10.3`; a fresh install of it is byte-identical. |
| `Downloads/` | Cached runtime archives, helper downloads (`helpers/<id>/`) and the Notepad++/7-Zip installers (`installers/`). |
| `Bottles/<name>/` | `vinum.json`, `prefix/` and `logs/` for each bottle. |

**Bottles:**

| Bottle | Backend | Runtime | Notes |
|---|---|---|---|
| Apps | WineD3D | default | Notepad++, 7-Zip. Helpers: corefonts, tahoma. |
| Dying Sun DXMT | DXMT | default (the DXMT runtime) | Best for House of the Dying Sun |
| Vagante | WineD3D | default | Works |
| gptk | D3DMetal | default (GPTK) | D3D11 sample |
| test | DXVK | default | D3D11 sample |

The "Dying Sun OSS" and "House of the Dying Sun" bottles were removed on 2026-11-28 (after the previous checkpoint).

**Shortcuts:** `~/Applications/Vinum/notepad++.app` (Apps bottle).

## Code layout

```
Package.swift                      VinumCore (lib), vinum (CLI), VinumApp (SwiftUI). No test target.
Sources/VinumCore/
  Bottle.swift                     Bottle (+ optional runtime, installedHelpers), Backend enum, BottleStore
  RuntimeManager.swift             runtime discovery, per-bottle resolution, GPTK/DXMT rules
  RuntimeInstaller.swift           RuntimeCatalog (+ DXVK graphics pack) + installer
  Download.swift                   download + SHA-256 check, shared by all installers
  WineLauncher.swift               env + extraEnvironment, run (logs, pid header, onExit), wineboot, wineserver -k/-w
  GraphicsBackend.swift            backend DLL install/restore, DLL overrides
  RecentPrograms.swift             RunLogHeader (write/parse), RecentProgram, RunLog
  RunTracking.swift                ProcessCheck (pid + start time), RunLog.state(), WineServerProbe
  PEIcon.swift                     exe icon resources -> .ico / CGImage / .icns
  Shortcut.swift                   ShortcutSpec + ShortcutMaker (~/Applications/Vinum stubs)
  Helpers.swift                    HelperCatalog + HelperInstaller (fonts, Visual C++, Wine Mono)
  RosettaCheck.swift               Rosetta check/install, VinumError
Sources/vinum/main.swift           CLI (see below) + selftest
Sources/VinumApp/
  VinumApp.swift                   scenes: main window, Settings, Licenses window, menu command
  AppModel.swift                   app state, bottles, running processes, installs, log viewer
  AppSettings.swift                Settings values (UserDefaults vinum.*)
  ContentView.swift                split view, sidebar rows, empty state, banners, sheets
  NewBottleSheet.swift             new-bottle sheet
  OpenFiles.swift                  AppDelegate (Finder open), OpenQueue, Open sheet, program icons, shortcuts
  BottleDetailView.swift           wine-label header, recent programs, settings, helpers, files
  SettingsView.swift               General / New bottles / Graphics & runtimes / Advanced
  RuntimesSheet.swift              runtime download list (RuntimeList, RuntimeRows)
  LogViewerSheet.swift             run list + live NSTextView log
  LicensesView.swift               Vinum + third-party licenses
  Theme.swift                      Palette, backend tints, BottleLabel
scripts/make-app.sh                builds build/Vinum.app (icon, LICENSE, CLI in Contents/Helpers, ad-hoc signed)
scripts/make-icon.swift            draws Resources/AppIcon-1024.png (grape cluster)
samples/d3d11-clear/               D3D11 test program
```

**CLI:**
- `vinum doctor | selftest | runtimes | install-runtime <id>` (DXVK: `install-runtime dxvk-1.10.3`)
- `vinum bottle create <name> | bottle init <bottle>`
- `vinum runtime <bottle> <id|default>`
- `vinum backend <bottle> <wined3d|dxvk|d3dMetal|dxmt> [--dxvk DIR]` (without `--dxvk`, uses or downloads the catalog DXVK)
- `vinum run <bottle> <exe|msi> [args…]`
- `vinum logs <bottle> [lines]` | `vinum status [bottle]`
- `vinum helpers [bottle]` | `vinum helper <bottle> <id>`
- `vinum shortcut <bottle> <exe> [args…]` | `vinum launch <shortcut.json>` (what shortcuts run)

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
- **Launch:** programs run as `wine <exe> [args]` (an `.msi` as `wine msiexec /i <msi>`) from the exe's own folder. Each run writes `logs/<yyyyMMdd-HHmmss>-<exe>.log` with a `RunLogHeader` (bottle, backend, runtime, exe, `args` space-joined for old readers, exact `args-json`, `pid`, `pidstart`) and an `exited with status N` line at the end. The header is written after the process starts; output waits on a suspended queue so it always follows the header.
- **Run tracking:** a run is live when its log has no exit line and its pid is alive with the same start time (guards against pid reuse). A dead pid with no exit line is "ended, status unknown"; older logs without a pid are "unknown". The app polls every 2 s off the main thread. `WineServerProbe` detects a prefix's wineserver from the write lock it holds on `/tmp/.wine-<uid>/server-<dev hex>-<inode hex>/lock`, without starting Wine ("Wine active").
- **Finder open:** `AppDelegate.application(_:open:)` queues files in `OpenQueue` until the model is ready (cold launch) and shows the main window, which the sheet needs. Both scenes use `.handlesExternalEvents(matching: [])`, or SwiftUI opens a window (it picked the Licenses window) for each event.
- **Main window:** a single `Window("Vinum", id: "main")` scene, so shared sheets show once (with a `WindowGroup`, a second window showed the Open sheet too). `AppDelegate`: `applicationShouldTerminateAfterLastWindowClosed` → false; `applicationShouldHandleReopen` and file opens call `showMainWindow()` (existing window, else SwiftUI's Window ▸ Vinum command); `applicationShouldTerminate` asks "Keep Running / Quit Anyway" while `AppModel.workInProgress` is set.
- **Shortcuts:** a stub app is a shell script that `exec`s `Vinum.app/Contents/Helpers/vinum launch Resources/shortcut.json` (falls back to finding Vinum.app by bundle id). `LSUIElement`, so no Dock bounce. Bundle id `<app id>.shortcut.<hash>`. `vinum launch` applies the app's Settings (log level, esync/msync) via `LaunchSettings`, read from the app's preferences domain.
- **Identity:** `AppIdentity.appBundleID` is the app's id; the bundled CLI reads it from the enclosing `Info.plist`, a `swift build` CLI uses the placeholder. `vinum doctor` prints the id and the Settings env. After an id change, the app copies `vinum.*` preferences from `com.example.vinum` once (`vinum.migratedFromPlaceholder`).
- **Helpers:** every file is pinned (URL + SHA-256). Fonts: `/usr/bin/tar` extracts the CAB `.exe`s, files are lowercased into `C:\windows\Fonts` and registered with one `regedit /S` import. Visual C++: the installer skips Wine's builtin msvcp140 etc. (they report a newer version), so the DLLs are copied out of the Burn bundle's payload CAB (`<dll>.dll_amd64` / `_x86`) and set to `native,builtin`, as winetricks does. Wine Mono: `msiexec /i … /qn`; such bottles drop `mscoree` from the default override.
- **Downloads:** every download is checked against the SHA-256 of its GitHub release before it is used. Runtimes are unpacked aside and moved into `Runtimes/` in one step.
- **Toolchain constraint:** the Command Line Tools lack the SwiftUI macro plugin, so the code uses no `@State` or `@AppStorage`. State lives in `ObservableObject`s with `@Published`.

## Verification

- `swift build` passes with no warnings. `vinum selftest` passes (≈60 checks). Besides the earlier checks (bottle round-trip, legacy `vinum.json`, sha256, env precedence, DXMT resolution) it covers: catalog sanity, DXVK detection, header round-trip and old headers, run states and pid reuse, shortcut stubs, helper catalog and the Wine Mono override, and PE icon parsing on a synthetic PE (including truncated input).
- Tested on 2026-11-29:
  - **DXVK:** a fresh install into a scratch home (`CFFIXED_USER_HOME=<dir>` redirects Application Support, a handy test trick) is byte-identical to the hand-installed folder.
  - **Run tracking:** `cmd.exe` runs with spaced arguments got the exact `args-json`. `vinum status` saw them live. The relaunched app showed **Running** for a run the CLI had started.
  - **Shortcut:** the Notepad++ shortcut (icon up to 512 px) launched Notepad++ through LaunchServices with Vinum closed.
  - **Finder open:** cold and warm, the sheet appears and a second file queues behind it. The extra Licenses window is fixed.
  - **Window lifecycle (clicked through):** closing the window during a bottle setup brought up "Quit Vinum while setting up …?" when Vorssaint's quit arrived. Keep Running kept Vinum up and the setup finished. Reopening brought the window back, and a Finder open with the window closed showed the window with its Open sheet. Cancel ran nothing.
  - **UI checks (clicked through):** Running is shown for a shortcut-started program and Stop all ends it; the New bottle sheet; a helper (Tahoma) installed from the Helpers section with its progress text; the Finder Open sheet with a different bottle picked, then Run.
  - **Helpers:** all four installed into a scratch bottle. Fonts landed in `C:\windows\Fonts` and in both registry keys. The VC++ DLLs are Microsoft 14.44 in system32 and syswow64. `mono-2.0` is present.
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

- **Mouse capture:** games capture the mouse. Cmd-Tab releases it. This is app-specific and fine as is.
- **Older logs:** logs from before 2026-11-29 have no pid; if they lack an exit line they show "Not finished".
- **Notepad++ menu bar:** with corefonts + Tahoma in the Apps bottle, the menu bar fits on one row. The □ boxes at its right end (Notepad++'s "＋ ▼ ✕" shortcuts) went away after the user clicked them, so they look like a Wine redraw glitch rather than missing glyphs. If they come back: Preferences > General > "Hide right shortcuts".
- **Vorssaint Auto Quit:** the user's Vorssaint utility (`com.vorssaint.utils`) sends a `quit` Apple Event to apps whose last window closed. That, not Vinum, was why closing the window quit Vinum. Vinum is in Vorssaint's saved exceptions, pending a Vorssaint restart (see "Where we left off"). If the Bundle id changes, update the exception too. Vinum itself never quits on window close, and asks before any quit (Vorssaint, Cmd-Q, logout) that would stop a download, helper install or bottle setup.
- **UI scripting notes:** Wine windows are not in the accessibility tree; find them with `CGWindowListCopyWindowInfo` by pid and capture with `screencapture -l <window id>`. When the terminal is full-screen, Vinum's window can open on another Space; File menu items cannot reach it, so quit and reopen.
- **Wine windows across Spaces:** when the user's terminal is full-screen in another Space, Wine windows shrink while they are off-screen.
- **DXVK 1.10.3:** the repack has no `dxgi.dll`/`d3d9.dll`. Upstream DXVK 2+ needs geometry shaders, which MoltenVK lacks.
- **D3DMetal:** 32-bit games crash on GPTK Wine 7.7 (`alloc_pages_vprot`). Use WineD3D or DXMT instead.
- **Editor noise:** SourceKit reports stale "cannot find …" errors in the editor. Ignore them; `swift build` is the source of truth.
- **Placeholder identity:** git author is "Vinum Developer", and the bundle ID defaults to `com.example.vinum` (set `VINUM_BUNDLE_ID` in `make-app.sh`). This Mac has no code-signing identity, so builds are ad-hoc signed.

## Next steps (ideas)

Ideas 1-6 from the previous list are done, as are shortcut Settings and the window lifecycle (see "Added 2026-11-29"). Remaining:

1. **Finish the Vorssaint exception:** after the user restarts Vorssaint, check `defaults read com.vorssaint.utils autoQuitExceptions` still lists `com.example.vinum` (re-add it if not, and restart again). Then test: open Vinum, close its window with nothing running, and confirm Vinum keeps running. Do not quit Vorssaint without asking; the permission check blocks it.
2. **Distribution (on hold):** the pipeline is ready (`VINUM_BUNDLE_ID`, `VINUM_SIGN_IDENTITY`, `scripts/notarize.sh`). Still needed: a real bundle id and a Developer ID certificate (Apple Developer Program), plus `notarytool store-credentials`. Existing shortcuts keep their old ids and recorded CLI path; re-create them after switching ids.
3. **Newer VC++:** `aka.ms/vs/18` now serves 14.52; 14.44 is pinned because it is the tested 2015-2022 line.
