# Vinum checkpoint

Date: 2026-11-27. Project: `~/Projects/Vinum` (not a git repo yet).

Vinum is a Swift front-end around Wine for running Windows `.exe` files on Apple Silicon. Plan: `~/.claude/plans/okay-idea-is-to-glowing-crane.md`.

## Environment

- Mac: Apple Silicon (arm64), macOS 27.2, Swift 6.4, Command Line Tools only (no full Xcode, so no XCTest and no `xcodebuild`).
- Rosetta 2: installed (user did this).
- Wine: Gcenx `wine-staging-11.21` at `~/Library/Application Support/Vinum/Runtimes/11.21-staging/Wine Staging.app/Contents/Resources/wine/bin/wine`. Runs under Rosetta and reports `wine-11.21 (Staging)`.
- Test bottle: `~/Library/Application Support/Vinum/Bottles/test`, prefix initialized with `wineboot`, backend currently `dxvk`.
- DXVK-macOS 1.10.3 repack (2023) extracted under the scratchpad at `<scratchpad>/dxvk/`. The scratchpad can be cleared, so re-download if it's gone: `gh release download v1.10.3-20230507-repack -R Gcenx/DXVK-macOS`.
- mingw-w64 installed via Homebrew at `/opt/homebrew/bin` (needs `PATH` set in new shells).

## Layout

```
Package.swift                  SwiftPM: VinumCore (lib), vinum (CLI), VinumApp (SwiftUI)
Sources/VinumCore/
  Bottle.swift                 Bottle model, BottleStore (create/save/load/list/delete)
  RosettaCheck.swift           Rosetta detect/install, VinumError
  RuntimeManager.swift         finds wine binary in Runtimes/, sha256Hex
  WineLauncher.swift           env (WINEPREFIX, WINEDLLOVERRIDES), run/initializePrefix/shutdown
  GraphicsBackend.swift        GraphicsBackendInstaller: apply(backend), dllOverrides, restoreBuiltins
Sources/vinum/main.swift       CLI: doctor, selftest, bottle create, run, backend
Sources/VinumApp/              SwiftUI: VinumApp, AppModel, ContentView, BottleDetailView, NewBottleSheet
scripts/make-app.sh            builds build/Vinum.app (ad-hoc signed, .exe/.msi doc types)
samples/d3d11-clear/           main.c + Makefile, D3D11 test program (builds with mingw)
```

## Done

- **M1 (CLI smoke test):** `wineboot -u` succeeded in the test bottle. `vinum run` launched `notepad.exe` as a Wine process. The window itself was not visually confirmed.
- **M2 (SwiftUI app):** `swift build` passes. `scripts/make-app.sh` builds `build/Vinum.app`, Info.plist lints, and the app launches and stays running. New bottles run `wineboot` in the background. Selftest passes.
- **M3 (graphics backends), partly:**
  - `vinum backend <bottle> dxvk|wined3d|d3dmetal [--dxvk DIR] [--d3dmetal DIR]` copies DLLs in and restores Wine builtins. Checksums confirmed for the switch back to WineD3D.
  - WineLauncher now sets `WINEDLLOVERRIDES` from the backend, plus `mscoree,mshtml=`.
  - With DXVK, `d3d11.dll` loads as `native`. The sample `d3d11-clear.exe` ran for 25 s without crashing.
  - Fixed two bugs found in review: switching away from DXVK deleted Wine's builtins, and the backend overrides were never applied.
  - The D3D11 sample now prints `D3D11 device created: NVIDIA GeForce 6800` and `frame loop started` under DXVK. The adapter name is probably DXVK's default, not a real GPU.
  - `vinum run` launches exes directly with `wine <exe>`, not `start /unix`, so console output reaches the log.
- **App backend control (2026-11-28):** the bottle detail view has a backend picker, DXVK and D3DMetal folder choosers (stored in UserDefaults), and a "setting up prefix" status line. `AppModel.setBackend` calls the same installer as the CLI.
- **App file picker:** uses `UTType` instead of the deprecated `allowedFileTypes`.

## Not verified

- **Rendered output:** the sample's blue clear color is not confirmed. Screenshots failed (`could not create image from display`), so screen-recording permission is needed for the terminal.
- **App click-through:** the app's backend picker and Run button have been built and launched, but not clicked through by hand.
- **D3DMetal, now tested (2026-11-28):** the `gptk` test bottle runs `d3d11-clear.exe` on D3DMetal. Adapter name is `AMD Compatibility Mode`, and no MoltenVK appears in the log.
  - Runtime: Gcenx `game-porting-toolkit` 3.0 cask, Wine 7.7 (GPTK 1.1), at `/Applications/Game Porting Toolkit.app/Contents/Resources/wine`. Installed with `brew trust gcenx/wine` and then `brew install --cask gcenx/wine/game-porting-toolkit`. The `--no-quarantine` flag is not supported by this Homebrew.
  - Apple's evaluation DMG is mounted read-only at `scratchpad/gptk-mount`. Its D3DMetal files are at `redist/lib/external/D3DMetal.framework`. The GPTK runtime already has the same files.
  - `RuntimeManager.wineBinary(for:)` picks the GPTK runtime for D3DMetal and the Gcenx runtime for everything else. Vinum's app and CLI use it.
  - `GraphicsBackendInstaller` defaults the D3DMetal DLLs to the GPTK runtime's `lib/wine/x86_64-windows`.
  - The CLI matches backend names exactly: `dxvk`, `wined3d`, and `d3dMetal` (camel case).
