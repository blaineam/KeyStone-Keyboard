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
# A bought Pro stays bought (the app drops it only for a refund), so the test that buys it runs after the ones that need it unbought.
buy=KeyStoneUITests/PaywallLayoutTests/testBuyingProUnlocksItAndItIsNotSoldAgain
if [ "${1:-}" != shots ]; then only+=(-skip-testing:$buy); fi

Tools/generate-klipy.sh >/dev/null
Tools/gen-suite-project.sh >/dev/null
# The newest iOS runtime that has this device: a machine's newest runtime may not (CoreSimulator: "Incompatible device").
runtime="$(xcrun simctl list runtimes available -j | DEVICE_TYPE="$DEVICE_TYPE" python3 -c 'import json,os,sys
r=[x for x in json.load(sys.stdin)["runtimes"] if x["platform"]=="iOS" and any(t["name"]==os.environ["DEVICE_TYPE"] for t in x["supportedDeviceTypes"])]
print(max(r,key=lambda x:[int(n) for n in x["version"].split(".")])["identifier"])')"
udid="$(xcrun simctl create KeyStoneSuite "$DEVICE_TYPE" "$runtime")"
trap 'xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true; xcrun simctl delete "$udid" >/dev/null 2>&1 || true' EXIT
xcrun simctl bootstatus "$udid" -b >/dev/null
rm -rf "$OUT/suite.xcresult"
# A new simulator's first StoreKit test process cannot buy, so the store is opened once in a run of its own, in its own build folder.
xcodebuild test -project KeyStone.xcodeproj -scheme KeyStone -destination "id=$udid" -derivedDataPath "$OUT/dd-prime" \
  -only-testing:KeyStoneSuiteTests/StoreKitPrimeTests CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO > "$OUT/prime.log" 2>&1 || { tail -30 "$OUT/prime.log"; exit 1; }
set +e
xcodebuild test -project KeyStone.xcodeproj -scheme KeyStone -destination "id=$udid" -derivedDataPath "$OUT/dd" "${only[@]}" \
  -parallel-testing-enabled NO -resultBundlePath "$OUT/suite.xcresult" CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO > "$OUT/test.log" 2>&1
status=$?
set -e
grep -E "error:|Test Case .*(passed|failed|skipped)|Executed|TEST " "$OUT/test.log" || tail -30 "$OUT/test.log"
if [ "${1:-}" != shots ]; then
  rm -rf "$OUT/buy.xcresult"
  set +e
  xcodebuild test -project KeyStone.xcodeproj -scheme KeyStone -destination "id=$udid" -derivedDataPath "$OUT/dd" -only-testing:$buy \
    -parallel-testing-enabled NO -resultBundlePath "$OUT/buy.xcresult" CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO > "$OUT/buy.log" 2>&1
  bought=$?
  set -e
  grep -E "error:|Test Case .*(passed|failed|skipped)|Executed|TEST " "$OUT/buy.log" || tail -30 "$OUT/buy.log"
  [ $bought = 0 ] || status=$bought
fi
xcrun xcresulttool export attachments --path "$OUT/suite.xcresult" --output-path "$OUT/shots" >/dev/null 2>&1 || true
echo "log and pictures: $OUT"
exit $status
