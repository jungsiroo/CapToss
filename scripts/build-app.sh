#!/bin/bash
# Builds build/CapToss.app.
#
#   scripts/build-app.sh            build (ad-hoc signed)
#   scripts/build-app.sh --run      build and (re)launch
#   scripts/build-app.sh --install  build, copy to /Applications and launch
#   scripts/build-app.sh --zip      build and write build/CapToss.zip for a release
#
# For a release that opens without Gatekeeper warnings, sign with a Developer ID
# and notarize:
#   SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" \
#   NOTARY_PROFILE=<notarytool keychain profile> scripts/build-app.sh --zip
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
APP=build/CapToss.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/CapToss "$APP/Contents/MacOS/CapToss"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp -s "$SIGN_IDENTITY" "$APP"
else
  codesign --force -s - "$APP" >/dev/null
fi
echo "built $APP"

case "${1:-}" in
  --run)
    pkill -x CapToss 2>/dev/null || true
    open "$APP"
    ;;
  --install)
    pkill -x CapToss 2>/dev/null || true
    rm -rf /Applications/CapToss.app
    ditto "$APP" /Applications/CapToss.app
    open /Applications/CapToss.app
    echo "installed /Applications/CapToss.app"
    ;;
  --zip)
    ZIP=build/CapToss.zip
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    if [[ -n "${SIGN_IDENTITY:-}" && -n "${NOTARY_PROFILE:-}" ]]; then
      xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
      xcrun stapler staple "$APP"
      rm -f "$ZIP"
      ditto -c -k --keepParent "$APP" "$ZIP"
      echo "notarized"
    else
      echo "note: not notarized; users must clear quarantine (see README)"
    fi
    echo "wrote $ZIP"
    ;;
esac
