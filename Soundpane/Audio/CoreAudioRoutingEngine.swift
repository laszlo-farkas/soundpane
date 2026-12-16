import AudioToolbox
import CoreAudio
import Foundation
import os

/// One process tap per configured app: mute the original stream, apply gain, and play it on the chosen output.
/// The tap is read through a private aggregate whose clock master is that output device. No virtual driver is installed.
final class CoreAudioRoutingEngine: AudioRoutingEngine {
    private let logger = Logger(subsystem: SoundpaneIdentity.bundleID, category: "engine")
    private var live: [String: LiveRoute] = [:]
    private var pendingStops: [String: DispatchWorkItem] = [:]
    private(set) var statusMessage: String?
    var onDevicePropertiesChanged: (() -> Void)?

    private let queue: DispatchQueue

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    private let routeReleaseDelay: TimeInterval = 0.45

    func sync(routes: [RouteRequest]) -> Set<String> {
        let wanted = Set(routes.map(\.bundleID))
        for bundleID in live.keys where !wanted.contains(bundleID) {
            scheduleStop(bundleID)
        }

        var messages: [String] = []
        var started = Set<String>()
        for request in routes {
            cancelPendingStop(request.bundleID)
            if let existing = live[request.bundleID], existing.matches(request) {
                existing.setGain(request.gain)
                started.insert(request.bundleID)
                continue
            }
            stop(request.bundleID)
            if live[request.bundleID] != nil {
                messages.append("\(request.bundleID): The previous route is still releasing.")
                continue
            }
            do {
                let route = try LiveRoute(request, logger: logger, queue: queue) { [weak self] in
                    self?.onDevicePropertiesChanged?()
                }
                live[request.bundleID] = route
                started.insert(request.bundleID)
            } catch let failure as EngineFailure {
                messages.append(failure.message(for: request.bundleID))
                logger.error("\(failure.description, privacy: .public)")
            } catch {
                messages.append("\(request.bundleID): \(error.localizedDescription)")
            }
        }
        let unique = Array(Set(messages)).sorted()
        statusMessage = unique.isEmpty ? nil : unique.joined(separator: "\n")
        return started
    }

    func suspendAll() {
        cancelAllPendingStops()
        for bundleID in Array(live.keys) {
            stop(bundleID)
        }
        statusMessage = nil
    }

    func shutdown() {
        suspendAll()
    }

    func meterLevels() -> [String: Float] {
        live.mapValues { $0.meterLevel() }
    }

    func outputMeterLevels() -> [String: Float] {
        var peaks: [String: Float] = [:]
        for route in live.values {
            let level = route.meterLevel()
            let uid = route.outputDeviceUID
            peaks[uid] = max(peaks[uid] ?? 0, level)
        }
        return peaks
    }

    private func stop(_ bundleID: String) {
        cancelPendingStop(bundleID)
        guard let route = live[bundleID] else { return }
        route.teardown()
        if route.isFullyTornDown {
            live.removeValue(forKey: bundleID)
        }
    }

    private func scheduleStop(_ bundleID: String) {
        cancelPendingStop(bundleID)
        let work = DispatchWorkItem { [weak self] in
            self?.stop(bundleID)
        }
        pendingStops[bundleID] = work
        queue.asyncAfter(deadline: .now() + routeReleaseDelay, execute: work)
    }

    private func cancelPendingStop(_ bundleID: String) {
        pendingStops[bundleID]?.cancel()
        pendingStops.removeValue(forKey: bundleID)
    }

    private func cancelAllPendingStops() {
        pendingStops.values.forEach { $0.cancel() }
        pendingStops.removeAll()
    }
}

/// Owned by both the route and the HAL's IO block. If the device refuses
/// teardown, a callback retained by Core Audio still has valid renderer state.
private final class RouteRenderState {
    let pointer: UnsafeMutableRawPointer

    init?(_ gain: Float) {
        guard let pointer = soundpane_render_state_create(gain, 0, 1) else { return nil }
        self.pointer = pointer
    }

    deinit { soundpane_render_state_destroy(pointer) }
}

