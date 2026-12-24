# Next production release: deploy runbook

One pass that takes every neon1 repository's waiting work to production, in this order: infrastructure, corpus and Neo, notify, site, 1NEON, admin, Bright. The [changelog entries](changelog.md) say what each release contains and which version it gets.

Each step follows the format of [`docs/runbooks/`](../../runbooks/): the action, a **Check** that proves it worked, and an **Undo**. Parameter names are given; their values never are. The order is a dependency order in the spirit of a launch checklist ([Google SRE, "Reliable Product Launches at Scale"](https://sre.google/sre-book/reliable-product-launches/)): nothing ships before what it reads from, and each step's smoke checks pass before the next step starts.

Drafted 2026-12-23 and refreshed 2026-12-24 from the branches named in [changelog.md](changelog.md). Nothing here has been run. Branch heads move, so re-read each **Check** on the day.

The neon1 project keeps its own deploy-day runbook (`RUNBOOK.md`, in its project files and at `~/code/_planning/neon1/release/` on the Mac), with exact commands for its release worktrees. This file is the reference behind it: what each step needs, in what order, and how to check it. Where the two differ, the section [Differences from the project's runbook](#differences-from-the-projects-runbook) says which one the code supports.

## Where things stand (Dec 24)

Production is untouched: no repository's `main` has moved since Dec 23. Every release branch has grown (about 780 commits in all), and most of the Dec 23 blockers are fixed on the release branches.

**Ready to ship once promoted:** the corpus (lint and tests pass on `content-clean`), notify, the site, 1NEON, and admin, each from its release branch as written in [changelog.md](changelog.md). The two serious findings of the Dec 23 nightly dev review are fixed on 1NEON `dev`: Neo no longer keeps answers for a retry (`210bb053`), and resolving a dispute can't credit twice (`5f30e749`, in merge `b272cc66`). The Dec 23 dev review's serious items are fixed on their branches too: Bright's signed-out flash after a code (`0af5847`), and Neo's booking link and tutoring answer (`a47a2a1`, on Neo's `release/next`). These were read in the commits; nobody ran them for this check.

**Still blocks it:**

1. **The 11 must-fix items of the Dec 24 release review** (neon1-handoffs, `2026-12-24-release-review/`; verdict "don't release yet", 11 must-fix and 82 findings). The neon1 project said at 2:12 PM ET that all 11 are real. Its report at 2:38 PM ET, not checked here: the four billing fixes are on 1NEON `dev`, with the full test run not finished; the aws-core CI permission is fixed for the next release; the rollback fix passed its tests; the other six go to 1NEON `dev` in its next push. Promote 1NEON only from a `dev` commit that holds all of them and whose full CI run is green.
2. **aws-core:** release from `release/next-dec24`, not `release/next-dec21`. `dec21` sets the Bedrock budgets back to $1 a day and $10 a month (live: $2 and $25) and removes the ledger, account-deletion, and Neo dev grants from the roles.
3. **aws-core `site/`** reads `/neon1-amplify/prod/api_domain` and `/neon1-amplify/prod/origin-secret` with no fallback, so the neon1-amplify production stack has to be applied and both written before `site/` can plan, even with visit counting off.
4. **1NEON `dev` still holds commit `3874846f`, authored "Claude".** Promoting `dev` puts it on `main`, against the no-AI-attribution rule. Removing it means rewriting `dev`'s history, which is Pradeep's call.
5. **1NEON billing** changed in about 40 commits on Dec 24 alone, many of them fixes to fixes the same day. Let them settle on `dev`, and promote only a commit whose full CI run is green.
6. **Neo** is still built from an untagged corpus commit (`a9e1c1d`); it is rebuilt from the corpus tag first (step 2b).
7. **Corpus:** the neon1 project cut `release/v0.55.0` (head `d18d076`, privacy 6.11). `content-clean` has moved on since: three 1NEON billing pages (`baf3e71`, `d16a01f`, `16c1515`) are not on the release branch, and `feat/signup-guard-privacy` (`7067c21`, off `content-clean` at privacy 6.10) numbers its own change 6.11 too. One commit has to hold both before the tag, or one of them becomes 6.12.

**Only Pradeep can do:** answer D7; check the Stripe live key's permissions and add the webhook events (step 5); write the two neon1-amplify parameters after applying that stack; say "deploy"; and choose the day. The neon1 project leans toward a day after Christmas, and so do I, since no client is on the invoice paths yet and 1NEON's billing work is still moving.

## Before you start

These decide what this release is. Each one changes steps below. On Dec 23 Pradeep took the suggested answer on D1 to D6 ("Do everything neon1 related you recommend", in his main chat, 9:14 AM ET); the Status column records it. On Dec 24 he settled D1: the release doesn't wait for legal review, which is considered at or near v1.0.0.

| # | Decision | Recommendation | Affects | Status |
|---|---|---|---|---|
| D1 | Ship the December legal editions (privacy 6.11, terms 1.17, cookie notice 3.5, service agreement 2.6, accessibility 1.4) before a lawyer reviews them? `CHANGES-LEGAL.md` marks every December entry "Not yet reviewed by a lawyer". | Ship them. The text is unreviewed, and the release says so plainly. | Steps 2, 4, 5 | Settled Dec 24: the release doesn't wait for legal review; that is considered at or near v1.0.0 |
| D2 | Turn on visit counting in production (`VISIT_COUNTING`)? `release/next-dec24` adds the `/amplify/v1/*` route to production `site/`, which then needs the Amplify production stack whether or not counting is on. Counting is opt-out. | Off for this release; apply the Amplify stack only so `site/` can plan. | Steps 1, 4 | Taken: off |
| D3 | Switch on Neo's Project tab (formerly Trin) and the shared AI credit in production 1NEON? It needs a `neon1-credits-prod` table, `trin_model` and `credits_table_*` in 1NEON's `infra/envs/prod`, and the ledger in the 1NEON ceiling. | Ship them off, as `dev`'s production Terraform already does. | Steps 1, 5 | Taken: off |
| D4 | Launch Bright in production? Every children's-data gate in step 7 is open. | Not in this release. If yes, a Learning-only preview with no accounts, or adults only. | Steps 1, 5, 7 | Taken: not in this release |
| D5 | Merge neon1-aws-core #18 (the $25 shared Bedrock ceiling)? | Merge it. | Step 1 | Taken; its amounts are on `release/next-dec24` |
| D6 | Tell clients before release that their next approval in 1NEON needs a service agreement 2.6 signature? | Yes. | Step 5 | Taken: yes |
| D7 | Number Neo v0.5.1 (the project's runbook) or v0.6.0? The release adds a command and two options and drops price ranges, which the standard counts as a minor. | v0.6.0. | Step 2b | New, open |

## Order at a glance

| Step | Repository | What ships | Waits on |
|---|---|---|---|
| 1 | neon1-aws-core | `release/next-dec24` merged into `main`; production grants; tag v0.15.0 | The Amplify production parameters |
| 2 | neon1-corpus, neon1-chat | Corpus v0.55.0, then Neo rebuilt from it | D7; step 1 (`neon1-cost-alerts` for Neo) |
| 3 | neon1-notify | Shared module, project replies, test notices | Nothing; it can run before step 2 (see below) |
| 4 | neon1-site | v0.90.0 | Step 2's corpus tag, within 15 minutes |
| 5 | neon1-1NEON | v0.30.0 and `retire-legacy` | Steps 1 and 3; Stripe; the review fixes; D3, D6 |
| 6 | neon1-admin | admin-dev apply and tag v0.1.0 | Steps 1 and 3 |
| 7 | neon1-bright | Not in this release (D4) | Everything above, plus a second pass of steps 1 and 5 |

Two places where the order needs care:

- **Corpus and site go together.** neon1.tech's deploy runs every 15 minutes and builds from the newest corpus tag. Once v0.55.0 exists, it rebuilds the old site `main` against the new corpus, which has new fields and removed pages that site `main` doesn't know. Run step 3 (notify) before step 2, so step 4 can follow the corpus tag at once.
- **Bright reverses part of the order.** Bright's production stack publishes the parameters that the aws-core edge and 1NEON's sign-in emails read, so a Bright launch needs Bright's Terraform first, then a second aws-core `site/` apply and a second 1NEON apply (step 7).

## 1. Infrastructure: neon1-aws-core v0.15.0

`release/next-dec24` (Dec 24) is 49 commits ahead of `main` and holds everything: `release/next`'s 15 commits from Dec 9, some applied by hand (the `neon1-cost-alerts` topic and function, TLS-only site buckets, `/contact`, Node.js 24, the state bucket policy), `release/next-dec21`'s production visit-counting route and Amplify ceiling, and `dev` (Identity Center sign-ins, `dev-guard/`, the ledger and account-deletion grants, the Bedrock budgets at their live $2 and $25, and the plan role's parameter list). Notify, Neo, and 1NEON all read `neon1-cost-alerts`; applying `account/` from today's `main` would plan to destroy it.

> **Do not plan or apply `account/` from `main` or from `release/next-dec21`.** `main` lacks `account/cost-alerts.tf` and `account/cost-alert/` (the `neon1-cost-alerts` topic, the `neon1-cost-alert` function, and the budgets' notify wiring), which are live in the account; applied from `main`, `account/` would delete them and budget alerts would stop reaching notify. `release/next-dec21` would lower the Bedrock budgets. Plan and apply only from `release/next-dec24`, or from `main` once `git log --oneline origin/main..origin/release/next-dec24` prints nothing.

> **Early step: the account permissions fix (`bdf0fec`, on `dev`, not yet in `release/next-dec24`).** `account/sso.tf` stops the `neon1-operator` role from editing the dev-stop and Bedrock-ceiling policies (a way to full admin) or changing the audit-trail bucket, and stops the connector role reading CloudFront's configuration. Merge it into `release/next-dec24` before planning (a cherry-pick conflicts only in `CHANGELOG.md`), apply `account/` first (`make apply STACK=account`), and do it before anyone is added to `neon1-operators` (empty on 2026-12-24, so nobody can use either role yet). Step 1.2 then also shows the two permission-set policies changing.
> **Check:** `aws sso-admin get-inline-policy-for-permission-set` for `neon1-operator` lists `AttachedPoliciesAreFixed` and `AuditLogsStay`. **Undo:** Revert the commit and apply.

1. **Before anything, apply the neon1-amplify production stack and write `/neon1-amplify/prod/api_domain` and `/neon1-amplify/prod/origin-secret`**, as that repository's runbook says. `site/` reads both with no fallback.
   **Check:** `aws ssm describe-parameters` lists both names (don't read the values). **Undo:** Not needed; nothing reads them until step 1.4.
2. **Plan every stack from `release/next-dec24`** with the production profile:
   ```sh
   export AWS_PROFILE=neon1
   git checkout --detach origin/release/next-dec24
   for s in account catchall dns github site; do make plan STACK=$s; done
   ```
   **Check:** No stack destroys or replaces anything. Expected, read from the code: `account/` adds `sso.tf`'s 11 Identity Center resources (or none, if they are already in state) and possibly `state-bucket.tf`'s two objects, moves the uptime Lambda to Node.js 24, and leaves the topic, function, and Bedrock budgets unchanged; `site/` adds the `amplify_path` function and `neon1-amplify-api` request policy, adds an origin and behavior and `DenyInsecureTransport` in place, and moves the not-found function to Node.js 24; `github/` changes the 1NEON, chat, and dev deploy ceilings in place (reply secret, `AdminDeleteUser`, Neo dev table, budget meter) and adds `neon1-boundary-amplify-prod`; `catchall/` changes its function; `dns/` none. Don't plan or apply `edge-dev/` or `dev-guard/` for this release. Anything else is drift: stop and read it. **Undo:** No change.
3. **Apply `github/`, then `account/`, by hand:** `make apply STACK=github`, then `make apply STACK=account`.
   **Check:** the 1NEON production boundary lists `parameter/neon1-notify/prod/reply_secret` and `cognito-idp:AdminDeleteUser`; `aws sns get-topic-attributes` on `neon1-cost-alerts` succeeds; the `neon1-bedrock-daily` and `neon1-bedrock-monthly` budgets still read $2 and $25. **Undo:** Re-apply from the previous commit.
4. **Merge `release/next-dec24` into `main`** with `## v0.15.0 - <date>` at the top of `CHANGELOG.md` in the same push. CI plans every stack, applies `site/` and `dns/`, and the `tag` job tags v0.15.0 once every stack's job passes.
   **Check:** The CI run passes. `curl -sI https://neon1.tech/contact` answers a redirect to `/#contact`. `aws s3api get-bucket-policy --bucket neon1-public-website` contains `DenyInsecureTransport`. `curl -sI https://neon1.tech/` is 200 and `curl -sI https://standby.neon1.tech/` is 404 while standby is off. On an unclaimed name such as `x.neon1.tech`, the not-found page's links lead to neon1.tech (the new `catchall.js` links are relative, so check they don't loop back to the not-found page). `git ls-remote --tags origin v0.15.0` shows the tag. **Undo:** `git revert -m 1 <merge>` on `main`; CI re-applies `site/` and `dns/`. Re-apply `github/` and `account/` from v0.14.0 only after checking that plan doesn't destroy `neon1-cost-alerts`.

Not in this release unless D3 or D4 says otherwise: a `credits-prod` stack and Bright's production edge in `site/` (draft #22).

Watch after: `neon1-site-down` (`account/uptime.tf`), and the next budget alert arriving through notify.

## 2. Corpus v0.55.0, then Neo v0.6.0

### 2a. neon1-corpus

The corpus has no `dev` branch. `content-clean` is 277 commits ahead of `main`, and `main` has nothing that `content-clean` lacks. A release is a tag plus seven bundles on GitHub; nothing here touches AWS.

Which commit is promoted is open (see "Still blocks it", item 7): the neon1 project's `release/v0.55.0` or `content-clean`. Where this section says `content-clean`, read the branch that holds the tagged commit.

1. **Confirm lint and tests on the head.** The Dec 23 failure is fixed (`4c54b60`); on Dec 24 at `a9e1c1d`, lint reported 0 problems in 111 documents and the tests passed 20 of 20.
   **Check:** `node tools/lint.mjs` reports 0 problems and `node --test tools/*.test.mjs` passes 20 of 20. **Undo:** No change.
2. **In one commit:** replace `## Unreleased` with `## v0.55.0 - <date>` and the entries from [changelog.md](changelog.md); add the missing `CHANGES-LEGAL.md` entries (privacy 4.1, 6.2, and 6.5, terms 1.13 and 1.16, cookies 1.12, 3.2, and 3.3, accessibility 1.4, the AI use editions, security disclosure 1.7, and the Trin rename) and fix its top heading. Bring the "what changed" lines in privacy and terms up to their own editions.
   **Check:** The `check` workflow (lint, tests, diagrams, export, gitleaks) is green on that exact commit. **Undo:** Revert the commit.
3. **Step 3 (notify) is done, and the site step is ready to start** (step 4.1 and 4.2 done on site `dev`).
4. **Promote:** run `release-control.yml` on `main` with `action=promote`, `expected_main=349ad0728c31c6a65ca1335f0665f201c2a907ff` (if `main` hasn't moved), `target=<full SHA of the content-clean head>`, and `source_branch=content-clean`. The default `source_branch` is `dev`, which the corpus doesn't have.
   **Check:** `gh release view v0.55.0 --repo neon1llc/neon1-corpus` lists seven assets: `chat`, `site`, `knowledge`, `ai`, `portal`, `blog`, and `standards` `.bundle.json`, with the v0.55.0 entry as notes. `main` equals the tagged commit. **Undo:** `release-control` with `action=rollback` and `target=v0.54.1` publishes v0.54.1's files as a new patch (v0.55.1).
5. **Go straight to step 4.3** (promote the site).

`release.yml` pushes the tag before lint and export run. If the release run fails, a tag exists with no bundles; the site watch would still build from it, and Neo's refresh would skip it. Fix forward with a patch release.

### 2b. neon1-chat (Neo)

`release/next` is Neo's working line (no `dev`), 82 commits ahead of `main`. Its bundle is pinned to corpus commit `a9e1c1d`, which no tag holds, so it must be rebuilt from the tag. The project's runbook skips the judged eval unless Pradeep asks; the README requires it before a release that changes the prompt or corpus, and this one changes both. The eval now asks the dev budget meter (`neon1-dev-budgets-job`, aws-core `dev-guard/`) for room first and stops if it can't reach it.

1. **Rebuild the bundle from v0.55.0** on `release/next`: run the `refresh` workflow, or `node scripts/build-corpus.mjs` locally, so every revision in `app/corpus/manifest.json` reads `neon1-corpus v0.55.0`.
   **Check:** `npm run check:corpus` passes against v0.55.0. **Undo:** Revert the commit.
2. **Run the judged eval gate**, as the README requires before a release that changes the prompt or corpus: a `bedrock` run, then `npm run eval -- judge` and `npm run eval -- gate`. The newest recorded run is from 2026-11-23.
   **Check:** The gate passes; review every miss. **Undo:** No change.
3. **In one commit:** `## Unreleased` becomes `## v0.6.0 - <date>` (or v0.5.1, per D7) with the entries from [changelog.md](changelog.md) (the corpus line names v0.55.0), and `package.json` and `package-lock.json` read 0.6.0.
   **Check:** CI's "Check the release number" step passes. **Undo:** Revert.
4. **Merge `release/next` into `main` with `--no-ff`.** `deploy.yml` packages the function, applies `infra/`, verifies, and tags. It needs `neon1-cost-alerts` (step 1): without it the budget update fails mid-apply. The plan should show the budget, alert topic, subscription, and failure metric filter moving to `[0]` (they gained `count`), `PER_DAY` 60 to 70, and the budget 5 to 25, with nothing destroyed. Stop if it would destroy the alert subscription, which needs a fresh email confirmation.
   **Check:** `node scripts/verify-release.mjs https://neon1.tech/chat/api/health` (the deploy's own step) passes. `GET https://neon1.tech/chat/api/health` is 200 with the release commit and corpus digest. A request to the API domain without CloudFront's header is 403. Asked about cost, Neo gives no dollar figure and links the pricing page; booking links are `calendly.com/book-neon1/initial`; asked whether neon1 offers tutoring, it says yes, through Bright, not open yet. A `POST` to `/chat/api/chat` with `content-type: text/plain` is 415. Tag v0.6.0 exists. The `neon1-chat-prod` budget lists the email and `neon1-cost-alerts` subscribers. **Undo:** `release-control.yml` with `action=rollback`, `target=v0.5.0`. It keeps `infra/`, so the Node.js 24 runtime stays.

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
   **Check:** 18 moved, 4 changed in place (both Lambdas, the send policy's `ses:FromAddress` condition, the inbound bucket policy), **0 to add, replace, or destroy**. The project's runbook says 3; the send policy change (`6c89c61`) is the fourth. Stop if `aws_ses_receipt_rule.reply`, `aws_route53_record.reply_mx`, `aws_s3_bucket.inbound`, or either Lambda would be replaced. An empty state (everything to add) means the wrong state bucket. **Undo:** No change.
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

**Production needs these fixes.** v0.29.1 lets a handover step be accepted twice, can draft two final invoices or none (and one before every step is accepted), and records a repeated hand payment twice. All are fixed on `dev` from `db1bd960`, so promote that commit or a later one. A credit on v0.29.1 is also never billed again. That is the rule, not a defect.

### Before promotion

1. **Stripe dashboard (live mode), by hand:**
   - Widen the restricted key stored in `/1neon/prod/stripe/secret-key`: write on Checkout Sessions, PaymentIntents, SetupIntents, Customers, and PaymentMethods, and read on Charges. The new five-minute check lists Checkout Sessions and PaymentIntents for payments whose notice never came, and expires stale payment pages. Without these, saving a card or bank account fails, and the missed-payment check can't tell refunds or methods apart.
   - Add `setup_intent.succeeded`, `payment_intent.succeeded`, `payment_intent.processing`, and `payment_intent.payment_failed` to the endpoint for `https://neon1.tech/1NEON/api/billing/stripe`.
   - Turn on US bank account debits with mandates, for saved bank accounts.

   **Check:** Stripe lists the events on the endpoint. **Undo:** Remove them.
2. **Confirm the shared pieces exist:** `/neon1-notify/prod/reply_secret` (step 3), the 1NEON ceiling's reply-secret and `AdminDeleteUser` grants (step 1.3), and `neon1-cost-alerts` (step 1).
   **Check:** `aws ssm describe-parameters --parameter-filters Key=Name,Values=/neon1-notify/prod/reply_secret` returns it, without reading its value. **Undo:** No change.
3. **GitHub Packages:** `@neon1llc/credits` 0.5.0 (a runtime dependency of `apps/api`), `@neon1llc/tokens` 0.1.25, `@neon1llc/ui` 0.3.11, and `@neon1llc/portal` 0.1.3 must grant this repository read access, since every workflow now installs with `packages: read`.
   **Check:** `deploy.yml`'s gate job's `npm ci` passes. **Undo:** No change.
4. **On `dev`:** replace `## Unreleased` with `## v0.30.0 - <date>` and the entries from [changelog.md](changelog.md) (with the Trin and AI credit block only if D3 is yes), and run `npm run bump -- 0.30.0`.
   **Check:** `ci-secrets`, `ci-app`, and `ci-terraform`, plus the layout, walkthrough, and accessibility checks, are green on that exact commit. Commit `3874846f` (authored "Claude") is still in `dev`'s history; decide before promoting whether to rewrite it. **Undo:** Revert.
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
- Ten minutes after the deploy, the scheduled pass logs `missed` as `{"recorded":0,"waiting":0,"alerted":0}` with no `error` (`aws logs tail /aws/lambda/1neon-prod-api --since 15m --filter-pattern '"missed"'`). An `error` most likely means the Stripe key lacks a permission; a `recorded` above 0 is a payment production had missed.
- As a test client's admin, Settings shows Billing details; Pay opens Stripe's page with card and bank and no Link (don't pay).
- Delete a throwaway test organization and confirm its only member's sign-in account is gone.

Watch after, for 24 hours: `1neon-prod-table-reads`, `1neon-prod-outbox-age`, `1neon-prod-outbox-failed`, `1neon-prod-api-errors`, `api-throttles`, `http-5xx`, `trigger-errors`.

Known effects: the new lifecycle rule deletes bug-report screenshots older than 90 days on its first run. Every client's next approval needs a 2.6 signature. Help and FAQ pages mention Trin while it's off.

SSM: `/neon1-notify/prod/reply_secret` (new read; neon1-notify's, set by hand). `/1neon/prod/stripe/secret-key` and `/1neon/prod/stripe/webhook-secret` keep their names; the key's scopes widen (step 1). Unchanged: `/1neon/prod/turnstile/secret-key`, `/1neon/prod/origin_secret`, `/1neon/prod/google_client_secret`, `/1neon/prod/app_bucket_domain`, `/1neon/prod/api_domain`. New in the Lambda environment, by Terraform: `REPLY_DOMAIN`, `REPLY_SECRET_PARAM`, `PHONE_HOLD_KEY` (a generated secret, also in state), and empty `TRIN_*`, `CREDITS_TABLE`, `GATE_CLIENT_ID`, `BRIGHT_CLIENT_ID`. Removed: `NEO_MODEL`, `NEO_MONTHLY_USD`.

## 6. neon1-admin v0.1.0

Admin has no production stack: its only Terraform root is `infra/envs/dev` (admin-dev.neon1.tech), nothing deploys it automatically, and admin.neon1.tech shows the standby page. This step applies dev from the released commit and tags it.

1. **Create `/neon1-admin/dev/owner_subjects`** (String, a JSON list of the owner's Cognito `sub`) before planning. Missing, the plan fails; empty, the API answers 403 to everything. `scripts/test-user.sh` now adds test users' subjects to it, so remove any left over: each one has full owner access.
   **Check:** `aws ssm describe-parameters` lists it. **Undo:** Delete it.
2. **Plan and apply `infra/envs/dev`** as its README says (`cd lambda && npm ci`, then `terraform plan -var="expected_account_id=$ACCOUNT_ID" -out=tfplan`, then `apply tfplan`). The apply now also writes to us-east-2 (a new provider alias), so the profile needs EventBridge rights there.
   **Check:** No replacements or destroys. New: the account's external-access analyzer `neon1-external-access` (the one aws-core's `release/next` defers to), the EventBridge security rules in us-east-1 and us-east-2, and the notice routes. **Undo:** Re-apply the previous commit's tree.
3. **Run `scripts/deploy-dev.sh`.**
   **Check:** Without the cookie, `https://admin-dev.neon1.tech/` and `/api/summary` are 404 with HSTS, Permissions-Policy, and `noindex` headers. Signed in through `make dev-link SITE=admin` (neon1-site), `/api/summary`, `/api/notifications`, `/api/financials`, `/api/releases/live`, and `/api/releases/read` are 200 (403 `owner_required` means `owner_subjects` is wrong). The bell lists notices from notify's logs. About five minutes after a console sign-in, one Security notice appears. **Undo:** Upload the previous build; the bucket is versioned.
4. **Merge `dev` into `main`, rename `## v0.1.0 (unreleased)` to `## v0.1.0 - <date>`, and tag by hand:** `git tag -a v0.1.0 -m "v0.1.0: the owner console on admin-dev"`.

The checks now run on a self-hosted runner labelled `neon1-light`; without one they never start. A production stack exists only on the unmerged branch `feat/admin-prod`. It waits on step 1 (the GitHub roles' trust fingerprints and `dev-guard/` for the Budgets page) and step 3 (notify's table names), or its first watch run reports false role changes and failed log reads.

Known issue to fix before relying on its alerts: `ROUTINE_ACTOR` in `lambda/alerts.mjs` expects roles named `neon1-github-…`, but the deploy roles are `github-…`, so routine IAM changes from GitHub-run Terraform may page the owner. Security and watch pages go through `neon1-notify-dev`, whose recipient allowlist decides whether they arrive.

## 7. neon1-bright: not in this release

Bright has never run in production, and nothing in `main` of any repository creates it. Drafts exist: neon1-bright #14 (`infra/envs/prod`) and neon1-aws-core #22 (Bright at neon1.tech/bright, behind a switch). These gates are open in the repository:

- No under-13 consent method is chosen yet (`docs/counsel-items.md`, D-04); the code stores a guardian's click and email as verified.
- The guardian notice is a fixture (`bright-guardian-v2`) and must match the published privacy edition.
- Every item of `docs/safeguarding-checklist.md` (D-01 to D-23) is open, including the data inventory, vendor contracts, written security program, incident tabletop, and New York's 30-day known-minor deletion.
- The privacy edition that covers Bright (now 6.11) exists only on corpus release and working branches, and the app doesn't link to the privacy policy or terms.
- Erasure doesn't reach backups, `AUDIT#` rows, logs, or LiveKit.
- No MFA for tutor or guardian accounts; uploads aren't scanned for malware.
- Whether real digest and nudge emails about minors go to guardians (`DIGEST_DRY_RUN`, `ENGAGE_DRY_RUN`).
- Retention jobs share the API function's 10-second timeout.
- All 1,817 in-house practice items are marked draft and are served to learners.

If D4 is yes, the order is:

1. neon1-aws-core: a `credits-prod` stack (`neon1-credits-prod`); the boundary already allows `neon1-credits-*`.
2. Corpus v0.55.0 live (privacy 6.11).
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

## Differences from the project's runbook

Checked on Dec 24 against the project's `RUNBOOK.md` (revision of 12:47 UTC). Where the code says otherwise, the code is cited.

- **Step 1 branch:** it checks out `release/next-dec21`. Use `release/next-dec24`, which holds all of `dec21` plus `dev`. From `dec21`, `account/` would set the Bedrock budgets to $1 and $10 (`account/variables.tf`; live amounts $2 and $25 per `e457c6a`) and `github/` would drop the ledger, `AdminDeleteUser`, Neo dev, and budget meter grants.
- **Step 1 counts:** it expects `account` 2 add, 2 change; `site` 4 change; `github` 2 change. On `dec24`, `account/` also has `sso.tf` (11 Identity Center resources), `site/` adds two resources, and `github/` adds the Amplify production ceiling. Re-read the plans against `dec24`.
- **Amplify parameters:** neither runbook had them before Dec 24. `site/` reads them unconditionally, so they come first (step 1.1 here).
- **Neo version:** v0.5.1 there, v0.6.0 by the standard (D7). The site's `scripts/whats-new-notes.json` key follows whichever is chosen.
- **Judged eval:** skipped there unless asked; required by neon1-chat's README for this release.
- **Notify plan:** "3 change" there; the code gives 4.
- **Order:** there, Neo deploys before notify and the site. Neo's new answers link Knowledge Center pages that exist only after the site step, so for those minutes some links 404. Either order works if the gap is accepted.
- **Admin:** there, a PR from `dev` to `main` only; here, also the admin-dev apply (step 6), since admin-dev is what runs.
- **PRs:** that runbook opens and merges PRs on deploy day. That's Pradeep's step on the day, outside the branches-only rule for prepared work.

## Pending, not in this release

Open drafts and branches that this release doesn't include:

- neon1-aws-core #22 (Bright production edge); #18 and #9, whose changes are now on `release/next-dec24`.
- neon1-bright #14 (production stack), #15, #16, and two older drafts into `main`.
- neon1-1NEON #37, #38; neon1-admin #11; neon1-chat #32; neon1-site #8; notify and admin `ci/mac-runner-on-main`.
- neon1-corpus `integration/consent-dec21` (a draft measurement notice that overlaps the cookie text).
- neon1-site `fix/pdf-ua` (all 57 PDFs pass PDF/UA-1); it conflicts with today's `dev` in `CHANGELOG.md` and `docs/design/documents.md`.
- neon1-admin `feat/admin-prod` (a production stack, not applied).

## Not verified

This runbook comes from reading each branch, not from running anything. On Dec 24, live AWS couldn't be read from this session (the AWS connection needs a new sign-in), so whether the Amplify parameters, `neon1-cost-alerts`, and the reply secret exist live is unchecked. No plan, build, test suite, or CI status was checked, so each **Check** above is the first real test. In particular: the expected plans in steps 1.2, 3.3, 5.6, and 6.2 are read from the Terraform, not run; whether `neon1-cost-alerts` exists live is inferred from `release/next`'s changelog ("Applied") and `main`'s `edge-dev/` referencing it; and the site's behavior on an old `main` with the new corpus is inferred from the code.
