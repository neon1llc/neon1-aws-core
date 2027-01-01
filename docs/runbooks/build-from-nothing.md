# Build from nothing

The order for an empty AWS account. Some stacks read each other, so a few are applied twice, with stand-in values in between. **This has not been rehearsed.** It comes from reading the Terraform and deploy scripts, so expect to fix a step or two, and correct this page when you do.

Stacks are folders here unless a repository is named. "Dev" and "prod" are that repository's `infra/envs/` folders.

## What you need

- A checkout of every neon1llc repository with a stack, plus neon1-site, and `gh` signed in with a token that can read GitHub Packages (`NODE_AUTH_TOKEN`).
- Terraform 1.11 or later, the AWS CLI, Node 24, Python 3, `make`, `jq`, and `zip`.
- The IAM user `break-glass-admin`, with administrator access and MFA, and its access key in the profile `neon1` (`export AWS_PROFILE=neon1`). The dev stop and the Bedrock stop name that user.
- The account ID in `.expected-account` here. It is `ID` below.

Here, `make plan STACK=x` then `make apply STACK=x` applies a stack. Where a step needs `-var` or `-target`, use Terraform itself: `terraform -chdir=x init`, then `terraform -chdir=x apply -var expected_account_id=ID …`. In other repositories, follow that repository's README or deploy script.

## By hand first

- Ask AWS for a higher Lambda concurrency limit (several stacks reserve some), SES production access, and access to the Bedrock models the variables name.
- Turn on Organizations (all features) and IAM Identity Center.
- The state bucket `neon1-tfstate`, with versioning on.
- The `neon1.tech` hosted zone, with the domain's name servers pointing at it. The certificate in step 2 can't be issued until they do.
- A KMS key for DNSSEC (`ECC_NIST_P256`, sign and verify, its policy letting `dnssec-route53.amazonaws.com` use it) under the alias `alias/neon1-tech-dnssec`. Then `aws route53 create-key-signing-key` with the name `neon1_tech_ksk` and status `ACTIVE`, and `aws route53 enable-hosted-zone-dnssec`. `dns/` imports both.
- The DynamoDB table `neon1-credits-prod`, keyed like `credits-dev/main.tf`'s. No stack makes it.
- The SecureString `/neon1/backup-account/google-saml-metadata`, from the Google Admin console, with its SHA-256 in `backup-account/`'s `google_metadata_sha256`.

## Values to change

Search every repository for the old value. Commit the changes where the deploy scripts run from (`main` or `dev`): they refuse uncommitted ones.

| What | Where |
|---|---|
| Account ID | `terraform.tfvars` and private values files in the app repositories |
| Zone ID, and the zone's first name server | `zone_id` everywhere; `primary_name_server` in `dns/` |
| Organization ID, and an unused email for the backup account | `backup-account/variables.tf` |
| Bucket names another account still holds | `grep -r neon1-`, starting with `neon1-tfstate` |
| CloudFront distribution IDs, once each exists (live, dev, admin-dev) | `grep` for each old ID: here, 1NEON, admin, bright, neon1-site |

Also:

