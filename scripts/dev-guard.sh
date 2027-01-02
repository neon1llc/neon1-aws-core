#!/usr/bin/env bash

# scripts/dev-guard.sh - Read, stop, lift, or test the dev spend guard.
# Usage: scripts/dev-guard.sh status|stop|lift|test|check

set -euo pipefail
export AWS_REGION=us-east-1
canary=neon1-dev-guard-canary
out=$(mktemp)
trap 'rm -f "$out"' EXIT


# Send the guard one request and print its answer
ask() {
  local failed
  failed=$(aws lambda invoke --function-name neon1-dev-guard --cli-binary-format raw-in-base64-out --payload "$1" "$out" --query FunctionError --output text)
  cat "$out"
  echo
  [ "$failed" = None ]
}

# Call AWS as the throwaway role: prints ACTIVE when allowed, DENIED when the stop holds
try() {
  local account creds
  account=$(aws sts get-caller-identity --query Account --output text)
  creds=$(aws sts assume-role --role-arn "arn:aws:iam::$account:role/$canary" --role-session-name dev-guard-test --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken]' --output text)
  read -r id key token <<<"$creds"
  env -u AWS_PROFILE AWS_ACCESS_KEY_ID="$id" AWS_SECRET_ACCESS_KEY="$key" AWS_SESSION_TOKEN="$token" \
    aws dynamodb describe-table --table-name neon1-credits-dev --query Table.TableStatus --output text 2>&1 |
    grep -oE 'ACTIVE|explicit deny' | sed 's/explicit deny/DENIED/' | head -1
}

# Wait up to a minute for IAM to catch up, then compare
expect() {
  local got=""
  for _ in $(seq 12); do
    got=$(try || true)
    [ "$got" = "$1" ] && { echo "ok: $2 ($got)"; return; }
    sleep 5
  done
  echo "FAILED: $2 (wanted $1, got ${got:-nothing})"
  return 1
}

case "${1:-status}" in
  status) ask '{"do":"status"}' ;;
  stop) ask '{"do":"stop"}' ;;
  lift) ask '{"do":"lift"}' ;;
  test)
    expect ACTIVE "the throwaway role works before the stop"
    ask '{"do":"test","hold":true}'
    expect DENIED "the stop denies it"
    ask '{"do":"test","release":true}'
    expect ACTIVE "the lift restores it"
    ;;
  check)
    # Every role tagged Environment=dev must be on the guard's list
    listed=$(ask '{"do":"roles"}')
    # Listed first, on their own lines, so a failed call stops the check instead of passing it
    tagged=$(aws resourcegroupstaggingapi get-resources --resource-type-filters iam:role --tag-filters Key=Environment,Values=dev --query 'ResourceTagMappingList[].ResourceARN' --output text)
    # "-dev" as a whole word: production's enrich-device role isn't one
    named=$(aws iam list-roles --query 'Roles[?contains(RoleName,`-dev-`) || ends_with(RoleName,`-dev`)].Arn' --output text)
    missing=0
    for role in $tagged $named; do
      name=${role##*/}
      case "$name" in neon1-dev-guard* | neon1-dev-budgets*) continue ;; esac
      grep -q "\"$name\"" <<<"$listed" || { echo "not covered: $name"; missing=1; }
    done
    # Every dev timer that is on must be one a stop pauses
    timed=$(ask '{"do":"rules"}')
    timers=$(aws events list-rules --query 'Rules[?ScheduleExpression && State==`ENABLED` && (contains(Name,`-dev-`) || ends_with(Name,`-dev`))].Name' --output text)
    for name in $timers; do
      case "$name" in neon1-dev-guard* | neon1-dev-budgets*) continue ;; esac
      grep -q "\"$name\"" <<<"$timed" || { echo "not paused by a stop: $name"; missing=1; }
    done
    [ "$missing" = 0 ] && echo "every dev role and timer is covered"
    ;;
  *) sed -n '4p' "$0"; exit 2 ;;
esac
