# dev-guard

Watches what dev costs and alerts the phone. It never stops dev by itself, and it never names a production role, schedule, or table.

| Amount | What happens | Read from |
| --- | --- | --- |
| $0.25, $0.50, and $1.00 in a UTC day | Phone alert and email | Usage counts, every five minutes |
| $5 in a month ($31 for December 2026) | Phone alert and email, once a day | Usage counts, every five minutes |

`make dev-status` shows today's estimate and what it was spent on.

## The spending meter

Work that can run up a cost asks `neon1-dev-budgets-job` for room before it starts. At its limit, only that kind of work pauses.

| Budget | A month | What pauses at the limit |
| --- | --- | --- |
| Test replays | $1.50 | Replays and bulk seeding on dev |
| AI evals | $3 | Evaluation runs |
| Free AI use | $15 | AI on the free allowance |
| Dev deploys | $2.50 | Deploys not marked urgent |

Dev itself, production, and paid AI credit never pause. The first refusal of the day in each budget sends a phone alert.

- **See what's left:** `n1 budget` in neon1-harness, or Budgets in neon1-admin's Financials.
- **Ship an urgent deploy:** put `[urgent]` in the commit message or tick the workflow's `urgent` box (site and 1NEON), or run `scripts/deploy-dev.sh --urgent` (admin and bright). It goes past the limit and still counts.
- **Add money:** Budgets in neon1-admin, for a day or a time you choose, signed with a passkey. A month's additions stop at $10. What isn't used goes back when the time ends.
- **Try the meter:** set `N1_BUDGET_TEST=1` for `n1`, so a refusal doesn't alert the phone.

If the meter can't be read, replays, seeding, and evals wait, and deploys go ahead. Limits are `budgets` in `variables.tf`. Once a week the meter corrects its count from the AWS bill.

## Stop dev by hand

`make dev-stop` is for a runaway cost that can't be ended at its source. It denies every dev role all AWS access, pauses dev's schedules, and denies the admin user dev's tables, functions, and uploads. Data stays as it is. `make dev-lift` starts dev again, also after a stop that failed partway.

## What it can't see

S3 requests and CloudFront key-value calls have no free usage counts. On December 22, with more than 50 deploys, they cost $0.83. The `neon1-dev-daily` budget emails about them the next day. Bedrock has its own budgets and stop in `account/`.

## Keep it right

- `make dev-guard-check` fails when a dev role isn't covered. Run it after adding one, and add new dev tables, functions, and schedules to `main.tf`.
- `make dev-guard-test` proves the stop by hand and its lift on a throwaway role.
- `neon1-dev-guard-not-working` emails when the guard has no clean run for 30 minutes.
- Extend the monthly limits in `edge-dev/main.tf` by November 2027.
