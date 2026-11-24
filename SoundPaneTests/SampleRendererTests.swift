import AudioToolbox
import XCTest

final class SampleRendererTests: XCTestCase {
    func testSmoothingCoefficientShrinksAsTheSampleRateGrows() {
        let slow = SampleRenderer.smoothingCoefficient(sampleRate: 8_000)
        let fast = SampleRenderer.smoothingCoefficient(sampleRate: 48_000)
        XCTAssertGreaterThan(slow, fast)
        XCTAssertGreaterThan(fast, 0)
        XCTAssertLessThanOrEqual(slow, 1)
    }

    func testHalfGainOnPlanarStereo() {
        let output = render(
            input: planar([[1, 1, 1, 1], [1, 1, 1, 1]]),
            output: planar([[0, 0, 0, 0], [0, 0, 0, 0]]),
            target: 0.5,
            smoothed: 0.5,
            coefficient: 1
        )
        XCTAssertEqual(output.channels[0], [0.5, 0.5, 0.5, 0.5])
        XCTAssertEqual(output.channels[1], [0.5, 0.5, 0.5, 0.5])
    }

    func testSilenceAndFade() {
        let silent = render(
            input: planar([[1, 1]]),
            output: planar([[0, 0]]),
            target: 0,
            smoothed: 0,
            coefficient: 1
        )
        XCTAssertEqual(silent.channels[0], [0, 0])

        let faded = render(
            input: planar([[1, 1]]),
            output: planar([[0, 0]]),
            target: 1,
            smoothed: 0,
            coefficient: 0.5
        )
        XCTAssertEqual(faded.channels[0][0], 0.5, accuracy: 0.0001)
        XCTAssertEqual(faded.channels[0][1], 0.75, accuracy: 0.0001)
        XCTAssertEqual(faded.smoothed, 0.75, accuracy: 0.0001)
    }

    func testMonoOutputAveragesStereoAndExtraChannelsAreSilent() {
        let mono = render(
            input: planar([[1, 1], [0.5, 0.5]]),
            output: planar([[0, 0]]),
            target: 1,
            smoothed: 1,
            coefficient: 1
        )
        XCTAssertEqual(mono.channels[0], [0.75, 0.75])

        let wider = render(
            input: planar([[1, 1], [0.5, 0.5]]),
            output: planar([[0, 0], [0, 0], [4, 4]]),
            target: 1,
            smoothed: 1,
            coefficient: 1
        )
        XCTAssertEqual(wider.channels[0], [1, 1])
        XCTAssertEqual(wider.channels[1], [0.5, 0.5])
        XCTAssertEqual(wider.channels[2], [0, 0])
    }

    func testMicrophoneBufferIsNotPlayed() {
        let output = render(
            input: planar([[9, 9], [1, 1], [0.5, 0.5]]),
            output: planar([[4, 4], [4, 4]]),
            target: 1,
            smoothed: 1,
            coefficient: 1,
            tapBufferOffset: 1,
            tapChannelCount: 2
        )
        XCTAssertEqual(output.channels[0], [1, 1])
        XCTAssertEqual(output.channels[1], [0.5, 0.5])
    }

    func testTapLayoutSkipsHardwareInputAndRejectsAMismatch() {
        let mic = AudioStreamSlice(channelCount: 1, sampleRate: 48_000, bufferCount: 1, isFloat32: true)
        let tapLeft = AudioStreamSlice(channelCount: 1, sampleRate: 48_000, bufferCount: 1, isFloat32: true)
        let tapRight = AudioStreamSlice(channelCount: 1, sampleRate: 48_000, bufferCount: 1, isFloat32: true)
        let tap = AudioStreamSlice(channelCount: 2, sampleRate: 48_000, bufferCount: 2, isFloat32: true)
        XCTAssertEqual(
            TapLayout.placement(aggregateInput: [mic, tapLeft, tapRight], hardwareInputStreamCount: 1, tap: tap),
            TapLayout.Placement(bufferOffset: 1, tapChannelCount: 2, sampleRate: 48_000)
        )
        let wrongRate = AudioStreamSlice(channelCount: 1, sampleRate: 44_100, bufferCount: 1, isFloat32: true)
        XCTAssertNil(TapLayout.placement(aggregateInput: [mic, wrongRate, tapRight], hardwareInputStreamCount: 1, tap: tap))
        XCTAssertNil(TapLayout.placement(aggregateInput: [mic], hardwareInputStreamCount: 1, tap: tap))
    }

    func testOutputScalarCompensationAppliesOnlyForBoost() {
        let input = planar([[1, 1], [1, 1]])
        let outputBuffers = planar([[0, 0], [0, 0]])

        guard let state = soundpane_render_state_create(1, 1, 1) else {
            XCTFail("Renderer state was not created")
            return
        }
        defer { soundpane_render_state_destroy(state) }
        soundpane_render_state_set_output_scalar(state, 0.5)

        let unity = renderWithExistingState(
            state: state,
            input: input,
            output: outputBuffers,
            target: 1,
            tapBufferOffset: 0,
            tapChannelCount: 2
        )
        XCTAssertEqual(unity.channels[0], [1, 1])
        XCTAssertEqual(unity.channels[1], [1, 1])

        soundpane_render_state_set_gain(state, 1.5)
        let boosted = renderWithExistingState(
            state: state,
            input: input,
            output: planar([[0, 0], [0, 0]]),
            target: 1.5,
            tapBufferOffset: 0,
            tapChannelCount: 2
        )
        XCTAssertEqual(boosted.channels[0][0], 3, accuracy: 0.0001)
        XCTAssertEqual(boosted.channels[1][0], 3, accuracy: 0.0001)
    }

