# Releasing SoundPane

Nothing that can sign, notarize, or authenticate should live in git. Use a **local `.env`** (gitignored) or **GitHub Actions secrets** on `laszlo-farkas/soundpane`.

## Local release

1. Copy `.env.example` to `.env` and fill in values locally (never commit `.env`).
2. Export a **Developer ID Application** certificate in Keychain (or import a `.p12` locally).
3. Optional: `xcrun notarytool store-credentials` and set `NOTARYTOOL_PROFILE` instead of Apple ID credentials.

```bash
./scripts/package-release.sh
```

Output: `dist/SoundPane-<MARKETING_VERSION>-Release-Sandboxed.zip`.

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

## GitHub Actions secrets (one-time)

From the repo root, with `gh auth login` and your Developer ID cert in the login keychain:

```bash
# optional: NOTARYTOOL_PROFILE=your-notarytool-profile
./scripts/setup-github-secrets.sh
```

This sets repository secrets via `gh secret set` (nothing sensitive is committed).

## GitHub Actions (tag push)

Pushing a tag `v*` runs [`.github/workflows/release.yml`](../.github/workflows/release.yml). Configure these **repository secrets** before relying on signed/notarized CI builds:

- `APPLE_CERTIFICATE_BASE64`
- `APPLE_CERTIFICATE_PASSWORD`
- `KEYCHAIN_PASSWORD`
- `APPLE_DEVELOPER_TEAM_ID`
- `SOUNDPANE_SIGN_IDENTITY`
- For notarization: either `APPLE_ID` + `APPLE_APP_SPECIFIC_PASSWORD`, or notary API key secrets used by the workflow

Bump `MARKETING_VERSION` in the Xcode project, commit, tag `vX.Y.Z`, push the tag. The workflow uploads `SoundPane-<version>-Release-Sandboxed.zip` to the GitHub Release.

## What stays public in the repo

- Bundle ID, GitHub repo name, PayPal.me links, and update-check URLs are intentional public metadata, not secrets.
- Do **not** commit: `.p12`, `.p8`, provisioning profiles, `.env`, notary logs with tokens, or app-specific passwords.