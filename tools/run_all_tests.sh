#!/usr/bin/env bash
# Every Python or Node test in tools/, found by name, so a new one is run without
# anybody adding it to a list. A test that nothing runs does not count.
#   bash tools/run_all_tests.sh py|node
# CI splits py: `mac` is the tests that run xcrun (tools/mac_tests.py), `linux` the rest.
# No test at all is a failure, and so is a test that hangs.
set -u
cd "$(dirname "$0")/.."
case "${1:-}" in
  py)    files=(tools/test_*.py);  run=(python3) ;;
  linux) mac=$(python3 tools/mac_tests.py list) || exit 1
         files=(); run=(python3)
         for t in tools/test_*.py; do grep -qxF "$t" <<<"$mac" || files+=("$t"); done ;;
  mac)   mac=$(python3 tools/mac_tests.py list) || exit 1
         files=($mac); run=(python3 tools/mac_tests.py trace) ;;
  node)  files=(tools/test_*.mjs); run=(node) ;;
  *) echo "usage: $0 py|linux|mac|node"; exit 2 ;;
esac
# The web job does not stage the TV packages or fetch the catalog.
known_skips='SKIP +(webos|tizen) (not staged|staged before)|SKIP +50-title size check'
limit=""; command -v timeout >/dev/null && limit="timeout 300"
fail=0; n=0
for t in "${files[@]}"; do
  [ -f "$t" ] || continue
  # Times a real stream to within 1 s; on a shared Linux runner it measures
  # archive.org's network. tools/test_studio_all.sh (case 8.66) runs it.
  [ "$t" = tools/test_web_room_playback.mjs ] && continue
  n=$((n + 1))
  if out=$($limit "${run[@]}" "$t" 2>&1 </dev/null); then
    echo "ok   $t"
    # A skip inside a passing test is printed, and only the known ones pass.
    skips=$(grep -E '^ *SKIP' <<<"$out")
    if [ -n "$skips" ]; then
      echo "$skips"
      if grep -qvE "$known_skips" <<<"$skips"; then
        fail=$((fail + 1)); echo "::error file=$t::$t skipped a check that is not on the known list"
      fi
    fi
  else
    rc=$?; fail=$((fail + 1)); echo "::error file=$t::$t failed (exit $rc)"; echo "$out" | tail -25
    # The checks that failed, by name, however far above the last lines they were.
    named=$(grep -E '^ *(FAIL|ERROR)' <<<"$out")
    if [ -n "$named" ]; then
      echo "Failed checks in $t:"; echo "$named"
      # One annotation a file: GitHub shows only ten a step.
      echo "::error file=$t::$(head -10 <<<"$named" | tr '\n' ';')"
    fi
  fi
done
echo "$1 tests: $((n - fail))/$n passed"
[ "$n" -gt 0 ] && [ "$fail" -eq 0 ]
