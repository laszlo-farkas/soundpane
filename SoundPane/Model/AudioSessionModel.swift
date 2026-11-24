import AppKit
import Foundation

final class AudioSessionModel {
    static let defaultRecentWindow: TimeInterval = 180

    let recentWindow: TimeInterval
    private(set) var settings: [String: AppAudioSetting]
    private(set) var pinnedApps: [PinnedApp]
    private var tracked: [String: TrackedApp] = [:]

    init(
        settings: [String: AppAudioSetting] = [:],
        pinnedApps: [PinnedApp] = [],
        recentWindow: TimeInterval = AudioSessionModel.defaultRecentWindow
    ) {
        self.recentWindow = recentWindow
        self.pinnedApps = pinnedApps
        self.settings = settings.filter { !$0.value.isPassthrough }
    }

    func setting(for bundleID: String) -> AppAudioSetting {
        settings[bundleID] ?? .passthrough
    }

    func setVolume(bundleID: String, volume: Double) {
        update(bundleID) { $0.volume = volume }
    }

    func setMuted(bundleID: String, isMuted: Bool) {
        update(bundleID) { $0.isMuted = isMuted }
    }

    func setOutputDevice(bundleID: String, uid: String?, name: String?) {
        update(bundleID) {
            $0.outputDeviceUID = uid
            $0.outputDeviceName = name
        }
    }

    func resetAll() {
        settings.removeAll()
    }

    func pinApp(_ app: PinnedApp) {
        guard !pinnedApps.contains(where: { $0.bundleID == app.bundleID }) else { return }
        pinnedApps.append(app)
    }

    func movePinnedApps(from source: IndexSet, to destination: Int) {
        pinnedApps.move(fromOffsets: source, toOffset: destination)
    }

    func unpinApp(bundleID: String) {
        pinnedApps.removeAll { $0.bundleID == bundleID }
        settings.removeValue(forKey: bundleID)
    }

    func ingest(_ processes: [ProcessSnapshot], now: Date) {
        let listed = processes.filter {
            ProcessIdentity.shouldList(bundleID: $0.bundleID, executableName: $0.executableName, pid: $0.pid)
        }
        var grouped: [String: [ProcessSnapshot]] = [:]
        for process in listed {
            guard let key = ProcessIdentity.stableKey(
                bundleID: process.bundleID,
                executableName: process.executableName,
                responsibleBundleID: process.responsibleBundleID
            ) else {
                continue
            }
            grouped[key, default: []].append(process)
        }

        let pinnedIDs = Set(pinnedApps.map(\.bundleID))
        var seen = Set<String>()
        for (key, members) in grouped {
            guard let chosen = ProcessIdentity.preferredMember(members) else { continue }
            seen.insert(key)
            let producing = members.filter(\.isProducingAudio)
            var entry = tracked[key] ?? TrackedApp(
                bundleID: key,
                displayName: chosen.displayName,
                pid: chosen.pid,
                isProducingAudio: false,
                processObjectIDs: [],
                lastProducedAt: nil
            )
            entry.displayName = chosen.displayName
            entry.pid = chosen.pid
            entry.isProducingAudio = !producing.isEmpty
            entry.processObjectIDs = producing.map(\.processObjectID).sorted()
            if entry.isProducingAudio {
                entry.lastProducedAt = now
            }
            tracked[key] = entry
        }

        for key in tracked.keys where !seen.contains(key) {
            tracked[key]?.isProducingAudio = false
            tracked[key]?.processObjectIDs = []
        }

        tracked = tracked.filter { key, entry in
            entry.isProducingAudio
                || isRecent(entry, now: now)
                || settings[key] != nil
                || pinnedIDs.contains(key)
        }
    }

    func rows(devices: [OutputDeviceSnapshot], defaultOutputUID: String?, now: Date) -> [AppRowState] {
        let result = pinnedApps.map { pin -> AppRowState in
            if let entry = tracked[pin.bundleID] {
                return rowState(
                    for: entry,
                    devices: devices,
                    defaultOutputUID: defaultOutputUID,
                    isAwaitingAudio: !entry.isProducingAudio,
                    isPinned: true
                )
            }
            let pid = NSRunningApplication.runningApplications(withBundleIdentifier: pin.bundleID).first?.processIdentifier ?? 0
            return rowState(
                bundleID: pin.bundleID,
                displayName: pin.displayName,
                pid: pid,
                isProducingAudio: false,
                devices: devices,
                defaultOutputUID: defaultOutputUID,
                isAwaitingAudio: true,
                isPinned: true
            )
        }
        return sortRows(result)
    }

