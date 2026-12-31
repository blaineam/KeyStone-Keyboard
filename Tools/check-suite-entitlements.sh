#!/bin/sh
# Stops a Suite build whose code and entitlements disagree. MillerSuite opens CloudKit when Info.plist says MillerSuiteCloudKit, and
# CloudKit without the iCloud entitlement traps at launch on a real iPhone (KeyStone 1.0.3 build 74). No simulator or unit test shows it.
#
#   (no arguments)                  build phase of project.suite.yml: the entitlements file and Info.plist Xcode is told to use
#   <entitlements> <Info.plist>     two files
#   --signed <KeyStone.app>         what a finished app was really signed with, the keyboard inside it included. Mac only.
#                                   Run it on the app in the archive and in the exported .ipa before it goes anywhere.
set -eu
die() { echo "error: $1" >&2; exit 1; }
flat() { tr -d ' \t\n\r' < "$1"; }
groups() { list=${1#*"<key>keychain-access-groups</key><array>"}; echo "${list%%"</array>"*}"; }   # the iCloud container ends the same way
has() { printf '%s' "$1" | grep -qE "$2"; }

check() { # <entitlements> <plist>, both XML
  signed=$(flat "$1"); plist=$(flat "$2")
  # Signed files carry the team prefix where the source file has $(AppIdentifierPrefix).
  has "$(groups "$signed")" '^<string>[^<]*[.)]com\.wemiller\.keystone\.shared</string>' ||
    die "com.wemiller.keystone.shared must be the first keychain group: the keyboard reads Pro from it"
  for group in 'com\.blainemiller\.suite' 'com\.blainemiller\.suite\.entitlement'; do
    has "$(groups "$signed")" "<string>[^<]*[.)]$group</string>" || die "no Suite keychain group $group, so a plan bought in another app would not unlock KeyStone"
  done
  has "$plist" '<key>MillerSuiteIdentifier</key><string>com\.blainemiller\.suite</string>' || die "Info.plist lacks MillerSuiteIdentifier, so nothing is shared"
  cloud=no
  has "$signed" '<key>com\.apple\.developer\.icloud-container-identifiers</key><array>(<string>[^<]*</string>)*<string>iCloud\.com\.blainemiller\.suite</string>' &&
    has "$signed" '<key>com\.apple\.developer\.icloud-services</key>(<array>(<string>[^<]*</string>)*<string>(CloudKit|\*)</string>|<string>\*</string>)' && cloud=yes
  code=no; has "$plist" '<key>MillerSuiteCloudKit</key>(<true/>|<string>(YES|yes|true|1)</string>|<integer>1</integer>)' && code=yes
  [ "$cloud" = "$code" ] || die "iCloud entitlement: $cloud, MillerSuiteCloudKit: $code. They must match, or the app crashes at launch (see project.suite.yml)"
  echo "Suite entitlements match the code (iCloud: $cloud)"
}
check_keyboard() { # <entitlements> <plist>: the keyboard reads one flag and never goes near the Suite or iCloud
  has "$(flat "$1")" '<string>[^<]*[.)]com\.wemiller\.keystone\.shared</string>' || die "the keyboard lacks com.wemiller.keystone.shared, so it can't see Pro"
  has "$(flat "$1")" 'icloud|com\.blainemiller\.suite' && die "the keyboard must not have iCloud or the Suite's keychain groups"
  has "$(flat "$2")" 'MillerSuite' && die "the keyboard's Info.plist must not have MillerSuite keys"
  echo "Keyboard entitlements: only its own group"
}

if [ "${1:-}" = --signed ]; then
  app=${2:?the .app to look at}
  tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
  for part in "$app" "$app/PlugIns/KeyStoneKeyboard.appex"; do
    [ -d "$part" ] || die "no $part"
    codesign -d --entitlements - --xml "$part" > "$tmp/signed" 2>/dev/null
    plutil -convert xml1 -o "$tmp/signed.xml" "$tmp/signed"; plutil -convert xml1 -o "$tmp/info.xml" "$part/Info.plist"
    if [ "$part" = "$app" ]; then check "$tmp/signed.xml" "$tmp/info.xml"; else check_keyboard "$tmp/signed.xml" "$tmp/info.xml"; fi
  done
  exit 0
fi
if [ "${1:-}" = --keyboard ]; then check_keyboard "$2" "$3"; exit 0; fi

root=${SRCROOT:-.}
path() { case "$1" in "") ;; /*) echo "$1" ;; *) echo "$root/$1" ;; esac; }
file=$(path "${1:-${CODE_SIGN_ENTITLEMENTS:-}}"); info=$(path "${2:-${INFOPLIST_FILE:-}}")
[ -f "$file" ] || die "no entitlements file at '$file'"
[ -f "$info" ] || die "no Info.plist at '$info'"
check "$file" "$info"
