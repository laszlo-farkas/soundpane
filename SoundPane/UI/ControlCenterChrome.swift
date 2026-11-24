import AppKit
import SwiftUI

// MARK: - Menu bar extra window (clear hosting; optional legacy vibrancy)

private enum LegacyChromeSubviewID {
    static let backdrop = "com.laszlofarkas.soundpane.chrome.backdrop"
    static let border = "com.laszlofarkas.soundpane.chrome.border"
}

/// Keeps `MenuBarExtra` windows transparent so system materials / `glassEffect` show through.
struct MenuBarExtraWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let anchor = PanelChromeAnchorView()
        DispatchQueue.main.async { Self.apply(to: anchor) }
        return anchor
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { Self.apply(to: nsView) }
    }

    fileprivate static func apply(to anchor: NSView) {
        guard let window = anchor.window, let contentView = window.contentView else { return }

        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovable = false

        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = NSColor.clear.cgColor
        contentView.layer?.masksToBounds = false

        transparentize(in: contentView)
        disableScrollViewBackgrounds(in: contentView)

        if #available(macOS 26.0, *) {
            removeLegacyChrome(from: contentView)
        } else {
            installLegacyPopoverChrome(in: contentView)
        }

        window.invalidateShadow()
    }

    @available(macOS, introduced: 14.2, obsoleted: 26.0)
    private static func installLegacyPopoverChrome(in contentView: NSView) {
        let radius = ControlCenterMetrics.panelCornerRadius
        let bounds = contentView.bounds

        let backdrop: NSVisualEffectView
        if let existing = findChromeSubview(in: contentView, id: LegacyChromeSubviewID.backdrop) as? NSVisualEffectView {
            backdrop = existing
        } else {
            backdrop = NSVisualEffectView(frame: bounds)
            backdrop.identifier = NSUserInterfaceItemIdentifier(LegacyChromeSubviewID.backdrop)
            backdrop.autoresizingMask = [.width, .height]
            contentView.addSubview(backdrop, positioned: .below, relativeTo: nil)
        }
        backdrop.frame = bounds
        backdrop.material = .popover
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.wantsLayer = true
        backdrop.layer?.cornerRadius = radius
        backdrop.layer?.cornerCurve = .continuous
        backdrop.layer?.masksToBounds = true

        let border: PopoverBorderOverlayView
        if let existing = findChromeSubview(in: contentView, id: LegacyChromeSubviewID.border) as? PopoverBorderOverlayView {
            border = existing
        } else {
            border = PopoverBorderOverlayView(frame: bounds)
            border.identifier = NSUserInterfaceItemIdentifier(LegacyChromeSubviewID.border)
            border.autoresizingMask = [.width, .height]
            contentView.addSubview(border, positioned: .above, relativeTo: backdrop)
        }
        border.frame = bounds
        border.cornerRadius = radius
    }

    private static func removeLegacyChrome(from contentView: NSView) {
        findChromeSubview(in: contentView, id: LegacyChromeSubviewID.backdrop)?.removeFromSuperview()
        findChromeSubview(in: contentView, id: LegacyChromeSubviewID.border)?.removeFromSuperview()
    }

    private static func findChromeSubview(in view: NSView, id: String) -> NSView? {
        if view.identifier?.rawValue == id { return view }
        for subview in view.subviews {
            if let found = findChromeSubview(in: subview, id: id) { return found }
        }
        return nil
    }

    private static func transparentize(in view: NSView) {
        let typeName = String(describing: type(of: view))
        if typeName.contains("Hosting") || view.className.contains("Hosting") {
            view.wantsLayer = true
            view.layer?.backgroundColor = NSColor.clear.cgColor
        }
        for subview in view.subviews {
            let id = subview.identifier?.rawValue
            if id == LegacyChromeSubviewID.backdrop || id == LegacyChromeSubviewID.border { continue }
            transparentize(in: subview)
        }
    }

    private static func disableScrollViewBackgrounds(in view: NSView) {
        if let scroll = view as? NSScrollView {
            scroll.drawsBackground = false
            scroll.backgroundColor = .clear
            scroll.contentView.drawsBackground = false
        }
        for subview in view.subviews {
            disableScrollViewBackgrounds(in: subview)
        }
    }
}

private final class PanelChromeAnchorView: NSView {
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        MenuBarExtraWindowConfigurator.apply(to: self)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        MenuBarExtraWindowConfigurator.apply(to: self)
    }
}

private final class PopoverBorderOverlayView: NSView {
    var cornerRadius: CGFloat = 10 { didSet { needsDisplay = true } }
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
            xRadius: cornerRadius,
            yRadius: cornerRadius
        )
        path.lineWidth = 1
        let stroke = NSColor(name: nil, dynamicProvider: { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? NSColor.white.withAlphaComponent(0.16) : NSColor.black.withAlphaComponent(0.14)
        })
        stroke.setStroke()
        path.stroke()
    }
}

