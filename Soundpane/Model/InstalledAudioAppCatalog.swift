import AppKit
import Foundation

struct IdleAppSnapshot: Equatable, Sendable {
    var bundleID: String
    var displayName: String
    var pid: Int32
}

enum InstalledAudioAppCatalog {
    private static let mediaCategoryTokens: Set<String> = [
        "public.app-category.music",
        "public.app-category.video",
        "public.app-category.entertainment",
        "public.app-category.games",
        "public.app-category.social-networking",
    ]

    private static let knownAudioBundles: Set<String> = [
        "com.apple.FaceTime",
        "com.apple.Music",
        "com.apple.QuickTimePlayerX",
        "com.apple.Safari",
        "com.apple.TV",
        "com.apple.VoiceMemos",
        "com.apple.podcasts",
        "com.apple.mobilephone",
        "com.brave.Browser",
        "com.google.Chrome",
        "com.hnc.Discord",
        "com.microsoft.edgemac",
        "com.microsoft.teams",
        "com.operasoftware.Opera",
        "com.spotify.client",
        "com.tinyspeck.slackmacgap",
        "com.valvesoftware.steam",
        "company.thebrowser.Browser",
        "org.mozilla.firefox",
        "org.videolan.vlc",
        "us.zoom.xos",
    ]

    private static let excludedBundleIDPrefixes: [String] = [
        "com.1password.",
        "com.apple.Passwords",
        "com.agilebits.",
    ]

    private static let excludedBundleIDs: Set<String> = [
        "com.apple.finder",
        "com.apple.systempreferences",
        "com.apple.systempreferences.AppleIDSettings",
        "com.apple.Settings",
        "com.apple.ActivityMonitor",
        "com.apple.calculator",
        "com.apple.iCal",
        "com.apple.Notes",
        "com.apple.Preview",
        "com.apple.Reminders",
        "com.apple.TextEdit",
        "com.apple.dt.Xcode",
        "com.apple.Terminal",
    ]

    private static let mediaTypePrefixes: [String] = [
        "public.audio",
        "public.aiff",
        "public.mp3",
        "public.mpeg-",
        "public.movie",
        "public.video",
        "public.avi",
        "com.apple.coreaudio",
        "com.apple.m4a-audio",
        "com.apple.quicktime-movie",
    ]

    static func discover() -> [IdleAppSnapshot] {
        var byBundleID: [String: IdleAppSnapshot] = [:]
        for app in runningAudioCapableApps() {
            byBundleID[app.bundleID] = app
        }
        for root in applicationRoots() {
            let isSystemVolume = root.path == "/System/Applications"
            for app in installedApps(in: root, systemVolume: isSystemVolume) where byBundleID[app.bundleID] == nil {
                byBundleID[app.bundleID] = app
            }
        }
        return byBundleID.values.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    static func isAudioCandidate(bundleID: String, plist: [String: Any], systemVolume: Bool) -> Bool {
        if excludedBundleIDs.contains(bundleID) { return false }
        if excludedBundleIDPrefixes.contains(where: { bundleID.hasPrefix($0) }) { return false }
        if knownAudioBundles.contains(bundleID) { return true }
        if let category = plist["LSApplicationCategoryType"] as? String,
           mediaCategoryTokens.contains(where: { category.contains($0) }) {
            return true
        }
        if declaresMediaTypes(plist: plist) { return true }
        if bundleIDLooksLikeBrowser(bundleID) { return true }
        if systemVolume || bundleID.hasPrefix("com.apple.") { return false }
        return false
    }

    private static func applicationRoots() -> [URL] {
        [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
        ]
    }

    private static func runningAudioCapableApps() -> [IdleAppSnapshot] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular,
                  let bundleID = app.bundleIdentifier,
                  ProcessIdentity.shouldList(bundleID: bundleID, executableName: "", pid: app.processIdentifier) else {
                return nil
            }
            let plist = plist(for: bundleID) ?? [:]
            let strictApple = bundleID.hasPrefix("com.apple.")
            guard isAudioCandidate(bundleID: bundleID, plist: plist, systemVolume: strictApple) else {
                return nil
            }
            let name = app.localizedName ?? bundleID
            return IdleAppSnapshot(bundleID: bundleID, displayName: name, pid: app.processIdentifier)
        }
    }

    private static func installedApps(in root: URL, systemVolume: Bool) -> [IdleAppSnapshot] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return urls.compactMap { url in
            guard url.pathExtension == "app" else { return nil }
            return snapshot(for: url, systemVolume: systemVolume)
        }
    }

    private static func snapshot(for appURL: URL, systemVolume: Bool) -> IdleAppSnapshot? {
        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard let plist = NSDictionary(contentsOf: plistURL) as? [String: Any],
              let bundleID = plist["CFBundleIdentifier"] as? String,
              !bundleID.isEmpty,
              ProcessIdentity.shouldList(bundleID: bundleID, executableName: appURL.deletingPathExtension().lastPathComponent, pid: -1)
        else {
            return nil
        }
        if plist["LSBackgroundOnly"] as? Bool == true { return nil }
        if plist["LSUIElement"] as? Bool == true { return nil }
        guard isAudioCandidate(bundleID: bundleID, plist: plist, systemVolume: systemVolume) else {
            return nil
        }
        let name = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String)
            ?? appURL.deletingPathExtension().lastPathComponent
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier ?? 0
        return IdleAppSnapshot(bundleID: bundleID, displayName: name, pid: pid)
    }

    private static func plist(for bundleID: String) -> [String: Any]? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let plistURL = url.appendingPathComponent("Contents/Info.plist")
        return NSDictionary(contentsOf: plistURL) as? [String: Any]
    }

    private static func bundleIDLooksLikeBrowser(_ bundleID: String) -> Bool {
        let lowered = bundleID.lowercased()
        return lowered.contains("chrome") || lowered.contains("firefox") || lowered.contains("safari")
            || lowered.contains("browser") || lowered.contains("opera") || lowered.contains("edg")
    }

    private static func declaresMediaTypes(plist: [String: Any]) -> Bool {
        let documentTypes = plist["CFBundleDocumentTypes"] as? [[String: Any]] ?? []
        for entry in documentTypes {
            let types = (entry["LSItemContentTypes"] as? [String]) ?? []
            if types.contains(where: { type in mediaTypePrefixes.contains(where: { type.contains($0) }) }) {
                return true
            }
        }
        let imported = plist["UTImportedTypeDeclarations"] as? [[String: Any]] ?? []
        for entry in imported {
            guard let id = entry["UTTypeIdentifier"] as? String else { continue }
            if mediaTypePrefixes.contains(where: { id.contains($0) }) { return true }
        }
        return false
    }
}