private final class LiveRoute {
    let bundleID: String
    let processObjectIDs: [UInt32]
    let outputDeviceUID: String
    private let renderState: RouteRenderState
    private var state: UnsafeMutableRawPointer { renderState.pointer }
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var hardwareDeviceID = AudioObjectID(kAudioObjectUnknown)
    private var bufferOffset: UInt32 = 0
    private var tapChannelCount: UInt32 = 0
    private var capturedRate: Float64 = 0
    private var isBluetoothRoute = false
    private var lastSyncedOutputScalar: Float = 1
    private var retired = false
    private var watchers: [DeviceWatcher] = []
    private let logger: Logger
    private let onDeviceChanged: () -> Void
    private let queue: DispatchQueue

    init(_ request: RouteRequest, logger: Logger, queue: DispatchQueue, onDeviceChanged: @escaping () -> Void) throws {
        self.bundleID = request.bundleID
        self.processObjectIDs = request.processObjectIDs
        self.outputDeviceUID = request.outputDeviceUID
        self.logger = logger
        self.queue = queue
        self.onDeviceChanged = onDeviceChanged
        guard let renderState = RouteRenderState(request.gain) else {
            throw EngineFailure("The audio renderer could not be created.", permission: false)
        }
        self.renderState = renderState
        do {
            try build(request)
        } catch {
            teardown()
            throw error
        }
    }

    deinit {
        teardown()
    }

    var isFullyTornDown: Bool {
        retired && tapID == kAudioObjectUnknown
    }

    func matches(_ request: RouteRequest) -> Bool {
        guard !retired, procID != nil else { return false }
        guard outputDeviceUID == request.outputDeviceUID,
              Set(processObjectIDs) == Set(request.processObjectIDs) else {
            return false
        }
        guard hardwareDeviceID != kAudioObjectUnknown,
              CoreAudioProperty.flag(hardwareDeviceID, kAudioDevicePropertyDeviceIsAlive) else {
            return false
        }
        // Sample rate / stream format can flicker when another device becomes the system default.
        // Rebuilding over the same output tears down the process tap and briefly unmutes the app on
        // the system default, so we only re-route when the target device or capture set changes.
        if isBluetoothRoute, bluetoothRouteNeedsRebuild() {
            return false
        }
        return true
    }

    /// AirPods/BT often switch nominal rate after connect; a stale tap crackles until the route rebuilds.
    private func bluetoothRouteNeedsRebuild() -> Bool {
        guard hardwareDeviceID != kAudioObjectUnknown, tapID != kAudioObjectUnknown else { return true }
        let currentRate = CoreAudioProperty.float64(hardwareDeviceID, kAudioDevicePropertyNominalSampleRate)
            ?? CoreAudioProperty.streamFormat(hardwareDeviceID, scope: kAudioObjectPropertyScopeOutput)?.mSampleRate
            ?? 0
        if capturedRate > 0, currentRate > 0, abs(currentRate - capturedRate) > 0.5 {
            return true
        }
        guard let tapFormat = CoreAudioProperty.tapFormat(tapID),
              let outFormat = CoreAudioProperty.streamFormat(hardwareDeviceID, scope: kAudioObjectPropertyScopeOutput)
        else {
            return false
        }
        return abs(tapFormat.mSampleRate - outFormat.mSampleRate) > 0.5
    }

    func setGain(_ gain: Float) {
        let capped = Float(min(AppAudioSetting.maxVolume, max(0, Double(gain))))
        soundpane_render_state_set_gain(state, capped)
    }

    func meterLevel() -> Float {
        guard !retired else { return 0 }
        return soundpane_render_state_meter_level(state)
    }

