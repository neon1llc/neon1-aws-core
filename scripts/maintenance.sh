#!/usr/bin/env bash
# scripts/maintenance.sh - Puts a product under maintenance or takes it off with no deploy, and changes the window or reason on its page.
# Usage: AWS_PROFILE=neon1 scripts/maintenance.sh dev|prod PRODUCT status|off|clear [--confirm-production]
#        AWS_PROFILE=neon1 scripts/maintenance.sh dev|prod PRODUCT on|set until=2027-01-02T03:00-05:00 [from=…] [reason="…"] [--confirm-production]
# PRODUCT is neon1 (the site), 1NEON, neo, or bright. admin has no switch: it has one user, who must always get in.
# Every change to prod needs --confirm-production; status doesn't.
#
# Times are Eastern with their offset: -05:00 in winter, -04:00 in summer. "on" closes the product: its pages go to
# /maintenance/PRODUCT/ and its API answers 503. It writes the window first, waits for it to reach CloudFront's edges, and
# only then switches on, so no page shows without its times. "set" changes only what it names, and leaves the switch as it
# was. With no "from", the one already set is kept, or it is now. A window set while off is listed at /maintenance/ ahead
# of time. "off" (or "done") opens the product and takes it off that list. "clear" removes the key, which also opens it; bright's stays, marked done.
# It writes one key, "maintenance:PRODUCT".
#
# Edges take up to a minute to agree, so for that long one load can show the product and the next the maintenance page.
# The script waits it out and then says the change has settled. MAINTENANCE_SETTLE changes the wait, in seconds.

set -euo pipefail

usage() { sed -n '3,6p' "$0" >&2; exit 2; }

confirmed=no args=()
for a in "$@"; do if [ "$a" = --confirm-production ]; then confirmed=yes; else args+=("$a"); fi; done
set -- ${args[@]+"${args[@]}"}

where="${1:-}" product="${2:-}" action="${3:-}"
case "$where" in dev) name=neon1-site-dev ;; prod) name=neon1-site-release ;; *) usage ;; esac
case "$product" in neon1 | 1NEON | neo | bright) ;; *) usage ;; esac
case "$action" in on | set | off | done | clear | status) ;; *) usage ;; esac
shift 3
if [ "$where" = prod ] && [ "$action" != status ] && [ "$confirmed" != yes ]; then
  echo "maintenance: this changes production. Add --confirm-production" >&2
  exit 2
fi
key="maintenance:$product" settle="${MAINTENANCE_SETTLE:-90}"
arn=$(aws cloudfront list-key-value-stores --query "KeyValueStoreList.Items[?Name=='$name'].ARN | [0]" --output text)
if [ -z "$arn" ] || [ "$arn" = "None" ]; then echo "$name: store not found" >&2; exit 1; fi
# One key is asked for by name: a list comes in pages, and a missed key would read as "off". Only "not found" means none
errors=$(mktemp)
trap 'rm -f "$errors"' EXIT
if ! now=$(aws cloudfront-keyvaluestore get-key --kvs-arn "$arn" --key "$key" --query Value --output text 2>"$errors"); then
  grep -q ResourceNotFoundException "$errors" || { cat "$errors" >&2; exit 1; }
  now=None
fi

