#!/bin/bash
# Deploying this repository's Cloudflare Worker without a login that runs out
# (.claude/skills/secrets-without-bookkeeping). wrangler's own login (OAuth)
# expires or is replaced, and then every deploy stops at "You are not
# authenticated". One Cloudflare API token, scoped to editing Workers and kept in
# the login Keychain as cloudflare:CLOUDFLARE_API_TOKEN, serves every repository
# on the account; wrangler is handed it in its environment. The token moves only
# through pipes: never echoed, never on a command line, never in a file.
#
#   pbpaste | tools/cf.sh store && pbcopy < /dev/null   a token you copied, into the Keychain (once per computer)
#   tools/cf.sh check                                  is the stored token active (says so, never shows it)
#   tools/cf.sh wrangler deploy                        wrangler in this repository's Worker folder
#   tools/cf.sh wrangler --dir path/to/worker deploy   another Worker folder in the repository
#
# The Worker folder: --dir, else WORKER_DIR in tools/app_config.py, else the
# repository's only wrangler.toml.
set -euo pipefail
ACCOUNT="cloudflare"; ITEM="cloudflare:CLOUDFLARE_API_TOKEN"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
die() { echo "cf: $*" >&2; exit 1; }
kc_get() { security find-generic-password -a "$ACCOUNT" -s "$ITEM" -w 2>/dev/null || die "no token in the Keychain yet: copy one from Cloudflare (Edit Cloudflare Workers, no expiry), then: pbpaste | tools/cf.sh store && pbcopy < /dev/null"; }
worker_dir() {
  if [ -f "$ROOT/tools/app_config.py" ]; then
    local d; d="$(cd "$ROOT/tools" && python3 -c 'import app_config; print(getattr(app_config, "WORKER_DIR", ""))' 2>/dev/null || true)"
    [ -n "$d" ] && [ -f "$ROOT/$d/wrangler.toml" ] && { echo "$ROOT/$d"; return; }
  fi
  local found; found="$(cd "$ROOT" && find . -name wrangler.toml -not -path '*/node_modules/*' -not -path './.claude/*' -not -path './.git/*' | sed 's#/wrangler.toml$##')"
  [ "$(printf '%s\n' "$found" | grep -c .)" = 1 ] || die "say which Worker with --dir (found: $(echo $found))"
  echo "$ROOT/${found#./}"
}
case "${1:-}" in
  store)
    IFS= read -r v || true
    v="$(printf '%s' "$v" | tr -d '[:space:]')"
    [[ "$v" =~ ^[A-Za-z0-9_-]{30,80}$ ]] || die "that does not look like a Cloudflare API token (copy it again, then run this)"
    printf 'add-generic-password -U -a %s -s %s -w %s\n' "$ACCOUNT" "$ITEM" "$v" | security -i >/dev/null
    v=""; "$0" check ;;
  check)
    printf 'Authorization: Bearer %s\n' "$(kc_get)" | curl -s -H @- https://api.cloudflare.com/client/v4/user/tokens/verify \
      | python3 -c 'import json,sys; d=json.load(sys.stdin); r=d.get("result") or {}; print("Cloudflare token:", r.get("status","refused"), "| expires:", r.get("expires_on") or "never") if d.get("success") else (print("Cloudflare refused the stored token:", [e.get("message") for e in d.get("errors",[])]), sys.exit(1))' ;;
  wrangler)
    shift
    dir=""
    if [ "${1:-}" = "--dir" ]; then dir="$ROOT/${2:?a folder after --dir}"; shift 2; fi
    [ -n "$dir" ] || dir="$(worker_dir)"
    [ -f "$dir/wrangler.toml" ] || die "no wrangler.toml in $dir"
    cd "$dir"
    # A brand-new token can be refused for about a minute (code 10500) while it reaches Cloudflare's edge.
    CLOUDFLARE_API_TOKEN="$(kc_get)" npx --yes wrangler "$@" ;;
  *) sed -n 2,17p "$0"; exit 1 ;;
esac