extension View {
    @ViewBuilder
    fileprivate func legacyPopoverSurface<S: Shape>(shape: S) -> some View {
        background {
            shape.fill(.clear)
                .background(LegacyPopoverMaterial(cornerRadius: ControlCenterMetrics.panelCornerRadius))
                .overlay(shape.strokeBorder(Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1))
        }
    }

    /// System popover chrome: Liquid Glass on macOS 26+, `NSVisualEffectView` popover material below.
    @ViewBuilder
    func nativeMenuBarPopoverSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: ControlCenterMetrics.panelCornerRadius, style: .continuous)
        #if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            legacyPopoverSurface(shape: shape)
        }
        #else
        legacyPopoverSurface(shape: shape)
        #endif
    }
}

private struct LegacyPopoverMaterial: NSViewRepresentable {
    var cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.layer?.cornerRadius = cornerRadius
    }
}

enum ControlCenterMetrics {
    static let panelWidth: CGFloat = 400
    static let panelCornerRadius: CGFloat = 10
    static let contentPadding = EdgeInsets(top: 14, leading: 18, bottom: 14, trailing: 18)
    /// Room for overlay scroll indicators beside row controls (system-style scrollbars unchanged).
    static let scrollIndicatorGutter: CGFloat = 11
    static let sectionSpacing: CGFloat = 0
    static let rowVerticalPadding: CGFloat = 10
    static let controlRowSpacing: CGFloat = 10
}

struct PopoverDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor).opacity(0.4))
            .frame(height: 1)
            .padding(.vertical, 8)
    }
}

struct PanelSectionLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .padding(.top, 2)
            .padding(.bottom, 4)
    }
}

struct PanelRowHeader: View {
    let title: String
    var subtitle: String?
    var icon: NSImage?

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
        }
    }
}

struct PopoverMenuRowStyle: ButtonStyle {
    var shortcut: String?
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.label
                .font(.body)
                .foregroundStyle(isEnabled ? .primary : .tertiary)
            Spacer(minLength: 0)
            if let shortcut {
                Text(shortcut)
                    .font(.body)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 7)
        .padding(.horizontal, 2)
        .background {
            if configuration.isPressed {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
            }
        }
        .contentShape(Rectangle())
    }
}

struct PopoverMenuButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        PopoverMenuRowStyle().makeBody(configuration: configuration)
    }
}

struct PanelQuitButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
    }
}

struct OutputDevicePicker: View {
    let devices: [OutputDeviceSnapshot]
    var includesSystemOutput = false
    @Binding var selection: String

    var body: some View {
        Picker("Output", selection: $selection) {
            if includesSystemOutput {
                Text("System Output").tag("")
            }
            ForEach(devices) { device in
                Text(device.name).tag(device.uid)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .controlSize(.small)
        .lineLimit(1)
        .frame(minWidth: 112, idealWidth: 156, maxWidth: 172)
    }
}

struct VolumeWithOutputRow<Output: View>: View {
    @Binding var value: Double
    var isEnabled: Bool
    @ViewBuilder var output: () -> Output

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            ControlCenterVolumeSlider(value: $value, isEnabled: isEnabled)
                .frame(minWidth: 0, maxWidth: .infinity)
            output()
        }
    }
}

struct ControlCenterVolumeSlider: View {
    @Binding var value: Double
    var isEnabled: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "speaker.fill")
                .imageScale(.small)
                .foregroundStyle(.tertiary)
                .frame(width: 11)
                .accessibilityHidden(true)
            NativeVolumeSlider(value: $value, isEnabled: isEnabled)
                .frame(height: 22)
                .opacity(isEnabled ? 1 : 0.45)
            Image(systemName: "speaker.wave.3.fill")
                .imageScale(.small)
                .foregroundStyle(.tertiary)
                .frame(width: 11)
                .accessibilityHidden(true)
        }
    }
}

private struct NativeVolumeSlider: NSViewRepresentable {
    @Binding var value: Double
    var isEnabled: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(value: $value)
    }

    func makeNSView(context: Context) -> NSSlider {
        let slider = NSSlider(
            value: value,
            minValue: 0,
            maxValue: 1,
            target: context.coordinator,
            action: #selector(Coordinator.changed(_:))
        )
        slider.isContinuous = true
        slider.controlSize = .mini
        slider.focusRingType = .none
        if let cell = slider.cell as? NSSliderCell {
            cell.controlSize = .mini
            cell.sliderType = .linear
        }
        context.coordinator.slider = slider
        return slider
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.value = $value
        if abs(slider.doubleValue - value) > 0.000_5 {
            slider.doubleValue = value
        }
        slider.isEnabled = isEnabled
    }

    final class Coordinator: NSObject {
        var value: Binding<Double>
        weak var slider: NSSlider?
        init(value: Binding<Double>) { self.value = value }

        @objc func changed(_ sender: NSSlider) {
            value.wrappedValue = sender.doubleValue
        }
    }
}