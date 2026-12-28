# Build status

Words used as defined in the brief, Appendix A. **The app has not been compiled by Xcode or run on any device yet.** Nothing below is VERIFIED.

| Area | Status | Notes |
| --- | --- | --- |
| Audio core, 107 processors, 12 meters | TESTED | 2,382 automated checks on Linux |
| Mixer graph, latency compensation, sends, sidechain, automation | TESTED | On Linux, through the C interface |
| Count-in, take capture, sample-rate conversion | TESTED | Simulated input only, no real microphone |
| Synth, sampler, 48 drum sounds | TESTED | Pitch, level, timing |
| Factory presets | TESTED | Ids and ranges checked. Not judged by ear |
| Swift app: all screens, saving, recovery, import, export | IN PROGRESS | Written and syntax-checked, never compiled |
| Startup and loading animation | IN PROGRESS | Look checked in a browser copy |
| Signed IPA | NOT STARTED | Needs a Mac build, then your signing |

## Not started
Looper, external MIDI keyboards, tempo changes inside a song, MIDI file import and export, pitch-bend and CC lanes, live automation recording, clip crossfade editor, track freeze, folders, MP3 export (iOS has no encoder), landscape layouts.

## Next
1. Compile on a Mac, fix errors. 2. `tools/simulator.sh`. 3. Real iPhone: microphone, latency, interruptions, heat.

## Decision: C++ core inside AVAudioEngine
One source node pulls the finished mix; one sink node feeds the microphone in. Playback and export share the same graph code. No third-party libraries.