    func testInterleavedInputWritesPlanarOutput() {
        let output = render(
            input: [(channels: 2, samples: [1, 0, 0.5, 0])],
            output: planar([[0, 0], [0, 0]]),
            target: 1,
            smoothed: 1,
            coefficient: 1
        )
        XCTAssertEqual(output.channels[0], [1, 0.5])
        XCTAssertEqual(output.channels[1], [0, 0])
    }

    private func planar(_ channels: [[Float]]) -> [(channels: UInt32, samples: [Float])] {
        channels.map { (1, $0) }
    }

    private struct Rendered {
        var channels: [[Float]]
        var smoothed: Float
    }

    private func renderWithExistingState(
        state: UnsafeMutableRawPointer,
        input: [(channels: UInt32, samples: [Float])],
        output: [(channels: UInt32, samples: [Float])],
        target: Float,
        tapBufferOffset: Int = 0,
        tapChannelCount: Int = 0
    ) -> Rendered {
        soundpane_render_state_set_gain(state, target)
        let inputMemory = OwnedBuffers(input)
        let outputMemory = OwnedBuffers(output)
        inputMemory.withList { inputList in
            outputMemory.withList { outputList in
                SampleRenderer.render(
                    input: inputList,
                    output: outputList,
                    state: state,
                    tapBufferOffset: tapBufferOffset,
                    tapChannelCount: tapChannelCount
                )
            }
        }
        return Rendered(channels: outputMemory.values(), smoothed: soundpane_render_state_smoothed(state))
    }

    private func render(
        input: [(channels: UInt32, samples: [Float])],
        output: [(channels: UInt32, samples: [Float])],
        target: Float,
        smoothed: Float,
        coefficient: Float,
        tapBufferOffset: Int = 0,
        tapChannelCount: Int = 0
    ) -> Rendered {
        let inputMemory = OwnedBuffers(input)
        let outputMemory = OwnedBuffers(output)
        guard let state = soundpane_render_state_create(target, smoothed, coefficient) else {
            XCTFail("Renderer state was not created")
            return Rendered(channels: [], smoothed: 0)
        }
        defer { soundpane_render_state_destroy(state) }
        inputMemory.withList { inputList in
            outputMemory.withList { outputList in
                SampleRenderer.render(
                    input: inputList,
                    output: outputList,
                    state: state,
                    tapBufferOffset: tapBufferOffset,
                    tapChannelCount: tapChannelCount
                )
            }
        }
        return Rendered(channels: outputMemory.values(), smoothed: soundpane_render_state_smoothed(state))
    }
}

private final class OwnedBuffers {
    private struct Buffer {
        var channels: UInt32
        var pointer: UnsafeMutablePointer<Float>
        var sampleCount: Int
    }

    private let buffers: [Buffer]

    init(_ source: [(channels: UInt32, samples: [Float])]) {
        buffers = source.map { item in
            let count = item.samples.count
            let pointer = UnsafeMutablePointer<Float>.allocate(capacity: max(count, 1))
            if count > 0 {
                pointer.initialize(from: item.samples, count: count)
            }
            return Buffer(channels: item.channels, pointer: pointer, sampleCount: count)
        }
    }

    func values() -> [[Float]] {
        buffers.map { buffer in
            guard buffer.sampleCount > 0 else { return [] }
            return (0..<buffer.sampleCount).map { buffer.pointer[$0] }
        }
    }

    func withList(_ body: (UnsafeMutablePointer<AudioBufferList>) -> Void) {
        let count = max(buffers.count, 1)
        let bytes = MemoryLayout<AudioBufferList>.size + max(0, count - 1) * MemoryLayout<AudioBuffer>.size
        let raw = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        let list = raw.bindMemory(to: AudioBufferList.self, capacity: 1)
        list.pointee.mNumberBuffers = UInt32(buffers.count)
        guard !buffers.isEmpty else {
            body(list)
            return
        }
        let audioBuffers = UnsafeMutableAudioBufferListPointer(list)
        for index in buffers.indices {
            let item = buffers[index]
            var audio = audioBuffers[index]
            audio.mNumberChannels = item.channels
            audio.mDataByteSize = UInt32(item.sampleCount * MemoryLayout<Float>.size)
            audio.mData = UnsafeMutableRawPointer(item.pointer)
            audioBuffers[index] = audio
        }
        body(list)
    }

    deinit {
        for buffer in buffers {
            if buffer.sampleCount > 0 {
                buffer.pointer.deinitialize(count: buffer.sampleCount)
            }
            buffer.pointer.deallocate()
        }
    }
}
