# Account stack

The `account/` stack owns account-wide guardrails: the CloudTrail audit trail and protected log bucket, recurring and one-time spend budgets with their alerts (the `neon1-cost-alerts` topic, sent on by neon1-notify), cost anomaly notifications, and shared security controls defined in this directory. It does not own application resources or the Route 53 zone.

`security-alerts.tf` emails the owner about account events that are never routine (root in use, new ways in, and changes to the trail, backups, keys, or the alerts themselves) through the `neon1-account-security` topic. It depends on no app stack. After the first apply, confirm both email subscriptions, then check delivery with a harmless event, such as creating and deleting an IAM user with no permissions.

This stack is applied manually and is excluded from CI apply. Use the approved `neon1` profile, review the plan, and apply only after an owner approves the exact plan:

```sh
export AWS_PROFILE=neon1
make check
make plan STACK=account
make apply STACK=account
```

`make apply` applies the saved plan after checking the expected account. Do not remove the CloudTrail bucket's protections or weaken account guardrails to clear a failed plan. Confirm alarm email subscriptions from the intended inbox. For cost alerts, follow [the cost alarm runbook](../docs/runbooks/respond-cost-alarm.md).

## Product check

`product_check.tf` runs `neon1-product-check` every five minutes. It asks 1NEON, bright, Neo, admin, and the sign-in domain whether they answer, and asks a failed one again after 15 seconds. Two failed runs of three set off the `neon1-product-check` alarm, and the log `/aws/lambda/neon1-product-check` names the product. `neon1-product-check-missing` emails when the check hasn't run for half an hour, and once soon after the first apply. A product closed with the standby or maintenance switch doesn't count. It sends the user agent `neon1-uptime`.

## Backups

`backups.tf` backs 1NEON production, the production records of bright, admin, Amplify, and the shared sign-up guard, and Terraform's state bucket (`neon1-tfstate`) up daily into the `neon1-backup` vault and keeps each backup 35 days. The vault is locked in governance mode: early deletion is refused. A full administrator can remove the lock (`aws backup delete-backup-vault-lock-configuration --backup-vault-name neon1-backup`); the daily operator role can't. Each one is copied to the `neon1-backup` account (`backup-account/`).

To restore from a copy: assume `OrganizationAccountAccessRole` in the backup account as `break-glass-admin`, then copy the recovery point back to this account with the `neon1-restore` role, kept at least 35 days or the vault's lock refuses it, and restore it here. Copying back hasn't been tried on production's vaults yet.

State holds secrets, so a restored copy gets the same care as the bucket: delete it once it has been used.

Changing the copy vault's lock or policy means detaching the `neon1-backup-account` service control policy first, then reattaching it.

`sso.tf` holds the two sign-ins through IAM Identity Center. The operator sign-in does one thing: it steps into the `daily-operator` role, which carries the daily limits. AWS owns the role a sign-in lands on and nothing can attach a policy to it, so the spend stops are attached to `daily-operator`. On the Mac, the `neon1-operator` profile names that role and takes its credentials from the sign-in:

```ini
[profile neon1-operator-signin]
sso_session = neon1-operator
sso_account_id = <account>
sso_role_name = neon1-operator

[profile neon1-operator]
role_arn = arn:aws:iam::<account>:role/daily-operator
role_session_name = pradeep
source_profile = neon1-operator-signin
region = us-east-1

[profile neon1-eval]
role_arn = arn:aws:iam::<account>:role/neon1-eval
source_profile = neon1-operator
region = us-east-1
```

Change the Mac profile in the same sitting as the apply: until then the old `neon1-operator` profile can do nothing but step into the role. In the console the sign-in tile lands on that empty role too; use Switch Role to `daily-operator`. Sessions on `daily-operator` last one hour and the CLI renews them while the sign-in lasts, so a tool that copies credentials out stops after an hour.

Apply order: `account`, then `dev-guard`. `dev-guard` names `daily-operator` in a trust policy, and IAM refuses a role that doesn't exist yet. Between the two applies a dev stop doesn't reach the daily role. After both, check whether a stop is on now (`aws iam list-attached-user-policies --user-name break-glass-admin`): one that tripped before the apply is not on `daily-operator`, so attach `neon1-bedrock-deny` to it by hand, or run `make dev-stop` again for the dev one.

The daily role can't do these, so they stay with `break-glass-admin`: applying `account` or `github`; changing a role's trust; adding permissions to a role without first putting it under a `neon1-boundary-*` or `neon1-tools-*-boundary` boundary; changing those boundary policies; handing a role to Step Functions, EC2, or GuardDuty's malware scan; detaching the Bedrock stop or changing its budget, `neon1-eval`, or `neon1-budget-action`.

`mac-jobs.tf` is the user for Tally, the sign-in count, and the session health check. Make its access key by hand as `break-glass-admin` and store it in the Keychain behind a `credential_process` profile named `neon1-mac-jobs`; it is never in state.

`operator-signin.tf` emails when the operator sign-in has a day left, when it has lapsed, and when no count has arrived for three days. The Mac runs `scripts/operator-signin.sh` each hour from launchd (`scripts/tech.neon1.operator-signin.plist`) and sends the days left with the jobs key. Sign in with `scripts/operator-signin.sh login`, at install and every time after, so the count starts at the sign-in; a plain `aws sso login` leaves the old count, and a "has lapsed" email follows while the sign-in works. Expect one "no count" email soon after the first apply; it clears once the Mac job sends a count. `OPERATOR_SIGNIN_DAYS` in the plist must match the sign-in length set in Identity Center (Settings, Authentication, session duration), which is 8 hours until changed.

## Daily check

`drift.tf` runs `neon1-drift` once a day. For 1NEON, bright, admin, Amplify, Neo, notify, and neon1-verify, it compares what AWS has now with what the last production apply left, and emails the security topic when something is new. A change is told once, and again only if it goes further or is put right and comes back. A product that can't be read is told on the second day in a row and weekly after that, and an alarm says when no run has finished for 30 hours. Run it by hand right after the first apply, or that alarm emails until the next morning.

- It names resources and settings, never values. Its memory is `drift/memory.json` in the state bucket. Without that file, the next run tells everything that differs once more.
- To clear a difference, apply the product's stack, which puts AWS back as its code says. If the change was right, put it in the code first.
- It compares settings. Code that waits to be applied isn't a difference, and neither is what a product's own code tells Terraform to leave alone.
- It compares AWS with each product's state file, so it is only as good as that file.
- This repository's own stacks are planned daily by `terraform.yml`.
- A new product goes in `drift_products`. If a product starts using a new kind of resource, its kind of read goes in the role's policy, or the email says that product can't be read.
- To run it by hand: `aws lambda invoke --function-name neon1-drift --invocation-type Event /dev/null`. Its log is `/aws/lambda/neon1-drift`.
- A new Terraform version changes `TERRAFORM` in `drift/index.mjs`. A new provider version changes `drift/reader/.terraform.lock.hcl`. A state written by a newer version than these can't be read.
