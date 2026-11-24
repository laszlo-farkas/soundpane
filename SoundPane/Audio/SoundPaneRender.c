#include "SoundPaneRender.h"

#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

typedef struct SoundPaneRenderState SoundPaneRenderState;

struct SoundPaneRenderState {
    _Atomic uint32_t targetGainBits;
    _Atomic uint32_t meterLevelBits;
    _Atomic uint32_t outputScalarBits;
    float smoothedGain;
    float coefficient;
    float meterSmoothed;
};

static uint32_t bits_from_gain(float gain) {
    uint32_t bits = 0;
    memcpy(&bits, &gain, sizeof(bits));
    return bits;
}

static float gain_from_bits(uint32_t bits) {
    float gain = 0;
    memcpy(&gain, &bits, sizeof(gain));
    return gain;
}

static float clamp_gain(float gain) {
    if (gain != gain || gain < 0) {
        return 0;
    }
    if (gain > 2.0f) {
        return 2.0f;
    }
    return gain;
}

static SoundPaneRenderState *typed_state(void *state) {
    return state;
}

static const SoundPaneRenderState *typed_state_const(const void *state) {
    return state;
}

void *soundpane_render_state_create(float target, float smoothed, float coefficient) {
    SoundPaneRenderState *state = calloc(1, sizeof(SoundPaneRenderState));
    if (state == NULL) {
        return NULL;
    }
    state->smoothedGain = smoothed;
    state->coefficient = coefficient > 0 ? coefficient : 1;
    soundpane_render_state_set_gain(state, target);
    soundpane_render_state_set_output_scalar(state, 1);
    return state;
}

void soundpane_render_state_destroy(void *state) {
    free(state);
}

void soundpane_render_state_set_gain(void *state, float gain) {
    SoundPaneRenderState *typed = typed_state(state);
    if (typed == NULL) {
        return;
    }
    atomic_store_explicit(&typed->targetGainBits, bits_from_gain(clamp_gain(gain)), memory_order_relaxed);
}

void soundpane_render_state_set_output_scalar(void *state, float scalar) {
    SoundPaneRenderState *typed = typed_state(state);
    if (typed == NULL) {
        return;
    }
    float clamped = scalar;
    if (clamped < 0.05f) {
        clamped = 0.05f;
    }
    if (clamped > 1.0f) {
        clamped = 1.0f;
    }
    atomic_store_explicit(&typed->outputScalarBits, bits_from_gain(clamped), memory_order_relaxed);
}

void soundpane_render_state_set_coefficient(void *state, float coefficient) {
    SoundPaneRenderState *typed = typed_state(state);
    if (typed == NULL) {
        return;
    }
    typed->coefficient = coefficient > 0 ? coefficient : 1;
}

float soundpane_render_state_smoothed(const void *state) {
    const SoundPaneRenderState *typed = typed_state_const(state);
    if (typed == NULL) {
        return 0;
    }
    return typed->smoothedGain;
}

float soundpane_render_state_meter_level(const void *state) {
    const SoundPaneRenderState *typed = typed_state_const(state);
    if (typed == NULL) {
        return 0;
    }
    return gain_from_bits(atomic_load_explicit(&typed->meterLevelBits, memory_order_relaxed));
}

static void clear_outputs(AudioBufferList *output) {
    if (output == NULL) {
        return;
    }
    for (UInt32 index = 0; index < output->mNumberBuffers; index++) {
        AudioBuffer *buffer = &output->mBuffers[index];
        if (buffer->mData != NULL && buffer->mDataByteSize > 0) {
            memset(buffer->mData, 0, buffer->mDataByteSize);
        }
    }
}

static float read_sample(const AudioBuffer *buffer, UInt32 frame, UInt32 channel, int planar, UInt32 channels) {
    if (buffer == NULL || buffer->mData == NULL || buffer->mNumberChannels == 0) {
        return 0;
    }
    const float *samples = (const float *)buffer->mData;
    UInt32 total = buffer->mDataByteSize / (UInt32)sizeof(float);
    if (planar) {
        if (frame >= total) {
            return 0;
        }
        return samples[frame];
    }
    UInt32 index = frame * channels + channel;
    if (index >= total) {
        return 0;
    }
    return samples[index];
}

static void write_sample(AudioBuffer *buffer, UInt32 frame, UInt32 channel, int planar, UInt32 channels, float value) {
    if (buffer == NULL || buffer->mData == NULL || buffer->mNumberChannels == 0) {
        return;
    }
    float *samples = (float *)buffer->mData;
    UInt32 total = buffer->mDataByteSize / (UInt32)sizeof(float);
    if (planar) {
        if (frame >= total) {
            return;
        }
        samples[frame] = value;
        return;
    }
    UInt32 index = frame * channels + channel;
    if (index >= total) {
        return;
    }
    samples[index] = value;
}

