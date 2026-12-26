import AppKit
import SwiftUI

enum SoundpaneSettingsPage: String, CaseIterable, Identifiable {
    case general = "General"
    case devices = "Audio Devices"
    case pinnedApps = "Pinned Apps"
    case updates = "Updates"
    case support = "Support"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .general: "switch.2"
        case .devices: "speaker.wave.2"
        case .pinnedApps: "music.note.list"
        case .updates: "arrow.clockwise"
        case .support: "cup.and.saucer"
        }
    }

    var iconColor: Color {
        switch self {
        case .general: .secondary
        case .devices: .indigo
        case .pinnedApps: .purple
        case .updates: .blue
        case .support: SupportTipButtons.coffeeOrange
        }
    }
}

struct SettingsPanel: View {
    @ObservedObject var model: SoundpaneModel
    @ObservedObject private var updates: UpdateCoordinator
    @State private var selectedPage = SoundpaneSettingsPage.general
    @State private var showsSidebar = true
    @AppStorage(MixerSectionPreference.showOutput) private var showMixerOutput = true
    @AppStorage(MixerSectionPreference.showInput) private var showMixerInput = true
    @State private var pinnedDropTarget: String?
    @State private var draggingPinnedBundleID: String?

    init(model: SoundpaneModel, initialPage: SoundpaneSettingsPage = .general) {
        _model = ObservedObject(wrappedValue: model)
        _updates = ObservedObject(wrappedValue: model.updates)
        _selectedPage = State(initialValue: initialPage)
    }

