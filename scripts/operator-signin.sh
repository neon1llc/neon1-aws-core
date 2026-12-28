#!/usr/bin/env bash

# scripts/operator-signin.sh - Report how many days the operator sign-in has left, so a reminder goes out a day
# before it lapses. Run hourly on the Mac by launchd. The reading is sent with the jobs key, not the sign-in, so
# it still arrives after the sign-in has lapsed.
# Usage: scripts/operator-signin.sh [login]   (OPERATOR_SIGNIN_DAYS, default 7, is how long a sign-in lasts)

set -euo pipefail
export AWS_REGION=us-east-1
lasts=${OPERATOR_SIGNIN_DAYS:-7}
signin=${OPERATOR_SIGNIN_PROFILE:-neon1-operator-signin}
jobs=${JOBS_PROFILE:-neon1-jobs}
since=${XDG_STATE_HOME:-$HOME/.local/state}/neon1/operator-signin-since
mkdir -p "$(dirname "$since")"

# Signing in early starts the count again
if [ "${1:-}" = login ]; then
  aws sso login --profile "$signin"
  rm -f "$since"
fi


# AWS doesn't say when a sign-in began, so the first hour it works is written down and counted from
if aws sts get-caller-identity --profile "$signin" >/dev/null 2>&1; then
  [ -s "$since" ] || date +%s >"$since"
  left=$((lasts - ($(date +%s) - $(cat "$since")) / 86400))
  [ "$left" -lt 0 ] && left=0
else
  rm -f "$since"
  left=0
fi

aws cloudwatch put-metric-data --profile "$jobs" --namespace Tally --metric-name OperatorSigninDaysLeft --value "$left"
echo "operator sign-in: $left days left"
