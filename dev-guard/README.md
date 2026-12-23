# dev-guard

Stops dev when it costs too much. Production roles, schedules, and data are never named in this stack.

| Limit | What happens | Read from |
| --- | --- | --- |
| $0.25, then $0.50, in a UTC day | Phone alert and email | Usage counts, every five minutes |
| $1.00 in a UTC day | Dev stops, with a phone alert | Usage counts, every five minutes |
| $5 in a month ($31 for December 2026) | Dev stops, with a phone alert | Usage counts and AWS billing, which runs hours late |

A stop denies every dev role all AWS access, pauses dev's schedules, and denies the admin user dev's tables, functions, and uploads. Data stays as it is.

## Lift a stop

Find what spent the money first: `make dev-status` shows today's largest costs. Then:

```bash
make dev-lift                # start dev again
make dev-lift DAY=3          # and allow $3 today
make dev-lift MONTH=10       # and allow $10 this month
```

A raised limit is needed when the old one is already passed, or the guard stops dev again within five minutes. The day limit goes back at midnight UTC. The stop from AWS billing runs once a month, and AWS resets it when the next month starts.

## What it can't see

S3 requests and CloudFront key-value calls have no free usage counts. On December 22, with more than 50 deploys, they cost $0.85. The `neon1-dev-daily` budget emails about them the next day. Bedrock has its own budgets and stop in `account/`.

## Keep it right

- `make dev-guard-check` fails when a dev role isn't covered. Run it after adding one, and add new dev tables, functions, and schedules to `main.tf`.
- `make dev-guard-test` proves the stop and the lift on a throwaway role.
- `neon1-dev-guard-not-working` emails when the guard has no clean run for 30 minutes.
- Extend the monthly limits in `edge-dev/main.tf` by November 2027.
