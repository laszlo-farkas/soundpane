import AppKit
import SwiftUI

struct SettingsPanel: View {
    @ObservedObject var model: SoundPaneModel
    @ObservedObject private var updates: UpdateCoordinator
    @State private var launchAtLogin = false
    @State private var pinnedDropTarget: String?
    @State private var draggingPinnedBundleID: String?

    init(model: SoundPaneModel) {
        _model = ObservedObject(wrappedValue: model)
        _updates = ObservedObject(wrappedValue: model.updates)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            settingsHeader

            Form {
                Section {
                    Toggle("Open Soundpane at login", isOn: $launchAtLogin)
                        .onChange(of: launchAtLogin) { _, enabled in
                            model.setLaunchAtLogin(enabled)
                        }
                }

                Section {
                    updateSection
                } header: {
                    Text("Updates")
                }

                Section {
                    Button("Terms of Use & Hearing Safety…") {
                        UsageLicenseWindowController.shared.presentForReview()
                    }
                }

                Section {
                    pinnedAppsList
                } header: {
                    HStack {
                        Text("Pinned Apps")
                        Spacer(minLength: 0)
                        Button {
                            model.requestAddApp()
                        } label: {
                            Image(systemName: "plus")
                                .imageScale(.medium)
                        }
                        .buttonStyle(.borderless)
                        .help("Add app")
                        .accessibilityLabel("Add app")
                    }
                }

                Section {
                    VStack(spacing: 10) {
                        SupportTipButtons.Coffee()
                        SupportTipButtons.Beer()
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
                } header: {
                    Text("Support")
                } footer: {
                    Text("Opens PayPal in your browser. Optional — thanks if you do.")
                        .font(.caption)
                }
            }
            .formStyle(.grouped)
        }
        .padding(.top, 12)
        .padding(.horizontal, 4)
        .frame(width: 440, height: 480)
        .sheet(isPresented: $model.isAddingApp) {
            AddAppSheet(
                candidates: model.addAppCandidates,
                onPick: { model.addPinnedApp($0) },
                onCancel: { model.isAddingApp = false }
            )
        }
        .onAppear {
            launchAtLogin = model.launchAtLogin
        }
    }

    @ViewBuilder
    private var updateSection: some View {
        switch updates.status {
        case .idle:
            Text("Soundpane checks GitHub Releases for updates.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .checking:
            Text("Checking for updates…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .upToDate:
            Text("You have the latest release (\(BuildInfo.marketingVersion)).")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case let .available(offer):
            VStack(alignment: .leading, spacing: 8) {
                Text("Version \(offer.version) is available (you have \(BuildInfo.marketingVersion)).")
                    .font(.subheadline)
                if let notes = offer.releaseNotes {
                    Text(notes)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                }
                HStack {
                    Button("Download") {
                        updates.openDownload(for: offer)
                    }
                    Button("Release notes") {
                        updates.openReleasePage(for: offer)
                    }
                }
            }
        case let .failed(message):
            Text("Could not check for updates: \(message)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        Button("Check for Updates…") {
            updates.checkForUpdates(userInitiated: true)
        }
    }

    private var settingsHeader: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(nsImage: appIcon)
                .resizable()
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("Soundpane")
                    .font(.title2.weight(.semibold))
                Text(BuildInfo.versionLabel)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(BuildInfo.bundleIdentifier)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .textSelection(.enabled)
                if let copyright = BuildInfo.humanCopyright {
                    Text(copyright)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                if let stamp = BuildInfo.debugStamp {
                    Text("Debug build \(stamp)")
                        .font(.caption2)
                        .foregroundStyle(.quaternary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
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
                                Divider()
                                    .padding(.leading, 38)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.trailing, 6)
                }
                .frame(height: 220)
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

    private var appIcon: NSImage {
        AppBundleIcon.image
    }

    private func pinnedRow(_ pin: PinnedApp, isDropTarget: Bool, isDragging: Bool) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: icon(for: pin.bundleID))
                .resizable()
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(pin.displayName)
                    .lineLimit(1)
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
                        Text(pin.displayName)
                            .lineLimit(1)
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