static UInt32 frame_count(const AudioBuffer *buffer, int planar) {
    if (buffer == NULL || buffer->mData == NULL || buffer->mNumberChannels == 0) {
        return 0;
    }
    UInt32 sampleSize = (UInt32)sizeof(float);
    if (planar || buffer->mNumberChannels == 1) {
        return buffer->mDataByteSize / sampleSize;
    }
    return buffer->mDataByteSize / (sampleSize * buffer->mNumberChannels);
}

void soundpane_render(
    const AudioBufferList *input,
    AudioBufferList *output,
    void *statePointer,
    uint32_t tapBufferOffset,
    uint32_t tapChannelCount
) {
    clear_outputs(output);
    SoundPaneRenderState *state = typed_state(statePointer);
    if (input == NULL || output == NULL || state == NULL) {
        return;
    }
    if (tapBufferOffset >= input->mNumberBuffers || output->mNumberBuffers == 0) {
        return;
    }

    uint32_t available = input->mNumberBuffers - tapBufferOffset;
    const AudioBuffer *first = &input->mBuffers[tapBufferOffset];
    int planar = !(available == 1 && first->mNumberChannels > 1);
    uint32_t inputChannels = planar ? available : first->mNumberChannels;
    if (tapChannelCount > 0 && inputChannels > tapChannelCount) {
        inputChannels = tapChannelCount;
    }
    int outputPlanar = !(output->mNumberBuffers == 1 && output->mBuffers[0].mNumberChannels > 1);
    uint32_t outputChannels = outputPlanar ? output->mNumberBuffers : output->mBuffers[0].mNumberChannels;
    uint32_t frames = frame_count(first, planar);
    uint32_t outputFrames = frame_count(&output->mBuffers[0], outputPlanar);
    if (outputFrames < frames) {
        frames = outputFrames;
    }
    if (frames == 0 || inputChannels == 0 || outputChannels == 0) {
        return;
    }

    uint32_t targetBits = atomic_load_explicit(&state->targetGainBits, memory_order_relaxed);
    float target = gain_from_bits(targetBits);
    float gain = state->smoothedGain;
    float coefficient = state->coefficient;
    float scalar = gain_from_bits(atomic_load_explicit(&state->outputScalarBits, memory_order_relaxed));
    float invScalar = 1.0f;
    /* Only gain above 1.0 needs master-volume compensation on the tap path. */
    if (target > 1.0f) {
        if (scalar < 0.05f) {
            scalar = 0.05f;
        }
        invScalar = 1.0f / scalar;
    }

    float bufferPeak = 0;
    for (uint32_t frame = 0; frame < frames; frame++) {
        gain += coefficient * (target - gain);
        float appliedGain = gain * invScalar;
        if (outputChannels == 1 && inputChannels >= 2) {
            const AudioBuffer *leftBuffer = planar ? &input->mBuffers[tapBufferOffset] : first;
            const AudioBuffer *rightBuffer = planar ? &input->mBuffers[tapBufferOffset + 1] : first;
            float left = read_sample(leftBuffer, frame, 0, planar, inputChannels);
            float right = read_sample(rightBuffer, frame, 1, planar, inputChannels);
            float mixed = 0.5f * (left + right) * appliedGain;
            float outMag = fabsf(mixed);
            bufferPeak = bufferPeak > outMag ? bufferPeak : outMag;
            write_sample(&output->mBuffers[0], frame, 0, outputPlanar, outputChannels, mixed);
        } else {
            uint32_t count = inputChannels < outputChannels ? inputChannels : outputChannels;
            for (uint32_t channel = 0; channel < count; channel++) {
                const AudioBuffer *buffer = planar ? &input->mBuffers[tapBufferOffset + channel] : first;
                float value = read_sample(buffer, frame, channel, planar, inputChannels);
                float out = value * appliedGain;
                float outMag = fabsf(out);
                bufferPeak = bufferPeak > outMag ? bufferPeak : outMag;
                AudioBuffer *destination = outputPlanar ? &output->mBuffers[channel] : &output->mBuffers[0];
                write_sample(destination, frame, channel, outputPlanar, outputChannels, out);
            }
        }
    }
    state->smoothedGain = gain;
    state->meterSmoothed = fmaxf(bufferPeak, state->meterSmoothed * 0.9f);
    float published = state->meterSmoothed > 1.0f ? 1.0f : state->meterSmoothed;
    atomic_store_explicit(&state->meterLevelBits, bits_from_gain(published), memory_order_relaxed);
}
