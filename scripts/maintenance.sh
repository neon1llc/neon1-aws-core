#!/usr/bin/env bash
# scripts/maintenance.sh - Changes the window or reason on a product's maintenance page at once, or puts back the text in site/functions/maintenance.js.
# Usage: AWS_PROFILE=neon1 [STORE=neon1-site-dev] scripts/maintenance.sh PRODUCT status|clear|done
#        AWS_PROFILE=neon1 [STORE=neon1-site-dev] scripts/maintenance.sh PRODUCT set until=2026-12-29T12:00-05:00 [from=…] [reason="…"]
#
# Times are Eastern with their offset: -05:00 in winter, -04:00 in summer. "set" replaces what was set before.
# "done" takes a product that has opened off the list at /maintenance/.
# It writes one key, "maintenance:PRODUCT". Whether a product is under maintenance at all is Terraform's (site/maintenance.tf).

set -euo pipefail

product="${1:-}" action="${2:-status}"
[[ "$product" =~ ^[A-Za-z0-9]+$ ]] || { sed -n '3,4p' "$0" >&2; exit 2; }
shift $(( $# > 1 ? 2 : 1 ))
name="${STORE:-neon1-site-release}" key="maintenance:$product"

value=""
case "$action" in
  set)
    # Built by Python so a quote in the reason can't break the JSON; a time that can't be read is refused here, not shown
    value=$(python3 - "$@" <<'PY'
import datetime, json, re, sys
out = {}
for arg in sys.argv[1:]:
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
print(json.dumps(out))
PY
    ) ;;
  done) value='{"done": true}' ;;
  clear | status) ;;
  *) sed -n '3,4p' "$0" >&2; exit 2 ;;
esac

arn=$(aws cloudfront list-key-value-stores --query "KeyValueStoreList.Items[?Name=='$name'].ARN | [0]" --output text)
if [ -z "$arn" ] || [ "$arn" = "None" ]; then echo "$name: store not found" >&2; exit 1; fi
now=$(aws cloudfront-keyvaluestore list-keys --kvs-arn "$arn" --query "Items[?Key=='$key'].Value | [0]" --output text)
if [ "$action" = status ] || { [ "$action" = clear ] && [ "$now" = None ]; }; then echo "$name $key: $now"; exit 0; fi

etag=$(aws cloudfront-keyvaluestore describe-key-value-store --kvs-arn "$arn" --query ETag --output text)
if [ -n "$value" ]; then aws cloudfront-keyvaluestore put-key --kvs-arn "$arn" --key "$key" --value "$value" --if-match "$etag" >/dev/null
else aws cloudfront-keyvaluestore delete-key --kvs-arn "$arn" --key "$key" --if-match "$etag" >/dev/null; fi
echo "$name $key: ${value:-cleared} (was $now)"
