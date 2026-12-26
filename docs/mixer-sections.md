# Mixer sections

Click **Output** or **Input** to collapse that section. When collapsed,
the header shows the selected system device if one is available. The mixer
remembers each collapse state. In **Settings → General → Menu bar mixer**,
hide either section entirely and return there to show it again. The Apps
section and individual app routing stay available.

Input uses the same stacked device layout as Output. **Set Default** changes
the macOS default microphone. Apps with their own explicit selection may
ignore it. Input gain sliders read and set hardware controls that the device
actually exposes in the Core Audio input scope; an unsupported device shows a
read-only meter track instead. If device-wide gain is unavailable, Soundpane
can use channel controls only when all input channels report writable gain.
It does not change output volume or apply an artificial microphone boost.

With the Input section open, Soundpane meters all compatible connected
inputs automatically. macOS remembers the first Microphone permission
decision. Soundpane does not prompt again if permission was denied; the user
can change it in System Settings. Capture stops when the mixer closes, Input
is hidden or collapsed, or the Mac sleeps. Disconnected devices stop
individually; levels remain unavailable when an input does not deliver data
or cannot run concurrently. No sound is recorded, saved, played back or
uploaded. The mic icon at a pinned app and **Apps using input**
show active input streams that macOS attributes to each app, not individual
app mic levels, gain controls, or routing.

The built-in Apple Phone app is available to pin when installed. Pinning
adds it to the app list; call audio can still be attributed to a different
macOS process depending on the OS and call type.

## Verification for GitHub issue #10

- `xcodebuild -project Soundpane.xcodeproj -scheme Soundpane -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath <private-build-dir> CODE_SIGNING_ALLOWED=NO test`: all 76 tests passed, including available/unavailable input selection and exact Phone bundle eligibility.
- A separate native fixture hosted the real mixer with fake input/output devices
  and a pinned app. Verified collapsing Output, expanding Input, seeing the
  system microphone picker, and hiding Input while the pinned app remained
  available. The fixture did not open an input stream.
- On the test Mac, read-only enumeration found both a Core Audio input and the
  installed Phone app in the actual catalog. The system microphone was not
  switched during the test, and no real call routing was exercised.


## Input-meter verification

The Apple Silicon test suite covers normalization, app/helper grouping and
exclusion of Soundpane's own meter. Native development previews show the
mixer and Phone picker with fictional levels and input activity. The real
microphone and an active Phone call were not used for these tests.


## Input device rows

All 79 automated tests passed on Apple Silicon. The new test sends a
clamped gain request to the exact selected device, rejects unsupported gain
and non-finite values, and verifies readback after failure without changing
the default input or current output. The native preview uses fictional
devices, levels and gains. No live hardware gain was changed.


## Automatic meter lifecycle

Synthetic tests verify that different input UIDs publish independent levels,
a missing device does not block the rest, removing it closes only its session,
and dismissing the mixer cancels queued starts before they reach a capture
session. Closing and reopening uses a new presentation, never a stale level.
The tests do not activate physical microphones or verify that a particular
combination of audio drivers allows simultaneous access.

## Hide individual devices, active output apps, and automatic restoration

In **Settings → Audio Devices**, hide individual input or output devices by
their stable device UID. The two directions are independent, even when one
physical device has both. This only changes Soundpane's lists and per-app
picker choices; it does not disable a device, alter an existing app route,
or change microphone permission. The current system default stays visible.
A hidden selected app output remains labelled in that app's picker, including
an unavailable saved output; choose System Output to clear the route or show
the device again in Settings. Disconnected hidden devices stay manageable.

In **Settings → General → Menu bar mixer**, optionally show only apps whose
output stream is active according to macOS. This includes new unpinned apps
and excludes idle pinned and input-only apps from the view. Active output
does not prove audible audio (a stream may be silent or muted). Switching
the view preserves pins, individual settings and routing. Simply appearing
as an unpinned row does not create a passthrough capture/tap; adjusting its
volume, route, mute or explicitly pinning it remains a user action.

In **Audio Devices**, independently opt in to restoring the current system
default input or output. This is best-effort automatic restoration, not a
system-wide lock or a guarantee against competing apps. Soundpane waits for
a stable change, spaces attempts, and allows at most three automatic
attempts per enable/retry (or new Soundpane launch) even when another app repeatedly changes it back.
It waits while the device is unavailable or the Mac sleeps. Explicitly
switching a default in Soundpane turns restoration off for that direction;
Stop/Retry is available, and queued automatic changes are revocable before
entering the HAL setter. A change already inside that synchronous setter
cannot be cancelled. Device gain and app-specific settings are independent.
The preferences are off by default.

Verification: all 100 native tests passed in the isolated Apple Silicon
development build, including synthetic input/output default changes during
target preflight, queued permit revocation, stale manual choices and blocked
wake discovery. Offscreen native SwiftUI previews cover dark/light Audio
Devices settings and the active-only mixer with fictional devices and apps.
A separate hardware trial on Apple Silicon used the real Core Audio default
output setter and production restoration logic. The Mac speakers were
changed briefly to a connected display and restored in one guarded attempt;
original input/output defaults and readable levels remained unchanged. A
separate owned silent output-only stream appeared as an unpinned active row
and disappeared after stopping. No microphone capture, real user app tap,
permission prompt, physical gain adjustment or input switch was performed.
Only one selectable microphone was connected; multi-input, Bluetooth,
real sleep/wake and Intel hardware behavior remain unverified.
