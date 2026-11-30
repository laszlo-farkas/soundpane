import SwiftUI

struct OutputDevicesCard: View {
    let devices: [OutputDeviceControlState]
    let outputMeterLevels: [String: Double]
    let referencedOutputUIDs: Set<String>
    let onVolume: (String, Double) -> Void
    let onMuted: (String, Bool) -> Void
    let onListeningMode: (String, HeadphoneListeningMode) -> Void
    let onSetDefault: (String) -> Void

    @State private var showAllOutputs = false

    private var defaultIsBluetooth: Bool {
        devices.contains { $0.isSystemDefault && $0.isBluetooth }
    }

    private var primaryDevices: [OutputDeviceControlState] {
        devices.filter { isPrimary($0) }
    }

    private var secondaryDevices: [OutputDeviceControlState] {
        devices.filter { !isPrimary($0) }
    }

    private var visibleDevices: [OutputDeviceControlState] {
        primaryDevices + (showAllOutputs ? secondaryDevices : [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ControlCenterMetrics.controlRowSpacing) {
            VStack(alignment: .leading, spacing: 2) {
                PanelSectionLabel(title: "Sound")
                Text("Master volume on the default output")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if visibleDevices.count >= ControlCenterMetrics.outputsScrollRowThreshold {
                ScrollView(.vertical, showsIndicators: true) {
                    deviceList(visibleDevices)
                }
                .scrollContentBackground(.hidden)
                .contentMargins(.trailing, ControlCenterMetrics.scrollContentTrailingInset, for: .scrollContent)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(maxHeight: ControlCenterMetrics.outputsScrollMaxHeight)
            } else {
                deviceList(visibleDevices)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !secondaryDevices.isEmpty {
                showMoreButton
            }

            if defaultIsBluetooth {
                Text("For adjusted apps, built-in speakers here with headphones chosen per app usually sounds cleaner on Bluetooth.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
        }
    }

    private func isPrimary(_ device: OutputDeviceControlState) -> Bool {
        device.isSystemDefault || !device.isVirtual || referencedOutputUIDs.contains(device.uid)
    }

    @ViewBuilder
    private var showMoreButton: some View {
        if showAllOutputs {
            Button("Show fewer outputs") {
                showAllOutputs = false
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
        } else {
            Button("Show \(secondaryDevices.count) more outputs…") {
                showAllOutputs = true
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func deviceList(_ list: [OutputDeviceControlState]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(list) { device in
                if device.id != list.first?.id {
                    PopoverDivider()
                }
                OutputDeviceControlRow(
                    device: device,
                    meterLevel: outputMeterLevels[device.uid] ?? 0,
                    isCompact: device.isVirtual && !device.isSystemDefault,
                    onVolume: { onVolume(device.uid, $0) },
                    onMuted: { onMuted(device.uid, $0) },
                    onListeningMode: { onListeningMode(device.uid, $0) },
                    onSetDefault: { onSetDefault(device.uid) }
                )
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct OutputDeviceControlRow: View {
    let device: OutputDeviceControlState
    var meterLevel: Double = 0
    var isCompact: Bool = false
    let onVolume: (Double) -> Void
    let onMuted: (Bool) -> Void
    let onListeningMode: (HeadphoneListeningMode) -> Void
    let onSetDefault: () -> Void

    private var percent: Int {
        Int((device.volume * 100).rounded())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 3 : 5) {
            HStack(alignment: .center, spacing: 8) {
                Text(device.name)
                    .font(isCompact ? .callout.weight(.medium) : .body.weight(.medium))
                    .lineLimit(1)
                defaultBadge
                Spacer(minLength: 0)
                if device.headphoneAccessory.canControlListeningMode {
                    listeningModeButtons
                }
            }

            if device.canControlVolume {
                ControlCenterVolumeSlider(
                    value: Binding(get: { device.volume }, set: onVolume),
                    isEnabled: device.canControlVolume,
                    meterLevel: meterLevel
                ) {
                    muteButton
                }
                .frame(maxWidth: .infinity)
                .accessibilityLabel(device.isSystemDefault ? "System volume" : "Volume for \(device.name)")
                .accessibilityValue("\(percent) percent")
            } else if !isCompact {
                Text("This output does not expose software volume.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, isCompact ? 1 : 2)
    }

    @ViewBuilder
    private var defaultBadge: some View {
        if device.isSystemDefault {
            Text("Default")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.accentColor.opacity(0.15), in: Capsule())
                .accessibilityLabel("System default output")
        } else {
            Button(action: onSetDefault) {
                Text("Default")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.quaternary.opacity(0.8), in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Set \(device.name) as system default output")
        }
    }

    private var activeListeningMode: HeadphoneListeningMode {
        device.headphoneAccessory.listeningMode
            ?? device.headphoneAccessory.supportedListeningModes.first
            ?? .off
    }

    private var listeningModeButtons: some View {
        HStack(spacing: 2) {
            ForEach(device.headphoneAccessory.supportedListeningModes) { mode in
                let isSelected = mode == activeListeningMode
                Button {
                    onListeningMode(mode)
                } label: {
                    Image(systemName: mode.symbolName)
                        .imageScale(.medium)
                        .symbolVariant(isSelected ? .fill : .none)
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(mode.label)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
    }

    private var muteButton: some View {
        Button {
            onMuted(!device.isMuted)
        } label: {
            Image(systemName: device.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .imageScale(.medium)
                .foregroundStyle(device.isMuted ? .secondary : .primary)
                .frame(width: 26, height: 26)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(
            device.isMuted
                ? (device.isSystemDefault ? "Unmute system output" : "Unmute \(device.name)")
                : (device.isSystemDefault ? "Mute system output" : "Mute \(device.name)")
        )
    }
}