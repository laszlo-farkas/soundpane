#!/usr/bin/env bash
# Upload notary credentials from the local notarytool profile to GitHub Actions secrets.
# The app-specific password lives in Apple's com.apple.gke.notary keychain — only notarytool
# can read it; pass the same password via APPLE_APP_SPECIFIC_PASSWORD or a one-line .env entry.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="${GITHUB_REPO:-laszlo-farkas/soundpane}"
ENV_NAME="${GITHUB_ENVIRONMENT:-release}"
GH_ENV=(-R "$REPO" -e "$ENV_NAME")
PROFILE="${NOTARYTOOL_PROFILE:?Set NOTARYTOOL_PROFILE to your local notarytool keychain profile name}"

if [[ -f "$ROOT/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT/.env"
  set +a
fi

if ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
  echo "✗ Keychain profile \"$PROFILE\" not found or invalid." >&2
  exit 1
fi

APPLE_ID="${APPLE_ID:-}"
if [[ -z "$APPLE_ID" ]]; then
  APPLE_ID=$(xcrun notarytool history --keychain-profile "$PROFILE" --verbose 2>&1 \
    | sed -n 's/.*Username: \([^,]*\).*/\1/p' | head -1)
fi
if [[ -z "$APPLE_ID" ]]; then
  echo "✗ Could not read Apple ID from profile $PROFILE" >&2
  exit 1
fi

echo "→ Setting APPLE_ID on ${REPO}…"
gh secret set APPLE_ID --body "$APPLE_ID" "${GH_ENV[@]}"

if [[ -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]]; then
  gh secret set APPLE_APP_SPECIFIC_PASSWORD --body "$APPLE_APP_SPECIFIC_PASSWORD" "${GH_ENV[@]}"
  echo "→ APPLE_APP_SPECIFIC_PASSWORD set."
else
  echo ""
  echo "Missing APPLE_APP_SPECIFIC_PASSWORD."
  echo "Keychain Access → search \"${PROFILE}\" → double-click → Show password (Touch ID)."
  echo "Then either add to .env or run:"
  echo "  APPLE_APP_SPECIFIC_PASSWORD='xxxx-xxxx-xxxx-xxxx' $0"
  exit 1
fi

echo "→ Done. gh secret list -R ${REPO}"