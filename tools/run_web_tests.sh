#!/usr/bin/env bash
# The website's own checks that need no browser: the rules read out of the shipped
# watch.js and tv.js. Run by web-tests.yml on every push that touches the site.
#   bash tools/run_web_tests.sh
set -uo pipefail
cd "$(dirname "$0")/.."
fail=0; n=0
for t in tools/test_web_aliases.mjs tools/test_web_audit_fixes.mjs tools/test_web_cartoons.mjs \
         tools/test_web_channel_order.mjs tools/test_web_copy_plan.mjs tools/test_web_ephemeral.mjs \
         tools/test_web_playlist_play.mjs tools/test_web_search_rank.mjs tools/test_web_search.mjs \
         tools/test_web_sort_rules.mjs tools/test_web_sync_failures.mjs tools/test_tv_accessibility.mjs \
         tools/test_tv_focus.mjs tools/test_tv_qr.mjs tools/test_tv_ua.mjs tools/test_together_web.mjs \
         tools/test_view_transition.mjs; do
  n=$((n + 1))
  if ! out=$(node "$t" 2>&1); then fail=$((fail + 1)); echo "FAIL $t"; echo "$out" | tail -6; fi
done
for t in tools/test_names.py tools/test_us_english.py tools/test_tv_compat.py; do
  n=$((n + 1))
  if ! out=$(python3 "$t" 2>&1); then fail=$((fail + 1)); echo "FAIL $t"; echo "$out" | tail -6; fi
done
for f in watch.js tv.js sw.js; do node --check "$f" || fail=$((fail + 1)); done
echo "web tests: $((n - fail))/$n passed"
exit $((fail > 0))
