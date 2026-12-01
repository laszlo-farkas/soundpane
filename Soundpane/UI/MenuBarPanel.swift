import AppKit
import SwiftUI

struct MenuBarPanel: View {
    @ObservedObject var model: SoundpaneModel
    @ObservedObject private var updates: UpdateCoordinator

    init(model: SoundpaneModel) {
        self.model = model
        _updates = ObservedObject(wrappedValue: model.updates)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            panelTitle
            PopoverDivider()
            if model.outputDeviceControls.isEmpty {
                Text("No output devices found.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                OutputDevicesCard(
                    devices: model.outputDeviceControls,
                    outputMeterLevels: model.outputMeterLevels,
                    referencedOutputUIDs: Set(
                        model.rows.compactMap {
                            let uid = $0.outputPickerSelection
                            return uid.isEmpty ? nil : uid
                        }
                    ),
                    onVolume: { model.setListedOutputVolume(uid: $0, volume: $1) },
                    onMuted: { model.setListedOutputMuted(uid: $0, isMuted: $1) },
                    onListeningMode: { model.setHeadphoneListeningMode($1, deviceUID: $0) },
                    onSetDefault: { model.setSystemOutputDevice(uid: $0) }
                )
            }

            if let statusMessage = model.statusMessage {
                PopoverDivider()
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 2)
            }

            if model.rows.isEmpty {
                PopoverDivider()
                emptyState
            } else {
                PopoverDivider()
                PanelSectionLabel(title: "Apps")
                ScrollView(.vertical, showsIndicators: appsScrollShowsIndicators) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(model.rows) { row in
                            if row.id != model.rows.first?.id {
                                PopoverDivider()
                            }
                            AppAudioRow(row: row, devices: model.devices, model: model)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollContentBackground(.hidden)
                .contentMargins(.trailing, appsScrollContentTrailingMargin, for: .scrollContent)
                .padding(
                    .trailing,
                    appsScrollShowsIndicators ? -ControlCenterMetrics.appsScrollBarOutset : 0
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(maxHeight: 340)
            }

            PopoverDivider()
            Toggle("Check updates automatically", isOn: $updates.checksAutomatically)
                .toggleStyle(.switch)
                .font(.caption)

            if let stamp = BuildInfo.debugStamp {
                PopoverDivider()
                Text("Debug \(stamp)")
                    .font(.caption2)
                    .foregroundStyle(.quaternary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .sheet(isPresented: $model.isAddingApp) {
            AddAppSheet(
                candidates: model.addAppCandidates,
                onPick: { model.addPinnedApp($0) },
                onCancel: { model.isAddingApp = false }
            )
        }
        .padding(ControlCenterMetrics.contentPadding)
        .frame(width: ControlCenterMetrics.panelWidth)
        .nativeMenuBarPopoverSurface()
        .background { MenuBarExtraWindowConfigurator() }
        .fixedSize(horizontal: true, vertical: true)
        .environment(\.controlActiveState, .active)
        .onAppear { model.refresh() }
        .onReceive(Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()) { _ in
            model.refreshMeterLevels()
        }
    }

    private var panelTitle: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Soundpane")
                    .font(.body.weight(.semibold))
                Text("Per-app volume and output")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                Button {
                    if UsageLicenseGate.isAccepted {
                        SoundpanePreferences.open()
                    } else {
                        UsageLicenseWindowController.shared.presentRequired()
                    }
                } label: {
                    Image(systemName: "gearshape")
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.borderless)
                .help("Settings")
                .accessibilityLabel("Settings")

                Button {
                    model.isAddingApp = true
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.borderless)
                .help("Add app")
                .accessibilityLabel("Add app")

                Button {
                    model.resetAll()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.borderless)
                .disabled(!model.hasCustomSettings)
                .help("Reset all to system volume")
                .accessibilityLabel("Reset all")
            }
        }
        .padding(.bottom, 2)
    }

    private var appsScrollShowsIndicators: Bool { model.rows.count > 4 }

