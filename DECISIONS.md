# Soundpane decisions

### The default build is not sandboxed

The **Soundpane** scheme signs with an empty entitlements file. Process taps are the whole product, and a sandboxed build that cannot create a tap would fail that with no recovery except a rebuild. Published reports disagree: EqualizerForMac's sandboxed probe saw render callbacks with the App Sandbox and `com.apple.security.device.audio-input` (https://github.com/IsaiahDupree/EqualizerForMac/commit/cc9bb0424a9d26c80054e55ff576077d8c6c8fee), while CoreAudioTapKit and Cachalot say taps are unavailable in the sandbox (https://github.com/CJStanfield/CoreAudioTapKit, https://cachalot.app/en/blog/record-system-audio-macos). Apple's own sample only requires `NSAudioCaptureUsageDescription` and macOS 14.2 (https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps). This environment cannot hear audio, so the default follows the path that does not depend on the disputed sandbox behavior.

The **Soundpane Sandboxed** scheme still builds. It uses `Soundpane/Soundpane-Sandboxed.entitlements` (`app-sandbox` plus `device.audio-input`, the pair from the probe that succeeded). That is the Mac App Store-shaped build. It was not submitted, and App Review of system-audio capture is a separate risk from whether the API runs.

### The default build does not request the microphone

