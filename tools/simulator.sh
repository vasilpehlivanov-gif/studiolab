#!/bin/bash
# Builds for the simulator, films the startup, lets SelfTest.swift use the app, and saves the screenshots it asks for.
set -uo pipefail
cd "$(dirname "$0")/.."; mkdir -p out/shots; B=app.studiolab.studio
limit() { perl -e 'alarm shift; exec @ARGV' "$@"; }
ID=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
b=[]
for r,l in json.load(sys.stdin)['devices'].items():
    if 'iOS-' in r:
        v=tuple(int(x) for x in r.split('iOS-')[1].split('-')); b+=[(v,'Pro' in d['name'] and 'Max' not in d['name'],d['name'],d['udid']) for d in l if d['name'].startswith('iPhone')]
print(sorted(b)[-1][3])")
limit 90 xcrun simctl boot "$ID"; limit 420 xcrun simctl bootstatus "$ID" -b | tail -1
limit 1200 xcodebuild -project StudioLab.xcodeproj -scheme StudioLab -configuration Debug -sdk iphonesimulator -destination "id=$ID" -derivedDataPath build-sim build > out/build-simulator.log 2>&1 || { grep "error:" out/build-simulator.log | sort -u | head -40; exit 1; }
limit 180 xcrun simctl install "$ID" build-sim/Build/Products/Debug-iphonesimulator/STUDIOLAB.app
limit 60 xcrun simctl privacy "$ID" grant microphone $B
limit 60 xcrun simctl status_bar "$ID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
D=$(limit 60 xcrun simctl get_app_container "$ID" $B data)/Documents; mkdir -p "$D"; rm -f "$D/log.txt"
xcrun simctl io "$ID" recordVideo --codec h264 --force out/start.mov & V=$!; sleep 3
SIMCTL_CHILD_SL_SHOTS=$(cat tools/shots) SIMCTL_CHILD_SL_TEST=1 limit 120 xcrun simctl launch "$ID" $B </dev/null; ( sleep 45; kill -INT $V ) &
END=$(($(date +%s) + 2400)); while [ "$(date +%s)" -lt $END ]; do
  if [ -f "$D/shot-want" ]; then N=$(cat "$D/shot-want"); rm -f "$D/shot-want"; limit 60 xcrun simctl io "$ID" screenshot "out/shots/$N.png" >/dev/null 2>&1; touch "$D/shot-done"; fi
  grep -q "^END" "$D/log.txt" 2>/dev/null && break; xcrun simctl spawn "$ID" launchctl list > /tmp/ll 2>/dev/null; grep -q $B /tmp/ll || [ ! -s /tmp/ll ] || { sleep 20; echo "app stopped"; break; }; sleep 0.15; done
cp "$D/log.txt" out/log.txt; sleep 5; cp "$D/Exports/Test Song.wav" out/ 2>/dev/null && afconvert -f m4af -d aac -b 256000 "out/Test Song.wav" out/song.m4a && rm "out/Test Song.wav"
find ~/Library/Logs/DiagnosticReports -name 'STUDIOLAB*' -newer StudioLab.xcodeproj/project.pbxproj -exec cp {} out/ \; 2>/dev/null
limit 60 xcrun simctl io "$ID" screenshot out/shots/99-last.png >/dev/null 2>&1; for f in out/shots/*.png; do sips -Z 1500 -s format jpeg -s formatOptions 84 "$f" --out "${f%.png}.jpg" >/dev/null 2>&1 && rm "$f"; done
cat out/log.txt; grep -q "^END" out/log.txt && ! grep -q "^NO" out/log.txt
