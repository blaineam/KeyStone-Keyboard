#!/bin/bash
# Builds the Miller Suite app and tests it on a new iPhone simulator, deleted afterwards. Needs what Tools/gen-suite-project.sh needs.
#
#   Tools/test-suite-app.sh            what the plans screen sells (SuiteTests) and how it looks and buys (UITests/PaywallLayoutTests)
#   Tools/test-suite-app.sh shots      the App Review pictures, one per purchase, written to $OUT/shots
set -euo pipefail
cd "$(dirname "$0")/.."
DEVICE_TYPE="${DEVICE_TYPE:-iPhone 17 Pro Max}"
OUT="${OUT:-$(mktemp -d)}"
if [ "${1:-}" = shots ]; then only=(-only-testing:KeyStoneUITests/ReviewShotUITests)
else only=(-only-testing:KeyStoneSuiteTests -only-testing:KeyStoneUITests/PaywallLayoutTests); fi

Tools/generate-klipy.sh >/dev/null
Tools/gen-suite-project.sh >/dev/null
runtime="$(xcrun simctl list runtimes available -j | python3 -c 'import json,sys
r=[x for x in json.load(sys.stdin)["runtimes"] if x["platform"]=="iOS"]
print(max(r,key=lambda x:[int(n) for n in x["version"].split(".")])["identifier"])')"
udid="$(xcrun simctl create KeyStoneSuite "$DEVICE_TYPE" "$runtime")"
trap 'xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true; xcrun simctl delete "$udid" >/dev/null 2>&1 || true' EXIT
xcrun simctl bootstatus "$udid" -b >/dev/null
rm -rf "$OUT/suite.xcresult"
set +e
xcodebuild test -project KeyStone.xcodeproj -scheme KeyStone -destination "id=$udid" -derivedDataPath "$OUT/dd" "${only[@]}" \
  -parallel-testing-enabled NO -resultBundlePath "$OUT/suite.xcresult" CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO > "$OUT/test.log" 2>&1
status=$?
set -e
grep -E "error:|Test Case .*(passed|failed|skipped)|Executed|TEST " "$OUT/test.log" || tail -30 "$OUT/test.log"
xcrun xcresulttool export attachments --path "$OUT/suite.xcresult" --output-path "$OUT/shots" >/dev/null 2>&1 || true
echo "log and pictures: $OUT"
exit $status
