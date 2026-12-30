#!/bin/zsh
# Ruru pre-release fault-injection suite.
#
# Runs the RuruChaos scheme against real WitnessKit code: a separate authority
# process on a disposable DuckDB file, RuruClient participants as separate
# processes, and a loopback fault proxy. Everything binds 127.0.0.1, uses
# temporary storage and never touches Keychain, login items, tunnels or the
# production database.
#
# Usage:
#   Scripts/Chaos/run_chaos.sh            # quick safety tier (~20 min)
#   Scripts/Chaos/run_chaos.sh --full     # every scenario (~75 min)
#   Scripts/Chaos/run_chaos.sh ChaosScenarioTests/test17DuplicateIdentity ...
#
# Output: $CHAOS_ROOT (default: a fresh temporary folder) with one folder per
# scenario, all-summaries.jsonl, xcodebuild logs, and SUMMARY.md.
set -u
setopt null_glob

REPO=${0:A:h:h:h}
cd "$REPO"

QUICK=(
  ChaosScenarioTests/test00Smoke
  ChaosScenarioTests/test02PrimaryCrash10s
  ChaosScenarioTests/test04AuthoritySIGKILL
  ChaosScenarioTests/test06RepeatedAuthorityRestarts
  ChaosScenarioTests/test09AsymmetricResponsesLost
  ChaosScenarioTests/test13LostSuccessfulResponses
  ChaosScenarioTests/test14DuplicateAndReorder
  ChaosScenarioTests/test16SuspendedOwnerGCPause
  ChaosScenarioTests/test17DuplicateIdentity
  ChaosScenarioTests/test18CredentialRotationAndRevocation
  ChaosStorageTests/test20DatabaseCorruption
  ChaosStorageTests/test22BackupRestore
  ChaosLoadTests/test23ConcurrentAcquires
  ChaosLoadTests/test24aHealthFlood
  ChaosLoadTests/test24eSlowloris
  ChaosLoadTests/test24gMixedFlood
  ChaosLoadTests/test25GracefulFailoverCycles
)
FULL=(
  ChaosScenarioTests
  ChaosStorageTests
  ChaosLoadTests
  ChaosRandomizedTests
  AuthorityCampaign
)

if [[ $# -eq 0 ]]; then
  TESTS=($QUICK)
elif [[ $1 == --full ]]; then
  TESTS=($FULL)
else
  TESTS=("$@")
fi

export CHAOS_ROOT=${CHAOS_ROOT:-$(mktemp -d -t RuruChaos)}
DD=${CHAOS_DERIVED_DATA:-$CHAOS_ROOT/DerivedData}
mkdir -p "$CHAOS_ROOT/logs" "$CHAOS_ROOT/work"
PROGRESS=$CHAOS_ROOT/logs/progress.log
echo "Chaos root: $CHAOS_ROOT"
echo "Commit: $(git rev-parse --short HEAD)$(git diff --quiet || echo ' +uncommitted')" | tee "$PROGRESS"
echo "Host: $(sysctl -n machdep.cpu.brand_string) $(sw_vers -productVersion)" | tee -a "$PROGRESS"

# Only this suite's own helpers are ever signalled.
cleanup_helpers() {
  local pid binary
  while read -r pid binary; do
    case "$binary" in
      "$DD"/Build/Products/Debug/ChaosParticipant|"$DD"/Build/Products/Debug/ChaosAuthority)
        kill -TERM "$pid" 2>/dev/null || true ;;
    esac
  done < <(ps -axo pid=,comm=)
  true
}
trap cleanup_helpers EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "Building RuruChaos…"
if ! xcodebuild -project Ruru.xcodeproj -scheme RuruChaos -derivedDataPath "$DD" -onlyUsePackageVersionsFromResolvedFile build-for-testing \
     > "$CHAOS_ROOT/logs/build.log" 2>&1; then
  grep -E "error:" "$CHAOS_ROOT/logs/build.log" | head -20
  echo "BUILD FAILED (see $CHAOS_ROOT/logs/build.log)"; exit 2
fi

failed=0
for t in $TESTS; do
  n=${t//\//_}
  echo "START $t $(date +%T)" | tee -a "$PROGRESS"
  TEST_RUNNER_CHAOS_ROOT=$CHAOS_ROOT xcodebuild -project Ruru.xcodeproj -scheme RuruChaos \
    -derivedDataPath "$DD" test-without-building -only-testing:ChaosTests/$t \
    > "$CHAOS_ROOT/logs/xcb-$n.log" 2>&1
  code=$?
  cleanup_helpers
  cases=$(grep -cE "Test Case .*passed" "$CHAOS_ROOT/logs/xcb-$n.log")
  bad=$(grep -cE "Test Case .*failed" "$CHAOS_ROOT/logs/xcb-$n.log")
  echo "END $t $(date +%T) exit=$code passed=$cases failed=$bad" | tee -a "$PROGRESS"
  grep -E "error: -\[|: error: " "$CHAOS_ROOT/logs/xcb-$n.log" | sed 's/^.*error: /    /' | head -8 | tee -a "$PROGRESS"
  [[ $code -ne 0 ]] && failed=$((failed + 1))
done

if [[ -f $CHAOS_ROOT/logs/all-summaries.jsonl ]]; then
  python3 -I "$REPO/Scripts/Chaos/summarize.py" "$CHAOS_ROOT/logs" > "$CHAOS_ROOT/SUMMARY.md"
  echo "Summary: $CHAOS_ROOT/SUMMARY.md"
fi
echo "Failed test runs: $failed"
exit $(( failed > 0 ))
