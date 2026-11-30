#!/usr/bin/env bash
# Set one secret on the GitHub Actions **release** environment (not visible in logs).
# Usage:
#   ./scripts/gh-env-release-secret.sh APPLE_APP_SPECIFIC_PASSWORD
#   echo 'xxxx-xxxx-xxxx-xxxx' | ./scripts/gh-env-release-secret.sh APPLE_APP_SPECIFIC_PASSWORD
set -euo pipefail

REPO="${GITHUB_REPO:-laszlo-farkas/soundpane}"
ENV_NAME="${GITHUB_ENVIRONMENT:-release}"
NAME="${1:?secret name}"

gh api -X PUT "repos/${REPO}/environments/${ENV_NAME}" --input /dev/null >/dev/null 2>&1 || true

if [[ -t 0 ]]; then
  gh secret set "$NAME" -R "$REPO" -e "$ENV_NAME"
else
  gh secret set "$NAME" -b "$(cat)" -R "$REPO" -e "$ENV_NAME"
fi

echo "→ Set environment secret ${NAME} on ${REPO} (${ENV_NAME})."