- `account/main.tf`: remove the `import` blocks, and put the new account's cost anomaly monitor in `monitor_arn_list` (`aws ce get-anomaly-monitors`).
- neon1-1NEON prod `main.tf`: remove the two texting `import` blocks, so Terraform requests a new number.
- `backup-account/`: comment out the `import` of `OrganizationAccountAccessRole`, apply with `-target=aws_organizations_organization.this -target=aws_organizations_account.backup`, then put it back and apply whole.
- Any other name AWS gives to one account at a time (the site's aliases, the sign-in domains) must be free before the stack that claims it.

## Stand-in values

A stack refuses a plan when a parameter it reads is missing. Write these with `aws ssm put-parameter --type String --name NAME --value VALUE` (`SecureString` for `origin-secret`). Where Terraform later makes the same name, delete the stand-in first (`aws ssm delete-parameter --name NAME`), or that apply fails because the parameter exists.

| Name | Value | Before | Delete before |
|---|---|---|---|
| `/1neon/prod/app_bucket_domain` | `neon1-1neon-app-prod.s3.us-east-1.amazonaws.com` | step 2 | step 8 |
| `/1neon/prod/api_domain` | `example.com` | step 2 | step 8 |
| `/1neon/prod/origin_secret` | `unset` | step 2 | step 8 |
| `/neon1-chat/prod/api_domain` | `example.com` | step 2 | step 8 |
| `/neon1-chat/prod/origin_secret` | `unset` | step 2 | step 8 |
| `/neon1-amplify/prod/api_domain` | `example.com` | step 2 | keep, overwrite in step 8 |
| `/neon1-amplify/prod/origin-secret` | `unset` | step 2 | keep, overwrite in step 8 |
| `/1neon/dev/sms/sender_arn` | `arn:aws:sms-voice:us-east-1:ID:phone-number/phone-00000000000000000000000000000000` | step 4 | step 6 |
| `/neon1-site/dev/distribution_arn` | `arn:aws:cloudfront::ID:distribution/E000000000000` | step 6 | step 7 |
| `/neon1-site/dev/gate_client_id` | `unset` | step 6 | step 7 |
| `/bright/dev/client_id` | `unset` | step 6 | step 10 |

Secrets and settings that are read and never made:

- `/neon1-chat/dev/turnstile_secret` (`SecureString`; Cloudflare's test secret on dev). Prod too, if `turnstile_site_key` is set there.
- `/neon1-admin/<env>/owner_subjects` (`String`, start with `[]`).
- `/neon1-admin/<env>/signin_key` (`SecureString`, a new random value), with its SHA-256 in that environment's `gate.js`.
- `/neon1/deploy/neon1-admin-<env>` (`SecureString`, holding `job_reports_url`). Admin's scripts stop without it.
- The private values files: `private.auto.tfvars` for bright and Amplify, and notify's `<env>.tfvars.json`. Each repository's README or `examples/` lists what goes in them.

## The order

1. `backup-account/`, `signup-guard-dev/`, `signup-guard-prod/`, `credits-dev/`, `tally/`, `tools/`, and `dns/`.
2. `site/` with `-var bright=false`. It makes the certificate and the live distribution. Put the new distribution ID in `github/` (`site_distribution_id`), 1NEON prod (`distribution_id`), and the other places under "Values to change".
3. `catchall/`. Then publish the website from neon1-site `main`: `npm ci --prefix knowledge`, install Playwright's Chromium, `make content knowledge-pdf deploy verify`. bright and admin load files from it.
4. The alert topics and the cost category that later stacks use: `account/` with `-target` for `aws_sns_topic_policy.cost_alerts`, `aws_sns_topic_policy.uptime`, `aws_sns_topic_policy.security`, and `aws_ce_cost_category.run_rate`. Then the first permission ceilings: `github/` with `-target=aws_iam_policy.NAME` for `boundary_portal`, `boundary_portal_dev`, `boundary_chat`, `boundary_chat_dev`, `boundary_amplify_dev`, `boundary_amplify_prod`, `boundary_notify`, and `boundary_verify`.
5. neon1-admin dev and prod. Amplify needs their sign-in pools. In prod, set `amplify_api_domain` empty, and apply once with `-var security_events=false`, then without it, since those rules look up the pool the first apply makes. Prod's README says how to pass its owner sign-in check the first time. Dev's `amplify_api_domain` can be `example.com` for now.
6. neon1-1NEON prod, only its mail identity (`-target=module.mail`), and wait until SES shows it verified: dev sends from it. Then neon1-1NEON dev, neon1-chat dev (`npm ci`, `node scripts/package.mjs` first), and neon1-amplify dev (`npm ci`, `bash scripts/package.sh` first). Then write `/neon1-amplify/dev/api_domain` and `/neon1-amplify/dev/origin-secret` by hand.
7. `edge-dev/` with `-var bright=false`. Then apply 1NEON dev again.
8. neon1-1NEON prod with `-var bright=false`, neon1-chat prod, and neon1-amplify prod. Then overwrite the two `/neon1-amplify/prod/` values with the real ones.
9. neon1-notify dev (it owns the mail rule set), then prod (`npm ci --prefix lambda --omit=dev` first). neon1-verify dev and prod.
10. `github/` with `-target` for `aws_iam_policy.boundary_bright` and `aws_iam_policy.boundary_bright_scan`, which need 1NEON's pools. Delete the bright stand-in. Then neon1-bright `scripts/deploy-dev.sh`, and `scripts/deploy-prod.sh --first`.
11. `github/`, whole. It needs both 1NEON pools, both admin pools, every app's API, `edge-dev/`, and the site's router. First set `portal_user_pool_id`, `portal_api_id`, and `chat_api_id` to the new IDs.
12. Now that bright exists: 1NEON dev, `edge-dev/`, and 1NEON prod without `-var bright=false`, then `site/` the same way. Then admin dev and prod again, with the new `amplify_api_domain`, `dev_api_origin`, `dev_distribution_id`, and `site_dev_store_arn`.
13. `access-logs/` (set `distributions`), then `account/` whole, then `dev-guard/` (set `distributions` in `main.tf`). If the cost allocation tag fails because AWS hasn't seen it yet, apply `account/` again a day later.
14. Ship what Terraform didn't. Store the role ARNs in each repository ([github/README.md](../../github/README.md), and 1NEON's `infra/README.md`), and each app's private values in `/neon1/deploy/`. Then run 1NEON's `deploy` workflow twice on `main` (its functions hold placeholders until then) and its `dev` workflow on `dev`, run admin's `scripts/deploy-prod.sh` and `scripts/deploy-dev.sh` for its web apps, and push neon1-site's dev release.

Afterward, make the first accounts (1NEON: `apps/api/src/scripts/bootstrap.ts`; admin: its prod README), write each owner's Cognito subject into `owner_subjects` and into Amplify's `owner_subjects_json`, and apply both again. Add yourself to the `neon1-operators` group, confirm each alarm email, and put in the remaining secrets each repository's README lists.
