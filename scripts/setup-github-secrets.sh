#!/usr/bin/env bash
# Push release signing/notary secrets to GitHub Actions (repo secrets).
# Run locally once; nothing is written to git. Requires: gh auth, login.keychain cert.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPO="${GITHUB_REPO:-laszlo-farkas/soundpane}"

if ! command -v gh >/dev/null; then
  echo "Install GitHub CLI (gh) and run: gh auth login" >&2
  exit 1
fi

if [[ -f "$ROOT/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT/.env"
  set +a
fi

IDENTITY="${SOUNDPANE_SIGN_IDENTITY:-}"
TEAM="${APPLE_DEVELOPER_TEAM_ID:-}"
if [[ -z "$IDENTITY" ]]; then
  IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null | rg 'Developer ID Application' | head -1 | sed -E 's/^[[:space:]]*[0-9]+\) ([0-9A-F]+) "(.+)"$/\2/')
fi
if [[ -z "$IDENTITY" ]]; then
  echo "No Developer ID Application identity found. Set SOUNDPANE_SIGN_IDENTITY in .env" >&2
  exit 1
fi
if [[ -z "$TEAM" ]]; then
  TEAM=$(printf '%s' "$IDENTITY" | sed -nE 's/.*\(([A-Z0-9]{10})\)$/\1/p')
fi
if [[ -z "$TEAM" ]]; then
  echo "Set APPLE_DEVELOPER_TEAM_ID in .env" >&2
  exit 1
fi

KEYCHAIN_PW="${KEYCHAIN_PASSWORD:-$(openssl rand -base64 24)}"
P12_PASS="${APPLE_CERTIFICATE_PASSWORD:-$(openssl rand -base64 24)}"
WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT
P12="$WORKDIR/codesign.p12"

echo "→ Exporting Developer ID identity to temporary .p12…"
security export -k "$HOME/Library/Keychains/login.keychain-db" -t identities -f pkcs12 -P "$P12_PASS" -o "$P12"
B64=$(base64 <"$P12" | tr -d '\n')

echo "→ Setting GitHub secrets on ${REPO}…"
gh secret set SOUNDPANE_SIGN_IDENTITY --body "$IDENTITY" -R "$REPO"
gh secret set APPLE_DEVELOPER_TEAM_ID --body "$TEAM" -R "$REPO"
gh secret set KEYCHAIN_PASSWORD --body "$KEYCHAIN_PW" -R "$REPO"
gh secret set APPLE_CERTIFICATE_BASE64 --body "$B64" -R "$REPO"
gh secret set APPLE_CERTIFICATE_PASSWORD --body "$P12_PASS" -R "$REPO"

if [[ -z "${APPLE_ID:-}" || -z "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]] && [[ -n "${NOTARYTOOL_PROFILE:-}" ]]; then
  KEYCHAIN_LABEL="$NOTARYTOOL_PROFILE"
  if security find-generic-password -l "$KEYCHAIN_LABEL" >/dev/null 2>&1; then
  APPLE_ID=$(security find-generic-password -l "$KEYCHAIN_LABEL" 2>&1 | sed -n 's/.*"acct"<blob>="\(.*\)".*/\1/p' | head -1)
    APPLE_APP_SPECIFIC_PASSWORD=$(security find-generic-password -l "$KEYCHAIN_LABEL" -w 2>/dev/null || true)
  fi
fi

if [[ -n "${APPLE_ID:-}" && -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]]; then
  gh secret set APPLE_ID --body "$APPLE_ID" -R "$REPO"
  gh secret set APPLE_APP_SPECIFIC_PASSWORD --body "$APPLE_APP_SPECIFIC_PASSWORD" -R "$REPO"
  echo "→ Notary: APPLE_ID + app-specific password set"
elif [[ -n "${NOTARYTOOL_PROFILE:-}" ]]; then
  echo ""
  echo "Note: could not read notary credentials for profile: ${NOTARYTOOL_PROFILE}"
  echo "Add APPLE_ID and APPLE_APP_SPECIFIC_PASSWORD to .env and re-run."
else
  echo ""
  echo "Tip: NOTARYTOOL_PROFILE=your-profile or APPLE_ID + APPLE_APP_SPECIFIC_PASSWORD in .env"
fi

echo "→ Done. Verify: gh secret list -R ${REPO}"