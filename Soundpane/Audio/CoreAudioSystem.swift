import AppKit
import AudioToolbox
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
    // Monitor state, HAL listeners and their debouncing all use the same serial
    // queue as route creation and teardown. No AppKit UI is touched here.
    private let queue: DispatchQueue
    private let workspaceNotifications: NotificationCenter

    init(queue: DispatchQueue, workspaceNotifications: NotificationCenter) {
        self.queue = queue
        self.workspaceNotifications = workspaceNotifications
    }

    private let logger = Logger(subsystem: SoundpaneIdentity.bundleID, category: "monitor")
    private var handler: (() -> Void)?
    private var pending: DispatchWorkItem?
    private var timer: DispatchSourceTimer?
    private var sleepObservers: [NSObjectProtocol] = []
    private var wakeWork: [DispatchWorkItem] = []
    private var deviceFollowUpWork: [DispatchWorkItem] = []
    private var systemListeners: [Listener] = []
    private var processListeners: [AudioObjectID: [AudioObjectPropertySelector: Listener]] = [:]
    private var headphoneListeners: [AudioObjectID: Listener] = [:]
    private var volumeListeners: [AudioObjectID: [Listener]] = [:]

    func start(onChange: @escaping () -> Void) {
        handler = onChange
        installSystemListeners()
        refreshProcessListeners()
        startTimer()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        pending?.cancel()
        pending = nil
        cancelWakeWork()
        cancelDeviceFollowUp()
        removeListeners()
        let center = workspaceNotifications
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
                responsibleBundleID: responsibleBundle,
                isUsingAudioInput: CoreAudioProperty.flag(objectID, kAudioProcessPropertyIsRunningInput)
            )
        }
    }

    func inputDevices() -> [InputDeviceSnapshot] {
        let current = CoreAudioProperty.objectID(CoreAudioProperty.system,
                                                 kAudioHardwarePropertyDefaultInputDevice)
        return CoreAudioProperty.objectList(objectID: CoreAudioProperty.system,
                                            selector: kAudioHardwarePropertyDevices)
            .compactMap { deviceID -> InputDeviceSnapshot? in
                guard let uid = uid(for: deviceID), !uid.isEmpty,
                      CoreAudioProperty.flag(deviceID, kAudioDevicePropertyDeviceIsAlive),
                      !CoreAudioProperty.inputStreams(deviceID).isEmpty
                else { return nil }
                let name = CoreAudioProperty.string(deviceID, kAudioDevicePropertyDeviceNameCFString) ?? uid
                let control = InputVolumeControl.read(deviceID: deviceID)
                return InputDeviceSnapshot(uid: uid, name: name, isDefault: deviceID == current,
                                           volume: control.volume, canControlVolume: control.writable,
                                           canSetDefault: isSelectableInput(deviceID))
            }
            .sorted { lhs, rhs in
                if lhs.isDefault != rhs.isDefault { return lhs.isDefault }
                let cmp = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                return cmp == .orderedSame ? lhs.uid < rhs.uid : cmp == .orderedAscending
            }
    }

    func defaultInputUID() -> String? {
        CoreAudioProperty.objectID(CoreAudioProperty.system, kAudioHardwarePropertyDefaultInputDevice)
            .flatMap { uid(for: $0) }
    }

    func setDefaultInputDevice(uid: String) -> Bool {
        guard let deviceID = CoreAudioProperty.deviceID(forUID: uid), self.uid(for: deviceID) == uid,
              isSelectableInput(deviceID) else { return false }
        return CoreAudioProperty.setDefaultInputDevice(deviceID)
    }

    func setInputDeviceVolume(uid: String, volume: Double) -> Bool {
        guard let deviceID = CoreAudioProperty.deviceID(forUID: uid), self.uid(for: deviceID) == uid,
              CoreAudioProperty.flag(deviceID, kAudioDevicePropertyDeviceIsAlive),
              !CoreAudioProperty.inputStreams(deviceID).isEmpty else { return false }
        return InputVolumeControl.set(deviceID: deviceID, volume: volume)
    }

    private func isSelectableInput(_ deviceID: AudioObjectID) -> Bool {
        CoreAudioProperty.flag(deviceID, kAudioDevicePropertyDeviceIsAlive)
            && !CoreAudioProperty.inputStreams(deviceID).isEmpty
            && CoreAudioProperty.uint32(deviceID, kAudioDevicePropertyDeviceCanBeDefaultDevice,
                                        scope: kAudioObjectPropertyScopeInput) == 1
    }

    func outputDeviceIsAvailable(uid: String) -> Bool {
        guard let deviceID = CoreAudioProperty.deviceID(forUID: uid) else { return false }
        guard CoreAudioProperty.flag(deviceID, kAudioDevicePropertyDeviceIsAlive) else { return false }
        return CoreAudioProperty.outputStreamCount(deviceID) > 0
    }

    func outputDevices() -> [OutputDeviceSnapshot] {
        CoreAudioProperty.objectList(
            objectID: CoreAudioProperty.system,
            selector: kAudioHardwarePropertyDevices
        ).compactMap { deviceID in
            guard CoreAudioProperty.outputStreamCount(deviceID) > 0 else { return nil }
            guard let uid = CoreAudioProperty.string(deviceID, kAudioDevicePropertyDeviceUID),
                  !uid.hasPrefix(SoundpaneIdentity.aggregateUIDPrefix) else {
                return nil
            }
            let name = CoreAudioProperty.string(deviceID, kAudioDevicePropertyDeviceNameCFString) ?? uid
            let isBluetooth = CoreAudioProperty.isBluetoothOutput(deviceID)
            let isVirtual = CoreAudioProperty.isVirtualOutput(deviceID)
            return OutputDeviceSnapshot(uid: uid, name: name, isBluetooth: isBluetooth, isVirtual: isVirtual,
                                        canSetDefault: isSelectableOutput(deviceID))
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
        let isBluetoothOutput = CoreAudioProperty.isBluetoothOutput(deviceID)
        guard let levels = SystemVolumeControl.read(deviceID: deviceID) else {
            return SystemOutputState(
                volume: 1,
                isMuted: false,
                outputDeviceUID: uid,
                outputDeviceName: name,
                canControlVolume: false,
                isBluetoothOutput: isBluetoothOutput
            )
        }
        return SystemOutputState(
            volume: levels.volume,
            isMuted: levels.isMuted,
            outputDeviceUID: uid,
            outputDeviceName: name,
            canControlVolume: levels.canControlVolume,
            isBluetoothOutput: isBluetoothOutput
        )
    }

    func outputDeviceControls(for snapshots: [OutputDeviceSnapshot], defaultOutputUID: String?) -> [OutputDeviceControlState] {
        refreshHeadphoneListeners(for: snapshots)
        refreshVolumeListeners(for: snapshots)
        return snapshots.map { snapshot in
            let deviceID = CoreAudioProperty.deviceID(forUID: snapshot.uid)
            let levels = deviceID.flatMap { SystemVolumeControl.read(deviceID: $0) }
            let accessory = BluetoothListeningMode.accessoryState(
                defaultOutputUID: snapshot.uid,
                defaultOutputName: snapshot.name
            )
            return OutputDeviceControlState(
                uid: snapshot.uid,
                name: snapshot.name,
                isBluetooth: snapshot.isBluetooth,
                isVirtual: snapshot.isVirtual,
                isSystemDefault: snapshot.uid == defaultOutputUID,
                volume: levels?.volume ?? 1,
                isMuted: levels?.isMuted ?? false,
                canControlVolume: levels?.canControlVolume ?? false,
                headphoneAccessory: accessory
            )
        }
        .sorted { lhs, rhs in
            if lhs.isSystemDefault != rhs.isSystemDefault { return lhs.isSystemDefault }
            if lhs.canControlVolume != rhs.canControlVolume { return lhs.canControlVolume }
            if lhs.isVirtual != rhs.isVirtual { return !lhs.isVirtual }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    func setOutputDeviceVolume(uid: String, volume: Double) -> Bool {
        guard let deviceID = CoreAudioProperty.deviceID(forUID: uid) else { return false }
        return SystemVolumeControl.setVolume(deviceID: deviceID, volume: volume)
    }

    func setOutputDeviceMuted(uid: String, isMuted: Bool) -> Bool {
        guard let deviceID = CoreAudioProperty.deviceID(forUID: uid) else { return false }
        return SystemVolumeControl.setMuted(deviceID: deviceID, isMuted: isMuted)
    }

    func setSystemVolume(_ volume: Double) -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }
        return SystemVolumeControl.setVolume(deviceID: deviceID, volume: volume)
    }

    func setSystemMuted(_ isMuted: Bool) -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }
        return SystemVolumeControl.setMuted(deviceID: deviceID, isMuted: isMuted)
    }

    private func isSelectableOutput(_ deviceID: AudioObjectID) -> Bool {
        CoreAudioProperty.flag(deviceID, kAudioDevicePropertyDeviceIsAlive)
            && CoreAudioProperty.outputStreamCount(deviceID) > 0
            && CoreAudioProperty.uint32(deviceID, kAudioDevicePropertyDeviceCanBeDefaultDevice,
                                        scope: kAudioObjectPropertyScopeOutput) == 1
    }

    func setDefaultOutputDevice(uid: String) -> Bool {
        // Preserve the explicit system picker behavior for drivers that do
        // not expose the optional default-capability query. Automatic
        // restoration separately requires an affirmative capability snapshot.
        guard let deviceID = CoreAudioProperty.deviceID(forUID: uid), self.uid(for: deviceID) == uid,
              CoreAudioProperty.flag(deviceID, kAudioDevicePropertyDeviceIsAlive),
              CoreAudioProperty.outputStreamCount(deviceID) > 0 else { return false }
        return CoreAudioProperty.setDefaultOutputDevice(deviceID)
    }

    func setHeadphoneListeningMode(_ mode: HeadphoneListeningMode, deviceUID: String) -> Bool {
        let name = outputDevices().first(where: { $0.uid == deviceUID })?.name
        return BluetoothListeningMode.setMode(mode, defaultOutputUID: deviceUID, defaultOutputName: name)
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
              !uid.hasPrefix(SoundpaneIdentity.aggregateUIDPrefix) else {
            return nil
        }
        return uid
    }

    func observeSleep(willSleep: @escaping () -> Void, didWake: @escaping () -> Void) {
        let center = workspaceNotifications
        sleepObservers.forEach { center.removeObserver($0) }
        sleepObservers.removeAll()
        sleepObservers.append(center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            // Publish the lifecycle event immediately on main so stale results
            // cannot be applied while a slow HAL call is still completing.
            self.queue.async { [weak self] in
                self?.cancelWakeWork()
                self?.cancelDeviceFollowUp()
            }
            willSleep()
        })
        sleepObservers.append(center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            didWake()
            // Retry discovery, not the wake lifecycle transition. A delayed
            // callback must never mark the model awake after a subsequent sleep.
            self.queue.async { [weak self] in
                self?.cancelWakeWork()
                self?.scheduleWake(after: 1.5)
                self?.scheduleWake(after: 4)
            }
        })
    }

    private func scheduleWake(after seconds: TimeInterval) {
        guard handler != nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.handler?() }
        wakeWork.append(work)
        queue.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func cancelWakeWork() {
        wakeWork.forEach { $0.cancel() }
        wakeWork.removeAll()
    }

    private func cancelDeviceFollowUp() {
        deviceFollowUpWork.forEach { $0.cancel() }
        deviceFollowUpWork.removeAll()
    }

    /// Default output and Bluetooth devices often appear before routes can start.
    private func scheduleDeviceFollowUp() {
        cancelDeviceFollowUp()
        for delay in [0.75, 2.0, 4.0] {
            let work = DispatchWorkItem { [weak self] in
                self?.handler?()
            }
            deviceFollowUpWork.append(work)
            queue.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func installSystemListeners() {
        let selectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDevices,
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultInputDevice,
            kAudioHardwarePropertyProcessObjectList,
        ]
        for selector in selectors {
            addListener(objectID: CoreAudioProperty.system, selector: selector) { [weak self] in
                guard let self else { return }
                if selector == kAudioHardwarePropertyProcessObjectList {
                    refreshProcessListeners()
                    emit()
                    return
                }
                if selector == kAudioHardwarePropertyDevices
                    || selector == kAudioHardwarePropertyDefaultOutputDevice {
                    emitForHardwareChange()
                } else {
                    emit()
                }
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
            processListeners.removeValue(forKey: objectID)?.values.forEach { $0.remove() }
        }
        let selectors = [kAudioProcessPropertyIsRunningOutput, kAudioProcessPropertyIsRunningInput]
        for objectID in current {
            for selector in selectors where processListeners[objectID]?[selector] == nil {
                addListener(objectID: objectID, selector: selector, storeOnSystem: false) { [weak self] in
                    self?.emit()
                }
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
        let callbackQueue = queue
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            callbackQueue.async { [weak self] in
                guard self?.handler != nil else { return }
                body()
            }
        }
        let status = AudioObjectAddPropertyListenerBlock(objectID, &address, queue, block)
        guard status == noErr else {
            logger.error("Listener \(selector) failed: \(status)")
            return
        }
        let listener = Listener(objectID: objectID, address: address, queue: queue, block: block)
        if storeOnSystem {
            systemListeners.append(listener)
        } else {
            processListeners[objectID, default: [:]][selector] = listener
        }
    }

    private func removeListeners() {
        systemListeners.forEach { $0.remove() }
        systemListeners.removeAll()
        processListeners.values.forEach { $0.values.forEach { $0.remove() } }
        processListeners.removeAll()
        headphoneListeners.values.forEach { $0.remove() }
        headphoneListeners.removeAll()
        volumeListeners.values.flatMap { $0 }.forEach { $0.remove() }
        volumeListeners.removeAll()
    }

    private func refreshVolumeListeners(for devices: [OutputDeviceSnapshot]) {
        let wanted = Set(devices.compactMap { CoreAudioProperty.deviceID(forUID: $0.uid) })
        for (deviceID, listeners) in volumeListeners where !wanted.contains(deviceID) {
            listeners.forEach { $0.remove() }
            volumeListeners.removeValue(forKey: deviceID)
        }
        let watches: [(AudioObjectPropertySelector, AudioObjectPropertyScope, UInt32)] = [
            (kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain),
            (kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeOutput, 0),
            (kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain),
            (kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain),
            (kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, 0),
            (kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain),
            (kAudioDevicePropertyMute, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain),
        ]
        for deviceID in wanted where volumeListeners[deviceID] == nil {
            var installed: [Listener] = []
            for (selector, scope, element) in watches {
                var address = AudioObjectPropertyAddress(
                    mSelector: selector,
                    mScope: scope,
                    mElement: element
                )
                let callbackQueue = queue
                let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                    callbackQueue.async { [weak self] in self?.emit(immediate: true) }
                }
                let status = AudioObjectAddPropertyListenerBlock(deviceID, &address, queue, block)
                guard status == noErr else { continue }
                installed.append(Listener(objectID: deviceID, address: address, queue: queue, block: block))
            }
            if !installed.isEmpty {
                volumeListeners[deviceID] = installed
            }
        }
    }

    private func refreshHeadphoneListeners(for devices: [OutputDeviceSnapshot]) {
        let wanted = Set(
            devices.compactMap { snapshot in
                BluetoothListeningMode.controlDeviceID(matchingUID: snapshot.uid, matchingName: snapshot.name)
            }
        )
        for (controlID, listener) in headphoneListeners where !wanted.contains(controlID) {
            listener.remove()
            headphoneListeners.removeValue(forKey: controlID)
        }
        for controlID in wanted where headphoneListeners[controlID] == nil {
            var address = AudioObjectPropertyAddress(
                mSelector: BluetoothListeningMode.listeningModePropertySelector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            let callbackQueue = queue
            let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
                callbackQueue.async { [weak self] in self?.emit() }
            }
            let status = AudioObjectAddPropertyListenerBlock(controlID, &address, queue, block)
            guard status == noErr else {
                logger.error("Headphone listener failed: \(status)")
                continue
            }
            headphoneListeners[controlID] = Listener(objectID: controlID, address: address, queue: queue, block: block)
        }
    }

    private func emitForHardwareChange() {
        emit(immediate: true)
        scheduleDeviceFollowUp()
    }

    private func emit(immediate: Bool = false) {
        guard handler != nil else { return }
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.handler?()
        }
        pending = work
        if immediate {
            queue.async(execute: work)
        } else {
            queue.asyncAfter(deadline: .now() + 0.25, execute: work)
        }
    }

    private func startTimer() {
        timer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 5, repeating: .seconds(5), leeway: .seconds(1))
        timer.setEventHandler { [weak self] in self?.emit() }
        self.timer = timer
        timer.resume()
    }
}

private final class Listener {
    let objectID: AudioObjectID
    let address: AudioObjectPropertyAddress
    let block: AudioObjectPropertyListenerBlock
    private let queue: DispatchQueue

    init(objectID: AudioObjectID, address: AudioObjectPropertyAddress, queue: DispatchQueue, block: @escaping AudioObjectPropertyListenerBlock) {
        self.objectID = objectID
        self.address = address
        self.queue = queue
        self.block = block
    }

    func remove() {
        var address = address
        AudioObjectRemovePropertyListenerBlock(objectID, &address, queue, block)
    }
}
