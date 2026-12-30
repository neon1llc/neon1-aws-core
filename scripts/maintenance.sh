#!/usr/bin/env bash
# scripts/maintenance.sh - Puts a product under maintenance or takes it off at once, and changes the window or reason on its page.
# Usage: AWS_PROFILE=neon1 [STORE=neon1-site-dev] scripts/maintenance.sh PRODUCT status|off|clear
#        AWS_PROFILE=neon1 [STORE=neon1-site-dev] scripts/maintenance.sh PRODUCT on|set until=2026-12-29T12:00-05:00 [from=…] [reason="…"]
# PRODUCT is neon1 (the site), 1NEON, neo, or bright. admin's switch is read by admin's own gate.
#
# Times are Eastern with their offset: -05:00 in winter, -04:00 in summer. "on" closes the product: its pages go to
# /maintenance/PRODUCT/ and its API answers 503. "set" changes only what it names, and leaves
# the switch as it was. With no "from", the one already set is kept, or it is now. A window set while off is listed at /maintenance/ ahead of time. "off" (or "done") opens the product
# and takes it off that list. "clear" removes the key, which also opens it. It writes one key, "maintenance:PRODUCT".
# A change reaches CloudFront's edges within about a minute.

set -euo pipefail

product="${1:-}" action="${2:-status}"
case "$product" in neon1 | 1NEON | neo | bright | admin) ;; *) sed -n '3,5p' "$0" >&2; exit 2 ;; esac
shift $(( $# > 1 ? 2 : 1 ))
name="${STORE:-neon1-site-release}" key="maintenance:$product"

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
elif before.get("done") is True:
    out["done"] = True
print(json.dumps(out))
PY
    ) ;;
  off | done) value='{"done": true}' ;;
  clear | status) ;;
  *) sed -n '3,5p' "$0" >&2; exit 2 ;;
esac

if [ "$action" = status ] || { [ "$action" = clear ] && [ "$now" = None ]; }; then echo "$name $key: $now"; exit 0; fi

etag=$(aws cloudfront-keyvaluestore describe-key-value-store --kvs-arn "$arn" --query ETag --output text)
if [ -n "$value" ]; then aws cloudfront-keyvaluestore put-key --kvs-arn "$arn" --key "$key" --value "$value" --if-match "$etag" >/dev/null
else aws cloudfront-keyvaluestore delete-key --kvs-arn "$arn" --key "$key" --if-match "$etag" >/dev/null; fi
echo "$name $key: ${value:-cleared} (was $now)"
