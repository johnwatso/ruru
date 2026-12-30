#!/bin/bash
# Use a fresh private folder outside the checkout. Never publish or invoke ShipHook.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
root=$PWD
abort() { echo "error: Release blocked. $*" >&2; exit 1; }
candidate() {
  local changes revision version build
  changes=$(git status --porcelain --untracked-files=normal) || return 1
  [[ -z "$changes" ]] || return 1
  revision=$(git rev-parse --verify HEAD) || return 1
  version=$(awk -F'"' '/^    MARKETING_VERSION:/{print $2}' project.yml) || return 1
  build=$(awk -F'"' '/^    CURRENT_PROJECT_VERSION:/{print $2}' project.yml) || return 1
  [[ -n "$version" && -n "$build" ]] || return 1
  printf '%s %s %s\n' "$revision" "$version" "$build"
}
# macOS Bash 3.2 does not reliably exit after a bare failed [[ ... ]].
require_unchanged() {
  local current
  current=$(candidate) || abort "Candidate is no longer clean."
  [[ "$current" == "$identity" ]] || abort "Candidate changed during qualification."
}
if [[ "${1:-}" == "--check" ]]; then
  identity=$(candidate) || abort "Use a clean candidate checkout with version and build."
  [[ "$identity" == *" $MARKETING_VERSION $CURRENT_PROJECT_VERSION" ]] || { echo "error: Release version override" >&2; exit 1; }
  exec xcrun swift Scripts/release_gate.swift "$2" $identity
fi
[[ "${1:-}" = /* && "$1" != "$root"/* ]] || { echo "Use an absolute qualification folder outside the checkout." >&2; exit 1; }
identity=$(candidate) || abort "Use a clean candidate checkout with version and build."
mkdir "$1"
export CHAOS_ROOT="$1" CHAOS_DERIVED_DATA="$1/DerivedData"
mkdir "$1/tmp"
export TMPDIR="$1/tmp/"
echo "$identity" > "$1/candidate"
xcodebuild -project Ruru.xcodeproj -scheme Ruru -derivedDataPath "$CHAOS_DERIVED_DATA" \
    -onlyUsePackageVersionsFromResolvedFile -parallel-testing-enabled NO test > "$1/tests.log" 2>&1
require_unchanged
Scripts/Chaos/run_chaos.sh --full
require_unchanged
echo "$identity" > "$1/complete"
if ! xcrun swift Scripts/release_gate.swift "$1" $identity; then
  rm -f "$1/complete"
  exit 1
fi
echo "Use RURU_QUALIFICATION=$1 for this candidate only."
