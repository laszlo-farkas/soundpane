# Security

## What must never be in git

- `.env`, `.p12`, `.p8`, app-specific passwords, Apple ID passwords
- Base64 certificate exports, provisioning profiles
- GitHub tokens (`ghp_`, `gho_`), private keys

Signing and notary values live in **local `.env`** and the GitHub **`release` environment** secrets only. See [RELEASING.md](RELEASING.md).

## Repository hygiene

- `.gitignore` blocks `.env`, `*.p12`, `*.p8`, and similar paths.
- Release workflow uses `environment: release` so jobs only pull deployment secrets from that environment (plus org defaults if configured).

## History scrub (2026-11-30)

Earlier commits briefly contained a **Developer ID signing identity default**, **Apple Team ID** in `project.pbxproj`, and a **notary keychain profile name** in `scripts/package-release.sh` examples. Those were removed from the tree and **purged from git history** via `git filter-repo` text replacement, then force-pushed to `main`.

If you cloned before the scrub, delete the old clone and re-clone, or `git fetch --force` and reset to `origin/main`.

The `v1.0.0` tag was moved to a scrubbed commit (old tag SHAs may still be cached on GitHub for a short time; avoid linking old commit URLs).

**Attribution scrub (2026-11-30):** commit authors and `Co-authored-by` trailers from automated agents were rewritten to Laszlo Farkas (`ymfhtc@gmail.com`) only (`.mailmap` + `scripts/history-scrub-agent-messages.txt`). Old SHAs on GitHub may still list a bot until caches refresh; re-clone or `git fetch --force` after the force-push.

**Rotation:** No app-specific password or private key was committed. If you are unsure, revoke the old SoundPane app-specific password on appleid.apple.com and update `APPLE_APP_SPECIFIC_PASSWORD` on the `release` environment.

## If something leaked

1. **Revoke and rotate** on Apple: app-specific passwords, Developer ID cert if a private key was exposed, App Store Connect API keys.
2. **Rotate** GitHub Actions secrets on `release` (`gh secret set … -e release`).
3. Open GitHub **Settings → Security** for secret scanning alerts on a public repo.