import SwiftUI

struct SystemOutputCard: View {
    let state: SystemOutputState
    let devices: [OutputDeviceSnapshot]
    let onVolume: (Double) -> Void
    let onMuted: (Bool) -> Void
    let onOutput: (String) -> Void

    private var percent: Int {
        Int((state.volume * 100).rounded())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ControlCenterMetrics.controlRowSpacing) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sound")
                        .font(.body.weight(.semibold))
                    Text(systemSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if state.canControlVolume {
                    muteButton
                }
            }

            if state.canControlVolume {
                VolumeWithOutputRow(
                    value: Binding(
                        get: { state.volume },
                        set: onVolume
                    ),
                    isEnabled: !state.isMuted
                ) {
                    if !devices.isEmpty {
                        OutputDevicePicker(
                            devices: devices,
                            selection: outputSelection
                        )
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("System volume")
                .accessibilityValue("\(percent) percent")
            } else if !devices.isEmpty {
                HStack(alignment: .center, spacing: 8) {
                    Text("This output does not expose software volume.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer(minLength: 8)
                    OutputDevicePicker(devices: devices, selection: outputSelection)
                }
            } else {
                Text("This output does not expose software volume.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if state.isBluetoothOutput {
                Text("For adjusted apps, built-in speakers here with headphones chosen per app usually sounds cleaner on Bluetooth.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var systemSubtitle: String {
        if state.isMuted { return "Muted" }
        if state.canControlVolume { return "Master volume" }
        return "Output device"
    }

    private var muteButton: some View {
        Button {
            onMuted(!state.isMuted)
        } label: {
            Image(systemName: state.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .imageScale(.medium)
                .foregroundStyle(state.isMuted ? .secondary : .primary)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(state.isMuted ? "Unmute system output" : "Mute system output")
    }

    private var outputSelection: Binding<String> {
        Binding(
            get: { state.outputDeviceUID ?? devices.first?.uid ?? "" },
            set: { uid in
                guard !uid.isEmpty else { return }
                onOutput(uid)
            }
        )
    }
}