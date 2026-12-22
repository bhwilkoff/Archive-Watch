#!/usr/bin/env bash
# A local Worker on :8799 for the room tests. --local only: nothing here may
# reach the live Worker.
set -u
cd "$(dirname "$0")/.."
log="${RUNNER_TEMP:-/tmp}/wrangler.log"
for sql in schema-rooms.sql migrate-rooms-copy.sql; do
  npx --yes wrangler d1 execute archivewatch-pulse --local -c worker/wrangler.toml --file="worker/$sql" >/dev/null 2>&1 || true
done
nohup npx --yes wrangler dev --local --port 8799 -c worker/wrangler.toml > "$log" 2>&1 &
for _ in $(seq 1 90); do
  curl -s --max-time 2 -X POST -H 'content-type: application/json' -d '{"filmID":"aw-ready"}' \
    http://127.0.0.1:8799/together/new | grep -q '"code"' && exit 0
  sleep 1
done
tail -20 "$log"; exit 1