    private func rowState(
        for entry: TrackedApp,
        devices: [OutputDeviceSnapshot],
        defaultOutputUID: String?,
        isAwaitingAudio: Bool,
        isPinned: Bool
    ) -> AppRowState {
        rowState(
            bundleID: entry.bundleID,
            displayName: entry.displayName,
            pid: entry.pid,
            isProducingAudio: entry.isProducingAudio,
            devices: devices,
            defaultOutputUID: defaultOutputUID,
            isAwaitingAudio: isAwaitingAudio,
            isPinned: isPinned
        )
    }

    private func rowState(
        bundleID: String,
        displayName: String,
        pid: Int32,
        isProducingAudio: Bool,
        devices: [OutputDeviceSnapshot],
        defaultOutputUID: String?,
        isAwaitingAudio: Bool,
        isPinned: Bool
    ) -> AppRowState {
        let setting = setting(for: bundleID)
        let resolution = RouteResolver.resolve(setting: setting, devices: devices, defaultOutputUID: defaultOutputUID)
        return AppRowState(
            bundleID: bundleID,
            displayName: displayName,
            pid: pid,
            isProducingAudio: isProducingAudio,
            isAwaitingAudio: isAwaitingAudio,
            isPinned: isPinned,
            setting: setting,
            outputPickerSelection: RouteResolver.pickerSelection(
                setting: setting,
                devices: devices,
                resolution: resolution
            ),
            fallbackNote: resolution.fallbackNote
        )
    }

    private func sortRows(_ rows: [AppRowState]) -> [AppRowState] {
        rows.sorted { lhs, rhs in
            if lhs.isProducingAudio != rhs.isProducingAudio {
                return lhs.isProducingAudio && !rhs.isProducingAudio
            }
            let lhsPin = pinnedApps.firstIndex { $0.bundleID == lhs.bundleID }
            let rhsPin = pinnedApps.firstIndex { $0.bundleID == rhs.bundleID }
            if let lhsPin, let rhsPin, lhsPin != rhsPin {
                return lhsPin < rhsPin
            }
            if lhsPin != nil, rhsPin == nil { return true }
            if lhsPin == nil, rhsPin != nil { return false }
            let nameOrder = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
            if nameOrder != .orderedSame { return nameOrder == .orderedAscending }
            return lhs.bundleID < rhs.bundleID
        }
    }

    func routes(devices: [OutputDeviceSnapshot], defaultOutputUID: String?) -> [RouteRequest] {
        tracked.values.compactMap { entry in
            guard entry.isProducingAudio, !entry.processObjectIDs.isEmpty else { return nil }
            let setting = setting(for: entry.bundleID)
            let resolution = RouteResolver.resolve(setting: setting, devices: devices, defaultOutputUID: defaultOutputUID)
            guard resolution.shouldIntercept, let uid = resolution.outputDeviceUID else { return nil }
            return RouteRequest(
                bundleID: entry.bundleID,
                processObjectIDs: entry.processObjectIDs,
                gain: resolution.gain,
                outputDeviceUID: uid
            )
        }
        .sorted { $0.bundleID < $1.bundleID }
    }

    private func update(_ bundleID: String, _ change: (inout AppAudioSetting) -> Void) {
        var setting = setting(for: bundleID)
        change(&setting)
        setting = AppAudioSetting(
            volume: setting.volume,
            isMuted: setting.isMuted,
            outputDeviceUID: setting.outputDeviceUID,
            outputDeviceName: setting.outputDeviceName
        )
        if setting.isPassthrough {
            settings.removeValue(forKey: bundleID)
        } else {
            settings[bundleID] = setting
        }
    }

    private func isRecent(_ entry: TrackedApp, now: Date) -> Bool {
        guard let last = entry.lastProducedAt else { return false }
        return now.timeIntervalSince(last) <= recentWindow
    }
}

private struct TrackedApp {
    var bundleID: String
    var displayName: String
    var pid: Int32
    var isProducingAudio: Bool
    var processObjectIDs: [UInt32]
    var lastProducedAt: Date?
}