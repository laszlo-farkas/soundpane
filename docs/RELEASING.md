# Releasing Soundpane

Nothing that can sign, notarize, or authenticate should live in git. Use a **local `.env`** (gitignored) or **GitHub Actions secrets** on `laszlo-farkas/soundpane`.

## Local release

1. Copy `.env.example` to `.env` and fill in values locally (never commit `.env`).
2. Export a **Developer ID Application** certificate in Keychain (or import a `.p12` locally).
3. Optional: `xcrun notarytool store-credentials` and set `NOTARYTOOL_PROFILE` instead of Apple ID credentials.

```bash
./scripts/package-release.sh
```

Output: `dist/Soundpane-<MARKETING_VERSION>-Release.zip` and its `.sha256` checksum sidecar.

## Environment variables

| Variable | Where | Purpose |
|----------|--------|---------|
| `SOUNDPANE_SIGN_IDENTITY` | Required for release script | Full codesign identity name (e.g. `Developer ID Application: Your Name (TEAMID)`) |
| `APPLE_DEVELOPER_TEAM_ID` | Local / CI | 10-character Apple Team ID for `xcodebuild` and notarytool |
| `APPLE_DEVELOPMENT_TEAM` | Local (alias) | Same as `APPLE_DEVELOPER_TEAM_ID` if you prefer this name |
| `NOTARYTOOL_PROFILE` | Local | Keychain profile name from `notarytool store-credentials` |
| `APPLE_ID` | CI (or local) | Apple ID email for notarytool |
| `APPLE_APP_SPECIFIC_PASSWORD` | CI (or local) | App-specific password for notarytool |
| `APPLE_CERTIFICATE_BASE64` | GitHub secret | Base64-encoded `.p12` export of Developer ID cert + private key |
| `APPLE_CERTIFICATE_PASSWORD` | GitHub secret | Password for that `.p12` |
| `KEYCHAIN_PASSWORD` | GitHub secret | Random password for the ephemeral CI keychain |

### Notary with App Store Connect API key (CI alternative)

| Variable | Purpose |
|----------|---------|
| `APPLE_NOTARY_KEY_ID` | Key ID |
| `APPLE_NOTARY_ISSUER_ID` | Issuer ID |
| `APPLE_NOTARY_KEY_PATH` | Path to `.p8` on the runner (write from a secret in the workflow) |

## GitHub Environment `release` (CI secrets)

The Release workflow uses the **`release`** [GitHub Environment](https://docs.github.com/en/actions/deployment/targeting-different-environments/using-environments-for-deployment). Store signing and notary values there as **Secrets** (never Variables — those are plain text).

### App-specific password (Soundpane)

After you create a password at [account.apple.com](https://account.apple.com) (Sign-In and Security → App-Specific Passwords), put it in the environment:

```bash
chmod +x scripts/gh-env-release-secret.sh

# Interactive (recommended — nothing in shell history):
./scripts/gh-env-release-secret.sh APPLE_APP_SPECIFIC_PASSWORD

# Or one line (avoid storing in ~/.bash_history if paranoid):
gh secret set APPLE_APP_SPECIFIC_PASSWORD -R laszlo-farkas/soundpane -e release
```

Same for other release secrets (add `-e release`):

```bash
gh secret set APPLE_ID -R laszlo-farkas/soundpane -e release
gh secret set APPLE_DEVELOPER_TEAM_ID -R laszlo-farkas/soundpane -e release
gh secret set SOUNDPANE_SIGN_IDENTITY -R laszlo-farkas/soundpane -e release
gh secret set APPLE_CERTIFICATE_BASE64 -R laszlo-farkas/soundpane -e release
gh secret set APPLE_CERTIFICATE_PASSWORD -R laszlo-farkas/soundpane -e release
gh secret set KEYCHAIN_PASSWORD -R laszlo-farkas/soundpane -e release
```

Signing cert (one-time): `./scripts/setup-github-secrets.sh` then copy each secret to the environment with `-e release`, or re-run that script after we add `-e` support.

## GitHub Actions (tag push)

Pushing a tag `v*` runs [`.github/workflows/release.yml`](../.github/workflows/release.yml). Configure these on the **`release` environment** (repository-level secrets also work as fallback, but prefer the environment):

- `APPLE_CERTIFICATE_BASE64`
- `APPLE_CERTIFICATE_PASSWORD`
- `KEYCHAIN_PASSWORD`
- `APPLE_DEVELOPER_TEAM_ID`
- `SOUNDPANE_SIGN_IDENTITY`
- For notarization: either `APPLE_ID` + `APPLE_APP_SPECIFIC_PASSWORD`, or notary API key secrets used by the workflow

Bump `MARKETING_VERSION` in the Xcode project, commit, tag `vX.Y.Z`, push the tag. The workflow uploads `Soundpane-<version>-Release.zip` and its `.sha256` checksum sidecar to the GitHub Release. The app updater downloads both, verifies the archive checksum and Developer ID signature, stages the replacement in Applications, then reopens Soundpane. Distribution uses the non-sandboxed `Soundpane` scheme.

## What stays public in the repo

- Bundle ID, GitHub repo name, PayPal.me links, and update-check URLs are intentional public metadata, not secrets.
- Do **not** commit: `.p12`, `.p8`, provisioning profiles, `.env`, notary logs with tokens, or app-specific passwords.
