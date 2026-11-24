#ifndef SoundPaneRender_h
#define SoundPaneRender_h

#include <CoreAudio/CoreAudioTypes.h>
#include <stdint.h>

/// Allocates the render state. The pointer is opaque. `smoothed` and `coefficient`
/// stay on the audio thread. The target gain is published as a relaxed atomic bit pattern.
void *soundpane_render_state_create(float target, float smoothed, float coefficient);
void soundpane_render_state_destroy(void *state);
void soundpane_render_state_set_gain(void *state, float gain);
void soundpane_render_state_set_coefficient(void *state, float coefficient);
/// Device software volume scalar so tap gain is absolute vs. the slider (1 = full).
void soundpane_render_state_set_output_scalar(void *state, float scalar);
float soundpane_render_state_smoothed(const void *state);
/// Recent tap peak level in 0...1 (relaxed atomic; published on the audio thread).
float soundpane_render_state_meter_level(const void *state);

/// Clears every output buffer, then copies the tap slice (buffers at `tapBufferOffset`)
/// onto the output at the smoothed gain. Hardware input buffers in front of the tap are ignored.
/// A `tapChannelCount` of 0 uses every channel in the slice.
void soundpane_render(
    const AudioBufferList *input,
    AudioBufferList *output,
    void *state,
    uint32_t tapBufferOffset,
    uint32_t tapChannelCount
);

#endif
