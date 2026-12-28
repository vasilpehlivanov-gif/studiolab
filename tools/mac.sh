#!/bin/bash
# Runs on a GitHub Mac: build, test, publish. Then waits a while for the next fix on the dev branch, so a scarce Mac is used fully.
set -uo pipefail
cd "$(dirname "$0")/.."; REPO="https://x-access-token:$GH_TOKEN@github.com/$GITHUB_REPOSITORY"; START=$(date +%s)
publish() { rm -rf /tmp/show; mkdir -p /tmp/show; cp -R out/. /tmp/show/; rm -f /tmp/show/STUDIOLAB.ipa /tmp/show/build-*.log; (cd /tmp/show && git init -q -b test-results && git config user.name github-actions && git config user.email actions@github.com && git add -A && git commit -qm "Results of $(cat /tmp/sha) $1" && git push -qf "$REPO" test-results); }
once() {
  rm -rf out; mkdir -p out; git rev-parse HEAD > /tmp/sha; xcodebuild -version > out/versions.txt; python3 tools/make_xcodeproj.py
  if [ -z "$(git diff --name-only "${LAST:-4b825dc642cb6eb9a060e54bf8d69288fbee4904}" HEAD -- StudioLab/Engine Tests)" ]; then :; else bash tools/test.sh 2>&1 | grep -v "warning\|note:" | tail -30 > out/audio-tests.txt; fi
  LAST=$(git rev-parse HEAD)
  xcodebuild -project StudioLab.xcodeproj -scheme StudioLab -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build > out/build-iphone.log 2>&1 || { grep -E "error:|unable to type-check" out/build-iphone.log | sort -u > out/errors.txt; [ -s out/errors.txt ] || tail -40 out/build-iphone.log > out/errors.txt; publish build-failed; return 1; }
  rm -rf Payload; mkdir Payload; cp -R build/Build/Products/Release-iphoneos/STUDIOLAB.app Payload/; rm -rf Payload/STUDIOLAB.app/_CodeSignature; zip -qry9 out/STUDIOLAB.ipa Payload; ls -la out/STUDIOLAB.ipa > out/ipa.txt; publish built
  bash tools/simulator.sh > out/simulator.txt 2>&1; publish tested
  gh release view latest >/dev/null 2>&1 || gh release create latest --title "STUDIOLAB for iPhone" --notes "Unsigned build. Install STUDIOLAB.ipa with Sideloadly, AltStore or SideStore, which sign it with your Apple ID. Needs iOS 17 or newer."
  gh release upload latest out/STUDIOLAB.ipa --clobber
}
while true; do
  once; N=0
  while true; do sleep 8; N=$((N+8)); git fetch -q "$REPO" dev 2>/dev/null && T=$(git rev-parse FETCH_HEAD) && [ "$T" != "$(cat /tmp/sha)" ] && [ "$(git merge-base "$T" "$(cat /tmp/sha)")" = "$(cat /tmp/sha)" ] && { git reset -q --hard "$T"; break; }; [ $N -gt 1500 ] && exit 0; [ $(($(date +%s) - START)) -gt 17000 ] && exit 0; done
done
