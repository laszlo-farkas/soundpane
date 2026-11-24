import SwiftUI

struct OutputDevicesCard: View {
    let devices: [OutputDeviceControlState]
    let onVolume: (String, Double) -> Void
    let onMuted: (String, Bool) -> Void
    let onListeningMode: (String, HeadphoneListeningMode) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: ControlCenterMetrics.controlRowSpacing) {
            PanelSectionLabel(title: "Outputs")

            ForEach(devices) { device in
                if device.id != devices.first?.id {
                    PopoverDivider()
                }
                OutputDeviceControlRow(
                    device: device,
                    onVolume: { onVolume(device.uid, $0) },
                    onMuted: { onMuted(device.uid, $0) },
                    onListeningMode: { onListeningMode(device.uid, $0) }
                )
            }
        }
    }
}

private struct OutputDeviceControlRow: View {
    let device: OutputDeviceControlState
    let onVolume: (Double) -> Void
    let onMuted: (Bool) -> Void
    let onListeningMode: (HeadphoneListeningMode) -> Void

    private var percent: Int {
        Int((device.volume * 100).rounded())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text(device.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if device.isSystemDefault {
                    Text("Default")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary.opacity(0.8), in: Capsule())
                }
                Spacer(minLength: 0)
                if device.headphoneAccessory.canControlListeningMode {
                    listeningModeButtons
                }
                if device.canControlVolume {
                    muteButton
                }
            }

            if device.canControlVolume {
                ControlCenterVolumeSlider(
                    value: Binding(get: { device.volume }, set: onVolume),
                    isEnabled: !device.isMuted
                )
                .accessibilityLabel("Volume for \(device.name)")
                .accessibilityValue("\(percent) percent")
            }
        }
        .padding(.vertical, 4)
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
                        .frame(width: 28, height: 28)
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
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(device.isMuted ? "Unmute \(device.name)" : "Mute \(device.name)")
    }

}