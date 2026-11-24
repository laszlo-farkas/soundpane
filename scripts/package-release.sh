#!/usr/bin/env bash
# Build, Developer ID–sign, optionally notarize, and zip SoundPane for another Mac.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SCHEME="${SOUNDPANE_SCHEME:-SoundPane-Sandboxed}"
CONFIG="${SOUNDPANE_CONFIGURATION:-Release-Sandboxed}"
DERIVED="$ROOT/build/DerivedData"
APP="$DERIVED/Build/Products/$CONFIG/SoundPane.app"
DIST="$ROOT/dist"
ZIP="$DIST/SoundPane-1.0-Release-Sandboxed.zip"
NOTARY_PROFILE="${NOTARYTOOL_PROFILE:-}"

echo "→ Building $SCHEME ($CONFIG) with Developer ID signing…"
xcodebuild \
  -project SoundPane.xcodeproj \
  -scheme "$SCHEME" \
  -configuration "$CONFIG" \
  -destination 'platform=macOS' \
  -derivedDataPath "$DERIVED" \
  build

if [[ ! -d "$APP" ]]; then
  echo "✗ Missing $APP" >&2
  exit 1
fi

echo "→ Verifying signature…"
codesign --verify --deep --strict --verbose=2 "$APP"

mkdir -p "$DIST"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
echo "→ Wrote $ZIP"

if [[ -n "$NOTARY_PROFILE" ]]; then
  echo "→ Notarizing (profile: $NOTARY_PROFILE)…"
  SUBMIT=$(mktemp)
  xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait 2>&1 | tee "$SUBMIT"
  if grep -q "status: Accepted" "$SUBMIT"; then
    xcrun stapler staple "$APP"
    rm -f "$ZIP"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
    echo "→ Stapled; updated $ZIP"
  else
    echo "✗ Notarization did not succeed. See log above." >&2
    exit 1
  fi
  rm -f "$SUBMIT"
else
  echo ""
  echo "Tip: For Gatekeeper on other Macs without right-click Open, notarize once:"
  echo "  xcrun notarytool store-credentials notarytool --apple-id YOU@email --team-id YOUR_TEAM_ID"
  echo "  NOTARYTOOL_PROFILE=notarytool $0"
fi

codesign -dv --verbose=4 "$APP" 2>&1 | rg -i "Authority|TeamIdentifier|runtime" || true
echo ""
echo "Done. Copy $ZIP to the other Mac, unzip, move SoundPane.app to Applications."