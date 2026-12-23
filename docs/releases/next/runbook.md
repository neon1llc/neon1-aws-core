# Next production release: deploy runbook

One pass that takes every neon1 repository's waiting work to production, in this order: infrastructure, corpus and Neo, notify, site, 1NEON, admin, Bright. The [changelog entries](changelog.md) say what each release contains and which version it gets.

Each step follows the format of [`docs/runbooks/`](../../runbooks/): the action, a **Check** that proves it worked, and an **Undo**. Parameter names are given; their values never are. The order is a dependency order in the spirit of a launch checklist ([Google SRE, "Reliable Product Launches at Scale"](https://sre.google/sre-book/reliable-product-launches/)): nothing ships before what it reads from, and each step's smoke checks pass before the next step starts.

Drafted 2026-12-23 from the branches named in [changelog.md](changelog.md). Nothing here has been run. Branch heads move, so re-read each "Check before" line on the day.

## Before you start

These decide what this release is. Each one changes steps below.

| # | Decision | Recommendation | Affects |
|---|---|---|---|
| D1 | Ship the December legal editions (privacy 6.4, terms 1.15, cookie notice 3.1, service agreement 2.6) before counsel reviews them? `CHANGES-LEGAL.md` marks every December entry "Not yet reviewed by a lawyer". | Hold the corpus, site, and 1NEON steps until counsel answers the lawyer packet, or ship them knowing the text is unreviewed. | Steps 2, 4, 5 |
| D2 | Turn on visit counting in production (`VISIT_COUNTING`)? Production has no `/amplify/v1/*` route and no Amplify production collector, and counting is opt-out. | Off for this release. | Steps 1, 4 |
| D3 | Switch on Trin and the shared AI credit in production 1NEON? It needs a `neon1-credits-prod` table, `trin_model` and `credits_table_*` in 1NEON's `infra/envs/prod`, and the ledger in the 1NEON ceiling. | Ship them off, as `dev`'s production Terraform already does. | Steps 1, 5 |
| D4 | Launch Bright in production? Every children's-data gate in step 7 is open. | Not in this release. If yes, a Learning-only preview with no accounts, or adults only. | Steps 1, 5, 7 |
| D5 | Merge neon1-aws-core #18 (the $25 shared Bedrock ceiling)? It is applied to the account but not merged, so any `account/` plan from `main` would set the budgets back to $10 and $1. | Merge it before step 1.2. | Step 1 |
| D6 | Tell clients before release that their next approval in 1NEON needs a service agreement 2.6 signature? | Yes, once D1 is settled. | Step 5 |

## Order at a glance

| Step | Repository | What ships | Waits on |
|---|---|---|---|
| 1 | neon1-aws-core | `release/next` merged into `main`; production reply-secret grant; tag v0.15.0 | D5 |
| 2 | neon1-corpus, neon1-chat | Corpus v0.55.0, then Neo v0.6.0 rebuilt from it | D1; step 1 (`neon1-cost-alerts` for Neo) |
| 3 | neon1-notify | Shared module, project replies, test notices | Nothing; it can run before step 2 (see below) |
| 4 | neon1-site | v0.90.0 | Step 2's corpus tag, within 15 minutes |
| 5 | neon1-1NEON | v0.30.0 and `retire-legacy` | Steps 1 and 3; Stripe; D1, D3, D6 |
| 6 | neon1-admin | admin-dev apply and tag v0.1.0 | Steps 1 and 3 |
| 7 | neon1-bright | Not in this release (D4) | Everything above, plus a second pass of steps 1 and 5 |

Two places where the order needs care:

- **Corpus and site go together.** neon1.tech's deploy runs every 15 minutes and builds from the newest corpus tag. Once v0.55.0 exists, it rebuilds the old site `main` against the new corpus, which has new fields and removed pages that site `main` doesn't know. Run step 3 (notify) before step 2, so step 4 can follow the corpus tag at once.
- **Bright reverses part of the order.** Bright's production stack publishes the parameters that the aws-core edge and 1NEON's sign-in emails read, so a Bright launch needs Bright's Terraform first, then a second aws-core `site/` apply and a second 1NEON apply (step 7).

## 1. Infrastructure: neon1-aws-core v0.15.0

`dev` is one commit ahead of `main`: `ccacb9a` (2026-12-23) lets both 1NEON ceilings call `cognito-idp:AdminDeleteUser`, so an organization's deletion can finish. `main` already applied `site/` and `dns/` on each push, and its Unreleased entries record which hand-applied stacks are live. `release/next` (last commit 2026-12-09) is 15 commits that never reached `main`, and some of them are applied by hand: the `neon1-cost-alerts` topic and function, the production reply-secret grant (not yet applied), TLS-only site buckets, `/contact`, Node.js 24, and the state bucket policy in Terraform. Notify, Neo, and 1NEON all read `neon1-cost-alerts`. Applying `account/` from today's `main` would plan to destroy it.

> **Do not plan or apply `account/` from `main` before this merge.** `release/next` has 15 commits that `main` lacks, among them `account/cost-alerts.tf` and `account/cost-alert/`: the `neon1-cost-alerts` topic, the `neon1-cost-alert` function, and the budgets' notify wiring. They are live in the account. Applied from `main` as it stands, `account/` would delete them, and budget alerts would stop reaching notify. `git log --oneline origin/main..origin/release/next` must print nothing before any `account/` apply.

1. **Merge `dev` and `release/next` into `main`, carrying its `site-dev/` changes to `edge-dev/`.** `main` renamed `site-dev/` to `edge-dev/`, which already has Node.js 24, `DenyInsecureTransport`, the touch-icon fix, and the cost-alert subscriber. Keep `main`'s `edge-dev/`, take `release/next`'s `account/`, `github/boundaries.tf` reply-secret line, `site/`, and `.github/` changes, and keep both CHANGELOG sets (as in [changelog.md](changelog.md)). Also merge #18 if D5 is yes.
   **Check:** `make check` passes. **Undo:** Don't push; reset the local merge.
2. **Plan every stack from the merged tree** with the production profile:
   ```sh
   export AWS_PROFILE=neon1
   for s in account catchall credits-dev dns edge-dev github site; do make plan STACK=$s; done
   ```
   **Check:** No stack destroys or replaces anything. Expected: `account/` no changes (the topic, function, and budgets are live from `release/next` and #18); `site/` adds the bucket's `DenyInsecureTransport` statement, the `/contact` router change, and Node.js 24 on the not-found function; `github/` adds `/neon1-notify/prod/reply_secret` and `cognito-idp:AdminDeleteUser` to the production 1NEON ceiling, and `AdminDeleteUser` to dev's; `edge-dev/`, `credits-dev/`, `dns/`, `catchall/` no changes. Anything else is drift: stop and read it. **Undo:** No change.
3. **Apply `github/` by hand:** `make apply STACK=github`.
   **Check:** `aws iam get-policy-version` on the 1NEON production boundary lists `parameter/neon1-notify/prod/reply_secret`. **Undo:** Revert the line and apply again.
4. **Apply `account/`** only if step 2 showed changes you meant: `make apply STACK=account`.
   **Check:** `aws sns get-topic-attributes --topic-arn arn:aws:sns:us-east-1:<account>:neon1-cost-alerts` succeeds; `aws lambda get-function-configuration --function-name neon1-cost-alert` shows `nodejs24.x`. **Undo:** Revert and apply.
5. **Push `main`.** CI checks, then plans and applies `site/` and `dns/`.
   **Check:** The CI run passes. `curl -sI https://neon1.tech/contact` answers a redirect to the contact form. `aws s3api get-bucket-policy --bucket neon1-public-website` contains `DenyInsecureTransport`. `curl -sI https://neon1.tech/` is 200. `curl -sI https://standby.neon1.tech/` is 404 while the standby switch is off. **Undo:** Revert the commit on `main` and let CI apply it.
6. **Put `## v0.15.0 - <date>` at the top of `CHANGELOG.md` in the push of step 5** (or a following one, after `github/` and `account/` are applied). `terraform.yml`'s `tag` job tags the top version once every stack's job has passed, and publishes the entry as the release notes.
   **Check:** `git ls-remote --tags origin v0.15.0` shows the tag, and the GitHub release reads the entry. **Undo:** None needed for a tag; a wrong entry gets a patch release.

Not in this release unless D2, D3, or D4 says otherwise: a `credits-prod` stack, Bright's production edge in `site/` (draft #22), and an `/amplify/v1/*` behavior and Amplify production ceiling for visit counting.

Watch after: `neon1-site-down` (`account/uptime.tf`), and the next budget alert arriving through notify.

## 2. Corpus v0.55.0, then Neo v0.6.0

### 2a. neon1-corpus

The corpus has no `dev` branch. `content-clean` is 239 commits ahead of `main`, and `main` has nothing that `content-clean` lacks. A release is a tag plus seven bundles on GitHub; nothing here touches AWS.

1. **Fix lint on `content-clean`.** `node tools/lint.mjs` reports one problem: the "How is the cost worked out?" answer in `corpus/faq/working-with-neon1.md` opens with 60 words, and the home page shows that paragraph, so the limit is 45.
   **Check:** `node tools/lint.mjs` reports 0 problems and `node --test tools/*.test.mjs` passes 20 of 20. **Undo:** Revert the commit.
2. **In one commit:** replace `## Unreleased` with `## v0.55.0 - <date>` and the entries from [changelog.md](changelog.md); add the missing `CHANGES-LEGAL.md` entries (privacy 4.1 and 6.2, terms 1.13, cookies 1.12, AI use editions, security disclosure 1.7) and fix its top heading.
   **Check:** The `check` workflow (lint, tests, diagrams, export, gitleaks) is green on that exact commit. **Undo:** Revert the commit.
3. **Step 3 (notify) is done, and the site step is ready to start** (step 4.1 and 4.2 done on site `dev`).
4. **Promote:** run `release-control.yml` on `main` with `action=promote`, `expected_main=349ad0728c31c6a65ca1335f0665f201c2a907ff` (if `main` hasn't moved), `target=<full SHA of the content-clean head>`, and `source_branch=content-clean`. The default `source_branch` is `dev`, which the corpus doesn't have.
   **Check:** `gh release view v0.55.0 --repo neon1llc/neon1-corpus` lists seven assets: `chat`, `site`, `knowledge`, `ai`, `portal`, `blog`, and `standards` `.bundle.json`, with the v0.55.0 entry as notes. `main` equals the tagged commit. **Undo:** `release-control` with `action=rollback` and `target=v0.54.1` publishes v0.54.1's files as a new patch (v0.55.1).
5. **Go straight to step 4.3** (promote the site).

`release.yml` pushes the tag before lint and export run. If the release run fails, a tag exists with no bundles; the site watch would still build from it, and Neo's refresh would skip it. Fix forward with a patch release.

### 2b. neon1-chat (Neo)

`release/next` is Neo's working line (no `dev`), 58 commits ahead of `main`. Its bundled corpus is pinned to the moving `content-clean` branch, so it must be rebuilt from the tag.

1. **Rebuild the bundle from v0.55.0** on `release/next`: run the `refresh` workflow, or `node scripts/build-corpus.mjs` locally, so every revision in `app/corpus/manifest.json` reads `neon1-corpus v0.55.0`.
   **Check:** `npm run check:corpus` passes against v0.55.0. **Undo:** Revert the commit.
2. **Run the judged eval gate**, as the README requires before a release that changes the prompt or corpus: a `bedrock` run, then `npm run eval -- judge` and `npm run eval -- gate`. The newest recorded run is from 2026-11-23.
   **Check:** The gate passes; review every miss. **Undo:** No change.
3. **In one commit:** `## Unreleased` becomes `## v0.6.0 - <date>` with the entries from [changelog.md](changelog.md) (the corpus line names v0.55.0), and `package.json` and `package-lock.json` read 0.6.0.
   **Check:** CI's "Check the release number" step passes. **Undo:** Revert.
4. **Merge `release/next` into `main` with `--no-ff`.** `deploy.yml` packages the function, applies `infra/`, verifies, and tags. It needs `neon1-cost-alerts` (step 1.4): without it the budget update fails mid-apply.
   **Check:** `node scripts/verify-release.mjs https://neon1.tech/chat/api/health` (the deploy's own step) passes. `GET https://neon1.tech/chat/api/health` is 200 with the release commit and corpus digest. A request to the API domain without CloudFront's header is 403. Asked about cost, Neo gives no dollar figure and links the pricing page; booking links are `calendly.com/book-neon1/initial`. Tag v0.6.0 exists. The `neon1-chat-prod` budget lists the email and `neon1-cost-alerts` subscribers. **Undo:** `release-control.yml` with `action=rollback`, `target=v0.5.0`. It keeps `infra/`, so the Node.js 24 runtime stays.

SSM, unchanged: `/neon1-chat/prod/api_domain`, `/neon1-chat/prod/origin_secret` (Terraform). The API isn't replaced, so `site/` needs no re-apply.

Watch after: the four `neon1-chat-prod-*` alarms for an hour. Don't merge a Monday `corpus-refresh/*` branch made before v0.55.0 existed; it would roll the corpus back.

## 3. neon1-notify

No deploy workflow and no versions: production is applied by hand and recorded under its date. `dev` (32 ahead) moves dev and production into one module with `moved` blocks, and a deployment now refuses to start without its private inputs.

1. **Prepare the private inputs**, outside the checkout:
   - `prod.backend.hcl`: `bucket`, `allowed_account_ids`.
   - `prod.tfvars.json`: `expected_account_id`, `domain`, `zone_id`, `operator_emails`, `allowed_recipients`, `chat_function`, `reply_domain`, and optionally `texts_live`.

   Each value must equal what `main`'s `infra/envs/prod/variables.tf` defaulted to (`git show origin/main:infra/envs/prod/variables.tf`); a different `reply_domain` or `zone_id` replaces the MX record and receipt rule.
   **Check:** A second person could match each value to `main`'s defaults. **Undo:** No change.
2. **Apply dev first.** Dev owns the region's active SES receipt rule set, which holds production's `reply-prod` rule. Expect 20 moved.
   **Check:** Dev plan shows 0 to destroy; after apply, a dev notice arrives in the test inbox. **Undo:** Re-apply `main`'s dev root.
3. **Plan production:**
   ```sh
   export AWS_PROFILE=neon1
   npm ci --prefix lambda --omit=dev
   terraform -chdir=infra/envs/prod init -input=false -reconfigure -backend-config="$PRIVATE_DIR/prod.backend.hcl"
   terraform -chdir=infra/envs/prod plan -input=false -var-file="$PRIVATE_DIR/prod.tfvars.json" -out=tfplan
   ```
   **Check:** 18 moved, about 4 changed in place (both Lambdas, the send policy, the inbound bucket policy), **0 to add, replace, or destroy**. Stop if `aws_ses_receipt_rule.reply`, `aws_route53_record.reply_mx`, `aws_s3_bucket.inbound`, or either Lambda would be replaced. An empty state (everything to add) means the wrong state bucket. **Undo:** No change.
4. **Apply:** `terraform -chdir=infra/envs/prod apply tfplan`.
   **Check:** `aws lambda get-function-configuration` on `neon1-notify-prod` and `neon1-notify-prod-inbound` shows `nodejs24.x` and `Successful`. Invoking `neon1-notify-prod` with a notice marked `"test": true` returns every channel `skipped:not_routed`. One real `info` notice to an operator arrives from the notify subdomain with the new card, which proves the new `ses:FromAddress` condition allows it. `aws s3api get-bucket-policy` on the inbound bucket contains `DenyInsecureTransport`. `aws ses describe-active-receipt-rule-set` shows `reply-dev` and `reply-prod` enabled. A reply to a chat alert email lands in that organization's chat. **Undo:** Check out `main`, re-init with its backend, and apply; the `moved` blocks work in one direction only, so this needs `terraform state mv` back. Prefer fixing forward.
5. **Merge `dev` into `main`; rename `## Unreleased` to `## <apply date>`; remove both `moved.tf` files** in a follow-up, as their comment says.

SSM, unchanged names, set by hand: `/neon1-notify/prod/pushover_app_token`, `/neon1-notify/prod/pushover_user_key`, `/neon1-notify/prod/reply_secret`, `/neon1-notify/prod/sms_to`. New reader: 1NEON production reads `/neon1-notify/prod/reply_secret` (step 5), which needs step 1.3.

Watch after: `/aws/lambda/neon1-notify-prod` and `-inbound` logs for a day.

## 4. neon1-site v0.90.0

`dev` is 397 commits ahead. Production builds from the newest corpus tag; dev builds from `content-clean`. Every new field the dev site reads exists only after step 2a. No Terraform, tables, or SSM parameters are involved; `deploy.yml` uploads a release folder and flips the release key.

1. **On `dev`, before step 2a's promote:** replace `## Unreleased` with `## v0.90.0` (no date on that line; `scripts/release.py` reads it) and the entries from [changelog.md](changelog.md), and run `make bump VERSION=0.90.0`. Without the bump, production ships labeled 0.89.0 and untagged, as the standby commits did.
   **Check:** `make check` passes. **Undo:** Revert.
2. **Set the `VISIT_COUNTING` repository variable** to anything but `on` (D2). If off, reword the `neon1-site@v0.90.0` note in `scripts/whats-new-notes.json`, which mentions visit counting.
   **Check:** Repository Settings, Variables shows the value. **Undo:** Change the variable.
3. **Within 15 minutes of the corpus tag,** run `release-control.yml` on `main` with `action=promote`, `expected_main=<main sha>`, and `target=<the dev commit whose check passed>`. It fast-forwards `main` and follows the production deploy. If the deploy stops at "a PDF isn't live yet", run `deploy.yml` by hand with `force_full`.
   **Check:** The deploy's `make verify` passes (it skips while standby is on, so also run `make content && make verify-live` from the released commit). `curl -s https://neon1.tech/version.json` reads 0.90.0. `curl -s https://neon1.tech/knowledge/corpus.json` names v0.55.0. These return 200: `/`, `/tour.html`, `/knowledge/`, `/knowledge/engagement/ways-to-engage/`, `/knowledge/company/history/`, `/knowledge/products/bright/`, `/blog/`, `/llms.txt`, `/sitemap.xml`. An old address such as `/knowledge/guides/first-call/` opens its "Moved" page. The content security policy header is unchanged. Tag v0.90.0 exists. **Undo:** `make rollback` flips the release key back in seconds; `release-control` with `action=rollback` restores the files on `main`.

`/1NEON/api/status` answers 404 until step 5; the site's pause notice stays hidden until then, which is expected.

Watch after: `neon1-site-down`.

## 5. neon1-1NEON v0.30.0

`dev` is 986 commits ahead of v0.29.1. Promotion is `release-control.yml`; `deploy.yml` applies `infra/envs/prod`, updates `1neon-prod-api` and `1neon-prod-auth-trigger`, syncs the web app, invalidates `/1NEON/*`, verifies, and tags.

### Before promotion

1. **Stripe dashboard (live mode), by hand:**
   - Widen the restricted key stored in `/1neon/prod/stripe/secret-key` to customers, setup intents, payment intents (create, capture, cancel), payment method detach, and Checkout Sessions. Without it, saving a card or bank account fails while invoice Pay keeps working.
   - Add `setup_intent.succeeded`, `payment_intent.succeeded`, `payment_intent.processing`, and `payment_intent.payment_failed` to the endpoint for `https://neon1.tech/1NEON/api/billing/stripe`.
   - Turn on US bank account debits with mandates, for saved bank accounts.

   **Check:** Stripe lists the events on the endpoint. **Undo:** Remove them.
2. **Confirm the shared pieces exist:** `/neon1-notify/prod/reply_secret` (step 3), the 1NEON ceiling grant (step 1.3), and `neon1-cost-alerts` (step 1.4).
   **Check:** `aws ssm describe-parameters --parameter-filters Key=Name,Values=/neon1-notify/prod/reply_secret` returns it, without reading its value. **Undo:** No change.
3. **GitHub Packages:** `@neon1llc/credits` 0.3.0 (a runtime dependency of `apps/api`), `@neon1llc/tokens` 0.1.12, `@neon1llc/ui` 0.3.0, and `@neon1llc/portal` 0.1.2 must grant this repository read access, since every workflow now installs with `packages: read`.
   **Check:** `deploy.yml`'s gate job's `npm ci` passes. **Undo:** No change.
4. **On `dev`:** replace `## Unreleased` with `## v0.30.0 - <date>` and the entries from [changelog.md](changelog.md) (with the Trin and AI credit block only if D3 is yes), and run `npm run bump -- 0.30.0`.
   **Check:** `ci-secrets`, `ci-app`, and `ci-terraform`, plus the layout, walkthrough, and accessibility checks, are green on that exact commit. **Undo:** Revert.
5. **Back up the table:** `aws dynamodb create-backup --table-name 1neon-prod --backup-name 1neon-prod-before-v0-30-0`. PITR is on, but `retire-legacy` has no dry run.
   **Check:** The backup's status is `AVAILABLE`. **Undo:** Delete the backup later.

### Promote

6. **Run `release-control.yml`** with `action=promote`, `expected_main=<main sha>`, `target=<that dev sha>`.
   **Check:** Terraform's plan shows changes in place only: both Lambdas to `nodejs24.x` with new environment variables, Cognito `lambda_config` entries set to null, the documents bucket's new `bug-screenshots` expiry, the `1neon-prod-table-reads` alarm, the `neon1-cost-alerts` budget subscriber, and the API policy (`ReplySecret` added, `Mail` narrowed to the notify subdomain, Neo's Bedrock statement removed). No replacements. The deploy's Verify step passes. **Undo:** `release-control` with `action=rollback`, `target=v0.29.1`. It keeps `infra/` and doesn't undo data: archived milestones, new row kinds, and 2.6 signatures stay.
7. **Run `retire-legacy` once,** from `apps/api` with production credentials: `TABLE_NAME=1neon-prod npx tsx src/scripts/retire-legacy.ts`. It turns open milestones into deliverables, archives the milestones, and rewrites the old "All milestone tasks done" exit rule. It prints what it changed and what it skipped (milestones over about 100 sub-items, projects at 100 deliverables) for a person to handle.
   **Check:** The printed list; a converted milestone shows under Plan. **Undo:** Restore from step 5's backup to a new table; there is no reverse script.

### Smoke checks

- `curl -s https://neon1.tech/1NEON/api/health` is 200 with `"env":"prod"` and the release's short commit.
- `curl -si https://neon1.tech/1NEON/api/status` is 200 with `{"pause":null,"signup":"open"}` and `cache-control: public, max-age=30`.
- `curl -si https://neon1.tech/1NEON/api/go/nonexistent` is 404, "This link has expired."
- `curl -si -X POST https://neon1.tech/1NEON/api/billing/stripe -d '{}'` is 400 `bad_signature`; a Stripe test event for each new type gets 200.
- As super: All clients shows Projects, Clients, and Settings, with Pause 1NEON off. A client project's Overview, Work (five layouts), Plan, NEON, Page, and Updates load.
- As a client admin, with D3 off: no AI credit card on the profile and no Trin tab.
- A project message in Updates on a test client has a Reply-To at `r.neon1.tech`; a reply lands in the project. If it doesn't, look for "reply secret unreadable" in `/aws/lambda/1neon-prod-api`.
- Cold-start logs have no "stripe keys unreadable" or "turnstile secret unreadable".

Watch after, for 24 hours: `1neon-prod-table-reads`, `1neon-prod-outbox-age`, `1neon-prod-outbox-failed`, `1neon-prod-api-errors`, `api-throttles`, `http-5xx`, `trigger-errors`.

Known effects: the new lifecycle rule deletes bug-report screenshots older than 90 days on its first run. Every client's next approval needs a 2.6 signature. Help and FAQ pages mention Trin while it's off.

SSM: `/neon1-notify/prod/reply_secret` (new read; neon1-notify's, set by hand). `/1neon/prod/stripe/secret-key` and `/1neon/prod/stripe/webhook-secret` keep their names; the key's scopes widen (step 1). Unchanged: `/1neon/prod/turnstile/secret-key`, `/1neon/prod/origin_secret`, `/1neon/prod/google_client_secret`, `/1neon/prod/app_bucket_domain`, `/1neon/prod/api_domain`. New in the Lambda environment, by Terraform: `REPLY_DOMAIN`, `REPLY_SECRET_PARAM`, `PHONE_HOLD_KEY` (a generated secret, also in state), and empty `TRIN_*`, `CREDITS_TABLE`, `GATE_CLIENT_ID`, `BRIGHT_CLIENT_ID`. Removed: `NEO_MODEL`, `NEO_MONTHLY_USD`.

## 6. neon1-admin v0.1.0

Admin has no production stack: its only Terraform root is `infra/envs/dev` (admin-dev.neon1.tech), nothing deploys it automatically, and admin.neon1.tech shows the standby page. This step applies dev from the released commit and tags it.

1. **Create `/neon1-admin/dev/owner_subjects`** (String, a JSON list of the owner's Cognito `sub`) before planning. Missing, the plan fails; empty, the API answers 403 to everything.
   **Check:** `aws ssm describe-parameters` lists it. **Undo:** Delete it.
2. **Plan and apply `infra/envs/dev`** as its README says (`cd lambda && npm ci`, then `terraform plan -var="expected_account_id=$ACCOUNT_ID" -out=tfplan`, then `apply tfplan`). The apply now also writes to us-east-2 (a new provider alias), so the profile needs EventBridge rights there.
   **Check:** No replacements or destroys. New: the account's external-access analyzer `neon1-external-access` (the one aws-core's `release/next` defers to), the EventBridge security rules in us-east-1 and us-east-2, and the notice routes. **Undo:** Re-apply the previous commit's tree.
3. **Run `scripts/deploy-dev.sh`.**
   **Check:** Without the cookie, `https://admin-dev.neon1.tech/` and `/api/summary` are 404 with HSTS, Permissions-Policy, and `noindex` headers. Signed in through `make dev-link SITE=admin` (neon1-site), `/api/summary`, `/api/notifications`, `/api/financials`, `/api/releases/live`, and `/api/releases/read` are 200 (403 `owner_required` means `owner_subjects` is wrong). The bell lists notices from notify's logs. About five minutes after a console sign-in, one Security notice appears. **Undo:** Upload the previous build; the bucket is versioned.
4. **Merge `dev` into `main`, rename `## v0.1.0 (unreleased)` to `## v0.1.0 - <date>`, and tag by hand:** `git tag -a v0.1.0 -m "v0.1.0: the owner console on admin-dev"`.

It waits on step 1 (the GitHub roles' trust fingerprints) and step 3 (notify's table names), or its first watch run reports false role changes and failed log reads.

Known issue to fix before relying on its alerts: `ROUTINE_ACTOR` in `lambda/alerts.mjs` expects roles named `neon1-github-…`, but the deploy roles are `github-…`, so routine IAM changes from GitHub-run Terraform may page the owner. Security and watch pages go through `neon1-notify-dev`, whose recipient allowlist decides whether they arrive.

## 7. neon1-bright: not in this release

Bright has never run in production, and nothing in `main` of any repository creates it. Drafts exist: neon1-bright #14 (`infra/envs/prod`) and neon1-aws-core #22 (Bright at neon1.tech/bright, behind a switch). These gates are open in the repository:

- Counsel hasn't chosen the under-13 consent method (`docs/counsel-items.md`, D-04); the code stores a guardian's click and email as verified.
- The guardian notice is a fixture (`bright-guardian-v2`) and must match the published privacy edition.
- Every item of `docs/safeguarding-checklist.md` (D-01 to D-23) waits on a lawyer, including the data inventory, vendor contracts, written security program, incident tabletop, and New York's 30-day known-minor deletion.
- Privacy 6.4, which covers Bright, exists only on corpus `content-clean`, and the app doesn't link to the privacy policy or terms.
- Erasure doesn't reach backups, `AUDIT#` rows, logs, or LiveKit.
- No MFA for tutor or guardian accounts; uploads aren't scanned for malware.
- Whether real digest and nudge emails about minors go to guardians (`DIGEST_DRY_RUN`, `ENGAGE_DRY_RUN`).
- Retention jobs share the API function's 10-second timeout.
- All 1,817 in-house practice items are marked draft and are served to learners.

If D4 is yes, the order is:

1. neon1-aws-core: a `credits-prod` stack (`neon1-credits-prod`); the boundary already allows `neon1-credits-*`.
2. Corpus v0.55.0 live (privacy 6.4).
3. neon1-bright: apply `infra/envs/prod` (#14). Build the API **without** `MACHINE_SIGNIN` and run `node scripts/check-prod-build.mjs`. Before the plan, set by hand: `/bright/prod/livekit_url`, `/bright/prod/livekit_api_key`, `/bright/prod/livekit_api_secret`, and `/1neon/prod/stripe/bright-webhook-secret`. Terraform creates `/bright/prod/api_domain`, `/bright/prod/origin_secret`, `/bright/prod/client_id`, and `/bright/prod/doc_token_secret`. Always set `ORIGIN_SECRET`: without it, the API skips its origin check.
4. neon1-aws-core: apply `site/` with Bright's behaviors, CSP, Permissions-Policy, and router (#22). This reads step 3's parameters.
5. neon1-1NEON: a second production apply that passes `bright_client_id` from `/bright/prod/client_id`, so sign-in codes name Bright.
6. Upload the web build, PhET sims, and course-guide PDFs under `bright/`, then invalidate `/bright/*`.
7. Stripe: a live webhook at `https://neon1.tech/bright/api/credits/webhook` for `checkout.session.completed` and the async succeeded, failed, and expired events.

Smoke checks then: `https://neon1.tech/bright/` 200; `/bright/api/me` signed out 401; the API domain without `x-origin-verify` 404; `/bright/api/auth/machine` and `/bright/api/dev/clock` 404; the webhook without a signature 400; a tutor's code email names Bright. Bright has no alarms yet.

## After the release

- Every repository's `CHANGELOG.md` top entry, tag, and package version agree (v0.15.0, v0.55.0, v0.6.0, v0.90.0, v0.30.0, v0.1.0, and notify's dated entry).
- Move this folder to `docs/releases/<date>/` and add what actually happened: times, plans' summaries, anything that differed.
- Record a release level only as far as it was proven: Released once tagged and live, Qualified only after a tested recovery.

## Rollback

| Repository | How | What it doesn't undo |
|---|---|---|
| neon1-aws-core | Revert on `main` and let CI apply `site/` and `dns/`; apply `github/` and `account/` by hand | Nothing in state is lost; versioned state in `neon1-tfstate` |
| neon1-corpus | `release-control` `action=rollback`, `target=v0.54.1` (published as v0.55.1) | Consumers that already rebuilt keep their copy until they rebuild |
| neon1-chat | `release-control` `action=rollback`, `target=v0.5.0` | `infra/` (Node.js 24, budget subscriber) stays |
| neon1-notify | Fix forward; going back needs state moves out of the module | Not applicable |
| neon1-site | `make rollback`, or `release-control` `action=rollback` | Shared fonts and media stay in the bucket |
| neon1-1NEON | `release-control` `action=rollback`, `target=v0.29.1` | Data: archived milestones, new row kinds, 2.6 signatures, deleted screenshots |
| neon1-admin | Upload the previous build | New account-wide analyzer and EventBridge rules stay until re-applied |

## Pending, not in this release

Open drafts and branches that this release doesn't include:

- neon1-aws-core #22 (Bright production edge), #18 (applied; see D5), #9 (its commits are in `release/next`).
- neon1-bright #14 (production stack), #15, #16, and two older drafts into `main`.
- neon1-1NEON #37, #38; neon1-admin #11; neon1-chat #32; neon1-site #8; notify and admin `ci/mac-runner-on-main`.
- neon1-corpus `wip/2026-12-22/polish-reconcile-corpus` (123 ahead of `main`) and `integration/consent-dec21` (a draft measurement notice that overlaps the cookie text).

## Not verified

This runbook comes from reading each branch, not from running anything. No plan, build, test suite, or CI status was checked, so each **Check** above is the first real test. In particular: the expected plans in steps 1.2, 3.3, 5.6, and 6.2 are read from the Terraform, not run; whether `neon1-cost-alerts` exists live is inferred from `release/next`'s changelog ("Applied") and `main`'s `edge-dev/` referencing it; and the site's behavior on an old `main` with the new corpus is inferred from the code.
