# STUDIOLAB

A native iPhone music studio: record, tune, make beats, arrange, mix, master and export. Local only, no account.

| Folder | What is inside |
| --- | --- |
| `StudioLab/Engine` | C++ audio core: mixer graph, 107 processors, 12 meters, synth, sampler, offline tools |
| `StudioLab/App` | Project format, saving and recovery, audio session, recording, export |
| `StudioLab/Views` | SwiftUI and UIKit interface |
| `Tests`, `tools` | Audio tests, preset checker, Xcode project generator, simulator run |

- Audio tests: `tools/test.sh`
- Presets: `python3 tools/presets.py` (after the tests)
- App: `python3 tools/make_xcodeproj.py`, then open `StudioLab.xcodeproj`, choose your team, run on an iPhone (iOS 17 or newer)

GitHub Actions builds an **unsigned** `STUDIOLAB.ipa` on every push to `main`. An unsigned IPA must be signed before it installs. Sideloadly, AltStore and SideStore do that with your own Apple ID.
