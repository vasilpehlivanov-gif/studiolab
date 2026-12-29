# Build status

Words used as defined in the brief, Appendix A. The app compiles with Xcode 26.6 and passes its own test run in the iPhone simulator. **It has not been run on a real iPhone yet**, so nothing below is VERIFIED.

| Area | Status | Notes |
| --- | --- | --- |
| Audio core, 107 processors, 12 meters | TESTED | 2,382 automated checks on Linux |
| Mixer graph, latency compensation, sends, sidechain, automation | TESTED | On Linux, through the C interface |
| Count-in, take capture, sample-rate conversion | TESTED | Simulated input only, no real microphone |
| Synth, sampler, 48 drum sounds | TESTED | Pitch, level, timing |
| Factory presets | TESTED | Ids and ranges checked. Not judged by ear |
| App: screens, editing, freeze, MIDI files, import, export, stems, save and reopen | TESTED | In the simulator, by `SelfTest.swift` |
| Microphone recording, monitoring, Looper, MIDI keyboards, crash recovery | IMPLEMENTED | Need a real iPhone to test |
| Startup animation | TESTED | Filmed in the simulator |
| Unsigned IPA | TESTED | On the Releases page. You sign it with Sideloadly or AltStore |

## Not started
Tempo changes inside a song, pitch-bend and CC lanes, clip crossfade editor, track folders, MP3 export (iOS has no encoder).

## Next
Real iPhone: microphone, latency, interruptions, heat, battery.

## Decision: C++ core inside AVAudioEngine
One source node pulls the finished mix; one sink node feeds the microphone in. Playback and export share the same graph code. No third-party libraries.
