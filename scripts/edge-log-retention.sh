#!/usr/bin/env bash

# scripts/edge-log-retention.sh - Keeps Lambda@Edge logs 90 days. AWS makes those log groups itself, with no expiry, in
# whichever region a copy of the function runs, so Terraform can't own them. This creates each group ahead of time where
# CloudFront runs these functions, and sets the retention on every one that exists. Safe to run again.
# Usage: scripts/edge-log-retention.sh <function name> ...
set -euo pipefail
[ "$#" -gt 0 ] || { echo "usage: $0 <function name> ..." >&2; exit 2; }
days=90

# The regions CloudFront's regional edge caches are in, where Lambda@Edge runs and logs
edge="us-east-1 us-east-2 us-west-1 us-west-2 ap-south-1 ap-northeast-1 ap-northeast-2 ap-southeast-1 ap-southeast-2 eu-central-1 eu-west-1 eu-west-2 sa-east-1"
enabled=$(aws ec2 describe-regions --region us-east-1 --query 'Regions[].RegionName' --output text | tr '\t' '\n')

for function in "$@"; do
  group="/aws/lambda/us-east-1.$function"
  for region in $enabled; do
    found=$(aws logs describe-log-groups --region "$region" --log-group-name-prefix "$group" \
      --query "length(logGroups[?logGroupName=='$group'])" --output text)
    if [ "$found" = 0 ]; then
      case " $edge " in *" $region "*) aws logs create-log-group --region "$region" --log-group-name "$group" ;; *) continue ;; esac
    fi
    aws logs put-retention-policy --region "$region" --log-group-name "$group" --retention-in-days "$days"
    echo "$region $group $days days"
  done
done
