#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SCHEME="${SOUNDPANE_SCHEME:-Soundpane-Sandboxed}"
CONFIG="${SOUNDPANE_CONFIGURATION:-Debug-Sandboxed}"

echo "→ Building $SCHEME ($CONFIG)…"
xcodebuild \
  -project Soundpane.xcodeproj \
  -scheme "$SCHEME" \
  -destination 'platform=macOS' \
  -configuration "$CONFIG" \
  build

APP="$(
  find "$HOME/Library/Developer/Xcode/DerivedData"/Soundpane-*/Build/Products/"$CONFIG"/Soundpane.app \
    -maxdepth 0 2>/dev/null \
    | while read -r path; do
        printf '%s\t%s\n' "$(stat -f '%m' "$path")" "$path"
      done \
    | sort -rn \
    | head -1 \
    | cut -f2-
)"

if [[ -z "${APP:-}" || ! -d "$APP" ]]; then
  echo "✗ Could not find Soundpane.app in DerivedData ($CONFIG)." >&2
  exit 1
fi

BIN="$APP/Contents/MacOS/Soundpane"
STAMP="$(stat -f '%Sm' -t '%Y-%m-%d %H:%M:%S' "$BIN" 2>/dev/null || echo '?')"

if pgrep -x Soundpane >/dev/null 2>&1; then
  echo "→ Stopping previous Soundpane…"
  killall Soundpane 2>/dev/null || true
  sleep 0.5
fi

echo "→ Launching: $APP"
echo "  Scheme: $SCHEME"
echo "  Binary built: $STAMP"
open "$APP"