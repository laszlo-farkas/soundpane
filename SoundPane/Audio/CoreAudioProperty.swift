import CoreAudio
import Foundation

enum CoreAudioProperty {
    static let system = AudioObjectID(kAudioObjectSystemObject)

    static func objectList(
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(objectID, &address, 0, nil, &size) == noErr, size > 0 else {
            return []
        }
        let stride = MemoryLayout<AudioObjectID>.size
        guard stride > 0, size % UInt32(stride) == 0 else { return [] }
        let count = Int(size) / stride
        guard count > 0 else { return [] }
        var values = [AudioObjectID](repeating: 0, count: count)
        let status: OSStatus = values.withUnsafeMutableBufferPointer { buffer in
            guard let baseAddress = buffer.baseAddress else { return 1 }
            return AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, baseAddress)
        }
        guard status == noErr else { return [] }
        let written = Int(size) / stride
        guard written > 0 else { return [] }
        if written >= values.count { return values }
        return Array(values.prefix(written))
    }

    static func deviceID(forUID uid: String) -> AudioObjectID? {
        objectList(objectID: system, selector: kAudioHardwarePropertyDevices).first { deviceID in
            string(deviceID, kAudioDevicePropertyDeviceUID) == uid
        }
    }

    static func inputStreams(_ deviceID: AudioObjectID) -> [AudioObjectID] {
        objectList(objectID: deviceID, selector: kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
    }

    static func virtualFormat(_ objectID: AudioObjectID) -> AudioStreamBasicDescription? {
        readFormat(objectID, selector: kAudioStreamPropertyVirtualFormat)
            ?? readFormat(objectID, selector: kAudioStreamPropertyPhysicalFormat)
    }

    static func tapFormat(_ tapID: AudioObjectID) -> AudioStreamBasicDescription? {
        readFormat(tapID, selector: kAudioTapPropertyFormat)
    }

    static func string(_ objectID: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        // CFString? is pointer-sized. The HAL returns a +1 object; ARC releases it when `value` ends,
        // which balances that retain after the String bridge keeps its own.
        var value: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        let status = withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, pointer)
        }
        guard status == noErr, let value else { return nil }
        return value as String
    }

    static func uint32(
        _ objectID: AudioObjectID,
        _ selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value) == noErr else {
            return nil
        }
        return value
    }

    static func flag(
        _ objectID: AudioObjectID,
        _ selector: AudioObjectPropertySelector
    ) -> Bool {
        (uint32(objectID, selector) ?? 0) != 0
    }

    static func pid(_ objectID: AudioObjectID) -> pid_t? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: pid_t = 0
        var size = UInt32(MemoryLayout<pid_t>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value) == noErr, value > 0 else {
            return nil
        }
        return value
    }

    static func float64(_ objectID: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Float64? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value) == noErr else {
            return nil
        }
        return value
    }

    static func objectID(_ objectID: AudioObjectID, _ selector: AudioObjectPropertySelector) -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &value) == noErr,
              value != kAudioObjectUnknown else {
            return nil
        }
        return value
    }

    static func outputStreamCount(_ deviceID: AudioObjectID) -> Int {
        objectList(objectID: deviceID, selector: kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput).count
    }

    static func streamFormat(_ deviceID: AudioObjectID, scope: AudioObjectPropertyScope) -> AudioStreamBasicDescription? {
        readFormat(deviceID, selector: kAudioDevicePropertyStreamFormat, scope: scope)
    }

    static func readFormat(
        _ objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
    ) -> AudioStreamBasicDescription? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(objectID, &address, 0, nil, &size, &format) == noErr else {
            return nil
        }
        return format
    }

    static func isFloat32(_ format: AudioStreamBasicDescription) -> Bool {
        format.mFormatID == kAudioFormatLinearPCM
            && format.mBitsPerChannel == 32
            && (format.mFormatFlags & kAudioFormatFlagIsFloat) != 0
    }
}
