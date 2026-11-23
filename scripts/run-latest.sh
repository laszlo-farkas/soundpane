#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "→ Building SoundPane (Debug)…"
xcodebuild \
  -project SoundPane.xcodeproj \
  -scheme SoundPane \
  -destination 'platform=macOS' \
  -configuration Debug \
  build

APP="$(
  find "$HOME/Library/Developer/Xcode/DerivedData"/SoundPane-*/Build/Products/Debug/SoundPane.app \
    -maxdepth 0 2>/dev/null \
    | while read -r path; do
        printf '%s\t%s\n' "$(stat -f '%m' "$path")" "$path"
      done \
    | sort -rn \
    | head -1 \
    | cut -f2-
)"

if [[ -z "${APP:-}" || ! -d "$APP" ]]; then
  echo "✗ Could not find SoundPane.app in DerivedData." >&2
  exit 1
fi

BIN="$APP/Contents/MacOS/SoundPane"
STAMP="$(stat -f '%Sm' -t '%Y-%m-%d %H:%M:%S' "$BIN" 2>/dev/null || echo '?')"

if pgrep -x SoundPane >/dev/null 2>&1; then
  echo "→ Stopping previous SoundPane…"
  killall SoundPane 2>/dev/null || true
  sleep 0.5
fi

echo "→ Launching: $APP"
echo "  Binary built: $STAMP"
open "$APP"