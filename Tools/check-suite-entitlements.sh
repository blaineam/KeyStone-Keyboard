#!/bin/sh
# Build phase of the Suite build (project.suite.yml). Stops a build whose code and entitlements disagree: using CloudKit without the
# iCloud entitlement traps at launch on a real iPhone (KeyStone 1.0.3 build 74), and no simulator or unit test shows it.
# Reads the entitlements file Xcode is told to sign with, so it also catches a project that points at the wrong file.
set -eu
file="${1:-${CODE_SIGN_ENTITLEMENTS:-}}"
conditions=" ${2:-${SWIFT_ACTIVE_COMPILATION_CONDITIONS:-}} "
case "$file" in "") echo "error: the Suite build has no entitlements file" >&2; exit 1 ;; /*) ;; *) file="${SRCROOT:-.}/$file" ;; esac
[ -f "$file" ] || { echo "error: no entitlements file at $file" >&2; exit 1; }

grep -q 'com\.blainemiller\.suite\.entitlement' "$file" || {
  echo "error: $file lacks the Suite keychain group, so a Suite plan bought in another app would not unlock KeyStone" >&2; exit 1; }

cloud=no; grep -q 'iCloud\.com\.blainemiller\.suite' "$file" && grep -q 'com\.apple\.developer\.icloud-services' "$file" && cloud=yes
case "$conditions" in *" KEYSTONE_SUITE_CLOUD "*) code=yes ;; *) code=no ;; esac
[ "$cloud" = "$code" ] || {
  echo "error: iCloud entitlement: $cloud, KEYSTONE_SUITE_CLOUD: $code. They must match, or the app crashes at launch (see project.suite.yml)" >&2; exit 1; }
echo "Suite entitlements match the code (iCloud: $cloud)"