`com.apple.security.device.audio-input` is only on the sandboxed scheme. The default app does not need it: system-audio capture is the separate `NSAudioCaptureUsageDescription` prompt, not microphone access. Darko Tasevski ran a sandboxed tap with that usage string and no extra entitlement (https://darkotasevski.dev/writing/capturing-macos-system-audio-with-a-core-audio-process-tap/). Keeping the key off the default build avoids a microphone prompt for a feature that does not use the microphone. The sandboxed scheme keeps the key because the only probe that demonstrated a sandboxed tap included it.

### Per-app boost requires a one-time hearing-safety acceptance

Pinned apps can be boosted above 100% (up to 200%). Users must accept a **Terms of Use and Hearing Safety** dialog once (`UsageLicenseGate`); declining quits the app. Volume above 100% is rejected in the model until accepted. The text is viewable again from Settings.

### The panel is an `NSStatusItem` popover

`NSStatusItem` + `NSPopover` gives left-click toggle, right-click Quit/Settings, and click-outside dismiss without fighting `MenuBarExtra` context menus. The popover hides its anchor arrow (`shouldHideAnchor`) because menu-bar icons reorder and the triangle misaligns. After show, the panel is re-shown a few times on short delays so height settles once SwiftUI finishes its first layout; clamping only pulls the window in when it would leave the visible frame. Chrome uses a single `.menu` vibrancy layer—no stacked SwiftUI backdrop on top of the system popover glass. Volume sliders show a live percent label (`0%`…`200%` on apps).

### Quit tears taps down; signal handlers do not

`muteBehavior` is `.mutedWhenTapped`, so the original stream is silent only while the tap is being read. FavTray describes the app's own audio returning if the mixer quits or crashes (https://favtray.com/blog/per-app-volume-mac-without-driver). Quit in the panel calls `shutdown()` before exit, which stops every aggregate and destroys every tap. A `kill -9` cannot run that code. Private taps are described as going away with the creating process (https://victorantos.com/posts/macos-process-taps-tapelark/). Handlers for `SIGSEGV` and friends were not added: Core Audio teardown allocates and takes locks, which is not safe in a signal handler and can hang the crash instead of releasing audio.

### Minimum system is macOS 14.2

Process taps shipped in macOS 14.2 (`API_AVAILABLE(macos(14.2))` on `AudioHardwareCreateProcessTap`). The project does not require macOS 15. The target gain is a relaxed atomic bit pattern (`atomic_store_explicit` / `atomic_load_explicit` on a `UInt32`), which is in the 14.2 SDK. The one-pole smoother stays on the audio thread. https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps

### No driver, one tap per adjusted app

An app at 100%, unmuted, on the system output is not tapped unless it is pinned in the list and playing now (so live meters and mute work immediately). Per-app boost above 100% (up to 200%) is tap gain, so it is always intercepted like any sub-unity volume. Anything else gets one private stereo mixdown tap of that app's Core Audio process objects, with `.mutedWhenTapped`, wrapped in a private aggregate whose clock master is the chosen output device. The IO callback multiplies samples by the slider gain and writes them to that device. Several apps are several aggregates; the HAL mixes them onto the hardware.

The tap list uses `kAudioAggregateDeviceTapListKey` and `kAudioSubTapDriftCompensationKey` so the tap follows the output device's clock. `kAudioAggregateDeviceTapAutoStartKey` is on, so the callback runs when the tapped app is producing audio instead of spinning while it is silent.

Stereo mixdown is the format. A surround app is folded to two channels while it is intercepted. Per-stream channel layouts were left out of 1.0.

### The original stream is silenced only while we play our copy

`.unmuted` would play the app twice. `.muted` would leave it silent if we failed before reading. `.mutedWhenTapped` silences the original for as long as the callback is running. If creating the aggregate or starting the device fails, the tap is destroyed so a failed route does not keep the app quiet.

Our own process is not in the tap. The callback writes to the output device, and that write is not part of the tapped app, so it does not feed back.

### Finding apps and devices

Core Audio's `kAudioHardwarePropertyProcessObjectList` plus `kAudioProcessPropertyIsRunningOutput` is the list of apps producing audio. The settings key is the parent app, not the process that happens to be rendering.

`responsibility_get_pid_responsible_for_pid` names that parent. A bundle ID that ends in `.helper`, or contains `.helper.`, is stored as the part before `.helper` (`com.google.Chrome.helper` and `com.google.Chrome.helper.renderer` are `com.google.Chrome`). `com.apple.WebKit.GPU`, `com.apple.WebKit.WebContent`, and `com.apple.WebKit.Networking` are not their own app: they use the responsible app's bundle ID, which is Safari when Safari is playing. A process with no bundle ID is `exec:` plus the executable name, not the localized display name. Every producing child `AudioObjectID` for that key is one tap, and the slider is saved under the same key. The row title is the responsible app's name, so Chrome and Safari do not show up as Helper or WebKit.

Property listeners on the process list, each process's running-output flag, the device list, and the default output device are the primary updates. Each routed hardware device is also watched for nominal sample rate, stream format, and `DeviceIsAlive`, and a change rebuilds that route so the smoother matches the new rate. A 5 second timer, with a 1 second tolerance, repeats the same refresh in case a listener is missed across sleep. A 0.25 second debounce collapses a burst of device changes. None of this polls audio samples. Property lists are trimmed to the size the HAL writes back.

The panel also keeps an app for three minutes after it stops, so the slider is still there between tracks. The tap itself is removed when the app is not producing, which releases the mute. When it plays again, the saved setting is applied, including after the process id changes.

`coreaudiod` is hidden. Tapping the audio server is not useful and is a good way to make the machine silent.

### Missing devices, sleep, and Bluetooth

The saved device UID is not overwritten when it disappears. The route falls back to the current system output when that device is still present, and otherwise to the first listed output. The row says "system output" only when the fallback is the real default. When the fallback is some other device, the row names that device. The output menu shows the device that is actually in use while the saved device is away, and shows the saved device again when it returns. When the saved UID is back in the device list, the route is rebuilt onto it.

Sleep sets a `sleeping` flag, destroys every tap and aggregate, and clears the applied routes. Refresh and publish do nothing until wake, so a device-list listener or the safety timer cannot rebuild a tap while the machine is going to sleep. Wake clears the flag and forces one engine sync even if the resolved routes match. The 1.5 second and 4 second follow-ups still run, because Bluetooth often returns late, and they are cancelled on the next sleep and in `stop()`.

Built-in outputs usually expose `kAudioDevicePropertyVolumeScalar` on output element 0. Bluetooth often exposes `kAudioHardwareServiceDeviceProperty_VirtualMainVolume` instead, which is what the menu bar and Control Center slider drives; Soundpane uses that when needed. Apple headphones can expose undocumented HAL properties `lstm` (listening mode) and `lsms` (supported modes) on a BT output endpoint sibling; Soundpane uses those for Off, Transparency, Adaptive, and Noise Cancellation. Spatialize Stereo (Off, Fixed, Head Tracked) has no public setter; Soundpane links to Sound settings.

Soundpane’s system output picker sets the Mac default device. Bluetooth as the default can change how macOS drives that radio (for example headset vs stereo), and the master slider there affects every stream on that device, including tapped apps on System Output. Routing an app to a Bluetooth device while the Mac default stays on built-in speakers is a separate path and often sounds better; the panel says so when a Bluetooth device is the system output.

When the device list or default output changes, refresh runs immediately (not only after the 0.25 second debounce) and follow-ups fire at 0.75, 2, and 4 seconds so AirPods and other Bluetooth outputs can finish coming up before route start is retried. Bluetooth routes use a larger IO buffer (2048 frames on the device and aggregate), slightly slower gain smoothing, no sub-tap drift compensation (it often crackles on AirPods), and rebuild when the tap sample rate diverges from the headset output. Process-object hold after playback pauses is ~2 seconds so brief Bluetooth silence does not tear the tap down. The engine re-syncs when resolved routes change. A system default change alone does not tear down live taps when an app is still routed to the same output UID. Route resolution still honors a saved device when the HAL reports it alive but the device list snapshot omits it briefly. While audio was playing, a ~1s hold keeps process object IDs in the route list across short `isRunningOutput` gaps, and the engine defers teardown ~0.45s when a route drops so taps are not destroyed during transient churn.

A route is remembered only after `AudioDeviceStart` succeeds. A denied capture prompt or a transient start failure is retried on the next refresh, including the safety timer. If the output format cannot be read, or the tap's trailing buffers are not the tap's channel count and sample rate, the tap is destroyed and the app is left on the system mix. Teardown skips `AudioDeviceStop` when the aggregate or the hardware device is already dead, because that call can block when Bluetooth disappears, and it still destroys the aggregate and the tap. A failed `AudioHardwareDestroyProcessTap` keeps the tap ID and retries it; a second tap is not created for that app while the first one is stuck.

### Persistence

UserDefaults, one JSON dictionary, keyed by bundle ID. Empty or corrupt documents load as no settings. One corrupt entry is skipped. A setting that is full volume, unmuted, and system output is not stored. Per-app volume is clamped to 0...2 (200% boost via the tap gain). System output device sliders stay 0...1. For app gain above 100% only, the tap renderer divides by the output device’s software volume scalar so boosted gain stays audible when the master slider is down; peaks may still clip past 0 dBFS. At or below 100% app gain, master volume attenuates the tap like any other stream.

### Gain on the audio thread

The per-sample loop is C (`SoundpaneRender.c`). The Debug scheme is `-Onone`, and the HAL thread does not run that Swift loop. The callback loads the target gain once, as a relaxed atomic `UInt32` bit pattern, and advances a one-pole smoother (about 10 ms) that is written only on the audio thread. It does not allocate, lock, log, or hop to the main actor.

Every output buffer is cleared with `memset` before the loop. Extra channels, and any tail past the tap, stay silent. A one-channel device averages the tap's first two channels.

An aggregate's input list is the hardware device's inputs first, then the tap. On AirPods and USB headsets buffer 0 is the microphone, so the renderer starts at the tap's buffer offset. The offset is the buffer count of those hardware input streams. The streams after them must be 32-bit float, at the tap's sample rate, and add up to the tap's channel count. Anything else destroys the tap and leaves the original stream playing. The same fail-closed path is used when an output or stream format cannot be read. The HAL aggregate callback is 32-bit float; a format that says otherwise is not tapped.

### Release uses the hardened runtime

Release and Release-Sandboxed set `ENABLE_HARDENED_RUNTIME` to YES. Debug stays off so a debugger can attach. CI runs the Soundpane scheme's tests and also builds the Soundpane-Sandboxed scheme. The sandboxed scheme is not the default: see the sandbox decision above.

### What 1.0 does not do

No EQ, hotkeys, notch UI, or music-service integration. No boost above 100%. No third-party packages.

## Mixer responsiveness and Settings handoff

The production monitor, HAL discovery, output writes, tap routing, delayed
teardown, and meter reads run on one serial audio-control queue. The realtime
renderer stays on Core Audio's callback thread. The UI publishes cached
snapshots on main; refresh bursts leave at most one trailing discovery, while
a route already in flight is followed by the latest requested app settings.
A sleep or quit generation invalidates late results. Device follow-ups after
wake refresh discovery without replaying the wake transition. The IO block
owns its renderer state until Core Audio releases the block.

The menu keeps its existing content in a nonactivating AppKit panel. Opening
Settings orders its window once, with a single activation on the next AppKit
turn, not timed focus retries. Reading the login-item status is asynchronous:
only an explicit toggle can register or unregister the app. A pending
approval is not registered again. The meter timer runs only with the mixer
open and meter changes do not restyle the AppKit window tree.

Slow discovery and route operations are logged locally at 100 ms or above
under the responsiveness category without adding names or device IDs.

### Standalone mixer surface (1.0.18)

The fullscreen-capable status panel no longer inherits popover material.
Its mixer content paints the system window background in both appearances
while keeping only the rounded exterior corners transparent. The panel
does not run the old popover material configurator. The Add App sheet,
panel placement, input, and audio routing are unchanged.