    func teardown() {
        retired = true
        removeWatchers()
        if aggregateID != kAudioObjectUnknown {
            let aggregateAlive = CoreAudioProperty.flag(aggregateID, kAudioDevicePropertyDeviceIsAlive)
            let hardwareAlive = hardwareDeviceID != kAudioObjectUnknown
                && CoreAudioProperty.flag(hardwareDeviceID, kAudioDevicePropertyDeviceIsAlive)
            if let procID {
                if aggregateAlive && hardwareAlive {
                    AudioDeviceStop(aggregateID, procID)
                }
                AudioDeviceDestroyIOProcID(aggregateID, procID)
                self.procID = nil
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
            aggregateID = kAudioObjectUnknown
        }
        if tapID != kAudioObjectUnknown {
            if AudioHardwareDestroyProcessTap(tapID) == noErr {
                tapID = kAudioObjectUnknown
            }
        }
    }

    private func build(_ request: RouteRequest) throws {
        guard !request.processObjectIDs.isEmpty else {
            throw EngineFailure("There is no audio process to capture.", permission: false)
        }
        guard !request.outputDeviceUID.isEmpty else {
            throw EngineFailure("No output device is available.", permission: false)
        }
        guard let hardwareID = CoreAudioProperty.deviceID(forUID: request.outputDeviceUID) else {
            throw EngineFailure("The output device could not be found, so this app was left on the system mix.", permission: false)
        }
        guard CoreAudioProperty.flag(hardwareID, kAudioDevicePropertyDeviceIsAlive) else {
            throw EngineFailure("The output device is not available, so this app was left on the system mix.", permission: false)
        }
        hardwareDeviceID = hardwareID
        isBluetoothRoute = CoreAudioProperty.isBluetoothOutput(hardwareID)

        let description = CATapDescription(stereoMixdownOfProcesses: request.processObjectIDs.map { AudioObjectID($0) })
        description.uuid = UUID()
        description.name = "Soundpane"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped

        var createdTap = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(description, &createdTap)
        guard tapStatus == noErr, createdTap != kAudioObjectUnknown else {
            throw EngineFailure(context: "Process tap", status: tapStatus)
        }
        tapID = createdTap

        let tapUID = CoreAudioProperty.string(createdTap, kAudioTapPropertyUID) ?? description.uuid.uuidString
        let aggregateUID = SoundpaneIdentity.aggregateUIDPrefix + UUID().uuidString
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey as String: "Soundpane",
            kAudioAggregateDeviceUIDKey as String: aggregateUID,
            kAudioAggregateDeviceMainSubDeviceKey as String: request.outputDeviceUID,
            kAudioAggregateDeviceIsPrivateKey as String: true,
            kAudioAggregateDeviceIsStackedKey as String: false,
            kAudioAggregateDeviceTapAutoStartKey as String: true,
            kAudioAggregateDeviceSubDeviceListKey as String: [
                [kAudioSubDeviceUIDKey as String: request.outputDeviceUID],
            ],
            kAudioAggregateDeviceTapListKey as String: [
                [
                    kAudioSubTapDriftCompensationKey as String: !isBluetoothRoute,
                    kAudioSubTapUIDKey as String: tapUID,
                ],
            ],
        ]

        var createdAggregate = AudioObjectID(kAudioObjectUnknown)
        let aggregateStatus = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &createdAggregate)
        guard aggregateStatus == noErr, createdAggregate != kAudioObjectUnknown else {
            throw EngineFailure(context: "Output route", status: aggregateStatus)
        }
        aggregateID = createdAggregate
        let bufferFrames: UInt32 = isBluetoothRoute ? 2_048 : 512
        setPreferredBufferSize(bufferFrames, deviceID: hardwareID)
        setPreferredBufferSize(bufferFrames, deviceID: createdAggregate)
        try validateOutputFormat(createdAggregate)

        let placement = try tapPlacement(aggregate: createdAggregate, hardware: hardwareID, tap: createdTap)
        bufferOffset = UInt32(placement.bufferOffset)
        tapChannelCount = UInt32(placement.tapChannelCount)
        guard let outputFormat = CoreAudioProperty.streamFormat(hardwareID, scope: kAudioObjectPropertyScopeOutput) else {
            throw EngineFailure("The audio format could not be read, so this app was left on the system mix.", permission: false)
        }
        capturedRate = CoreAudioProperty.float64(hardwareID, kAudioDevicePropertyNominalSampleRate) ?? outputFormat.mSampleRate
        let smoothSeconds = isBluetoothRoute ? 0.025 : 0.010
        let coefficient = SampleRenderer.smoothingCoefficient(
            sampleRate: capturedRate > 0 ? capturedRate : placement.sampleRate,
            seconds: smoothSeconds
        )
        soundpane_render_state_set_gain(state, request.gain)
        setCoefficient(coefficient)

