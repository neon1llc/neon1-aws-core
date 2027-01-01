#!/usr/bin/env bash

# scripts/edge-functions.sh - Saves the CloudFront Functions that are live, and puts a saved set back.
# CloudFront keeps no earlier version of a function, so the way back from a bad router is a copy taken before the
# apply. Restore needs AWS alone: no Terraform, no checkout of an older tag, no build. Terraform then sees a change
# on its next plan, which is right: apply the fixed code, or the older tag, when there is time.
# Usage: AWS_PROFILE=neon1 scripts/edge-functions.sh save DIR [name ...]     (no names means every neon1-* function)
#        AWS_PROFILE=neon1 scripts/edge-functions.sh restore DIR [name ...]  (no names means every function in DIR)
set -euo pipefail

action="${1:-}"
dir="${2:-}"
case "$action" in save | restore) ;; *) echo "usage: $0 save|restore DIR [name ...]" >&2; exit 2 ;; esac
[ -n "$dir" ] || { echo "usage: $0 save|restore DIR [name ...]" >&2; exit 2; }
shift 2

if [ "$action" = save ]; then
  mkdir -p "$dir"
  if [ "$#" -gt 0 ]; then names="$*"; else
    names=$(aws cloudfront list-functions --stage LIVE --query "FunctionList.Items[?starts_with(Name, 'neon1-')].Name" --output text)
  fi
  [ -n "$names" ] || { echo "save: no live function found" >&2; exit 1; }
  for name in $names; do
    # The code as CloudFront runs it, and the settings an update must send back with it (runtime, comment, stores)
    aws cloudfront get-function --name "$name" --stage LIVE "$dir/$name.js" >/dev/null
    aws cloudfront describe-function --name "$name" --stage LIVE --query FunctionSummary.FunctionConfig --output json >"$dir/$name.json"
    [ -s "$dir/$name.js" ] || { echo "save: $name came back empty" >&2; exit 1; }
    echo "saved $name ($(wc -c <"$dir/$name.js" | tr -d ' ') bytes)"
  done
  exit 0
fi

if [ "$#" -gt 0 ]; then names="$*"; else
  names=$(find "$dir" -maxdepth 1 -name '*.js' -exec basename {} .js \; | sort)
fi
[ -n "$names" ] || { echo "restore: no saved function in $dir" >&2; exit 1; }
# Every file is checked before the first function changes, so a half-saved folder restores nothing
for name in $names; do
  [ -s "$dir/$name.js" ] && [ -s "$dir/$name.json" ] || { echo "restore: $dir holds no full copy of $name" >&2; exit 1; }
done
for name in $names; do
  etag=$(aws cloudfront describe-function --name "$name" --stage DEVELOPMENT --query ETag --output text)
  etag=$(aws cloudfront update-function --name "$name" --if-match "$etag" --function-config "file://$dir/$name.json" \
    --function-code "fileb://$dir/$name.js" --query ETag --output text)
  aws cloudfront publish-function --name "$name" --if-match "$etag" >/dev/null
  echo "restored $name"
done
echo "live at every edge within a few minutes; Terraform's next plan will show these functions as changed"
