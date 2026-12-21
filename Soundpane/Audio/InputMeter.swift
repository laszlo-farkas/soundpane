import AVFoundation
import Foundation
import os

/// A short-lived, panel-scoped level meter. The capture callback never
/// reads, stores, forwards, or plays samples. Only AVCapture's channel-level
/// metadata is published. All session operations use controlQueue; the
/// delegate uses a separate queue and touches only the locked observation.
protocol InputMeterSession: AnyObject {
    func start(uid: String) -> Bool
    func read() -> Double?
    func stop()
}

final class InputMeter: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, InputMeterSession, @unchecked Sendable {
    private var session: AVCaptureSession?
    private var output: AVCaptureAudioDataOutput?
    private let controlQueue: DispatchQueue

    init(controlQueue: DispatchQueue) {
        self.controlQueue = controlQueue
        super.init()
    }
    private let callbackQueue = DispatchQueue(label: "soundpane.input-meter.samples")
    private struct Observation {
        var output: ObjectIdentifier?
        var uptime: TimeInterval?
    }
    private let observation = OSAllocatedUnfairLock(initialState: Observation())

    static func level(decibels: Float) -> Double {
        guard decibels.isFinite else { return 0 }
        // A 54 dB display range keeps quiet speech visible.
        return min(1, max(0, (Double(decibels) + 54) / 54))
    }

    func start(uid: String) -> Bool {
        dispatchPrecondition(condition: .onQueue(controlQueue))
        stop()
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              let source = AVCaptureDevice(uniqueID: uid), source.hasMediaType(.audio), source.isConnected,
              let input = try? AVCaptureDeviceInput(device: source) else { return false }
        let session = AVCaptureSession()
        let output = AVCaptureAudioDataOutput()
        session.beginConfiguration()
        guard session.canAddInput(input) else { session.commitConfiguration(); return false }
        session.addInput(input)
        guard session.canAddOutput(output) else { session.commitConfiguration(); return false }
        session.addOutput(output)
        session.commitConfiguration()
        guard output.connection(with: .audio) != nil else { return false }
        observation.withLock { $0 = Observation(output: ObjectIdentifier(output)) }
        output.setSampleBufferDelegate(self, queue: callbackQueue)
        self.output = output
        self.session = session
        session.startRunning()
        if !session.isRunning { stop(); return false }
        return true
    }

    func read() -> Double? {
        dispatchPrecondition(condition: .onQueue(controlQueue))
        guard session?.isRunning == true,
              AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
              let channels = output?.connection(with: .audio)?.audioChannels else { return nil }
        guard let lastBufferUptime = observation.withLock({ $0.uptime }),
              ProcessInfo.processInfo.systemUptime - lastBufferUptime < 0.6
        else { return nil }
        return channels.map { Self.level(decibels: $0.averagePowerLevel) }.max() ?? 0
    }

    func stop() {
        dispatchPrecondition(condition: .onQueue(controlQueue))
        let session = self.session
        output?.setSampleBufferDelegate(nil, queue: nil)
        output = nil
        self.session = nil
        observation.withLock { $0 = Observation() }
        session?.stopRunning()
    }

    func captureOutput(_ captureOutput: AVCaptureOutput, didOutput _: CMSampleBuffer,
                       from _: AVCaptureConnection) {
        let identifier = ObjectIdentifier(captureOutput)
        let now = ProcessInfo.processInfo.systemUptime
        observation.withLock { if $0.output == identifier { $0.uptime = now } }
    }
}

/// Owns one capture session per exact visible input UID. The desired request
/// is replaced synchronously so a queued start cannot outlive a dismissed
/// panel. A close followed by a reopen retires the previous sessions.
final class InputMeterBank: @unchecked Sendable {
    private struct Demand: Equatable {
        let epoch: UUID?
        let uids: Set<String>
    }
    let queue = DispatchQueue(label: "soundpane.input-meter-bank", qos: .userInitiated)
    private let desired = OSAllocatedUnfairLock(initialState: Demand(epoch: nil, uids: []))
    private let make: (DispatchQueue) -> any InputMeterSession
    private var sessions: [String: any InputMeterSession] = [:]
    private var attempted = Set<String>()
    private var epoch: UUID?

    init(make: @escaping (DispatchQueue) -> any InputMeterSession = { InputMeter(controlQueue: $0) }) {
        self.make = make
    }

    func setVisible(epoch: UUID?, uids: Set<String>) {
        let next = Demand(epoch: epoch, uids: epoch == nil ? [] : uids)
        let changed = desired.withLock { old in
            guard old != next else { return false }
            old = next
            return true
        }
        if changed { queue.async { self.apply(next) } }
    }

    private func apply(_ revision: Demand) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard desired.withLock({ $0 }) == revision else { return }
        if epoch != revision.epoch {
            sessions.values.forEach { $0.stop() }
            sessions.removeAll()
            attempted.removeAll()
            epoch = revision.epoch
        }
        for uid in Set(sessions.keys).subtracting(revision.uids) { sessions.removeValue(forKey: uid)?.stop() }
        attempted.formIntersection(revision.uids)
        guard revision.epoch != nil else { return }
        for uid in revision.uids.sorted() where !attempted.contains(uid) {
            guard desired.withLock({ $0 }) == revision else { return }
            attempted.insert(uid)
            let session = make(queue)
            if session.start(uid: uid) {
                guard desired.withLock({ $0 }) == revision else {
                    session.stop()
                    attempted.remove(uid)
                    return
                }
                sessions[uid] = session
            }
        }
    }

    func read(epoch expected: UUID) -> [String: Double] {
        dispatchPrecondition(condition: .onQueue(queue))
        let current = desired.withLock { $0 }
        guard epoch == expected, current.epoch == expected else { return [:] }
        let visible = sessions.filter { current.uids.contains($0.key) }
        return visible.compactMapValues { $0.read() }
    }
}