- **D3D9 and DXGI:** the DXVK 1.10.3 repack ships no `dxgi.dll` or `d3d9.dll`, so Wine's builtin DXGI runs alongside DXVK. Check whether a newer DXVK-macOS build is needed.

## Gaps and known issues

- **DXVK is not bundled:** the user must choose a DXVK folder in the app. There is no download flow.
- **App prefix-setup state:** shown in the detail view, but the Run button is not disabled while setup runs.
- **App shows Rosetta install button:** untested.
- **No `@State`:** the Command Line Tools lack the SwiftUI macro plugin, so view state lives in `AppModel` as `@Published` properties.
- **`vinum run` error handling:** minimal.
- **Editor diagnostic:** the IDE reports `No such module 'VinumCore'` in `AppModel.swift`. `swift build` passes, so this is probably stale indexing.
- **Launch from `vinum run` vs. the app:** the app's Run button calls `WineLauncher.run` directly, so it gets the same env as the CLI. It has not been tested end to end.
- **Not a git repo, nothing committed.**

## Closed (2026-11-28)

- D3D11 blue render: confirmed by the user on screen.
- D3DMetal: tested on the `gptk` bottle (see above).
- Git: repo initialized, two commits (`7540697`, `faf6380`).
- Run button is disabled while a prefix is being set up.
- CLI backend names are case-insensitive. `vinum run` checks that the exe exists first.
- Evaluation DMG detached.

## CrossOver runtimes (2026-11-28)

Each bottle can pin a Wine runtime (`vinum runtimes`, `vinum runtime <bottle> <name|default>`, `vinum bottle init <bottle>`, plus the "Wine runtime" picker in the app). Only version-named folders (starting with a digit) can become the default runtime.

- **`crossover-24.0.7-oss`, the working one:** Gcenx's open-source WineCX 24.0.7_7 (LGPL, Wine 9.0), from the `Sikarugir-App/Engines` release `WS12WineCX24.0.7_7.tar.xz` (sha256 `203f9e9f…5fd1c`).
  - Layout: `wswine.bundle/{bin,lib}`. The engine's rpath is `@loader_path/../../`, so the x86_64 support dylibs (libinotify, freetype, MoltenVK, gnutls, …) were copied from the 11.21-staging runtime into `wswine.bundle/lib/`, and the runtime root has symlinks to them.
  - The engine tarball is kept in `Vinum/Downloads/winecx-24.0.7_7/`.
- **House of the Dying Sun** (Unity 5.4, 32-bit) **is playable** in the `Dying Sun OSS` bottle (WineD3D). The user confirmed it on screen. Unity falls back to D3D9 over OpenGL. It still crashes on every other runtime.
- **Commercial CrossOver trial (removed):** we tried the MacPorts `CrossOver` port (licence Commercial). It gave a black screen, because its WineD3D sends D3D11 to Vulkan/MoltenVK and the Metal shader compile fails. Its runtime, its bottle and the overlay clone have been deleted.
- **Runtime downloads:** `RuntimeInstaller` + `RuntimeCatalog` (`Sources/VinumCore/RuntimeInstaller.swift`).
  - The app has a "Wine runtimes" toolbar button that opens a sheet with Install buttons. The CLI has `vinum install-runtime <name>`, and `vinum runtimes` lists the uninstalled ones.
  - Each install downloads to `Vinum/Downloads/<id>/` with progress, checks the SHA-256 (GitHub release digest), unpacks with `tar`, then moves the result into `Runtimes/` in one step.
  - For a Wineskin engine, it installs the required runtime first and copies its support dylibs into the engine.
  - Tested: a fresh download install of `crossover-24.0.7-oss` is identical to the hand-made one. The Wine Staging entry has not been installed through the button yet.
- Not done yet: try CrossOver's DXMT (32-bit D3D11 → Metal) as a backend.
- The game captures the mouse. Cmd-Tab releases it.

## Still open

