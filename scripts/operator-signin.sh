#!/usr/bin/env bash

# scripts/operator-signin.sh - Report how many days the operator sign-in has left, so a reminder goes out a day
# before it lapses. Run hourly on the Mac by launchd (scripts/tech.neon1.operator-signin.plist). The reading is sent
# with the jobs key, not the sign-in, so it still arrives after the sign-in has lapsed.
# Usage: scripts/operator-signin.sh [login]   (OPERATOR_SIGNIN_DAYS, default 7, must match the sign-in length set
# in Identity Center). Run it with `login` once at install and for every later sign-in, so the count starts then.

set -euo pipefail
# launchd starts jobs without Homebrew on the path
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
export AWS_REGION=us-east-1
lasts=${OPERATOR_SIGNIN_DAYS:-7}
signin=${OPERATOR_SIGNIN_PROFILE:-neon1-operator-signin}
jobs=${JOBS_PROFILE:-neon1-mac-jobs}
since=${XDG_STATE_HOME:-$HOME/.local/state}/neon1/operator-signin-since
mkdir -p "$(dirname "$since")"

# AWS doesn't say when a sign-in began, so the time of each sign-in made here is written down and counted from
if [ "${1:-}" = login ]; then
  aws sso login --profile "$signin"
  date +%s >"$since"
fi

if problem=$(aws sts get-caller-identity --profile "$signin" 2>&1 >/dev/null); then
  [ -s "$since" ] || date +%s >"$since"
  left=$((lasts - ($(date +%s) - $(cat "$since")) / 86400))
  [ "$left" -lt 0 ] && left=0
elif grep -qiE 'sso login|error loading sso token|token has expired|expired token|session .*(expired|invalid)|refresh failed' <<<"$problem"; then
  # Some versions of the CLI say "expired" when it is only offline. The jobs key tells the two apart
  aws sts get-caller-identity --profile "$jobs" >/dev/null 2>&1 || { echo "operator sign-in: offline, or the jobs key failed" >&2; exit 1; }
  rm -f "$since"
  left=0
else
  # No network after a wake, or AWS busy: the sign-in may be fine, so nothing is sent and the count stays
  echo "operator sign-in: couldn't check ($problem)" >&2
  exit 1
fi

aws cloudwatch put-metric-data --profile "$jobs" --namespace Tally --metric-name OperatorSigninDaysLeft --value "$left"
echo "operator sign-in: $left days left"
