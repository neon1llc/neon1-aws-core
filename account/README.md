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
