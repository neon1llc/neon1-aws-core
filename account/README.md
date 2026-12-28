# Account stack

The `account/` stack owns account-wide guardrails: the CloudTrail audit trail and protected log bucket, recurring and one-time spend budgets with their alerts (the `neon1-cost-alerts` topic, sent on by neon1-notify), cost anomaly notifications, and shared security controls defined in this directory. It does not own application resources or the Route 53 zone.

This stack is applied manually and is excluded from CI apply. Use the approved `neon1` profile, review the plan, and apply only after an owner approves the exact plan:

```sh
export AWS_PROFILE=neon1
make check
make plan STACK=account
make apply STACK=account
```

`make apply` applies the saved plan after checking the expected account. Do not remove the CloudTrail bucket's protections or weaken account guardrails to clear a failed plan. Confirm alarm email subscriptions from the intended inbox. For cost alerts, follow [the cost alarm runbook](../docs/runbooks/respond-cost-alarm.md).

## Backups

`backups.tf` backs 1NEON production up daily into the `neon1-backup` vault and keeps each backup 35 days. The vault is locked in governance mode: early deletion is refused. A full administrator can remove the lock (`aws backup delete-backup-vault-lock-configuration --backup-vault-name neon1-backup`); the daily operator role can't. Each one is copied to the `neon1-backup` account (`backup-account/`), so it survives losing this one.

To restore from a copy: assume `OrganizationAccountAccessRole` in the backup account as `break-glass-admin`, then start a restore job from `neon1-backup-copies` with the `neon1-restore` role, or copy the recovery point back to this account first.

Changing the copy vault's lock or policy means detaching the `neon1-backup-account` service control policy first, then reattaching it.

`sso.tf` holds the two sign-ins through IAM Identity Center. The operator sign-in does one thing: it steps into the `daily-operator` role, which carries the daily limits. AWS owns the role a sign-in lands on and nothing can attach a policy to it, so the spend stops are attached to `daily-operator`. On the Mac, the `neon1-operator` profile names that role and takes its credentials from the sign-in:

```
[profile neon1-operator-signin]
sso_session = neon1-operator
sso_account_id = <account>
sso_role_name = neon1-operator

[profile neon1-operator]
role_arn = arn:aws:iam::<account>:role/daily-operator
source_profile = neon1-operator-signin
region = us-east-1
```

`mac-jobs.tf` is the user for Tally and the session health check. Make its access key by hand as `break-glass-admin` and store it in the Keychain behind a `credential_process` profile; it is never in state.

`operator-signin.tf` emails a day before the operator sign-in lapses. The Mac runs `scripts/operator-signin.sh` each hour from launchd; it counts days from the first hour the sign-in worked and sends the number with the jobs key. Sign in again with `scripts/operator-signin.sh login`, which also restarts the count. Set `OPERATOR_SIGNIN_DAYS` to the sign-in length chosen in Identity Center.
