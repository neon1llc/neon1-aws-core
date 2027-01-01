# neon1-aws-core

Terraform for neon1's AWS account.

## The repository's two halves

neon1-aws-core holds the AWS foundations: the account, DNS, GitHub access, the shared site distributions and Terraform state. Shared application code (design tokens, UI and portal packages) lives in neon1-app-core. Each app repository owns its own app code and the infrastructure only it uses.

Each folder with a `versions.tf` is a stack. State for each is in `s3://neon1-tfstate/<stack>/terraform.tfstate`.

Production's website and DNS, applied by CI when a version is released:

- `site/` hosts neon1.tech: private S3 origin, CloudFront, the certificate, and the apex and `www` records. See [site/README.md](site/README.md).
- `dns/` holds the zone-wide records no app stack owns: a dated SOA serial, CAA (Amazon only), and the apex mail records for Google Workspace (MX, SPF, DKIM, DMARC, TLS reporting, and BIMI). See [dns/README.md](dns/README.md).

Applied by hand:

- `access-logs/` keeps CloudFront's access logs for 90 days, and lines that show an attack for up to a year. See [access-logs/README.md](access-logs/README.md).
- `account/` holds account-wide guardrails: the CloudTrail audit trail and its locked bucket, the recurring-spend and one-time-fee budgets, the Bedrock spend block, uptime (site and 1NEON API) and cost alerts (sent on by neon1-notify), and the cost anomaly email. See [account/README.md](account/README.md).
- `backup-account/` makes the second AWS account that keeps copies of production's backups.
- `catchall/` shows the not-found page on every other `neon1.tech` name through a wildcard record and its own small distribution.
- `credits-dev/` holds dev's one AI-credit ledger. See [credits-dev/README.md](credits-dev/README.md).
- `dashboards/` draws the CloudWatch dashboards for production, development, and cost and security. See [dashboards/README.md](dashboards/README.md).
- `dev-guard/` estimates what dev spends and alerts. See [dev-guard/README.md](dev-guard/README.md).
- `edge-dev/` hosts dev.neon1.tech, a private copy of the site with its own bucket, distribution, release store, and sign-in. See [edge-dev/README.md](edge-dev/README.md).
- `github/` lets GitHub Actions reach AWS without stored keys. See [github/README.md](github/README.md).
- `signup-guard-dev/` and `signup-guard-prod/` hold who may not sign up. `make test` fails if the two differ by more than their environment.
- `tally/` emails when Tally, the record of timed work on the Mac, has not reported for 12 hours. See [tally/README.md](tally/README.md).
- `tools/` holds the permission ceilings for short-lived tool machines. See [tools/README.md](tools/README.md).

In every stack, `versions.tf` holds the versions, the state, and the provider, and `variables.tf` and `outputs.tf` hold what goes in and out. A larger stack has one file for each purpose, such as `distribution.tf`, `headers.tf`, and `origins.tf`, and its `main.tf` keeps what those files share.

The Route 53 zone for neon1.tech is referenced, not owned. Each stack manages only its own records and leaves the rest alone. Credentials come from the environment (`AWS_PROFILE=neon1` locally, OIDC in CI). No profile is set in providers or backends.

## Checks and deploys

```bash
make check                 # fmt, validate, tflint, trivy, gitleaks
export AWS_PROFILE=neon1
make plan STACK=site       # saves site/tfplan
make apply STACK=site      # applies exactly that plan
```

`make plan` and `make apply` first check that the credentials belong to the expected account, read from `EXPECTED_ACCOUNT` or the untracked `.expected-account` file (12 digits). The providers also refuse any other account through `allowed_account_ids`. CI takes the account from its role ARN.

`make check` uses tflint, trivy, and gitleaks when installed, and their pinned Docker images when not. Without tflint or Docker, lint is skipped locally. Accepted trivy findings and their reasons are in `.trivyignore`.

The `deploy` workflow applies `site` and `dns`. It is started by hand on `main`, twice. `gh workflow run deploy.yml --ref main` runs the checks, plans both stacks, changes nothing, and prints an approval. The same command with `-f approve=<approval>` applies exactly that plan, `site` first, and stops if the commit or anything in AWS differs. It uses the role in the repository variable `AWS_TERRAFORM_ROLE_ARN`. The changelog's newest entry must be a dated version that no other commit was released as, and it's tagged once the apply and the header check pass. Deleting a kind that `deploy.json` lists under `keep` is done by hand. A push to `main` only plans. Pushing a tag does nothing, because anyone who can push a branch can push a tag, and only `main` is protected. CI only plans the other stacks, with a read-only role, and doesn't plan `backup-account`, which needs the full administrator, or `dashboards`, which lists every distribution and that role may not. Apply `github` by hand, as [github/README.md](github/README.md) describes. A new stack needs a line in the workflow matrix and its state path in `plan_stacks` (`github/plan.tf`).

