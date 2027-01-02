# dashboards

Three CloudWatch dashboards: `neon1-production`, `neon1-development`, and `neon1-cost-security`.

```bash
export AWS_PROFILE=neon1
make plan STACK=dashboards
make apply STACK=dashboards
```

To apply development alone: `terraform -chdir=dashboards plan -var expected_account_id=ID -var 'dashboards=["development"]' -out=tfplan`. It needs the AWS CLI and Python 3, which read each distribution's alias. CI checks this stack but doesn't plan it: its read-only role may not list distributions.

## What appears by itself

Functions, tables, queues, topics, rules, workflows, HTTP APIs, distributions, buckets, user pools, and log groups. A name with the word `dev` is development; every other name is production. A new metric of neon1's own needs one line in `own_metrics`. Logged errors, bright page crashes, and Neo failures are graphed for production only: development has no log filters for them.

The cost and security dashboard covers the whole account, development included.

## Not here, and why

| What | Why | Where to look |
|---|---|---|
| Visits, recordings, and visitor statistics | Held in DynamoDB and S3, not as CloudWatch metrics | admin, Visitors |
| Product health summaries and dev spend by category | admin already shows them | admin, Health |
| Spend by service or product, and budgets | Not CloudWatch metrics | AWS Billing |
| Copies in the backup account | Another account | that account |
| Lambda@Edge copies | Each reports in the region nearest the viewer | AWS's Lambda dashboard in that region |
| CloudTrail, KMS, IAM, Route 53 records, SSM, certificates | No metric worth a graph | alarms and email alerts |

## Cost

AWS charges nothing for three dashboards of up to 50 metrics each. AWS doesn't say whether series found by `SEARCH` count toward the 50. Apply development first, and a day later read the CloudWatch usage type on the bill: `DashboardsUsageHour-Basic` is free, and `DashboardsUsageHour` is $3 a month for each dashboard.
