<div align="center">

<img src="https://raw.githubusercontent.com/laszlo-farkas/soundpane/main/Soundpane/Assets.xcassets/AppIcon.appiconset/icon_128x128.png" width="96" height="96" alt="Soundpane" />

# Soundpane

**Per-app volume, output routing, and microphone controls from the menu bar**

![License](https://img.shields.io/badge/license-BSD--3--Clause-blue)
![CI](https://img.shields.io/github/actions/workflow/status/laszlo-farkas/soundpane/soundpane.yml?branch=main&label=CI)
![Release](https://img.shields.io/github/actions/workflow/status/laszlo-farkas/soundpane/release.yml?event=push&label=Release)
![macOS](https://img.shields.io/badge/macOS-14.2%2B-000000?logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-5-FA7343?logo=swift&logoColor=white)
![Version](https://img.shields.io/github/v/release/laszlo-farkas/soundpane?label=version)

![Menu bar](https://img.shields.io/badge/menu%20bar-app-4D4D4D)
![Core Audio](https://img.shields.io/badge/Core%20Audio-process%20taps-0A84FF)
![App Sandbox](https://img.shields.io/badge/App%20Sandbox-not%20used-8E8E93)
![Signed](https://img.shields.io/badge/signed-Developer%20ID%20%2B%20notarized-success)

<br>

<p><sub>Free and open source. Tips help me maintain releases, signing, and macOS compatibility for this repo.</sub></p>

<a href="https://paypal.me/laszlofarkas78/5USD">
  <img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-$5-FF8406?style=for-the-badge&logo=buymeacoffee&logoColor=white" alt="Buy me a coffee ($5)">
</a>
&nbsp;
<a href="https://paypal.me/laszlofarkas78">
  <img src="https://img.shields.io/badge/Support%20this%20project-Any%20amount-168B75?style=for-the-badge&logo=paypal&logoColor=white" alt="Support this project (choose any amount)">
</a>

<br>

<hr style="width: 55%; margin: 1.25em auto; border: 0; border-top: 1px solid #8b949e; opacity: 0.35;">

<p>
  <a href="#watch-the-demo">Demo</a> · <a href="#screenshots">Screenshots</a> · <a href="#why">Why</a> · <a href="#install">Install</a> · <a href="#permissions-and-privacy">Permissions &amp; privacy</a> · <a href="#what-the-panel-does">Using the panel</a> · <a href="#develop">Develop</a> · <a href="#support">Support</a> · <a href="https://github.com/laszlo-farkas/soundpane/releases/latest">Releases</a>
</p>

</div>

Soundpane is a menu bar app for macOS 14.2 and later. It sets a volume for each app that is playing audio, and it can send that app to a different output device. System volume stays where it is: Spotify can stay at 40% on the speakers while a Zoom call stays at 100% on headphones.

It does this with Core Audio process taps. There is no kernel extension, no virtual audio device, and no extra driver. For an app you have adjusted, Soundpane taps that app's output, silences the original while the tap is playing, applies your volume, and plays the result on the device you picked. At 100%, unmuted, on the system output, the app is left alone.

The mixer also lets you choose the Mac’s default microphone, adjust input gain where the device supports it, and see live input levels while the Input section is open.

## Watch the demo

### 18-second trailer

[![Watch the Soundpane 1.0.20 trailer. The native mixer shows pinned apps with fictional devices and levels.](docs/screenshots/soundpane-1.0.20-trailer.png)](https://youtu.be/-_xclTyTEnU)

[Watch on YouTube](https://youtu.be/-_xclTyTEnU) · [Watch on the Soundpane site](https://laszlo-farkas.com/apps/soundpane/#trailer)

### Soundpane overview

[![Watch the Soundpane demo. The mixer shows Chrome and Music volume, microphone levels, and the default input.](docs/screenshots/soundpane-demo-input-controls.jpg)](https://youtu.be/5oogcT6RhPY)

[Watch on YouTube](https://youtu.be/5oogcT6RhPY) · [Watch on the Soundpane site](https://laszlo-farkas.com/apps/soundpane/#demo)

### Soundpane 1.0.20: New mixer controls

[![Watch the Soundpane 1.0.20 demo. The native mixer shows active output apps, with fictional devices and apps.](docs/screenshots/soundpane-1.0.20-new-features.png)](https://youtu.be/_wENX15uy_A)

[Watch on YouTube](https://youtu.be/_wENX15uy_A) · [Watch on the Soundpane site](https://laszlo-farkas.com/apps/soundpane/#new-features-demo)

## Screenshots

A closer look at Soundpane. Select any image to view it at full size.

<table>
  <tr>
    <td width="50%" valign="top" align="center">
      <a href="docs/screenshots/audio-panel-cropped.png"><img src="docs/screenshots/audio-panel-cropped.png" width="300" alt="Soundpane menu bar panel with output volume controls, per-app volume sliders, and output selectors" /></a>
      <p align="left"><strong>Audio at your fingertips</strong><br>Adjust output levels and each pinned app’s volume, mute, and audio destination from the menu bar.</p>
      <a href="docs/screenshots/input-mixer.png"><img src="docs/screenshots/input-mixer.png" width="300" alt="Soundpane input mixer with default selector, microphone gain sliders and simultaneous live level meters" /></a>
      <p align="left"><strong>Microphone controls</strong><br>Choose a default input, adjust supported hardware gain, and see live levels. Example device names and levels shown.</p>
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshots/pinned-apps-cropped.png"><img src="docs/screenshots/pinned-apps-cropped.png" width="100%" alt="Pinned Apps settings showing Zoom and Podcasts with add, reorder, and remove controls" /></a>
      <p><strong>Your apps, in your order</strong><br>Pin the apps you want to control. Add, remove, and reorder them to keep your audio controls close at hand.</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/screenshots/general-settings-cropped.png"><img src="docs/screenshots/general-settings-cropped.png" width="100%" alt="Soundpane General settings with launch at login, Terms of Use and Hearing Safety, and app version" /></a>
      <p><strong>Simple setup</strong><br>Choose whether Soundpane opens at login, review the terms and hearing safety guidance, and find the installed version.</p>
    </td>
    <td width="50%" valign="top">
      <a href="docs/screenshots/updates-cropped.png"><img src="docs/screenshots/updates-cropped.png" width="100%" alt="Soundpane Updates settings with automatic update checks enabled and Check for Updates" /></a>
      <p><strong>Stay up to date</strong><br>Manage automatic update checks or check for a new release whenever you choose.</p>
    </td>
  </tr>
</table>

## Why

I made Soundpane because meeting audio was often too quiet compared with the rest of my apps. I didn't want to keep adjusting the volume by hand before, during, and after every meeting.

## Install

Requires **macOS 14.2** or later.

1. Download the latest **`Soundpane-<version>-Release.zip`** from [Releases](https://github.com/laszlo-farkas/soundpane/releases/latest).
2. Unzip, then move **Soundpane.app** into **Applications**.
3. Open Soundpane. Allow **System Settings > Privacy & Security > System Audio Recording Only** when prompted (wording may vary by macOS version).

The public GitHub release is a non-sandboxed Developer ID build, signed and notarized. Bundle ID: `com.laszlo-farkas.soundpane`.

## Permissions and privacy

The GitHub build asks for **System Audio Recording Only** to use Apple’s [Core Audio process taps](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps). The Input meter asks for separate **Microphone** permission when you first open the Input section; macOS remembers your choice. Selecting the default input and adjusting supported gain do not require microphone capture. Soundpane does not request screen recording access.

Soundpane checks which apps are playing audio or using an input and which devices are available. It processes app audio on your Mac to adjust playback volume, route it, or show levels. Input metering stops when the section or mixer closes. Neither microphone nor app audio is saved or uploaded.

## What the panel does

Soundpane has no Dock icon. **Click** the speaker in the menu bar to open the panel; **click outside** the panel (or another app) to dismiss it. **Control-click** or **right-click** the icon for **Settings...** and **Quit Soundpane**.

The mixer lists **Output**, **Input**, and your pinned **Apps**. Collapse Output or Input individually, or hide either section in **Settings → General → Menu bar mixer**. You can also hide individual input/output devices in **Settings → Audio Devices**. This only changes what Soundpane displays; the current system default stays visible, and saved routes are preserved. The same page offers separate, off-by-default automatic restoration of the selected input and output. It is a best-effort feature with bounded attempts, not a system-wide lock.

- **⚙ Settings** opens a normal macOS settings window (version info, **Open at login**, **Pinned Apps**, and **Support** tips). Pin, remove, scroll, and **drag** by the row handle to reorder; order is saved and used in the menu bar list.
- **Input** lists connected microphones. Choose **Set Default**, adjust gain where supported, and see levels for compatible inputs automatically. Apps with their own microphone setting may ignore the system default; Soundpane does not route microphones per app. A mic icon shows reported input activity, not a per-app input level.
- **+** adds apps from an installed-app picker, including Apple’s **Phone** app if present. By default, pinned apps appear in the panel and the list is saved across launches.
- In **Settings → General → Menu bar mixer**, enable **Show only apps with active output** to see apps with a current output stream, including unpinned apps. An active stream can be silent or muted. The preference preserves your pins and settings; simply displaying an active app does not start audio capture or change its routing.
- Each row has a volume slider (up to 200% after accepting the hearing-safety terms), a mute button, and an output picker on the right. **System Output** follows the current default device.
- **↺** (**Reset All to System Volume**) clears every saved volume, mute, and output choice.
- Settings are stored in UserDefaults by the parent app's bundle ID. Chrome helpers and Safari's WebKit processes are saved as Chrome and Safari. A tool with no bundle ID is stored as `exec:` plus its executable name.
- The saved volume, mute, and device are applied again when that app plays. If the device is unplugged, Soundpane uses the system output and moves back when the device returns.

The mixer keeps an opaque system-colored background in light and dark mode so windows behind it do not obscure controls.

## Develop

Open `Soundpane.xcodeproj` and run the **Soundpane** scheme.

To run the latest **App Store-shaped** sandbox build from the terminal (stops any running copy, rebuilds, relaunches):

```bash
./scripts/run-latest.sh
```

That uses the **Soundpane-Sandboxed** scheme and **Debug-Sandboxed**. Override with `SOUNDPANE_SCHEME` or `SOUNDPANE_CONFIGURATION` (for example `Release-Sandboxed`).

A **Developer ID-signed** zip for another Mac (non-sandboxed Release). Signing credentials are **environment variables only** (local `.env` or GitHub Actions secrets); see [`docs/RELEASING.md`](docs/RELEASING.md):

```bash
cp .env.example .env   # fill in SOUNDPANE_SIGN_IDENTITY + team ID locally
./scripts/package-release.sh
```

Output: `dist/Soundpane-<version>-Release.zip`.

In Debug builds the panel footer shows **Debug** and the time the binary was last built so you can confirm you are not looking at an old process.

```bash
xcodebuild -project Soundpane.xcodeproj -scheme Soundpane -destination 'platform=macOS' test CODE_SIGNING_ALLOWED=NO
```

The **Soundpane** scheme is the one to run. It is not sandboxed. **Soundpane Sandboxed** is the same app with the App Sandbox and the audio-input entitlement, for a Mac App Store-shaped build. CI builds that scheme as well as testing Soundpane. The choice is explained in `DECISIONS.md`.

Logs from the audio engine use the subsystem `com.laszlo-farkas.soundpane` in Console.

## Manual test

This was not run on a Mac with audio hardware. CI compiles the app and runs the unit tests only.

Run the **Soundpane** scheme on macOS 14.2 or later, signed as you ship it. Confirm the menu-bar speaker, no Dock icon, and no microphone prompt until Input is opened for metering. Use two sources (Music or Spotify, and a Zoom or Teams call) plus a Chrome or Safari video. Repeat the routing cases on built-in speakers and on a duplex headset (AirPods or a USB headset with a mic).

1. At 100%, unmuted, system output: one source only, no second copy, and the other source is unchanged. System volume is never moved.
2. Music at 40% on speakers, call at 100% on the headset. Each is only on its own device. Drag the slider; it should ramp, not click, and the menu should stay responsive.
3. Mute and unmute. Mute must be silence, not a second full-volume copy. Unmute returns to 40%.
4. Chrome and Safari: one row named for the app, not "Helper" or "WebKit". Its slider moves the video. Quit and relaunch the browser; the saved level returns. Same for Zoom if the call audio is a helper.
5. Unplug the headset mid-audio. Audio falls back within a second, the saved device name stays, and the row says so. Plug it back; audio returns to the headset. Force-quit the headset's Bluetooth radio the same way and confirm the main thread does not beachball.
6. Switch the headset between 44.1 kHz and 48 kHz, and switch the system default output while a custom level is active. Pitch stays correct, and an untapped app keeps playing.
7. Sleep for at least a minute with a custom level active, including while Bluetooth is connected. Wake, unlock, and wait 10 seconds. Audio, level, and device match what you set. Immediately sleep again and wake again. Nothing stays silent.
8. Deny System Audio Recording, then allow it. The app must keep playing at the original level while denied, and the slider must apply after Allow without a relaunch. A failed tap must never be the only copy.
9. Quit from the menu bar icon's context menu. Every app returns to full system output immediately. Force-quit Soundpane from Activity Monitor and confirm the same. Reset All clears volume, mute, and device together. Opening the panel and clicking the desktop dismisses it without quitting.
10. Leave two adjusted apps running for several minutes. Activity Monitor: Soundpane should sit well under a few percent CPU with the panel closed, and at about zero extra CPU when every app is at passthrough. No fan spin, no coreaudiod overload, no dropouts when a third untapped app plays.

## Support

Optional tips via PayPal. Support options are available at the top of this page and in the app under **Settings > Support** (panel gear or context menu > Settings...). The volume panel stays free of donate buttons.

<a href="https://paypal.me/laszlofarkas78/5USD">
  <img src="https://img.shields.io/badge/Buy%20me%20a%20coffee-$5-FF8406?style=for-the-badge&logo=buymeacoffee&logoColor=white" alt="Buy me a coffee ($5)">
</a>
&nbsp;
<a href="https://paypal.me/laszlofarkas78">
  <img src="https://img.shields.io/badge/Support%20this%20project-Any%20amount-168B75?style=for-the-badge&logo=paypal&logoColor=white" alt="Support this project (choose any amount)">
</a>

## License

The **source code** in this repository is licensed under the [**BSD 3-Clause License**](LICENSE). If you redistribute or reuse it (source or binary), you must **keep the copyright notice and license text** and **not use the author's name** to promote a derivative product without permission.

The **Soundpane app** (Mac App Store and [GitHub Releases](https://github.com/laszlo-farkas/soundpane/releases)) is built from this source. Running the app also requires accepting the in-app **Terms of Use and Hearing Safety** (boost above 100%, liability). That is separate from the open-source license on the code.
