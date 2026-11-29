#!/usr/bin/env bash
# Notarizes and staples build/Vinum.app (built by make-app.sh with a Developer ID identity),
# then zips it for sharing as build/Vinum-<version>.zip.
#
# One-time setup, which stores your Apple credentials in the login keychain:
#   xcrun notarytool store-credentials vinum-notary \
#       --apple-id <your Apple ID> --team-id <TEAMID> --password <app-specific password>
#
# Settings:
#   VINUM_NOTARY_PROFILE  keychain profile name from store-credentials (default: vinum-notary)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

APP_DIR="build/Vinum.app"
PROFILE="${VINUM_NOTARY_PROFILE:-vinum-notary}"

[[ -d "$APP_DIR" ]] || { echo "No $APP_DIR. Run scripts/make-app.sh first." >&2; exit 1; }

# Ad-hoc apps cannot be notarized; say so before uploading anything.
AUTHORITY="$(codesign -dv --verbose=2 "$APP_DIR" 2>&1 | grep '^Authority=' | head -1 || true)"
if [[ "$AUTHORITY" != Authority=Developer\ ID\ Application* ]]; then
    echo "$APP_DIR is not signed with a Developer ID Application identity." >&2
    echo "Rebuild with: VINUM_SIGN_IDENTITY=\"Developer ID Application: …\" scripts/make-app.sh" >&2
    exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_DIR/Contents/Info.plist")"
UPLOAD="build/Vinum-${VERSION}-notarize.zip"
OUTPUT="build/Vinum-${VERSION}.zip"

ditto -c -k --keepParent "$APP_DIR" "$UPLOAD"
xcrun notarytool submit "$UPLOAD" --keychain-profile "$PROFILE" --wait
rm -f "$UPLOAD"

xcrun stapler staple "$APP_DIR"
spctl --assess --type execute --verbose=2 "$APP_DIR"

ditto -c -k --keepParent "$APP_DIR" "$OUTPUT"
echo "$REPO_ROOT/$OUTPUT"
