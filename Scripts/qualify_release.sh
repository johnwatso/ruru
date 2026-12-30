#!/bin/bash
# Use a fresh private folder outside the checkout. Never publish or invoke ShipHook.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
root=$PWD
candidate() {
  [[ -z "$(git status --porcelain --untracked-files=normal)" ]] || { echo "Use a clean candidate checkout" >&2; return 1; }
  printf '%s %s %s\n' "$(git rev-parse HEAD)" "$(awk -F'"' '/^    MARKETING_VERSION:/{print $2}' project.yml)" "$(awk -F'"' '/^    CURRENT_PROJECT_VERSION:/{print $2}' project.yml)"
}
if [[ "${1:-}" == "--check" ]]; then
  identity=$(candidate)
  [[ "$identity" == *" $MARKETING_VERSION $CURRENT_PROJECT_VERSION" ]] || { echo "error: Release version override" >&2; exit 1; }
  exec xcrun swift Scripts/release_gate.swift "$2" $identity
fi
[[ "${1:-}" = /* && "$1" != "$root"/* ]] || { echo "Use an absolute qualification folder outside the checkout." >&2; exit 1; }
identity=$(candidate)
mkdir "$1"
export CHAOS_ROOT="$1" CHAOS_DERIVED_DATA="$1/DerivedData"
mkdir "$1/tmp"
export TMPDIR="$1/tmp/"
echo "$identity" > "$1/candidate"
xcodebuild -project Ruru.xcodeproj -scheme Ruru -derivedDataPath "$CHAOS_DERIVED_DATA" \
    -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled NO test > "$1/tests.log" 2>&1
[[ "$(candidate)" == "$identity" ]]
Scripts/Chaos/run_chaos.sh --full
[[ "$(candidate)" == "$identity" ]]
echo "$identity" > "$1/complete"
if ! xcrun swift Scripts/release_gate.swift "$1" $identity; then
  rm -f "$1/complete"
  exit 1
fi
echo "Use RURU_QUALIFICATION=$1 for this candidate only."