        installWatchers(on: hardwareID)
        installVolumeScalarWatchers(on: hardwareID)
        syncOutputVolumeScalar()

        let offset = bufferOffset
        let channels = tapChannelCount
        let block: AudioDeviceIOBlock = { [renderState] _, input, _, output, _ in
            withExtendedLifetime(renderState) {
                soundpane_render(input, output, renderState.pointer, offset, channels)
            }
        }
        var createdProc: AudioDeviceIOProcID?
        let procStatus = AudioDeviceCreateIOProcIDWithBlock(&createdProc, createdAggregate, nil, block)
        guard procStatus == noErr, let createdProc else {
            throw EngineFailure(context: "Audio callback", status: procStatus)
        }
        procID = createdProc

        let startStatus = AudioDeviceStart(createdAggregate, createdProc)
        guard startStatus == noErr else {
            throw EngineFailure(context: "Audio start", status: startStatus)
        }
        logger.info("Routing \(request.bundleID, privacy: .public) to \(request.outputDeviceUID, privacy: .public)")
    }

    private func tapPlacement(aggregate: AudioObjectID, hardware: AudioObjectID, tap: AudioObjectID) throws -> TapLayout.Placement {
        guard let tapFormat = CoreAudioProperty.tapFormat(tap) else {
            throw EngineFailure("The tap format could not be read, so this app was left on the system mix.", permission: false)
        }
        let hardwareCount = CoreAudioProperty.inputStreams(hardware).count
        let streams = CoreAudioProperty.inputStreams(aggregate)
        var slices: [AudioStreamSlice] = []
        slices.reserveCapacity(streams.count)
        for stream in streams {
            guard let format = CoreAudioProperty.virtualFormat(stream) else {
                throw EngineFailure("An input stream format could not be read, so this app was left on the system mix.", permission: false)
            }
            slices.append(.slice(from: format))
        }
        guard let placement = TapLayout.placement(
            aggregateInput: slices,
            hardwareInputStreamCount: hardwareCount,
            tap: .slice(from: tapFormat)
        ) else {
            throw EngineFailure("The tap did not match this device, so this app was left on the system mix.", permission: false)
        }
        return placement
    }

    private func validateOutputFormat(_ deviceID: AudioObjectID) throws {
        guard let format = CoreAudioProperty.streamFormat(deviceID, scope: kAudioObjectPropertyScopeOutput) else {
            throw EngineFailure("The audio format could not be read, so this app was left on the system mix.", permission: false)
        }
        guard CoreAudioProperty.isFloat32(format) else {
            throw EngineFailure("The output device is not using 32-bit float audio, so this app was left on the system mix.", permission: false)
        }
    }

    private func setCoefficient(_ coefficient: Float) {
        soundpane_render_state_set_coefficient(state, coefficient)
    }

    private func setPreferredBufferSize(_ frames: UInt32, deviceID: AudioObjectID) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyBufferFrameSize,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value = frames
        let size = UInt32(MemoryLayout<UInt32>.size)
        _ = withUnsafePointer(to: &value) { pointer in
            AudioObjectSetPropertyData(deviceID, &address, 0, nil, size, pointer)
        }
    }

    private func installWatchers(on deviceID: AudioObjectID) {
        let watches: [(AudioObjectPropertySelector, AudioObjectPropertyScope)] = [
            (kAudioDevicePropertyNominalSampleRate, kAudioObjectPropertyScopeGlobal),
            (kAudioDevicePropertyStreamFormat, kAudioObjectPropertyScopeOutput),
            (kAudioDevicePropertyStreamFormat, kAudioObjectPropertyScopeInput),
            (kAudioDevicePropertyDeviceIsAlive, kAudioObjectPropertyScopeGlobal),
        ]
        for (selector, scope) in watches {
            let watcher = DeviceWatcher(deviceID: deviceID, selector: selector, scope: scope, queue: queue) { [weak self] in
                guard let self, !self.retired else { return }
                self.onDeviceChanged()
            }
            if watcher.install() {
                watchers.append(watcher)
            }
        }
    }

    private func removeWatchers() {
        watchers.forEach { $0.remove() }
        watchers.removeAll()
    }

    private func installVolumeScalarWatchers(on deviceID: AudioObjectID) {
        let selectors: [AudioObjectPropertySelector] = [
            kAudioDevicePropertyVolumeScalar,
            kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        ]
        for selector in selectors {
            let watcher = DeviceWatcher(
                deviceID: deviceID,
                selector: selector,
                scope: kAudioObjectPropertyScopeOutput,
                queue: queue,
                onChange: { [weak self] in self?.syncOutputVolumeScalar() }
            )
            if watcher.install() {
                watchers.append(watcher)
            }
            let mainWatcher = DeviceWatcher(
                deviceID: deviceID,
                selector: selector,
                scope: kAudioObjectPropertyScopeGlobal,
                queue: queue,
                onChange: { [weak self] in self?.syncOutputVolumeScalar() }
            )
            if mainWatcher.install() {
                watchers.append(mainWatcher)
            }
        }
    }

    private func syncOutputVolumeScalar() {
        guard !retired, hardwareDeviceID != kAudioObjectUnknown else { return }
        guard let control = SystemVolumeControl.read(deviceID: hardwareDeviceID) else {
            lastSyncedOutputScalar = 1
            soundpane_render_state_set_output_scalar(state, 1)
            return
        }
        if control.isMuted || control.volume <= 0.000_1 {
            lastSyncedOutputScalar = 1
            soundpane_render_state_set_output_scalar(state, 1)
            return
        }
        let scalar = Float(min(1, control.volume))
        if isBluetoothRoute, abs(scalar - lastSyncedOutputScalar) < 0.02 {
            return
        }
        lastSyncedOutputScalar = scalar
        soundpane_render_state_set_output_scalar(state, scalar)
    }


}

