# dev-guard

Watches what dev costs and alerts the phone. It never stops dev by itself, and it never names a production role, schedule, or table.

| Amount | What happens | Read from |
| --- | --- | --- |
| $0.25, $0.50, and $1.00 in a UTC day | Phone alert and email | Usage counts, every five minutes |
| $5 in a month ($31 for December 2026) | Phone alert and email, once a day | Usage counts, every five minutes |

`make dev-status` shows today's estimate and what it was spent on.

## Stop dev by hand

`make dev-stop` is for a runaway cost that can't be ended at its source. It denies every dev role all AWS access, pauses dev's schedules, and denies the admin user dev's tables, functions, and uploads. Data stays as it is. `make dev-lift` starts dev again.

## What it can't see

S3 requests and CloudFront key-value calls have no free usage counts. On December 22, with more than 50 deploys, they cost $0.83. The `neon1-dev-daily` budget emails about them the next day. Bedrock has its own budgets and stop in `account/`.

## Keep it right

- `make dev-guard-check` fails when a dev role isn't covered. Run it after adding one, and add new dev tables, functions, and schedules to `main.tf`.
- `make dev-guard-test` proves the stop by hand and its lift on a throwaway role.
- `neon1-dev-guard-not-working` emails when the guard has no clean run for 30 minutes.
- Extend the monthly limits in `edge-dev/main.tf` by November 2027.
