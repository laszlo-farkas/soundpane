import AppKit
import SwiftUI

// MARK: - Menu bar extra window (clear hosting; optional legacy vibrancy)

private enum LegacyChromeSubviewID {
    static let backdrop = "com.laszlo-farkas.soundpane.chrome.backdrop"
    static let border = "com.laszlo-farkas.soundpane.chrome.border"
}

/// Keeps `MenuBarExtra` windows transparent so system materials / `glassEffect` show through.
struct MenuBarExtraWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        PanelChromeAnchorView()
    }

    // Meters can update 20 times a second. Only attachment or appearance
    // changes require another traversal of the AppKit window contents.
    func updateNSView(_ nsView: NSView, context: Context) {}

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
        tuneWindowMaterials(in: contentView)

        window.invalidateShadow()
    }

    private static func tuneWindowMaterials(in view: NSView) {
        if let effect = view as? NSVisualEffectView {
            effect.material = .menu
            effect.blendingMode = .behindWindow
            effect.state = .active
        }
        let typeName = String(describing: type(of: view))
        if typeName.contains("Popover") || view.className.contains("Popover") {
            view.wantsLayer = true
            view.layer?.backgroundColor = NSColor.clear.cgColor
        }
        for subview in view.subviews {
            tuneWindowMaterials(in: subview)
        }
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
        backdrop.material = .menu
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

    static func tunePopoverWindowMaterials(in view: NSView) {
        tuneWindowMaterials(in: view)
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
    private var updateScheduled = false

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        scheduleChromeUpdate()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        scheduleChromeUpdate()
    }

    private func scheduleChromeUpdate() {
        guard window != nil, !updateScheduled else { return }
        updateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.updateScheduled = false
            MenuBarExtraWindowConfigurator.apply(to: self)
        }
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
    /// The standalone mixer needs its own fill; system-backed popovers keep
    /// their native material. Only the rounded exterior remains clear.
    @ViewBuilder
    func nativeMenuBarPopoverSurface(opaque: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: ControlCenterMetrics.panelCornerRadius, style: .continuous)
        background {
            shape.fill(opaque ? Color(nsColor: .windowBackgroundColor) : .clear)
                .overlay(shape.strokeBorder(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 1))
        }
    }
}

enum ControlCenterMetrics {
    static let panelWidth: CGFloat = 400
    static let panelCornerRadius: CGFloat = 10
    static let contentPadding = EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
    /// Trailing inset inside scroll views so row controls (incl. mute) align with non-scrolled rows.
    static let scrollContentTrailingInset: CGFloat = 0
    /// Gap between app row controls and the vertical scroller when the apps list scrolls.
    static let appsScrollContentTrailingGutter: CGFloat = 10
    /// Nudge the scroller into the panel’s trailing padding (pairs with the gutter above).
    static let appsScrollBarOutset: CGFloat = 10
    static let sectionSpacing: CGFloat = 0
    static let rowVerticalPadding: CGFloat = 6
    static let controlRowSpacing: CGFloat = 6
    /// ~two output rows visible before vertical scrolling.
    static let outputsScrollMaxHeight: CGFloat = 136
    static let outputsScrollRowThreshold = 2
}

struct PopoverDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor).opacity(0.4))
            .frame(height: 1)
            .padding(.vertical, 5)
    }
}

struct PanelSectionLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .padding(.top, 1)
            .padding(.bottom, 2)
    }
}

struct PanelRowHeader: View {
    let title: String
    var subtitle: String?
    var icon: NSImage?

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 20, height: 20)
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

private enum VolumeMeterStyle {
    /// Green at the left; trailing edge moves yellow → red as level rises (independent of accent slider).
    static func gradient(level: CGFloat) -> LinearGradient {
        let t = Double(min(1, max(0, level)))
        let trailHue = 0.33 * (1 - t)
        return LinearGradient(
            colors: [
                Color(hue: 0.33, saturation: 0.78, brightness: 0.86).opacity(0.9),
                Color(hue: trailHue, saturation: 0.88, brightness: 0.94).opacity(0.92),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}

/// Same level palette as the playback sliders, but no handle or input gain control.
struct ControlCenterInputMeter: View {
    let level: Double

    var body: some View {
        let fraction = CGFloat(min(1, max(0, level)))
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.15))
                Capsule().fill(VolumeMeterStyle.gradient(level: fraction))
                    .frame(width: proxy.size.width * fraction)
                    .animation(.linear(duration: 0.05), value: fraction)
            }
        }
        .frame(height: 5)
        .accessibilityLabel("Microphone level")
        .accessibilityValue(level >= 0.9 ? "High" : level >= 0.5 ? "Moderate" : level > 0.06 ? "Low" : "Quiet")
    }
}

