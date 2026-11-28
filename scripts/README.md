# scripts

- `make-app.sh`: builds `VinumApp` in release mode and packages it as `build/Vinum.app`.
- Run from anywhere: `scripts/make-app.sh` (requires Xcode command-line tools for `swift` and `codesign`).
- Output: `build/Vinum.app`, ad-hoc signed; the absolute path is printed on success.
