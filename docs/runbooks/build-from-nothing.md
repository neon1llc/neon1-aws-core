# Build from nothing

The order for an empty AWS account. Some stacks read each other, so a few are applied twice, with stand-in values in between. **This has not been rehearsed.** It comes from reading what each stack's Terraform looks up, so expect to fix a step or two, and correct this page when you do.

Stacks are folders here unless a repository is named. "Dev" and "prod" are that repository's `infra/envs/` folders.

## By hand first

- The `neon1.tech` hosted zone, and the DNSSEC key `alias/neon1-tech-dnssec` with its key-signing key (`dns/` imports it).
- The state bucket `neon1-tfstate`, with versioning on.
- The DynamoDB table `neon1-credits-prod`. No stack makes it.
- New account values in each stack's variables: the account ID, `zone_id`, and the state bucket's name if it changes.
- `account/` imports an audit trail that already exists, and `backup-account/` the role AWS makes in a new account. On a new account, make the trail's parts by hand or take `account/`'s `import` blocks out.

## Stand-in values

A stack refuses a plan when a parameter it reads is missing. Write these with `aws ssm put-parameter --type String --name NAME --value VALUE`. Where Terraform later makes the same name, delete the stand-in first (`aws ssm delete-parameter --name NAME`), or that apply fails because the parameter exists.

| Name | Value | Before | Delete before |
|---|---|---|---|
| `/1neon/prod/app_bucket_domain` | `neon1-1neon-app-prod.s3.us-east-1.amazonaws.com` | step 2 | step 7 |
| `/1neon/prod/api_domain` | `example.com` | step 2 | step 7 |
| `/1neon/prod/origin_secret` | `unset` | step 2 | step 7 |
| `/neon1-chat/prod/api_domain` | `example.com` | step 2 | step 7 |
| `/neon1-chat/prod/origin_secret` | `unset` | step 2 | step 7 |
| `/neon1-amplify/prod/api_domain` | `example.com` | step 2 | keep, overwrite in step 7 |
| `/neon1-amplify/prod/origin-secret` | `unset` | step 2 | keep, overwrite in step 7 |
| `/1neon/dev/sms/sender_arn` | `arn:aws:sms-voice:us-east-1:ACCOUNT:phone-number/phone-00000000000000000000000000000000` | step 4 | step 5 |
| `/neon1-site/dev/distribution_arn` | `arn:aws:cloudfront::ACCOUNT:distribution/E000000000000` | step 5 | step 6 |
| `/neon1-site/dev/gate_client_id` | `unset` | step 5 | step 6 |
| `/bright/dev/client_id` | `unset` | step 5 | step 10 |

Secrets that Terraform reads and never makes: `/neon1-chat/<env>/turnstile_secret` where `turnstile_site_key` is set, and `/neon1-admin/<env>/owner_subjects` (start with `[]`). Put them in as `SecureString`.

## The order

1. `backup-account/`, `signup-guard-dev/`, `signup-guard-prod/`, `credits-dev/`, `tally/`, `tools/`, and `dns/`.
2. `site/` with `bright = false`. It makes the certificate and the live distribution. Put the new distribution ID in `github/` (`site_distribution_id`) and 1NEON prod (`distribution_id`).
3. `catchall/`.
4. `github/`, only the ceilings the first app stacks need: `terraform -chdir=github apply` with `-target=aws_iam_policy.NAME` for `boundary_portal`, `boundary_portal_dev`, `boundary_chat`, `boundary_chat_dev`, `boundary_amplify_dev`, and `boundary_amplify_prod`.
5. neon1-1NEON dev, neon1-chat dev, and neon1-amplify dev. Then write `/neon1-amplify/dev/api_domain` and `/neon1-amplify/dev/origin-secret` by hand.
6. `edge-dev/` with `bright = false`. Then apply 1NEON dev again.
7. neon1-1NEON prod with `bright = false`, neon1-chat prod, and neon1-amplify prod. Then overwrite the two `/neon1-amplify/prod/` values with the real ones.
8. neon1-admin dev and prod.
9. `github/`, whole. It needs both 1NEON pools, both admin pools, `edge-dev/`, and the site's router. Set `portal_user_pool_id`, `portal_api_id`, and `chat_api_id` to the new IDs.
10. neon1-notify dev (it owns the mail rule set), then prod. neon1-verify dev and prod. neon1-bright dev and prod.
11. Again, now that bright exists: 1NEON dev, `edge-dev/` and 1NEON prod with `bright = true`, then `site/` with `bright = true`.
12. `access-logs/` (set `distributions`), then `account/`, then `dev-guard/` (set `distributions` in `main.tf`).

Afterward, write each owner's Cognito subject into `owner_subjects` and apply admin again, confirm each alarm email, and put in the secrets each repository's README lists.
