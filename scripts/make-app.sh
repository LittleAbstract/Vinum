#!/usr/bin/env bash
# Builds build/Vinum.app.
#
# Settings (environment variables):
#   VINUM_BUNDLE_ID      bundle id, e.g. org.yourname.vinum   (default: com.example.vinum)
#   VINUM_VERSION        CFBundleShortVersionString            (default: 0.1.0)
#   VINUM_BUILD          CFBundleVersion                        (default: 1)
#   VINUM_SIGN_IDENTITY  codesign identity, e.g. "Developer ID Application: Name (TEAMID)".
#                        Default "-" is ad-hoc signing, which runs only on this Mac.
# With a real identity the app is signed for notarization (hardened runtime, timestamp);
# then run scripts/notarize.sh.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

BUNDLE_ID="${VINUM_BUNDLE_ID:-com.example.vinum}"
VERSION="${VINUM_VERSION:-0.1.0}"
BUILD="${VINUM_BUILD:-1}"
SIGN_IDENTITY="${VINUM_SIGN_IDENTITY:--}"

if [[ ! "$BUNDLE_ID" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]]; then
    echo "VINUM_BUNDLE_ID must look like org.example.vinum (letters, digits, hyphens, dots)" >&2
    exit 1
fi

APP_DIR="build/Vinum.app"
CONTENTS="$APP_DIR/Contents"

swift build -c release --product VinumApp
swift build -c release --product vinum

rm -rf "$APP_DIR"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources" "$CONTENTS/Helpers"
cp ".build/release/VinumApp" "$CONTENTS/MacOS/Vinum"
# The CLI, which program shortcuts (~/Applications/Vinum/*.app) run.
cp ".build/release/vinum" "$CONTENTS/Helpers/vinum"

# App icon: Resources/AppIcon-1024.png (drawn by scripts/make-icon.swift) -> AppIcon.icns
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
for px in 16 32 128 256 512; do
    sips -z $px $px Resources/AppIcon-1024.png --out "$ICONSET/icon_${px}x${px}.png" >/dev/null
    sips -z $((px * 2)) $((px * 2)) Resources/AppIcon-1024.png --out "$ICONSET/icon_${px}x${px}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$CONTENTS/Resources/AppIcon.icns"
cp LICENSE "$CONTENTS/Resources/LICENSE"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>Vinum</string>
    <key>CFBundleDisplayName</key>
    <string>Vinum</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleExecutable</key>
    <string>Vinum</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD}</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Windows Executable</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>com.microsoft.windows-executable</string>
            </array>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>exe</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Windows Installer Package</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>com.microsoft.msi-installer</string>
            </array>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>msi</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --deep --sign - "$APP_DIR"
else
    # Inside out: the helper tool first, then the app. Hardened runtime and a secure timestamp
    # are required for notarization.
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" \
        --identifier "${BUNDLE_ID}.cli" "$CONTENTS/Helpers/vinum"
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_DIR"
    codesign --verify --strict --verbose=2 "$APP_DIR"
fi

echo "$REPO_ROOT/$APP_DIR"