    private var appsScrollContentTrailingMargin: CGFloat {
        appsScrollShowsIndicators
            ? ControlCenterMetrics.appsScrollContentTrailingGutter
            : ControlCenterMetrics.scrollContentTrailingInset
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No apps yet")
                .font(.body.weight(.medium))
            Text("Use + above to add an app. Levels apply when it plays audio.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }

}

private struct AppAudioRow: View {
    let row: AppRowState
    let devices: [OutputDeviceSnapshot]
    @ObservedObject var model: SoundpaneModel

    var body: some View {
        VStack(alignment: .leading, spacing: ControlCenterMetrics.controlRowSpacing) {
            HStack(alignment: .center, spacing: 0) {
                PanelRowHeader(title: row.displayName, subtitle: rowSubtitle, icon: appIcon)
                rowActions
            }

            ControlCenterVolumeSlider(
                value: Binding(
                    get: { row.setting.volume },
                    set: { model.setVolume(bundleID: row.bundleID, volume: $0) }
                ),
                isEnabled: true,
                maximum: AppAudioSetting.maxVolume,
                meterLevel: row.isProducingAudio ? (model.appMeterLevels[row.bundleID] ?? 0) : 0
            ) {
                muteButton
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Volume for \(row.displayName)")
            .accessibilityValue("\(row.setting.percent) percent")

            if row.setting.volume > 1, !row.setting.isMuted {
                HStack(alignment: .top, spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text("Levels above 100% can damage hearing. Reduce if audio distorts.")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Hearing safety warning. Levels above 100% can damage hearing. Reduce if audio distorts.")
            }

            if let note = row.fallbackNote {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, ControlCenterMetrics.rowVerticalPadding)
        .animation(.easeInOut(duration: 0.18), value: row.id)
    }

    private var rowActions: some View {
        HStack(spacing: 4) {
            if row.isPinned && row.isAwaitingAudio {
                removePinButton
            }
            if !appOutputDevices.isEmpty {
                OutputDevicePicker(
                    devices: appOutputDevices,
                    includesSystemOutput: true,
                    selection: outputSelection
                )
            }
        }
    }

    private var rowSubtitle: String? {
        if row.isProducingAudio { return "Playing now" }
        if row.isAwaitingAudio {
            return row.setting.isPassthrough ? "Waiting for audio" : "Saved for next playback"
        }
        return "Idle"
    }

    private var appOutputDevices: [OutputDeviceSnapshot] {
        var list = devices
        if let saved = row.setting.outputDeviceUID,
           !devices.contains(where: { $0.uid == saved }),
           let name = row.setting.outputDeviceName {
            list.append(OutputDeviceSnapshot(uid: saved, name: name))
        }
        return list
    }

    private var removePinButton: some View {
        Button {
            model.removePinnedApp(bundleID: row.bundleID)
        } label: {
            Image(systemName: "minus.circle")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
        }
        .buttonStyle(.borderless)
        .help("Remove from list")
        .accessibilityLabel("Remove \(row.displayName)")
    }

    private var muteButton: some View {
        Button {
            model.setMuted(bundleID: row.bundleID, isMuted: !row.setting.isMuted)
        } label: {
            Image(systemName: row.setting.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .imageScale(.medium)
                .foregroundStyle(row.setting.isMuted ? .secondary : .primary)
                .frame(width: 26, height: 26)
        }
        .buttonStyle(.borderless)
        .help(row.setting.isMuted ? "Unmute" : "Mute")
        .accessibilityLabel(row.setting.isMuted ? "Unmute \(row.displayName)" : "Mute \(row.displayName)")
    }

    private var outputSelection: Binding<String> {
        Binding(
            get: { row.outputPickerSelection },
            set: { newValue in
                if newValue.isEmpty {
                    model.setOutputDevice(bundleID: row.bundleID, uid: nil, name: nil)
                } else {
                    let name = devices.first(where: { $0.uid == newValue })?.name ?? row.setting.outputDeviceName
                    model.setOutputDevice(bundleID: row.bundleID, uid: newValue, name: name)
                }
            }
        )
    }

    private var appIcon: NSImage {
        if row.pid > 0, let icon = NSRunningApplication(processIdentifier: row.pid)?.icon {
            return icon
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: row.bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .application)
    }
}
