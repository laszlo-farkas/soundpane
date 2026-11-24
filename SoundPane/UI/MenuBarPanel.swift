import AppKit
import SwiftUI

struct MenuBarPanel: View {
    @ObservedObject var model: SoundPaneModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            panelTitle
            PopoverDivider()
            SystemOutputCard(
                state: model.systemOutput,
                devices: model.devices,
                onVolume: { model.setSystemVolume($0) },
                onMuted: { model.setSystemMuted($0) },
                onOutput: { model.setSystemOutputDevice(uid: $0) }
            )

            if !model.outputDeviceControls.isEmpty {
                PopoverDivider()
                OutputDevicesCard(
                    devices: model.outputDeviceControls,
                    onVolume: { model.setOutputDeviceVolume(uid: $0, volume: $1) },
                    onMuted: { model.setOutputDeviceMuted(uid: $0, isMuted: $1) },
                    onListeningMode: { model.setHeadphoneListeningMode($1, deviceUID: $0) }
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
                ScrollView(.vertical, showsIndicators: model.rows.count > 4) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(model.rows) { row in
                            if row.id != model.rows.first?.id {
                                PopoverDivider()
                            }
                            AppAudioRow(row: row, devices: model.devices, model: model)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .contentMargins(.trailing, ControlCenterMetrics.scrollIndicatorGutter, for: .scrollContent)
                .frame(maxHeight: 400)
            }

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
    }

    private var panelTitle: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SoundPane")
                    .font(.body.weight(.semibold))
                Text("Per-app volume and output")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                Button {
                    SoundPanePreferences.open()
                } label: {
                    Image(systemName: "gearshape")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.borderless)
                .help("Settings")
                .accessibilityLabel("Settings")

                Button {
                    model.isAddingApp = true
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.borderless)
                .help("Add app")
                .accessibilityLabel("Add app")

                Button {
                    model.resetAll()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.borderless)
                .disabled(!model.hasCustomSettings)
                .help("Reset all to system volume")
                .accessibilityLabel("Reset all")
            }
        }
        .padding(.bottom, 2)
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
    @ObservedObject var model: SoundPaneModel

    var body: some View {
        VStack(alignment: .leading, spacing: ControlCenterMetrics.controlRowSpacing) {
            HStack(alignment: .center, spacing: 0) {
                PanelRowHeader(title: row.displayName, subtitle: rowSubtitle, icon: appIcon)
                rowActions
            }

            VolumeWithOutputRow(
                value: Binding(
                    get: { row.setting.volume },
                    set: { model.setVolume(bundleID: row.bundleID, volume: $0) }
                ),
                isEnabled: !row.setting.isMuted
            ) {
                if !appOutputDevices.isEmpty {
                    OutputDevicePicker(
                        devices: appOutputDevices,
                        includesSystemOutput: true,
                        selection: outputSelection
                    )
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Volume for \(row.displayName)")
            .accessibilityValue("\(row.setting.percent) percent")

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
        HStack(spacing: 2) {
            if row.isPinned && row.isAwaitingAudio {
                removePinButton
            }
            muteButton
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
                .frame(width: 28, height: 28)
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
                .frame(width: 28, height: 28)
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