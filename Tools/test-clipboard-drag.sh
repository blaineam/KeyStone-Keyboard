#!/bin/bash
# Drags clipboard entries in the real keyboard on an iPhone simulator (UITests/ClipboardDragTests.swift).
#
#   Tools/test-clipboard-drag.sh                  a new simulator, deleted afterwards
#   ONLY="ClipboardDragTests/testHandleDragsAtOnce" Tools/test-clipboard-drag.sh
#
# The simulator gets KeyStone in its keyboard list before the tests start, which is what a user does in Settings.
set -euo pipefail
cd "$(dirname "$0")/.."
DEVICE_TYPE="${DEVICE_TYPE:-iPhone 17 Pro}"
OUT="${OUT:-$(mktemp -d)}"; mkdir -p "$OUT"
ONLY="${ONLY:-ClipboardDragTests}"
RESULT="$OUT/clipboard-drag.xcresult"

Tools/generate-klipy.sh >/dev/null
xcodegen generate >/dev/null
runtime="$(xcrun simctl list runtimes available -j | python3 -c 'import json,sys
r=[x for x in json.load(sys.stdin)["runtimes"] if x["platform"]=="iOS"]
print(max(r,key=lambda x:[int(n) for n in x["version"].split(".")])["identifier"])')"
echo "simulator: $DEVICE_TYPE on ${runtime##*.}"
udid="$(xcrun simctl create KeyStoneDrag "$DEVICE_TYPE" "$runtime")"
trap 'xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true; xcrun simctl delete "$udid" >/dev/null 2>&1 || true' EXIT
xcrun simctl bootstatus "$udid" -b >/dev/null

xcodebuild build-for-testing -project KeyStone.xcodeproj -scheme KeyStone -destination "id=$udid" -derivedDataPath "$OUT/dd" \
  CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO > "$OUT/build.log" 2>&1 || { grep -E "error:" "$OUT/build.log" | sort -u | head -40; tail -5 "$OUT/build.log"; exit 1; }

xcrun simctl install "$udid" "$OUT/dd/Build/Products/Debug-iphonesimulator/KeyStone.app"
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
xcrun simctl spawn "$udid" defaults write -g AppleKeyboards -array "en_US@sw=QWERTY;hw=Automatic" "com.wemiller.keystone.keyboard"
xcrun simctl spawn "$udid" defaults write -g AppleKeyboardsExpanded -int 1
xcrun simctl spawn "$udid" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
xcrun simctl shutdown "$udid"; xcrun simctl bootstatus "$udid" -b >/dev/null

rm -rf "$RESULT"
only=(); for t in $ONLY; do only+=("-only-testing:KeyStoneUITests/$t"); done
set +e
xcodebuild test-without-building -project KeyStone.xcodeproj -scheme KeyStone -destination "id=$udid" -derivedDataPath "$OUT/dd" \
  "${only[@]}" -parallel-testing-enabled NO -resultBundlePath "$RESULT" > "$OUT/test.log" 2>&1
status=$?
set -e
grep -E "PROBE|error:|Test Case .*(passed|failed|skipped)|Executed|TEST " "$OUT/test.log" || tail -30 "$OUT/test.log"
exit $status