Changes move through neon1's four [release levels](https://github.com/neon1llc/neon1-corpus/blob/main/corpus/standards/versioning.md#release-levels): Implemented, Verified, Released, and Qualified. Every stack's plan or apply passing and the tag mark Released. I read any plan that replaces or destroys a resource before applying it. Qualified needs a tested recovery, such as restoring neon1.tech from this repository.

## How the repositories fit together

| Repository | Owns | Reads from others | Deploys |
|---|---|---|---|
| neon1-aws-core | The neon1.tech distribution, certificate, and apex and `www` records (`site/`); the SOA, CAA, and apex mail records (`dns/`); every GitHub role and boundary (`github/`); the account's guardrails and backups | The address and origin secret that 1NEON, the assistant, bright, and Amplify publish in SSM | `site` and `dns` from GitHub; the rest by hand |
| neon1-app-core | Shared app code: `@neon1llc/tokens`, `@neon1llc/ui`, `@neon1llc/portal`, `@neon1llc/credits`, `@neon1llc/signup-guard` | Nothing | Packages to GitHub Packages |
| neon1-site | The website, Knowledge Center, and blog | neon1-corpus | A whole new release from GitHub, and the words of each corpus release |
| neon1-1NEON | The portal's buckets, table, functions, user pool, HTTP API, and alarms | neon1-corpus, and neon1-notify for alerts | Terraform and app from GitHub |
| neon1-chat | The assistant's table, function, HTTP API, and alarms | neon1-corpus | Terraform (which ships the code) from GitHub, dev and prod |
| neon1-notify | The notice and reply functions, the reply bucket, the SES receipt rule, and the `notify.neon1.tech` mail records | Nothing | Terraform from GitHub, dev and prod |
| neon1-admin | The owner console, and the account's external-access analyzer | Views of the others | Terraform and app from GitHub, dev and prod |
| neon1-bright | bright's table, function, HTTP API, sign-in client, materials bucket, and alarms | 1NEON's user pool | Terraform and app from GitHub, dev and prod |
| neon1-amplify | Visit monitoring: its HTTP API, functions, table, and pipeline | The viewer details CloudFront passes on | Terraform from GitHub, dev and prod |

Every repository deploys the same way: a push to `dev` deploys dev, a push to `main` deploys nothing, and production takes two runs of the `deploy` workflow on `main`, a plan and then the run that ships exactly that plan.

The SSM parameters are the shared contract. 1NEON publishes `app_bucket_domain` and `api_domain`, and the assistant, bright, and Amplify each publish an `api_domain` and an origin secret. The `site` stack reads them on each apply. Some stacks read each other, so an empty account takes stand-in values and a few second passes: [Build from nothing](docs/runbooks/build-from-nothing.md).

Manual steps:

- Confirming each alarm email subscription once from the inbox.
- Rotating the origin secret, described in neon1-chat's README.

Everything here is production-specific: one account, `us-east-1`, and the names above. A staging account would need its own state bucket, `EXPECTED_ACCOUNT`, and variable values.

To roll back, revert the commit on main under a new patch version and deploy it, or apply `github` by hand. Or put a release's own `site/`, `dns/`, `package.json`, `package-lock.json`, and `CHANGELOG.md` back on main, and start `deploy.yml` with its tag as `rollback`: then a new advisory about the build tools only warns. A bad CloudFront Function has a faster way: `scripts/edge-functions.sh save DIR` before an apply keeps what is live, and `restore DIR` puts it back with AWS alone. The standby screen needs none of this: `scripts/standby.sh on` takes seconds. State is versioned in `neon1-tfstate`, so a bad state write can be restored from an earlier object version.

## Branch rules

neon1-aws-core, neon1-site, neon1-1NEON, and neon1-chat carry the same two rulesets on `main`. They're set in each repo's GitHub settings (Rules), not in Terraform.

- **main: no force push or deletion** blocks force pushes and deleting `main`, for everyone.
- **main: required checks** requires the repo's CI checks before anything lands on `main`: `ci-secrets`, `ci-app`, and `ci-terraform` in neon1-1NEON and neon1-chat, and `check` in neon1-site and here. Repository admins bypass it, so the owner can still push directly. Dependabot, the corpus refresh, and any other writer need green checks. Deploys wait on their checks for the same commit, so a bypassed push that fails a check still doesn't ship.

In an emergency, an admin can switch a ruleset to "Disabled" in the repo's settings, make the fix, and switch it back. Renaming a CI job means updating the required check name in the same change.

## License

neon1-aws-core is source-available. You can read, run and change it, and every release becomes fully open two years after it's published.

| What | License | File |
|---|---|---|
| Code: templates, scripts, Makefile | Functional Source License 1.1, ALv2 Future License. Use it for anything except a competing product or service. Each release becomes Apache-2.0 after two years. | `LICENSE-CODE` |
| Written text: README and docs | CC BY-ND 4.0. Share word for word with credit, no altered versions. | `LICENSE` |
| neon1's names, logos, and brand marks | Not licensed for reuse | [TRADEMARK.md](https://github.com/neon1llc/.github/blob/main/TRADEMARK.md) |

Required credit on every copy: "© neon1 LLC (neon1.tech)". Keep the `NOTICE` file with every copy.
