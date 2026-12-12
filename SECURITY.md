# Security policy

## Supported releases

Please check the [latest release](https://github.com/laszlo-farkas/soundpane/releases/latest) before reporting a vulnerability. If the issue also affects an older release, include the versions you tested.

## Reporting a vulnerability

Please use [Report a vulnerability](https://github.com/laszlo-farkas/soundpane/security/advisories/new) to contact the maintainer privately. Do not disclose unpatched vulnerabilities in public issues, discussions, or pull requests. Use the normal issue tracker for bugs that are not security-sensitive.

Include the app version, macOS version, what could be affected, and the shortest steps needed to reproduce the issue. If logs or screenshots help, remove names, local paths, account details, tokens, and other private information. Please allow time to investigate and coordinate a fix before public disclosure.

## Data handled by the app

Soundpane processes app audio locally through Core Audio process taps. Audio is not recorded or saved. The app does not send analytics or crash reports.

## Network connections

Update checks contact GitHub Releases. When you choose to install an update, Soundpane downloads the release archive and SHA-256 checksum, then verifies the checksum and Developer ID signature before replacing the app.

## macOS permissions

Soundpane may request **System Audio Recording Only** access to process app audio. Review this permission in System Settings and grant it only if you use Soundpane's audio controls.

## Release credentials

Never commit `.env` files, Apple app-specific passwords, Apple ID passwords, Developer ID private keys or certificate exports, provisioning profiles, GitHub tokens, or notary credentials. Keep local release credentials in ignored local configuration. Store CI release credentials in the repository's GitHub Actions `release` environment, using Secrets for sensitive values and Variables only for non-sensitive values.

Release workflows should expose credentials only to the steps that need them and remove temporary signing material when the job finishes. Public signing metadata identifies the publisher; it is not a substitute for protecting the certificate's private key.

## If a credential is exposed

Revoke or rotate it immediately, replace the affected GitHub Actions environment value, and review recent workflow runs. If a Developer ID private key or certificate export was exposed, revoke the certificate with Apple and issue a replacement.
