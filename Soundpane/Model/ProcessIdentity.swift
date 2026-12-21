import Foundation

enum ProcessIdentity {
    private static let webKitProcesses: Set<String> = [
        "com.apple.WebKit.GPU",
        "com.apple.WebKit.WebContent",
        "com.apple.WebKit.Networking",
    ]

    /// Parent bundle ID for settings and routing.
    /// `.helper` suffixes are stripped. WebKit GPU and WebContent processes are not their own app:
    /// the responsible app's bundle ID is used instead. Tools with no bundle ID are `exec:` plus the executable name.
    static func stableKey(bundleID: String?, executableName: String, responsibleBundleID: String?) -> String? {
        if let responsible = parentBundleID(responsibleBundleID) {
            return responsible
        }
        if let own = parentBundleID(bundleID) {
            return own
        }
        let executable = executableName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !executable.isEmpty else { return nil }
        return "exec:\(executable)"
    }

    static func shouldList(
        bundleID: String?,
        executableName: String,
        pid: Int32,
        ownPID: Int32 = Int32(ProcessInfo.processInfo.processIdentifier)
    ) -> Bool {
        if pid == ownPID { return false }
        if bundleID == SoundpaneIdentity.bundleID { return false }
        if executableName == "coreaudiod" { return false }
        return true
    }

    static func inputActivity(_ processes: [ProcessSnapshot],
                              ownPID: Int32 = ProcessInfo.processInfo.processIdentifier) -> [InputActivity] {
        let eligible = processes.filter {
            $0.isUsingAudioInput && shouldList(bundleID: $0.bundleID, executableName: $0.executableName,
                                              pid: $0.pid, ownPID: ownPID)
        }
        let keyed = Dictionary(grouping: eligible) {
            stableKey(bundleID: $0.bundleID, executableName: $0.executableName,
                      responsibleBundleID: $0.responsibleBundleID)
        }
        return keyed.compactMap { key, members -> InputActivity? in
            guard let key, let member = preferredMember(members) else { return nil }
            return InputActivity(id: key, name: member.displayName)
        }.sorted { lhs, rhs in
            let cmp = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            return cmp == .orderedSame ? lhs.id < rhs.id : cmp == .orderedAscending
        }
    }

    static func preferredMember(_ processes: [ProcessSnapshot]) -> ProcessSnapshot? {
        let producing = processes.filter(\.isProducingAudio)
        let pool = producing.isEmpty ? processes : producing
        return pool.min { lhs, rhs in
            let leftHelper = lhs.displayName.localizedCaseInsensitiveContains("helper")
                || lhs.bundleID?.localizedCaseInsensitiveContains("helper") == true
                || isWebKit(lhs.bundleID)
            let rightHelper = rhs.displayName.localizedCaseInsensitiveContains("helper")
                || rhs.bundleID?.localizedCaseInsensitiveContains("helper") == true
                || isWebKit(rhs.bundleID)
            if leftHelper != rightHelper { return !leftHelper }
            if lhs.displayName.count != rhs.displayName.count {
                return lhs.displayName.count < rhs.displayName.count
            }
            return lhs.pid < rhs.pid
        }
    }

    private static func isWebKit(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return webKitProcesses.contains(bundleID)
    }

    /// A bundle ID this process can be saved as, or nil when the caller must use the responsible app.
    private static func parentBundleID(_ bundleID: String?) -> String? {
        guard let trimmed = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if isWebKit(trimmed) { return nil }
        if trimmed.hasSuffix(".helper") {
            let parent = String(trimmed.dropLast(".helper".count))
            return parent.isEmpty ? nil : parent
        }
        if let range = trimmed.range(of: ".helper.") {
            let parent = String(trimmed[..<range.lowerBound])
            return parent.isEmpty ? nil : parent
        }
        return trimmed
    }
}