value=""
case "$action" in
  on | set)
    # Built by Python so a quote in the reason can't break the JSON; a time that can't be read is refused here, not shown
    value=$(python3 - "$action" "$now" "$@" <<'PY'
import datetime, json, re, sys, zoneinfo
action, was, args = sys.argv[1], sys.argv[2], sys.argv[3:]
out = {}
for arg in args:
    k, eq, v = arg.partition("=")
    if not eq or k not in ("from", "until", "reason", "about") or not v.strip():
        sys.exit(f"maintenance: can't read {arg!r}")
    if k in ("from", "until"):
        if not re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d-0[45]:00", v):
            sys.exit(f"maintenance: {k} must look like 2026-12-29T04:00-05:00")
        datetime.datetime.fromisoformat(v)
    out[k] = v
if not out:
    sys.exit("maintenance: nothing to set")
if "until" in out and datetime.datetime.fromisoformat(out["until"]) <= datetime.datetime.now(datetime.timezone.utc):
    sys.exit("maintenance: until is already past")
try:
    before = dict(json.loads(was))
except (ValueError, TypeError):
    before = {}
if action == "on" and "until" not in out:
    sys.exit("maintenance: on needs until=")
# "set" changes what it names and keeps the rest. "on" starts afresh
if action == "set":
    out = {**{k: before[k] for k in ("from", "until", "reason", "about") if k in before}, **out}
if "until" in out:
    moment = datetime.datetime.fromisoformat
    now = datetime.datetime.now(zoneinfo.ZoneInfo("America/New_York"))
    kept = before.get("from")
    # A window that starts later than now is not the start of a closing that happens now
    if action == "on" and kept and moment(kept) > now:
        kept = None
    out.setdefault("from", kept or now.isoformat(timespec="minutes"))
    if moment(out["from"]) >= moment(out["until"]):
        sys.exit("maintenance: from must be before until")
if action == "on" or before.get("on") is True:
    out["on"] = True
elif before.get("done") is True and not any(a.startswith("until=") for a in args):
    out["done"] = True
print(json.dumps(out))
PY
    ) ;;
  off | done) value='{"done": true}' ;;
  # bright's page has a window of its own, long past, that an empty key would list again
  clear) if [ "$product" = bright ]; then value='{"done": true}'; fi ;;
  status) ;;
esac

if [ "$action" = status ] || { [ "$action" = clear ] && [ "$now" = None ]; }; then echo "$name $key: $now"; exit 0; fi

# Writes the key, or removes it when the value is empty
write() {
  local etag
  etag=$(aws cloudfront-keyvaluestore describe-key-value-store --kvs-arn "$arn" --query ETag --output text)
  if [ -n "$1" ]; then aws cloudfront-keyvaluestore put-key --kvs-arn "$arn" --key "$key" --value "$1" --if-match "$etag" >/dev/null
  else aws cloudfront-keyvaluestore delete-key --kvs-arn "$arn" --key "$key" --if-match "$etag" >/dev/null; fi
}

# True once the live page counts down to the window's end. Only production's page can be read without a signed-in browser
shows() {
  local page left
  page=$(curl -s -m 10 "https://neon1.tech/maintenance/$product/" || true)
  left=$(sed -n 's/.*data-left=\([0-9]*\).*/\1/p' <<<"$page" | head -n 1)
  [ -n "$left" ] && python3 -c 'import datetime, json, sys
end = datetime.datetime.fromisoformat(json.loads(sys.argv[1])["until"])
sys.exit(abs((end - datetime.datetime.now(datetime.timezone.utc)).total_seconds() - int(sys.argv[2])) > 120)' "$value" "$left"
}

# Switching on: the window goes first, so that every edge has it before any page is sent there
if [ "$action" = on ] && ! python3 -c 'import json, sys; sys.exit(json.loads(sys.argv[1]).get("on") is not True)' "$now" 2>/dev/null; then
  write "$(python3 -c 'import json, sys; v = json.loads(sys.argv[1]); del v["on"]; print(json.dumps(v))' "$value")"
  echo "$name $key: window written, not yet on. Waiting for it to show"
  if [ "$where" = prod ]; then
    tries=30
    until shows; do
      tries=$((tries - 1))
      if [ "$tries" -le 0 ]; then
        if [ "$now" = None ]; then write ""; else write "$now"; fi
        echo "maintenance: the window never showed, so $product was NOT switched on. $key is back as it was" >&2
        exit 1
      fi
      sleep 6
    done
  fi
  sleep "$settle"
fi

write "$value"
echo "$name $key: ${value:-cleared} (was $now)"
echo "Waiting ${settle}s for every edge to agree. Until then a visitor can see either state"
sleep "$settle"
echo "Settled: $product on $where"