    var body: some View {
        settingsColumns
            .frame(minWidth: 730, minHeight: 570)
            .background {
                if #available(macOS 26, *) {
                    SettingsBackdrop().ignoresSafeArea()
                }
            }
            .sheet(isPresented: $model.isAddingApp) {
                AddAppSheet(
                    candidates: model.addAppCandidates,
                    onPick: { model.addPinnedApp($0) },
                    onCancel: { model.isAddingApp = false }
                )
            }
            .onAppear { model.loadLaunchAtLogin() }
    }

    @ViewBuilder
    private var settingsColumns: some View {
        if #available(macOS 26, *) {
            HSplitView {
                if showsSidebar {
                    sidebar
                        .padding(.top, 24)
                        .frame(minWidth: 200, idealWidth: 225, maxWidth: 285)
                }
                VStack(spacing: 0) {
                    detailHeader
                    detail
                }
                .frame(minWidth: 445, maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea(edges: .top)
                .background {
                    Color(nsColor: .windowBackgroundColor)
                        .ignoresSafeArea(edges: .vertical)
                }
            }
        } else {
            NavigationSplitView {
                sidebar
                    .navigationSplitViewColumnWidth(min: 200, ideal: 225, max: 285)
            } detail: {
                VStack(spacing: 0) {
                    legacyDetailHeader
                    detail
                }
            }
            .navigationSplitViewStyle(.balanced)
        }
    }

    @available(macOS 26, *)
    private var detailHeader: some View {
        let toggleLabel = showsSidebar ? "Hide Sidebar" : "Show Sidebar"
        return HStack(spacing: 12) {
            Button {
                showsSidebar.toggle()
            } label: {
                Label(toggleLabel, systemImage: "sidebar.left")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.glass)
            .help(toggleLabel)

            Text("Soundpane Settings")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())

            Button {
                model.refresh()
            } label: {
                Label("Refresh Audio Apps", systemImage: "arrow.clockwise")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.glass)
            .help("Refresh Audio Apps")
        }
        .buttonBorderShape(.capsule)
        .padding(.leading, showsSidebar ? 20 : 88)
        .padding(.trailing, 14)
        .frame(height: 52)
    }

    private var legacyDetailHeader: some View {
        HStack(spacing: 12) {
            Button {
                showsSidebar.toggle()
            } label: {
                Label(showsSidebar ? "Hide Sidebar" : "Show Sidebar", systemImage: "sidebar.left")
                    .labelStyle(.iconOnly)
            }
            .help(showsSidebar ? "Hide Sidebar" : "Show Sidebar")

            Text("Soundpane Settings")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button("Refresh Audio Apps", systemImage: "arrow.clockwise") {
                model.refresh()
            }
            .labelStyle(.iconOnly)
            .help("Refresh Audio Apps")
        }
        .padding(.horizontal, 14)
        .frame(height: 52)
    }

    private var sidebar: some View {
        List(selection: Binding<SoundpaneSettingsPage?>(
            get: { selectedPage },
            set: { if let page = $0 { selectedPage = page } }
        )) {
            Section {
                sidebarRow(.general)
                sidebarRow(.devices)
            }
            Section {
                sidebarRow(.pinnedApps)
            }
            Section {
                sidebarRow(.updates)
                sidebarRow(.support)
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .accessibilityLabel("Sidebar")
    }

    private func sidebarRow(_ page: SoundpaneSettingsPage) -> some View {
        let selected = selectedPage == page
        return Label {
            Text(page.rawValue)
                .fontWeight(selected ? .medium : .regular)
                .foregroundStyle(selected ? Color(nsColor: .alternateSelectedControlTextColor) : .primary)
        } icon: {
            Image(systemName: page.symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 20, height: 20)
                .foregroundStyle(selected ? Color(nsColor: .alternateSelectedControlTextColor) : page.iconColor)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(selected ? Color.white.opacity(0.15) : page.iconColor.opacity(0.15))
                )
                .accessibilityHidden(true)
        }
        .padding(.vertical, 2)
        .tag(page)
    }

    private var detail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(selectedPage.rawValue)
                    .font(.system(.largeTitle, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                pageContent
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(.horizontal, 35)
            .padding(.top, 25)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private var pageContent: some View {
        switch selectedPage {
        case .general: general
        case .devices: deviceSettings
        case .pinnedApps: pinnedApps
        case .updates: updatesPage
        case .support: support
        }
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsGroup("Menu bar mixer") {
                Toggle("Show Output section", isOn: $showMixerOutput).toggleStyle(.switch)
                Toggle("Show Input section", isOn: $showMixerInput).toggleStyle(.switch)
                Toggle("Show only apps with active output", isOn: Binding(
                    get: { model.mixerCustomization.activeAppsOnly },
                    set: { model.setActiveAppsOnly($0) }
                )).toggleStyle(.switch)
                Text("Includes unpinned apps when macOS reports an active output stream. An active stream may be silent or muted. Your pinned apps and saved controls stay unchanged.")
                    .foregroundStyle(.secondary)
            }

            settingsGroup("Startup") {
                Toggle("Open Soundpane at login", isOn: Binding(
                    get: { model.loginItemEnabled ?? false },
                    set: { model.setLaunchAtLogin($0) }
                ))
                .toggleStyle(.switch)
                .disabled(model.loginItemEnabled == nil || model.loginItemBusy)
                if let message = model.loginItemMessage {
                    Text(message).foregroundStyle(.secondary)
                }
            }

            settingsGroup("Terms and conditions") {
                Text("Review the Terms of Use and Hearing Safety agreement.")
                    .foregroundStyle(.secondary)
                Button("Terms of Use & Hearing Safety…") {
                    UsageLicenseWindowController.shared.presentForReview()
                }
            }

            settingsGroup("About Soundpane") {
                HStack(spacing: 12) {
                    Image(nsImage: AppBundleIcon.image)
                        .resizable()
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Soundpane").fontWeight(.semibold)
                        Text(BuildInfo.versionLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let copyright = BuildInfo.humanCopyright {
                            Text(copyright)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        if let stamp = BuildInfo.debugStamp {
                            Text("Debug build \(stamp)")
                                .font(.caption2)
                                .foregroundStyle(.quaternary)
                        }
                    }
                }
            }
        }
    }

    private var deviceSettings: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Show or hide individual devices in Soundpane without changing the hardware or saved app routes. The current system default always stays visible.")
                .foregroundStyle(.secondary)
            ForEach(AudioDeviceDirection.allCases) { direction in
                settingsGroup("\(direction.title) devices") {
                    let items = model.deviceVisibilityItems(direction)
                    if items.isEmpty {
                        Text("No devices found.").foregroundStyle(.secondary)
                    }
                    ForEach(items) { item in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).lineLimit(1)
                                Text(deviceVisibilitySummary(item))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .help(item.uid)
                            Spacer()
                            Toggle("Show \(item.name) in \(direction.rawValue)", isOn: Binding(
                                get: { !item.isHidden },
                                set: { model.setDeviceHidden(!$0, uid: item.uid, direction: direction) }
                            ))
                            .toggleStyle(.switch)
                            .labelsHidden()
                        }
                        if item.uid != items.last?.uid { Divider() }
                    }
                }
            }
            settingsGroup("Automatic default restoration") {
                Text("Soundpane can try to restore a selected system default if macOS or another app changes it. This is not a system-wide lock. Choosing another default in Soundpane stops restoration. Each enable or retry allows up to three attempts to avoid fighting other apps.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(AudioDeviceDirection.allCases) { direction in
                    let target = model.restorationTarget(direction)
                    Toggle("Restore selected \(direction.rawValue) automatically", isOn: Binding(
                        get: { model.restorationTarget(direction) != nil },
                        set: { model.setRestorationEnabled($0, direction: direction) }
                    ))
                    .toggleStyle(.switch)
                    .disabled(target == nil && !model.canEnableRestoration(direction))
                    if let target {
                        LabeledContent("Selected \(direction.rawValue)", value: target.name)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            if let message = model.restorationMessages[direction] {
                                Text(message)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            Button("Retry") { model.retryRestoration(direction) }
                                .accessibilityLabel("Retry automatic \(direction.rawValue) restoration")
                        }
                    } else if !model.canEnableRestoration(direction) {
                        Text(model.pendingManualDefaultDirections.contains(direction)
                             ? "Waiting for the default device change."
                             : "Select an available system default first.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if direction != AudioDeviceDirection.allCases.last { Divider() }
                }
            }
        }
    }

    private func deviceVisibilitySummary(_ item: DeviceVisibilityItem) -> String {
        if item.isDefault {
            return item.isHidden ? "System default · hidden when not default" : "System default · always visible"
        }
        if !item.isConnected { return "Unavailable · hidden" }
        return item.isHidden ? "Connected · hidden" : "Connected · visible"
    }

    private var pinnedApps: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsGroup("Per-app audio") {
                Text("Pin apps to keep their individual volume and output settings available.")
                    .foregroundStyle(.secondary)
                HStack {
                    Text("Pinned applications")
                        .fontWeight(.medium)
                    Spacer()
                    Button {
                        model.requestAddApp()
                    } label: {
                        Label("Add app", systemImage: "plus")
                    }
                    .labelStyle(.iconOnly)
                    .help("Add app")
                    .accessibilityLabel("Add app")
                }
                pinnedAppsList
            }
        }
    }

    @ViewBuilder
    private var updatesPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsGroup("Software updates") {
                updateSection
            }
        }
    }

    private var support: some View {
        VStack(alignment: .leading, spacing: 18) {
            settingsGroup("Support Soundpane") {
                Text("Optional tips help maintain development, releases, and macOS compatibility.")
                    .foregroundStyle(.secondary)
                SupportTipButtons.Coffee()
                SupportTipButtons.Beer()
                Text("Opens PayPal in your browser. Optional — thanks if you do.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder
    private var updateSection: some View {
        Toggle("Check updates automatically", isOn: $updates.checksAutomatically)
            .toggleStyle(.switch)
        switch updates.status {
        case .idle:
            Text("Soundpane checks GitHub Releases for updates.")
                .foregroundStyle(.secondary)
        case .checking:
            Label("Checking for updates…", systemImage: "arrow.triangle.2.circlepath")
                .foregroundStyle(.secondary)
        case .installing:
            Label("Downloading and verifying update…", systemImage: "arrow.down.circle")
                .foregroundStyle(.secondary)
        case .upToDate:
            Label("You have the latest release (\(BuildInfo.marketingVersion)).", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.secondary)
        case let .available(offer):
            VStack(alignment: .leading, spacing: 8) {
                Text("Version \(offer.version) is available (you have \(BuildInfo.marketingVersion)).")
                if let notes = offer.releaseNotes {
                    Text(notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                }
                HStack {
                    Button("Install Update") { updates.install() }
                        .disabled(updates.status == .installing)
                    Button("Release notes") { updates.openReleasePage(for: offer) }
                }
            }
        case let .failed(message):
            Label("Could not check for updates: \(message)", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
        }
        Button("Check for Updates…") {
            updates.checkForUpdates(userInitiated: true)
        }
        .disabled(updates.status == .checking || updates.status == .installing)
    }

    private var pinnedAppsList: some View {
        Group {
            if model.pinnedApps.isEmpty {
                Text("No pinned apps yet.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 8)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(model.pinnedApps, id: \.bundleID) { pin in
                            pinnedRow(
                                pin,
                                isDropTarget: pinnedDropTarget == pin.bundleID,
                                isDragging: draggingPinnedBundleID == pin.bundleID
                            )
                            .dropDestination(for: String.self) { draggedIDs, _ in
                                draggingPinnedBundleID = nil
                                pinnedDropTarget = nil
                                guard let dragged = draggedIDs.first else { return false }
                                return reorderPinned(draggedBundleID: dragged, before: pin.bundleID)
                            } isTargeted: { targeted in
                                withAnimation(.easeInOut(duration: 0.12)) {
                                    if targeted {
                                        pinnedDropTarget = pin.bundleID
                                    } else if pinnedDropTarget == pin.bundleID {
                                        pinnedDropTarget = nil
                                    }
                                }
                            }
                            if pin.bundleID != model.pinnedApps.last?.bundleID {
                                Divider().padding(.leading, 38)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.trailing, 6)
                }
                .frame(maxHeight: 280)
            }
        }
    }

    private func reorderPinned(draggedBundleID: String, before targetBundleID: String) -> Bool {
        guard draggedBundleID != targetBundleID,
              let from = model.pinnedApps.firstIndex(where: { $0.bundleID == draggedBundleID }),
              let to = model.pinnedApps.firstIndex(where: { $0.bundleID == targetBundleID })
        else { return false }
        let destination = to > from ? to + 1 : to
        model.movePinnedApps(from: IndexSet(integer: from), to: destination)
        return true
    }

    private func pinnedRow(_ pin: PinnedApp, isDropTarget: Bool, isDragging: Bool) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: icon(for: pin.bundleID))
                .resizable()
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(pin.displayName).lineLimit(1)
                Text(pin.bundleID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Image(systemName: "line.3.horizontal")
                .imageScale(.small)
                .foregroundStyle(.tertiary)
                .frame(width: 20, height: 24)
                .contentShape(Rectangle())
                .draggable(pin.bundleID) {
                    HStack(spacing: 8) {
                        Image(nsImage: icon(for: pin.bundleID))
                            .resizable()
                            .frame(width: 20, height: 20)
                        Text(pin.displayName).lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onAppear { draggingPinnedBundleID = pin.bundleID }
                    .onDisappear { draggingPinnedBundleID = nil }
                }
                .accessibilityLabel("Reorder")
                .help("Drag to reorder")
            Button {
                model.removePinnedApp(bundleID: pin.bundleID)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .frame(width: 24, height: 24)
            .help("Remove from list")
            .accessibilityLabel("Remove \(pin.displayName)")
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isDropTarget ? Color.accentColor.opacity(0.18) : Color.clear)
        }
        .overlay(alignment: .top) {
            if isDropTarget {
                Rectangle()
                    .fill(Color.accentColor)
                    .frame(height: 2)
                    .padding(.horizontal, 4)
            }
        }
        .opacity(isDragging ? 0.38 : 1)
        .animation(.easeInOut(duration: 0.12), value: isDropTarget)
        .animation(.easeInOut(duration: 0.12), value: isDragging)
    }

    private func icon(for bundleID: String) -> NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .application)
    }
}

private func settingsGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 8) {
        Text(title)
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
        VStack(alignment: .leading, spacing: 11, content: content)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.038), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.055)))
    }
}

private struct SettingsBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let tint = Color(nsColor: .windowBackgroundColor)
        if reduceTransparency {
            tint
        } else {
            SidebarBlur().overlay(tint.opacity(0.08))
        }
    }
}

private struct SidebarBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let backdrop = NSVisualEffectView()
        backdrop.material = .sidebar
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        return backdrop
    }

    func updateNSView(_ backdrop: NSVisualEffectView, context: Context) {}
}