struct ControlCenterVolumeSlider<Trailing: View>: View {
    @Binding var value: Double
    var isEnabled: Bool
    var maximum: Double
    var meterLevel: Double
    var leadingSymbol: String
    @ViewBuilder var trailing: () -> Trailing

    init(
        value: Binding<Double>,
        isEnabled: Bool,
        maximum: Double = 1,
        meterLevel: Double = 0,
        leadingSymbol: String = "speaker.fill",
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self._value = value
        self.isEnabled = isEnabled
        self.maximum = maximum
        self.meterLevel = meterLevel
        self.leadingSymbol = leadingSymbol
        self.trailing = trailing
    }

    private var percentLabel: String {
        guard isEnabled else { return "0%" }
        return "\(Int((value * 100).rounded()))%"
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: leadingSymbol)
                .imageScale(.small)
                .foregroundStyle(.tertiary)
                .frame(width: 11)
                .accessibilityHidden(true)
            MeteredVolumeSlider(
                value: $value,
                isEnabled: isEnabled,
                maximum: maximum,
                meterLevel: meterLevel
            )
            Text(percentLabel)
                .font(.caption.monospacedDigit())
                .foregroundStyle(isEnabled ? .secondary : .tertiary)
                .frame(minWidth: 38, alignment: .trailing)
                .accessibilityHidden(true)
            trailing()
        }
    }
}

extension ControlCenterVolumeSlider where Trailing == EmptyView {
    init(
        value: Binding<Double>,
        isEnabled: Bool,
        maximum: Double = 1,
        meterLevel: Double = 0
    ) {
        self.init(value: value, isEnabled: isEnabled, maximum: maximum, meterLevel: meterLevel, trailing: { EmptyView() })
    }
}

/// SwiftUI track so live meter colors replace the system blue slider fill.
private struct MeteredVolumeSlider: View {
    @Binding var value: Double
    var isEnabled: Bool
    var maximum: Double
    var meterLevel: Double

    private let thumbWidth: CGFloat = 11
    private let trackHeight: CGFloat = 5

    var body: some View {
        GeometryReader { proxy in
            let travel = max(1, proxy.size.width - thumbWidth)
            let settingFraction = CGFloat(min(1, max(0, value / maximum)))
            let thumbX = travel * settingFraction
            let meterT = CGFloat(min(1, max(0, meterLevel)))
            // Map 0…1 meter to 0…volume thumb: peak hits the handle, not past it.
            let meterSpan = thumbX + thumbWidth * 0.5
            let meterW = meterSpan * meterT
            let showsNominalCap = maximum > 1.001
            let nominalThumbX = travel * CGFloat(1.0 / maximum)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.15))
                    .frame(height: trackHeight)

                if showsNominalCap {
                    Rectangle()
                        .fill(Color.primary.opacity(0.28))
                        .frame(width: 1, height: 14)
                        .offset(x: nominalThumbX + thumbWidth * 0.5)
                        .accessibilityHidden(true)
                }

                Capsule()
                    .fill(VolumeMeterStyle.gradient(level: meterT))
                    .frame(width: max(0, meterW), height: trackHeight)
                    .animation(.linear(duration: 0.05), value: meterT)

                Capsule()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.25), radius: 0.75, y: 0.5)
                    .frame(width: thumbWidth, height: 16)
                    .offset(x: thumbX)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard isEnabled else { return }
                        apply(positionX: gesture.location.x, travel: travel)
                    }
            )
        }
        .frame(height: 20)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityElement(children: .ignore)
        .accessibilityAdjustableAction { direction in
            let step = max(0.01, maximum / 24)
            switch direction {
            case .increment: value = min(maximum, value + step)
            case .decrement: value = max(0, value - step)
            @unknown default: break
            }
        }
    }

    private func apply(positionX: CGFloat, travel: CGFloat) {
        let centered = positionX - thumbWidth / 2
        let clamped = min(travel, max(0, centered))
        value = Double(clamped / travel) * maximum
    }
}