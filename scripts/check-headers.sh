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
content-security-policy form-action 'self'
x-frame-options deny
x-content-type-options nosniff
referrer-policy strict-origin-when-cross-origin
permissions-policy geolocation=()
permissions-policy payment=()
permissions-policy usb=()"

for path in / /knowledge/ /blog/ /1NEON/ /1NEON/api/health /bright/ /bright/live /no-such-page; do
  headers=$(curl -sS --max-time 20 --retry 2 -o /dev/null -D - "$origin$path" | tr -d '\r' | tr '[:upper:]' '[:lower:]')
  bad=0
  while read -r name value; do
    line=$(grep "^$name:" <<<"$headers" || true)
    if ! grep -qF -- "$value" <<<"$line"; then
      echo "$path: $name does not say $value"
      bad=1
    fi
  done <<<"$want"
  policy=$(grep '^content-security-policy:' <<<"$headers" || true)
  # Inline scripts and styles, and eval, stay refused everywhere
  code=$(grep -oE '(default|script|style)-src[^;]*' <<<"$policy" || true)
  if grep -qE 'unsafe-(inline|eval)' <<<"$code"; then
    echo "$path: the policy allows inline code or eval"
    bad=1
  fi
  # No directive takes any host, or plain http
  if grep -qE " (\*|https?:|http://[^ ;]*)( |;|$)" <<<"$policy"; then
    echo "$path: the policy names a source that is open to any host or to plain http"
    bad=1
  fi
  # Camera and microphone are off except on bright, whose live rooms use them itself
  case $path in /bright*) use="(self)" ;; *) use="()" ;; esac
  allowed=$(grep '^permissions-policy:' <<<"$headers" || true)
  for feature in camera microphone; do
    if ! grep -qF -- "$feature=$use" <<<"$allowed"; then
      echo "$path: permissions-policy does not say $feature=$use"
      bad=1
    fi
  done
  if [ "$bad" = 0 ]; then echo "ok $path"; else failed=1; fi
done

exit "$failed"
