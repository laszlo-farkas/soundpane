import AppKit
import CoreAudio
import Darwin
import Foundation
import os

@_silgen_name("responsibility_get_pid_responsible_for_pid")
private func responsibilityGetPIDResponsibleForPID(_ pid: pid_t, _ responsiblePID: UnsafeMutablePointer<pid_t>) -> Int32

enum ProcessLookup {
    static func executableName(pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 4096)
        let length = buffer.withUnsafeMutableBytes { raw -> Int32 in
            guard let base = raw.baseAddress else { return 0 }
            return proc_pidpath(pid, base, UInt32(raw.count))
        }
        guard length > 0 else { return "" }
        return buffer.withUnsafeBufferPointer { pointer in
            guard let base = pointer.baseAddress else { return "" }
            return URL(fileURLWithPath: String(cString: base)).lastPathComponent
        }
    }

    static func displayName(pid: pid_t, executableName: String, bundleID: String?) -> String {
        if let name = NSRunningApplication(processIdentifier: pid)?.localizedName, !name.isEmpty {
            return name
        }
        if !executableName.isEmpty { return executableName }
        if let bundleID, !bundleID.isEmpty { return bundleID }
        return "Process \(pid)"
    }

    static func responsiblePID(for pid: pid_t) -> pid_t? {
        var responsible: pid_t = 0
        let status = responsibilityGetPIDResponsibleForPID(pid, &responsible)
        guard status == 0, responsible > 0, responsible != pid else { return nil }
        return responsible
    }

    static func bundleID(for pid: pid_t) -> String? {
        guard let identifier = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier,
              !identifier.isEmpty else {
            return nil
        }
        return identifier
    }
}

final class CoreAudioSystem: SystemAudioProviding {
    deinit {
        stop()
    }

    private let logger = Logger(subsystem: SoundPaneIdentity.bundleID, category: "monitor")
    private var handler: (() -> Void)?
    private var pending: DispatchWorkItem?
    private var timer: Timer?
    private var sleepObservers: [NSObjectProtocol] = []
    private var wakeWork: [DispatchWorkItem] = []
    private var systemListeners: [Listener] = []
    private var processListeners: [AudioObjectID: Listener] = [:]

    func start(onChange: @escaping () -> Void) {
        handler = onChange
        installSystemListeners()
        refreshProcessListeners()
        startTimer()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        pending?.cancel()
        pending = nil
        cancelWakeWork()
        removeListeners()
        let center = NSWorkspace.shared.notificationCenter
        sleepObservers.forEach { center.removeObserver($0) }
        sleepObservers.removeAll()
        handler = nil
    }

    func processes() -> [ProcessSnapshot] {
        let ownPID = pid_t(ProcessInfo.processInfo.processIdentifier)
        return CoreAudioProperty.objectList(
            objectID: CoreAudioProperty.system,
            selector: kAudioHardwarePropertyProcessObjectList
        ).compactMap { objectID in
            guard let pid = CoreAudioProperty.pid(objectID) else { return nil }
            let rawBundle = CoreAudioProperty.string(objectID, kAudioProcessPropertyBundleID)
            let bundleID = (rawBundle?.isEmpty == false) ? rawBundle : nil
            let executable = ProcessLookup.executableName(pid: pid)
            guard ProcessIdentity.shouldList(
                bundleID: bundleID,
                executableName: executable,
                pid: pid,
                ownPID: ownPID
            ) else { return nil }
            let responsiblePID = ProcessLookup.responsiblePID(for: pid)
            let responsibleBundle = responsiblePID.flatMap { ProcessLookup.bundleID(for: $0) }
            var displayName = ProcessLookup.displayName(pid: pid, executableName: executable, bundleID: bundleID)
            if let responsiblePID,
               let parentName = NSRunningApplication(processIdentifier: responsiblePID)?.localizedName,
               !parentName.isEmpty {
                displayName = parentName
            }
            return ProcessSnapshot(
                processObjectID: objectID,
                pid: pid,
                bundleID: bundleID,
                displayName: displayName,
                executableName: executable,
                isProducingAudio: CoreAudioProperty.flag(objectID, kAudioProcessPropertyIsRunningOutput),
                responsibleBundleID: responsibleBundle
            )
        }
    }

