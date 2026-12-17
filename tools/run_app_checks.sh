#!/usr/bin/env bash
# Checks that read the apps' source. Run before pushing app work; the catalog's
# own tests are run_pipeline_tests.sh, and an app check must never block a publish.
set -u
cd "$(dirname "$0")/.."
fail=0; n=0
for t in us_english platform_shape android_list_keys tv_type_scale guide_blocks public_domain_day hero_rule_parity search_rank_parity platform_guard copy_plan fragmenter_tracks names title_order; do
  n=$((n+1))
  if ! out=$(python3 "tools/test_$t.py" 2>&1 </dev/null); then
    fail=$((fail+1)); echo "FAIL test_$t"; echo "$out" | tail -8
  fi
done
echo "app checks: $((n-fail))/$n passed"
[ "$fail" -eq 0 ]
