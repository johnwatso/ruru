#!/bin/zsh
# Run after building RuruChaos for testing. Only sign copies of the test
# products. Never sign or launch Ruru.app or use distribution credentials.
set -euo pipefail
umask 077
if [[ $# != 2 || -z "$2" || "$2" == "-" || "$2" == "Developer ID"* || "$2" == *Distribution* ]]; then
    echo "Usage: $0 <Build/Products/Debug> <local development identity>" >&2
    exit 2
fi
products=${1:A}
identity=$2
root=$(mktemp -d /private/tmp/ruru-drill.XXXXXX)
echo "Rehearsal directory: $root"
mkdir "$root/bin" "$root/home" "$root/tmp"
cp -R "$products"/{ChaosAuthority,ChaosParticipant,ChaosTests.xctest,WitnessKit.framework} "$root/bin/"
for library in "$products"/PackageFrameworks/DuckDB*.framework(N); do cp -R "$library" "$root/bin/"; done
cd "$root/bin"
for item in *.framework ChaosTests.xctest/Contents/Frameworks/*.framework ChaosTests.xctest ChaosAuthority ChaosParticipant; do
    codesign --force --sign "$identity" --timestamp=none "$item"
    codesign --verify --deep --strict "$item"
    codesign --display --verbose=2 "$item" 2>&1 | grep '^Authority='
done
runner=$(xcrun --find xctest)
env -i HOME="$root/home" CFFIXED_USER_HOME="$root/home" TMPDIR="$root/tmp" \
    PATH=/usr/bin:/bin CHAOS_ROOT="$root" DYLD_FRAMEWORK_PATH="$PWD" \
    "$runner" -XCTest ChaosTests.ChaosScenarioTests/testApplicationConfirmedTakeover \
    "$PWD/ChaosTests.xctest" 2>&1 | tee "$root/result.log"
grep -q 'testApplicationConfirmedTakeover.*passed' "$root/result.log"
test -s "$root/logs/application-confirmed/effects.jsonl"
