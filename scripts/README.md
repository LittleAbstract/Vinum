# scripts

- `make-app.sh`: builds `VinumApp` and the `vinum` CLI in release mode and packages them as `build/Vinum.app` (CLI in `Contents/Helpers/vinum`, which program shortcuts run). Prints the app's absolute path on success.
  - `VINUM_BUNDLE_ID`: bundle id (default `com.example.vinum`). It also names the preferences domain and prefixes shortcut ids; on the first launch under a new id, Vinum copies its settings over from `com.example.vinum`.
  - `VINUM_VERSION`, `VINUM_BUILD`: version strings (default `0.1.0`, `1`).
  - `VINUM_SIGN_IDENTITY`: codesign identity. The default `-` is ad-hoc signing, which only runs on this Mac. A `Developer ID Application: …` identity signs with the hardened runtime and a timestamp, ready for notarization.
- `notarize.sh`: notarizes and staples a Developer ID build, then writes `build/Vinum-<version>.zip` for sharing. One-time setup: `xcrun notarytool store-credentials vinum-notary --apple-id … --team-id … --password <app-specific password>`; `VINUM_NOTARY_PROFILE` picks another profile name. Refuses ad-hoc builds.
- `make-icon.swift`: draws `Resources/AppIcon-1024.png`.

Example release build:

```sh
VINUM_BUNDLE_ID=org.yourname.vinum VINUM_VERSION=0.2.0 \
VINUM_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" scripts/make-app.sh
scripts/notarize.sh
```