- Git author name is a placeholder ("Vinum Developer"). Needs the user's name if they want it changed.
- App click-through by hand, including Rosetta install and D3DMetal bottles.
- DXVK: the app needs a folder chosen by hand. No download flow.
- M4: winetricks, a log viewer, and `.exe` file association (the Info.plist declares it, but Finder hasn't been tested).
- The IDE shows stale SourceKit errors for `RuntimeManager.wineBinary` and `gptkWineRoot`. `swift build` passes.

## Next steps

1. Visually confirm the D3D11 sample renders (enable screen recording for the terminal, then retake the screenshot).
2. ~~Add a backend picker to the app~~ done. Still missing: a DXVK download or install flow.
3. Click through the app by hand: create a bottle, switch backends, run `d3d11-clear.exe` with the Run button, and delete a bottle.
4. Decide on D3DMetal: get the GPTK files from the user, then test the layout guess.
5. M4: winetricks (vcredist, dotnet, fonts), a log viewer, `.exe` file association from Finder, and polish.
6. ~~Replace the deprecated `allowedFileTypes`~~ done.
7. Initialize git and commit once the user asks for it.

## UI and icon (2026-11-28)

- **App icon:** `scripts/make-icon.swift` draws `Resources/AppIcon-1024.png`: a green glass bottle on a claret tile, with a paper label showing a window frame. `make-app.sh` turns it into `AppIcon.icns`.
- **Bottle page:** opens with a wine-label header (New York serif name, foil rule, the runtime and graphics it runs on). It has:
  - a Run program button, plus drag-and-drop of `.exe`/`.msi` onto the page
  - a running indicator and a Stop all button (`wineserver -k`)
  - Recent programs, read from the run-log headers (`RecentProgram`), with Run again
  - Settings
  - Files: show the C: drive, show logs, delete
- **Sidebar:** each row has a glass icon tinted by backend, a short runtime name, and a green dot while a program runs. The app reopens on the last selected bottle.
- **Palette** (`Sources/VinumApp/Theme.swift`): claret #6B1F3A, cellar #3E0F22, glass #2F5D50, paper #EFE6D2, foil #A8842F.

## Settings, themes, logs, grape icon (2026-11-28)

- **Icon:** a grape cluster with a vine leaf and tendril on a deep cellar tile (`scripts/make-icon.swift`).
- **Settings window** (Cmd-,), `SettingsView` + `AppSettings` (UserDefaults keys `vinum.*`). Four tabs:
  - General: appearance (system, light or dark; also sets `NSApp.appearance`).
  - New bottles: default backend, runtime and Windows version.
  - Graphics & runtimes: DXVK folder, GPTK status, and the runtime downloads (`RuntimeRows`).
  - Advanced: log detail (WINEDEBUG), the esync/msync toggle, and folder shortcuts.
- **Settings reach Wine through `WineLauncher.extraEnvironment`.** Precedence: process env, built-in defaults, settings, then the bottle env. Sync off forces `WINEESYNC`/`WINEMSYNC=0`. Selftest covers this.
- **Log viewer sheet** ("View logs", plus "View last log" on recent programs): lists runs with their exit status and shows the log in an NSTextView that follows it live. Core: `RunLog` in `RecentPrograms.swift`.
- **Fixes:**
  - The detail view is keyed by bottle (`.id`), so an action can't run a program in the previously selected bottle. That bug ran `dyingsun.exe` in Vagante.
  - Banners moved into the detail column, so the toolbar is unified again.
- **Tested through UI scripting:**
  - Dark switch from Settings
  - log viewer
  - Vagante → Dying Sun → Run logs to the right bottle and runtime
  - Stop all
  - a new bottle picks up the Settings defaults

## DXMT backend (2026-11-28)

- **New backend `Bottle.Backend.dxmt`, "DXMT (Metal)":** D3D10/11 (32- and 64-bit) translated straight to Metal by [DXMT](https://github.com/3Shain/dxmt) 0.80.
  - **Result:** House of the Dying Sun runs on Direct3D 11 (`Dying Sun DXMT` bottle). The user says it runs nicely.
- **Why it needs its own runtime:** the DXMT release is built as Wine *builtins*, so it can't be dropped into a prefix like DXVK. It needs a runtime whose `lib/wine` has it.
  - Catalog entry `crossover-24.0.7-dxmt`, layout `.builtinOverlay`: an APFS clone (`cp -c`) of `crossover-24.0.7-oss` with DXMT's `x86_64-unix`/`x86_64-windows`/`i386-windows` files laid over it.
  - Tested: the installer output is identical to the hand-made one.
- **Runtime selection:** `RuntimeManager.wineBinary(for:)` sends DXMT bottles to `dxmtRuntimeID` unless one is pinned.
  - A pinned runtime must have `winemetal.so` (`hasDXMT`). The DXMT runtime is never the default.
  - Leaving DXMT drops a pinned DXMT runtime. Any backend switch that changes the Wine runtime re-runs prefix setup.
  - Picking DXMT, or creating a DXMT bottle, without the runtime downloads it first and shows progress in the runtimes sheet.
- Selftest covers DXMT runtime resolution.
- DXVK 1.10.3 now lives in `Vinum/Graphics/dxvk-1.10.3`, and the app's DXVK folder setting points there.
- DXMT v0.80 is MIT; later DXMT versions move to LGPL.

## Licenses page (2026-11-28)

- Vinum › Licenses… (and Settings › General › About) opens `LicensesView`.
- It covers Wine, CrossOver Wine, DXMT, DXVK, MoltenVK, the runtime support libraries and GPTK, giving for each: its role, license, how it reaches the Mac, copyright, and links.
- The MIT (DXMT) and zlib (DXVK) texts are embedded, copied from their repos at the release tags. LGPL and Apache are linked.
- Vinum itself is MIT (`LICENSE`, "Copyright (c) 2026 The Vinum authors"). It is shown first on the Licenses page and copied into the app bundle.
