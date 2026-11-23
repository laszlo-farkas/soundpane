import AppKit
import SwiftUI

struct AddAppSheet: View {
    let candidates: [IdleAppSnapshot]
    let onPick: (IdleAppSnapshot) -> Void
    let onCancel: () -> Void

    @State private var query = ""

    private var filtered: [IdleAppSnapshot] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return candidates }
        return candidates.filter {
            $0.displayName.localizedCaseInsensitiveContains(needle)
                || $0.bundleID.localizedCaseInsensitiveContains(needle)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Add App")
                    .font(.title3.weight(.semibold))
                Text("Pick an app to pin in SoundPane.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Search", text: $query)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(.quaternary.opacity(0.65), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

            ScrollView {
                LazyVStack(spacing: 0) {
                    if filtered.isEmpty {
                        Text("No matching apps")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 24)
                    } else {
                        ForEach(filtered, id: \.bundleID) { app in
                            appRow(app)
                            if app.bundleID != filtered.last?.bundleID {
                                Divider().padding(.leading, 38)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .frame(minHeight: 220, maxHeight: 320)

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.bordered)
            }
        }
        .padding(18)
        .frame(width: 360)
        .nativeMenuBarPopoverSurface()
    }

    private func appRow(_ app: IdleAppSnapshot) -> some View {
        Button {
            onPick(app)
        } label: {
            HStack(spacing: 12) {
                Image(nsImage: icon(for: app))
                    .resizable()
                    .frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.displayName)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(app.bundleID)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func icon(for app: IdleAppSnapshot) -> NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSWorkspace.shared.icon(for: .application)
    }
}