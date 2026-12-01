#!/usr/bin/env bash
# Build, Developer ID–sign, optionally notarize, and zip Soundpane for another Mac.
# Secrets and signing identity come from the environment only — never commit them.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

if [[ -f "$ROOT/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT/.env"
  set +a
fi

SCHEME="${SOUNDPANE_SCHEME:-Soundpane}"
CONFIG="${SOUNDPANE_CONFIGURATION:-Release}"
DERIVED="$ROOT/build/DerivedData"
APP="$DERIVED/Build/Products/$CONFIG/Soundpane.app"
DIST="$ROOT/dist"
NOTARY_PROFILE="${NOTARYTOOL_PROFILE:-}"

TEAM="${APPLE_DEVELOPER_TEAM_ID:-${APPLE_DEVELOPMENT_TEAM:-}}"
XCODE_EXTRA=()
if [[ -n "$TEAM" ]]; then
  XCODE_EXTRA+=(DEVELOPMENT_TEAM="$TEAM")
fi

echo "→ Building $SCHEME ($CONFIG) with Developer ID signing…"
xcodebuild \
  -project Soundpane.xcodeproj \
  -scheme "$SCHEME" \
  -configuration "$CONFIG" \
  -destination 'platform=macOS' \
  -derivedDataPath "$DERIVED" \
  "${XCODE_EXTRA[@]}" \
  build

if [[ ! -d "$APP" ]]; then
  echo "✗ Missing $APP" >&2
  exit 1
fi

MARKETING_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
ZIP="$DIST/Soundpane-${MARKETING_VERSION}-Release.zip"

if [[ -z "${SOUNDPANE_SIGN_IDENTITY:-}" ]]; then
  echo "✗ Set SOUNDPANE_SIGN_IDENTITY to your full Developer ID Application identity name." >&2
  echo "  See docs/RELEASING.md (local .env or GitHub Actions secrets)." >&2
  exit 1
fi
SIGN_IDENTITY="$SOUNDPANE_SIGN_IDENTITY"

echo "→ Re-signing for distribution (hardened runtime, secure timestamp)…"
ENTS=$(mktemp -t soundpane-ents).plist
codesign -d --entitlements :- "$APP" > "$ENTS" 2>/dev/null
/usr/libexec/PlistBuddy -c "Delete :com.apple.security.get-task-allow" "$ENTS" 2>/dev/null || true
codesign --force --options runtime --timestamp --entitlements "$ENTS" --sign "$SIGN_IDENTITY" "$APP"
rm -f "$ENTS"
if codesign -d --entitlements - "$APP" 2>/dev/null | grep -q get-task-allow; then
  echo "✗ get-task-allow is still in the app signature" >&2
  exit 1
fi

echo "→ Verifying signature…"
codesign --verify --deep --strict --verbose=2 "$APP"

mkdir -p "$DIST"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
echo "→ Wrote $ZIP"

notary_configured=false
if [[ -n "$NOTARY_PROFILE" ]]; then
  notary_configured=true
elif [[ -n "${APPLE_ID:-}" && -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" && -n "${APPLE_DEVELOPER_TEAM_ID:-}" ]]; then
  notary_configured=true
elif [[ -n "${APPLE_NOTARY_KEY_ID:-}" && -n "${APPLE_NOTARY_ISSUER_ID:-}" && -n "${APPLE_NOTARY_KEY_PATH:-}" ]]; then
  notary_configured=true
fi

if $notary_configured; then
  echo "→ Notarizing…"
  SUBMIT=$(mktemp)
  set +e
  if [[ -n "$NOTARY_PROFILE" ]]; then
    xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait 2>&1 | tee "$SUBMIT"
  elif [[ -n "${APPLE_ID:-}" ]]; then
    xcrun notarytool submit "$ZIP" \
      --apple-id "$APPLE_ID" \
      --password "$APPLE_APP_SPECIFIC_PASSWORD" \
      --team-id "$APPLE_DEVELOPER_TEAM_ID" \
      --wait 2>&1 | tee "$SUBMIT"
  else
    xcrun notarytool submit "$ZIP" \
      --key "$APPLE_NOTARY_KEY_PATH" \
      --key-id "$APPLE_NOTARY_KEY_ID" \
      --issuer "$APPLE_NOTARY_ISSUER_ID" \
      --wait 2>&1 | tee "$SUBMIT"
  fi
  NOTARY_EXIT=${PIPESTATUS[0]}
  set -e
  if [[ "$NOTARY_EXIT" -eq 0 ]] && grep -q "status: Accepted" "$SUBMIT"; then
    xcrun stapler staple "$APP"
    rm -f "$ZIP"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
    echo "→ Stapled; updated $ZIP"
  else
    echo "✗ Notarization did not succeed. See log above." >&2
    rm -f "$SUBMIT"
    exit 1
  fi
  rm -f "$SUBMIT"
else
  echo ""
  echo "Tip: For Gatekeeper on other Macs, notarize with one of:"
  echo "  NOTARYTOOL_PROFILE=<your-keychain-profile> $0"
  echo "  APPLE_ID + APPLE_APP_SPECIFIC_PASSWORD + APPLE_DEVELOPER_TEAM_ID (see docs/RELEASING.md)"
fi

CHECKSUM="$ZIP.sha256"
shasum -a 256 "$ZIP" | awk -v name="$(basename "$ZIP")" '{ print $1 "  " name }' > "$CHECKSUM"
echo "→ Wrote $CHECKSUM"

codesign -dv --verbose=4 "$APP" 2>&1 | rg -i "Authority|TeamIdentifier|runtime" || true
echo ""
echo "Done. Copy $ZIP to the other Mac, unzip, move Soundpane.app to Applications."

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  echo "zip_path=$ZIP" >>"$GITHUB_OUTPUT"
  echo "checksum_path=$CHECKSUM" >>"$GITHUB_OUTPUT"
fi
