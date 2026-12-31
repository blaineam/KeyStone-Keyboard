#!/bin/sh
# Generates KeyStone.xcodeproj with the Miller Suite layer. Needs the package, the private registry and Apple's root
# (see project.suite.yml). Refuses to run without them so a Suite build is never half-configured.
set -eu
cd "$(dirname "$0")/.."
# The one version of the package this app was written and tested against: blaineam/ark at this commit, folder MillerSuite.
# The sum is over its Swift files and string catalog, so a copy counts as well as a checkout. Move both together.
PACKAGE_COMMIT=1ec8b2b64bc011b49c717d56cf093174d15bc583
PACKAGE_SUM=e940c80581ea85dc8b9cdda4e65481f069c26b6888cb10614ac757bc3d67399b
for v in MILLER_SUITE_PATH MILLER_SUITE_REGISTRY MILLER_SUITE_ROOT_CERT; do
  eval "val=\${$v:-}"; [ -n "$val" ] || { echo "set $v (see project.suite.yml)" >&2; exit 1; }
  [ -e "$val" ] || { echo "$v does not exist: $val" >&2; exit 1; }
done
sum() { if command -v shasum >/dev/null; then shasum -a 256 "$@"; else sha256sum "$@"; fi; }
found=$(cd "$MILLER_SUITE_PATH" && find Package.swift Sources -type f \( -name '*.swift' -o -name '*.xcstrings' \) | LC_ALL=C sort | while read -r f; do sum "$f"; done | sum | cut -d' ' -f1)
[ "$found" = "$PACKAGE_SUM" ] || [ "${MILLER_SUITE_ANY:-}" = 1 ] || {
  echo "MILLER_SUITE_PATH is not MillerSuite at ark commit $PACKAGE_COMMIT (sum $found)" >&2; exit 1; }
mkdir -p .suite-inputs
cp "$MILLER_SUITE_REGISTRY" .suite-inputs/MillerSuiteRegistry.json
cp "$MILLER_SUITE_ROOT_CERT" .suite-inputs/AppleRootCA-G3.cer
exec xcodegen generate --spec project.suite.yml
