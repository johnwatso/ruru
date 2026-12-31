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
if [[ "${1:-}" == "--check" || "${1:-}" == "--for-build" || "${1:-}" == "--export" ]]; then
  identity=$(candidate) || abort "Use a clean candidate checkout with version and build."
  [[ "$identity" == *" $MARKETING_VERSION $CURRENT_PROJECT_VERSION" ]] || abort "Release version override."
  if [[ "$1" == "--check" ]]; then
    exec xcrun swift Scripts/release_gate.swift "$2" $identity
  elif [[ "$1" == "--export" ]]; then
    # Only from a complete, passing campaign for this exact checkout.
    xcrun swift Scripts/release_gate.swift "$2" $identity --export "$3"
    exec xcrun swift Scripts/release_gate.swift "$3" $identity --report
  fi
  if [[ -n "${RURU_QUALIFICATION:-}" ]]; then
    xcrun swift Scripts/release_gate.swift "$RURU_QUALIFICATION" $identity
  else
    # Hosted archives lack the local runner's directory. Never run code or
    # extract an archive from the network. Refuse unsigned or unrelated data.
    [[ "${ACTION:-}" == "install" ]] || abort "Supply RURU_QUALIFICATION."
    sha=${identity%% *}
    [[ "${SHIPHOOK_SHA:-$sha}" == "$sha" ]] || abort "Unexpected archive checkout."
    scratch=$(mktemp -d)
    trap 'rm -rf "$scratch"' EXIT
    fetch() {
      /usr/bin/curl -qfsS --proto '=https' --connect-timeout 10 --max-time 35 \
        --retry 2 --max-filesize "$1" -o "$2" "$3" || abort "Could not retrieve qualification."
    }
    fetch 1048576 "$scratch/source.json" "https://api.github.com/repos/johnwatso/ruru/commits/qualification-$sha"
    proof=$(xcrun swift Scripts/qualification_source.swift "$scratch/source.json" "$sha") || abort "Untrusted report."
    fetch 524288 "$scratch/report.json" "https://raw.githubusercontent.com/johnwatso/ruru/$proof/Documentation/Audit/Qualification/$sha.json"
    xcrun swift Scripts/release_gate.swift "$scratch/report.json" $identity --report
  fi
  require_unchanged
  if [[ -n "${2:-}" ]]; then
    printf '%s\n' "$identity" >"$2"
    chmod 644 "$2"
  fi
  exit 0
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