private final class DeviceWatcher {
    let deviceID: AudioObjectID
    let address: AudioObjectPropertyAddress
    let block: AudioObjectPropertyListenerBlock
    private var installed = false
    private let queue: DispatchQueue

    init(
        deviceID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope,
        queue: DispatchQueue,
        onChange: @escaping () -> Void
    ) {
        self.deviceID = deviceID
        self.queue = queue
        address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        block = { _, _ in
            queue.async(execute: DispatchWorkItem(block: onChange))
        }
    }

    func install() -> Bool {
        var address = address
        let status = AudioObjectAddPropertyListenerBlock(deviceID, &address, queue, block)
        installed = status == noErr
        return installed
    }

    func remove() {
        guard installed else { return }
        installed = false
        var address = address
        AudioObjectRemovePropertyListenerBlock(deviceID, &address, queue, block)
    }
}

private struct EngineFailure: Error, CustomStringConvertible {
    var description: String
    var isPermission: Bool

    init(_ description: String, permission: Bool) {
        self.description = description
        self.isPermission = permission
    }

    init(context: String, status: OSStatus) {
        let code = EngineFailure.statusText(status)
        let permission = status == kAudioHardwareIllegalOperationError || code == "'nope'"
        if permission {
            self.description = "Soundpane needs permission to capture app audio. Allow it in System Settings › Privacy & Security › System Audio Recording Only, then move the slider again. (\(context) \(code))"
        } else {
            self.description = "\(context) failed (\(code))."
        }
        self.isPermission = permission
    }

    func message(for bundleID: String) -> String {
        isPermission ? description : "\(bundleID): \(description)"
    }

    private static func statusText(_ status: OSStatus) -> String {
        let value = UInt32(bitPattern: status)
        let bytes = [
            UInt8(truncatingIfNeeded: value >> 24),
            UInt8(truncatingIfNeeded: value >> 16),
            UInt8(truncatingIfNeeded: value >> 8),
            UInt8(truncatingIfNeeded: value),
        ]
        if bytes.allSatisfy({ $0 >= 32 && $0 < 127 }), let text = String(bytes: bytes, encoding: .utf8) {
            return "'\(text)'"
        }
        return String(status)
    }
}
