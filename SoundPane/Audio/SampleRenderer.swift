import AudioToolbox
import CoreAudio
import Foundation

struct AudioStreamSlice: Equatable {
    var channelCount: Int
    var sampleRate: Double
    var bufferCount: Int
    var isFloat32: Bool

    static func slice(from format: AudioStreamBasicDescription) -> AudioStreamSlice {
        let channels = Int(format.mChannelsPerFrame)
        let planar = (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let buffers = channels > 0 ? (planar ? channels : 1) : 0
        return AudioStreamSlice(
            channelCount: channels,
            sampleRate: format.mSampleRate,
            bufferCount: buffers,
            isFloat32: CoreAudioProperty.isFloat32(format)
        )
    }
}

enum TapLayout {
    struct Placement: Equatable {
        var bufferOffset: Int
        var tapChannelCount: Int
        var sampleRate: Double
    }

    /// Aggregate input streams are the device's own inputs first, then the tap.
    /// The placement is nil when the trailing streams are not the tap's channel count and rate.
    static func placement(
        aggregateInput: [AudioStreamSlice],
        hardwareInputStreamCount: Int,
        tap: AudioStreamSlice
    ) -> Placement? {
        guard hardwareInputStreamCount >= 0, hardwareInputStreamCount <= aggregateInput.count else { return nil }
        guard tap.isFloat32, tap.channelCount > 0, tap.sampleRate > 0 else { return nil }
        let head = aggregateInput.prefix(hardwareInputStreamCount)
        let tail = aggregateInput.dropFirst(hardwareInputStreamCount)
        guard !tail.isEmpty else { return nil }
        guard tail.allSatisfy({ $0.isFloat32 && abs($0.sampleRate - tap.sampleRate) < 1 }) else { return nil }
        let channels = tail.reduce(0) { $0 + $1.channelCount }
        guard channels == tap.channelCount else { return nil }
        let offset = head.reduce(0) { $0 + max($1.bufferCount, 0) }
        return Placement(bufferOffset: offset, tapChannelCount: channels, sampleRate: tap.sampleRate)
    }
}

enum SampleRenderer {
    /// One-pole coefficient so a gain change settles in about `seconds` (10 ms by default).
    static func smoothingCoefficient(sampleRate: Double, seconds: Double = 0.010) -> Float {
        guard sampleRate > 0, seconds > 0 else { return 1 }
        let value = 1 - exp(-1 / (sampleRate * seconds))
        return Float(min(1, max(0, value)))
    }

    /// Clears the output, then renders the tap slice. The per-sample loop is in C.
    static func render(
        input: UnsafePointer<AudioBufferList>,
        output: UnsafeMutablePointer<AudioBufferList>,
        state: UnsafeMutableRawPointer,
        tapBufferOffset: Int = 0,
        tapChannelCount: Int = 0
    ) {
        soundpane_render(
            input,
            output,
            state,
            UInt32(max(0, tapBufferOffset)),
            UInt32(max(0, tapChannelCount))
        )
    }
}
