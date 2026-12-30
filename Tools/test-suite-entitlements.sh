#!/bin/sh
# Generates the Miller Suite project in a throwaway copy and checks what the app would be signed with against what its code uses.
# CKContainer(identifier:) traps, uncatchably, in an app signed without the iCloud entitlement, and no simulator run shows it
# (KeyStone 1.0.3 build 74 crashed at launch that way). Needs only xcodegen: the private Suite inputs are stood in for.
set -eu
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
rsync -a --exclude .git --exclude .build --exclude .suite-inputs --exclude '*.xcodeproj' "$repo/" "$tmp/repo/"
mkdir "$tmp/MillerSuite"
touch "$tmp/MillerSuite/Package.swift" "$tmp/registry.json" "$tmp/root.cer"
MILLER_SUITE_PATH="$tmp/MillerSuite" MILLER_SUITE_REGISTRY="$tmp/registry.json" MILLER_SUITE_ROOT_CERT="$tmp/root.cer" \
  "$tmp/repo/Tools/gen-suite-project.sh" >/dev/null

pbx="$tmp/repo/KeyStone.xcodeproj/project.pbxproj"
failed=0
fail() { echo "FAIL: $1" >&2; failed=1; }

# The app target's signing file (the other one belongs to the keyboard extension).
signed=$(sed -n 's/.*CODE_SIGN_ENTITLEMENTS = "*\([^";]*\)"*;.*/\1/p' "$pbx" | grep -v '^Keyboard/' | sort -u)
[ "$(printf '%s\n' "$signed" | grep -c .)" = 1 ] || { echo "FAIL: expected one app entitlements file, got: $signed" >&2; exit 1; }
file="$tmp/repo/$signed"
echo "The Suite app is signed with $signed"

grep -q 'com\.blainemiller\.suite\.entitlement' "$file" || fail "$signed lacks the Suite keychain group"

# Does a device build create the CloudKit store? The nearest #if above it decides.
guard=$(awk '/^[[:space:]]*#if /{g=$0} /^[[:space:]]*#endif/{g=""} /CloudKitEntitlementStore\(/{print "found " g; exit}' "$tmp/repo/App/Suite/KeyStoneSuite.swift")
uses=no
case "$guard" in
  "") ;;
  *KEYSTONE_SUITE_CLOUD*) grep -q 'SWIFT_ACTIVE_COMPILATION_CONDITIONS = .*KEYSTONE_SUITE_CLOUD' "$pbx" && uses=yes ;;
  *) uses=yes ;;
esac
entitled=no
grep -q 'iCloud\.com\.blainemiller\.suite' "$file" && grep -q 'com\.apple\.developer\.icloud-services' "$file" && entitled=yes
echo "Device build uses CloudKit: $uses, signed with iCloud: $entitled"
[ "$uses" = "$entitled" ] || fail "CloudKit use and the iCloud entitlement disagree; the app traps at launch"

# The build phase must refuse the combination that crashed: code that uses CloudKit, no iCloud entitlement.
check="$tmp/repo/Tools/check-suite-entitlements.sh"
if [ ! -x "$check" ]; then
  fail "no build-phase check of entitlements against code"
elif [ "$entitled" = no ] && "$check" "$file" KEYSTONE_SUITE_CLOUD >/dev/null 2>&1; then
  fail "the build-phase check accepts CloudKit code without the iCloud entitlement"
fi

[ "$failed" = 0 ] && echo "PASS"
exit "$failed"
