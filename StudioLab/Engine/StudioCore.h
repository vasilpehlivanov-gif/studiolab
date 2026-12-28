// C interface between the STUDIOLAB audio core and Swift. Functions marked [audio] are real-time safe; the rest belong to the main thread.
#ifndef STUDIOCORE_H
#define STUDIOCORE_H
#include <stdbool.h>
#include <stdint.h>
#ifndef __clang__
#define _Nonnull
#define _Nullable
#endif
#ifdef __cplusplus
extern "C" {
#endif
typedef struct SLEngine SLEngine;
const char *_Nonnull sl_catalog(void);                                  // JSON description of every processor and instrument
SLEngine *_Nonnull sl_create(double sampleRate);
void sl_destroy(SLEngine *_Nonnull);
void sl_render(SLEngine *_Nonnull, float *_Nonnull L, float *_Nonnull R, int n);                          // [audio]
void sl_push_input(SLEngine *_Nonnull, const float *_Nonnull L, const float *_Nullable R, int n, double rate); // [audio]
// media: interleaved float, owned by the caller until sl_destroy
void sl_media(SLEngine *_Nonnull, int id, const float *_Nonnull data, int64_t frames, int channels, double rate);
// graph, built then swapped in at a block boundary. kind: 0 audio 1 instrument 2 reference 5 bus 6 return 9 master
void sl_begin(SLEngine *_Nonnull, double bpm, int beatsPerBar);
int sl_strip(SLEngine *_Nonnull, int id, int kind);
void sl_insert(SLEngine *_Nonnull, int strip, int instance, const char *_Nonnull plugin, int keyStrip);
void sl_instrument(SLEngine *_Nonnull, int strip, int instance, const char *_Nonnull plugin);
void sl_route(SLEngine *_Nonnull, int strip, int toStrip);
void sl_send(SLEngine *_Nonnull, int strip, int sendId, int toStrip, float db, bool pre);
void sl_clip(SLEngine *_Nonnull, int strip, int media, double startBeat, int64_t offset, int64_t length, float gainDb, int64_t fadeIn, int64_t fadeOut, int curve, int64_t loop);
void sl_note(SLEngine *_Nonnull, int strip, double beat, double length, int note, float velocity, float probability);
void sl_lane(SLEngine *_Nonnull, int strip, int type, int instance, int param, const double *_Nonnull beats, const float *_Nonnull values, const int *_Nonnull shapes, int count);
void sl_commit(SLEngine *_Nonnull);
void sl_collect(SLEngine *_Nonnull);
int sl_latency(SLEngine *_Nonnull);
// continuous controls
void sl_gain(SLEngine *_Nonnull, int strip, float db);
void sl_pan(SLEngine *_Nonnull, int strip, float pan);
void sl_flags(SLEngine *_Nonnull, int strip, bool mute, bool solo, bool polarity, bool monitor);
void sl_send_level(SLEngine *_Nonnull, int sendId, float db);
void sl_param(SLEngine *_Nonnull, int instance, int param, float value);
void sl_bypass(SLEngine *_Nonnull, int instance, bool on);
void sl_ir(SLEngine *_Nonnull, int instance, const float *_Nonnull data, int frames, int channels);
void sl_pad(SLEngine *_Nonnull, int instance, int pad, int media, const float *_Nonnull values, int count);
int sl_pad_hits(SLEngine *_Nonnull, int instance, int pad);
// transport
void sl_play(SLEngine *_Nonnull, double beat, int countInBeats, bool record);
void sl_stop(SLEngine *_Nonnull);
void sl_record(SLEngine *_Nonnull, bool on);                            // punch in or out while playing
void sl_seek(SLEngine *_Nonnull, double beat);
void sl_loop(SLEngine *_Nonnull, bool on, double start, double end);
void sl_metronome(SLEngine *_Nonnull, bool on, float db);
void sl_live_note(SLEngine *_Nonnull, int strip, int note, float velocity);
double sl_beat(SLEngine *_Nonnull);
bool sl_playing(SLEngine *_Nonnull);
int sl_counting(SLEngine *_Nonnull);
// input and takes
void sl_input(SLEngine *_Nonnull, int mode, float gainDb, bool lowLatency);
float sl_input_peak(SLEngine *_Nonnull, int channel);
int sl_take_read(SLEngine *_Nonnull, float *_Nonnull interleaved, int maxFrames);
double sl_take_start(SLEngine *_Nonnull);
// meters
void sl_meter(SLEngine *_Nonnull, int strip, float *_Nonnull out4);     // peak L, peak R, rms, input peak; linear, resets peaks
void sl_master(SLEngine *_Nonnull, float *_Nonnull out5);               // momentary, short-term, integrated LUFS, true peak, sample peak
void sl_master_reset(SLEngine *_Nonnull);
int sl_scope(SLEngine *_Nonnull, float *_Nonnull out, int n);
int sl_vis(SLEngine *_Nonnull, int instance, float *_Nonnull out, int n);
float sl_gr(SLEngine *_Nonnull, int instance);
float sl_load(SLEngine *_Nonnull);
int sl_dropouts(SLEngine *_Nonnull);
// offline tools
int sl_drum(int kind, int kit, double rate, float *_Nonnull out, int max);
int sl_peaks(const float *_Nonnull data, int64_t frames, int channels, int bucket, float *_Nonnull outMinMax, int maxBuckets);
int64_t sl_stretch(const float *_Nonnull in, int64_t frames, int channels, double rate, double timeRatio, double semitones, float *_Nonnull out, int64_t maxOut);
int sl_pitch_track(const float *_Nonnull in, int64_t frames, int channels, double rate, float *_Nonnull notes, int maxPoints, double *_Nonnull hopSeconds);
void sl_pitch_render(const float *_Nonnull in, int64_t frames, int channels, double rate, const float *_Nonnull semitones, const float *_Nonnull formant, int points, double hopSeconds, float *_Nonnull out);
int sl_detect_key(const float *_Nonnull in, int64_t frames, int channels, double rate, float *_Nonnull confidence);  // 0-11 major, 12-23 minor
double sl_detect_bpm(const float *_Nonnull in, int64_t frames, int channels, double rate);
int sl_onsets(const float *_Nonnull in, int64_t frames, int channels, double rate, int64_t *_Nonnull out, int max);
void sl_loudness(const float *_Nonnull in, int64_t frames, int channels, double rate, float *_Nonnull out5);
#ifdef __cplusplus
}
#endif
#endif
