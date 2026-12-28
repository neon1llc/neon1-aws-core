#!/usr/bin/env bash

# scripts/check-headers.sh - Checks that the live site still sends its security headers, on a page of each kind and on a missing page.
# Usage: scripts/check-headers.sh [origin]   (https://neon1.tech unless given)
set -euo pipefail

origin="${1:-https://neon1.tech}"
failed=0

# One line per header: its name, then what its value must contain
want="strict-transport-security max-age=63072000; includesubdomains; preload
content-security-policy default-src 'self'
content-security-policy object-src 'none'
content-security-policy base-uri 'self'
content-security-policy frame-ancestors 'none'
x-frame-options deny
x-content-type-options nosniff
referrer-policy strict-origin-when-cross-origin
permissions-policy camera=(), microphone=(), geolocation=()"

for path in / /knowledge/ /blog/ /1NEON/ /1NEON/api/health /no-such-page; do
  headers=$(curl -sS --max-time 20 --retry 2 -o /dev/null -D - "$origin$path" | tr -d '\r' | tr '[:upper:]' '[:lower:]')
  bad=0
  while read -r name value; do
    if ! grep "^$name:" <<<"$headers" | grep -qF -- "$value"; then
      echo "$path: $name does not say $value"
      bad=1
    fi
  done <<<"$want"
  # Inline scripts and eval stay refused everywhere
  if grep '^content-security-policy:' <<<"$headers" | grep -oE 'script-src[^;]*' | grep -qE 'unsafe-(inline|eval)'; then
    echo "$path: script-src allows inline script or eval"
    bad=1
  fi
  if [ "$bad" = 0 ]; then echo "ok $path"; else failed=1; fi
done

exit "$failed"
