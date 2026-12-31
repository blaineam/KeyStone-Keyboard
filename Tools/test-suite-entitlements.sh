#!/bin/sh
# Generates both projects in throwaway copies and checks what each would be signed with against what its code uses.
# CKContainer(identifier:) traps, uncatchably, in an app signed without the iCloud entitlement, and no simulator run shows it
# (KeyStone 1.0.3 build 74 crashed at launch that way). Needs only xcodegen: the private Suite inputs are stood in for.
#   Miller Suite build   iCloud entitlement and MillerSuiteCloudKit both there, the build phase refuses either one alone
#   open-source build    none of the Suite: no package, no code that can open CloudKit, no keys, no groups
#   keyboard             never either of them, in both builds
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failed=0
fail() { echo "FAIL: $1" >&2; failed=1; }
copy() { mkdir -p "$1"; (cd "$repo" && tar -cf - --exclude .git --exclude .build --exclude .suite-inputs --exclude '*.xcodeproj' .) | tar -xf - -C "$1"; }

copy "$tmp/suite"; copy "$tmp/open"
mkdir "$tmp/MillerSuite" "$tmp/MillerSuite/Sources"
touch "$tmp/MillerSuite/Package.swift" "$tmp/registry.json" "$tmp/root.cer"
MILLER_SUITE_ANY=1 MILLER_SUITE_PATH="$tmp/MillerSuite" MILLER_SUITE_REGISTRY="$tmp/registry.json" MILLER_SUITE_ROOT_CERT="$tmp/root.cer" \
  "$tmp/suite/Tools/gen-suite-project.sh" >/dev/null
(cd "$tmp/open" && xcodegen generate >/dev/null)

# The app target's file for a build setting; the others belong to the keyboard. Exactly one, or Xcode may sign with another.
setting() { # <project folder> <setting>
  found=$(sed -n "s/.*[[:space:]]$2 = \"*\([^\";]*\)\"*;.*/\1/p" "$1/KeyStone.xcodeproj/project.pbxproj" | grep -v '^Keyboard/' | sort -u)
  [ "$(printf '%s\n' "$found" | grep -c .)" = 1 ] || { echo "FAIL: expected one app $2, got: $found" >&2; exit 1; }
  echo "$found"
}
check="$repo/Tools/check-suite-entitlements.sh"

# Miller Suite build
cd "$tmp/suite"
signed=$(setting . CODE_SIGN_ENTITLEMENTS); info=$(setting . INFOPLIST_FILE)
echo "Suite app: signed with $signed, $info"
"$check" "$signed" "$info" || fail "the Suite build disagrees with itself"
grep -q 'check-suite-entitlements.sh' KeyStone.xcodeproj/project.pbxproj || fail "the Suite build has no entitlements build phase"
grep -q 'iCloud\.com\.blainemiller\.suite' "$signed" || fail "$signed has no iCloud container, so plans don't reach other devices"
# The build phase must refuse the combination that crashed, its reverse, and a missing group.
sed 's/iCloud\.com\.blainemiller\.suite/iCloud.other/' "$signed" > no-container
sed 's/>CloudKit</>CloudDocuments</' "$signed" > no-cloudkit
tr -d '\n\t' < "$info" | sed 's#<key>MillerSuiteCloudKit</key><true/>##' > no-flag
sed 's/)com\.blainemiller\.suite</)com.other</' "$signed" > no-group
sed 's/)com\.wemiller\.keystone\.shared</)com.other</' "$signed" > not-first
for wrong in "no-container $info" "no-cloudkit $info" "$signed no-flag" "no-group $info" "not-first $info" "App/KeyStone.entitlements $info"; do
  # shellcheck disable=SC2086
  if "$check" $wrong >/dev/null 2>&1; then fail "the build phase accepts $wrong"; fi
done
# Nothing but MillerSuite's own guarded store may open CloudKit.
if grep -rnE 'import CloudKit|CKContainer\(|CloudKitEntitlementStore\(' App Keyboard Packages --include='*.swift'; then fail "code that opens CloudKit without MillerSuite's check"; fi

# Open-source build
cd "$tmp/open"
signed=$(setting . CODE_SIGN_ENTITLEMENTS); info=$(setting . INFOPLIST_FILE)
echo "Open-source app: signed with $signed, $info"
if grep -qE 'icloud|blainemiller' "$signed"; then fail "$signed carries Suite or iCloud entitlements"; fi
if grep -q 'MillerSuite' "$info"; then fail "$info carries MillerSuite keys"; fi
if grep -qE 'MillerSuite|KeyStoneSuite|PaywallContent|paywall\.xcassets' KeyStone.xcodeproj/project.pbxproj; then fail "the open-source project contains parts of the Suite"; fi

# The keyboard, in both
for build in suite open; do
  "$check" --keyboard "$tmp/$build/Keyboard/KeyStoneKeyboard.entitlements" "$tmp/$build/Keyboard/Info.plist" || fail "$build build: keyboard"
done
if grep -rnE 'import (MillerSuite|CloudKit)|Paywall-' "$repo/Keyboard" "$repo/Packages" --include='*.swift'; then fail "the keyboard's code reaches the Suite or the paywall"; fi

[ "$failed" = 0 ] && echo "PASS"
exit "$failed"
