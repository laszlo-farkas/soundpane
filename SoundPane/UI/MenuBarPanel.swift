import AppKit
import SwiftUI

struct MenuBarPanel: View {
    @ObservedObject var model: SoundPaneModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if let statusMessage = model.statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                Divider()
            }
            if model.rows.isEmpty {
                emptyState
            } else if model.rows.count > 4 {
                ScrollView {
                    rows
                }
                .frame(maxHeight: 420)
            } else {
                rows
            }
            Divider()
            footer
        }
        .frame(width: 320)
        .environment(\.controlActiveState, .active)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "speaker.wave.2.fill")
                .font(.title3)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text("SoundPane")
                    .font(.headline)
                Text("Volume and output for each app")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(model.rows) { row in
                AppAudioRow(row: row, devices: model.devices, model: model)
                if row.id != model.rows.last?.id {
                    Divider()
                        .padding(.leading, 44)
                }
            }
        }
        .padding(.vertical, 4)
        .animation(.easeInOut(duration: 0.18), value: model.rows.map(\.id))
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "waveform")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("No apps are playing audio")
                .font(.callout)
            Text("Start music or a call and it will show up here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 22)
    }

    private var footer: some View {
        HStack {
            Button("Reset All to System Volume") {
                model.resetAll()
            }
            .disabled(!model.hasCustomSettings)
            Spacer(minLength: 8)
            Button("Quit") {
                NSApp.terminate(nil)
            }
        }
        .buttonStyle(.borderless)
        .font(.subheadline)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct AppAudioRow: View {
    let row: AppRowState
    let devices: [OutputDeviceSnapshot]
    @ObservedObject var model: SoundPaneModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            icon
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(row.isProducingAudio ? Color.green : Color.secondary.opacity(0.45))
                        .frame(width: 6, height: 6)
                        .accessibilityLabel(row.isProducingAudio ? "Playing" : "Played recently")
                    Text(row.displayName)
                        .font(.body)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(row.setting.percent)%")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button {
                        model.setMuted(bundleID: row.bundleID, isMuted: !row.setting.isMuted)
                    } label: {
                        Image(systemName: row.setting.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .frame(width: 20)
                    }
                    .buttonStyle(.borderless)
                    .help(row.setting.isMuted ? "Unmute" : "Mute")
                    .accessibilityLabel(row.setting.isMuted ? "Unmute \(row.displayName)" : "Mute \(row.displayName)")
                }
                Slider(
                    value: Binding(
                        get: { row.setting.volume },
                        set: { model.setVolume(bundleID: row.bundleID, volume: $0) }
                    ),
                    in: 0...1
                )
                .disabled(row.setting.isMuted)
                .opacity(row.setting.isMuted ? 0.45 : 1)
                .accessibilityLabel("Volume for \(row.displayName)")
                .accessibilityValue("\(row.setting.percent) percent")
                HStack(spacing: 8) {
                    Text("Output")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Picker("Output", selection: outputSelection) {
                        Text("System Output").tag("")
                        if let saved = row.setting.outputDeviceUID,
                           !devices.contains(where: { $0.uid == saved }) {
                            Text(row.setting.outputDeviceName ?? "Unavailable device").tag(saved)
                        }
                        ForEach(devices) { device in
                            Text(device.name).tag(device.uid)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(maxWidth: 180)
                }
                if let note = row.fallbackNote {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var icon: some View {
        Image(nsImage: appIcon)
            .resizable()
            .frame(width: 28, height: 28)
            .accessibilityHidden(true)
    }

    private var appIcon: NSImage {
        if let icon = NSRunningApplication(processIdentifier: row.pid)?.icon {
            return icon
        }
        return NSWorkspace.shared.icon(for: .application)
    }

    private var outputSelection: Binding<String> {
        Binding(
            get: { row.setting.outputDeviceUID ?? "" },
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
}