    func outputDevices() -> [OutputDeviceSnapshot] {
        CoreAudioProperty.objectList(
            objectID: CoreAudioProperty.system,
            selector: kAudioHardwarePropertyDevices
        ).compactMap { deviceID in
            guard CoreAudioProperty.outputStreamCount(deviceID) > 0 else { return nil }
            guard let uid = CoreAudioProperty.string(deviceID, kAudioDevicePropertyDeviceUID),
                  !uid.hasPrefix(SoundPaneIdentity.aggregateUIDPrefix) else {
                return nil
            }
            let name = CoreAudioProperty.string(deviceID, kAudioDevicePropertyDeviceNameCFString) ?? uid
            return OutputDeviceSnapshot(uid: uid, name: name)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func defaultOutputUID() -> String? {
        defaultOutputDeviceID().flatMap { uid(for: $0) }
    }

    func systemOutputState() -> SystemOutputState {
        guard let deviceID = defaultOutputDeviceID(),
              let uid = uid(for: deviceID) else {
            return SystemOutputState(volume: 1, isMuted: false, outputDeviceUID: nil, outputDeviceName: nil, canControlVolume: false)
        }
        let name = CoreAudioProperty.string(deviceID, kAudioDevicePropertyDeviceNameCFString) ?? uid
        guard let levels = SystemVolumeControl.read(deviceID: deviceID) else {
            return SystemOutputState(
                volume: 1,
                isMuted: false,
                outputDeviceUID: uid,
                outputDeviceName: name,
                canControlVolume: false
            )
        }
        return SystemOutputState(
            volume: levels.volume,
            isMuted: levels.isMuted,
            outputDeviceUID: uid,
            outputDeviceName: name,
            canControlVolume: levels.canControlVolume
        )
    }

    func setSystemVolume(_ volume: Double) -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }
        return SystemVolumeControl.setVolume(deviceID: deviceID, volume: volume)
    }

    func setSystemMuted(_ isMuted: Bool) -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }
        return SystemVolumeControl.setMuted(deviceID: deviceID, isMuted: isMuted)
    }

    func setDefaultOutputDevice(uid: String) -> Bool {
        guard let deviceID = CoreAudioProperty.deviceID(forUID: uid) else { return false }
        return CoreAudioProperty.setDefaultOutputDevice(deviceID)
    }

    private func defaultOutputDeviceID() -> AudioObjectID? {
        guard let deviceID = CoreAudioProperty.objectID(
            CoreAudioProperty.system,
            kAudioHardwarePropertyDefaultOutputDevice
        ) else { return nil }
        guard let uid = uid(for: deviceID) else { return nil }
        _ = uid
        return deviceID
    }

    private func uid(for deviceID: AudioObjectID) -> String? {
        guard let uid = CoreAudioProperty.string(deviceID, kAudioDevicePropertyDeviceUID),
              !uid.hasPrefix(SoundPaneIdentity.aggregateUIDPrefix) else {
            return nil
        }
        return uid
    }

    func observeSleep(willSleep: @escaping () -> Void, didWake: @escaping () -> Void) {
        let center = NSWorkspace.shared.notificationCenter
        sleepObservers.forEach { center.removeObserver($0) }
        sleepObservers.removeAll()
        sleepObservers.append(center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.cancelWakeWork()
            willSleep()
        })
        sleepObservers.append(center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.cancelWakeWork()
            didWake()
            // Bluetooth and the default device often reappear a moment after wake.
            self?.scheduleWake(didWake, after: 1.5)
            self?.scheduleWake(didWake, after: 4)
        })
    }

    private func scheduleWake(_ body: @escaping () -> Void, after seconds: TimeInterval) {
        let work = DispatchWorkItem(block: body)
        wakeWork.append(work)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func cancelWakeWork() {
        wakeWork.forEach { $0.cancel() }
        wakeWork.removeAll()
    }

    private func installSystemListeners() {
        let selectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDevices,
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyProcessObjectList,
        ]
        for selector in selectors {
            addListener(objectID: CoreAudioProperty.system, selector: selector) { [weak self] in
                if selector == kAudioHardwarePropertyProcessObjectList {
                    self?.refreshProcessListeners()
                }
                self?.emit()
            }
        }
    }

    private func refreshProcessListeners() {
        let current = Set(CoreAudioProperty.objectList(
            objectID: CoreAudioProperty.system,
            selector: kAudioHardwarePropertyProcessObjectList
        ))
        let stale = processListeners.keys.filter { !current.contains($0) }
        for objectID in stale {
            processListeners.removeValue(forKey: objectID)?.remove()
        }
        for objectID in current where processListeners[objectID] == nil {
            addListener(objectID: objectID, selector: kAudioProcessPropertyIsRunningOutput, storeOnSystem: false) { [weak self] in
                self?.emit()
            }
        }
    }

    private func addListener(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        storeOnSystem: Bool = true,
        body: @escaping () -> Void
    ) {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            body()
        }
        let status = AudioObjectAddPropertyListenerBlock(objectID, &address, DispatchQueue.main, block)
        guard status == noErr else {
            logger.error("Listener \(selector) failed: \(status)")
            return
        }
        let listener = Listener(objectID: objectID, address: address, block: block)
        if storeOnSystem {
            systemListeners.append(listener)
        } else {
            processListeners[objectID] = listener
        }
    }

    private func removeListeners() {
        systemListeners.forEach { $0.remove() }
        systemListeners.removeAll()
        processListeners.values.forEach { $0.remove() }
        processListeners.removeAll()
    }

    private func emit() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.handler?()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func startTimer() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            self?.emit()
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

private final class Listener {
    let objectID: AudioObjectID
    let address: AudioObjectPropertyAddress
    let block: AudioObjectPropertyListenerBlock

    init(objectID: AudioObjectID, address: AudioObjectPropertyAddress, block: @escaping AudioObjectPropertyListenerBlock) {
        self.objectID = objectID
        self.address = address
        self.block = block
    }

    func remove() {
        var address = address
        AudioObjectRemovePropertyListenerBlock(objectID, &address, DispatchQueue.main, block)
    }
}
