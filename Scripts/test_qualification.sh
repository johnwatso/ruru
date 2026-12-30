#!/bin/bash
# Exercise the release wrapper on the actual system shell. Disposable stubs
# replace the build, revision and campaign only inside the fixture directory.
set -euo pipefail
cd "$(dirname "$0")/.."
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture/repo/Scripts/Chaos" "$fixture/bin"
cp Scripts/qualify_release.sh "$fixture/repo/Scripts/"
cp project.yml "$fixture/repo/"
cat >"$fixture/bin/git" <<'STUB'
#!/bin/bash
case "$1" in
  status) if [ -e "$ROOT/dirty" ]; then echo ' M fixture'; fi ;;
  rev-parse) cat "$ROOT/hash" ;;
  *) exit 2 ;;
esac
STUB
cat >"$fixture/bin/xcodebuild" <<'STUB'
#!/bin/bash
case "$CHANGE" in
  dirty) touch "$ROOT/dirty" ;;
  early) echo replacement >"$ROOT/hash" ;;
esac
STUB
cat >"$fixture/repo/Scripts/Chaos/run_chaos.sh" <<'STUB'
#!/bin/bash
touch "$ROOT/campaign"
echo replacement >"$ROOT/hash"
STUB
chmod +x "$fixture/bin/"* "$fixture/repo/Scripts/Chaos/run_chaos.sh"
export ROOT="$fixture" PATH="$fixture/bin:$PATH"
for step in dirty early late; do
  echo fixture > "$ROOT/hash"
  rm -f "$ROOT/dirty" "$ROOT/campaign"
  if CHANGE="$step" "$fixture/repo/Scripts/qualify_release.sh" "$fixture/result-$step" >"$fixture/run.log" 2>&1; then
    echo "Unexpected qualification on changed input" >&2
    exit 1
  fi
  grep -q 'Release blocked. Candidate' "$fixture/run.log" || { cat "$fixture/run.log"; exit 1; }
  if [[ "$step" == late ]]; then
    test -e "$ROOT/campaign"
  else
    test ! -e "$ROOT/campaign"
  fi
  test ! -e "$fixture/result-$step/complete"
done
echo "Changed-candidate checks passed."
