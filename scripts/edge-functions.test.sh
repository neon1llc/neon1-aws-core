#!/usr/bin/env bash

# scripts/edge-functions.test.sh - Runs edge-functions.sh against a stand-in for the AWS CLI: a save, a restore of what
# was saved, and the refusals. Usage: bash scripts/edge-functions.test.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/live"
printf 'function handler(e){return e.request}' >"$work/live/neon1-site-router"
printf 'function handler(e){return e.response}' >"$work/live/neon1-maintenance"

# The stand-in keeps each function's live code in a file and writes every call to a log
cat >"$work/bin/aws" <<'FAKE'
#!/usr/bin/env bash
echo "$*" >>"$WORK/calls"
name=""; code=""; args=("$@")
for i in "${!args[@]}"; do
  case "${args[$i]}" in --name) name="${args[$((i + 1))]}" ;; --function-code) code="${args[$((i + 1))]#fileb://}" ;; esac
done
case "$2" in
  list-functions) printf 'neon1-site-router\tneon1-maintenance\n' ;;
  get-function) cp "$WORK/live/$name" "${args[$((${#args[@]} - 1))]}" ;;
  describe-function) case "$*" in *FunctionConfig*) echo '{"Comment":"c","Runtime":"cloudfront-js-2.0"}' ;; *) echo "E-$name" ;; esac ;;
  update-function) cp "$code" "$WORK/live/$name"; echo "E2-$name" ;;
  publish-function) case "$*" in *"--if-match E2-$name"*) ;; *) echo "wrong etag" >&2; exit 1 ;; esac ;;
esac
FAKE
chmod +x "$work/bin/aws"
export WORK="$work" PATH="$work/bin:$PATH"
fail() { echo "FAIL: $1" >&2; exit 1; }

"$here/edge-functions.sh" save "$work/copy" >/dev/null
cmp -s "$work/copy/neon1-site-router.js" "$work/live/neon1-site-router" || fail "save copies the live code"
grep -q cloudfront-js-2.0 "$work/copy/neon1-maintenance.json" || fail "save keeps the settings"

# A bad apply changes both; restore brings both back, each published with the tag its own update returned
echo broken >"$work/live/neon1-site-router"; echo broken >"$work/live/neon1-maintenance"
"$here/edge-functions.sh" restore "$work/copy" >/dev/null
grep -q 'e.request' "$work/live/neon1-site-router" || fail "restore puts the router back"
grep -q 'e.response' "$work/live/neon1-maintenance" || fail "restore puts the second function back"
[ "$(grep -c publish-function "$work/calls")" = 2 ] || fail "restore publishes each function once"

# One named function alone
echo broken >"$work/live/neon1-site-router"; echo broken >"$work/live/neon1-maintenance"
"$here/edge-functions.sh" restore "$work/copy" neon1-maintenance >/dev/null
grep -q broken "$work/live/neon1-site-router" || fail "a named restore leaves the others alone"

# A folder missing half a copy changes nothing
rm "$work/copy/neon1-site-router.json"; : >"$work/calls"
if "$here/edge-functions.sh" restore "$work/copy" >/dev/null 2>&1; then fail "a half copy is refused"; fi
if grep -q update-function "$work/calls"; then fail "a refused restore changes nothing"; fi
if "$here/edge-functions.sh" publish "$work/copy" >/dev/null 2>&1; then fail "an unknown action is refused"; fi
echo "edge-functions: ok"
