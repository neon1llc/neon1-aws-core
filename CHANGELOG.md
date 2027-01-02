# Changelog

neon1-aws-core (formerly neon1-aws-infrastructure) releases use `v0.MINOR.PATCH` until the first complete release, v1.0.0 (see neon1's [versioning standard](https://neon1.tech/knowledge/standards/versioning/)). Each release is tagged on the commit that was applied, once every stack's run has passed.

## Unreleased

- `site/`: bright's read-aloud recordings under `/bright/audio/` are served, on dev behind its sign-in and on neon1.tech.

## v0.21.2 - 2027-01-01

- `dev-guard/`: AI evals may spend $5 in January 2027, for full tests of Neo's answers. February goes back to $3.
- `dev-guard/`: a stop also pauses the alert service's hourly check on dev, and `make dev-guard-check` compares dev's timers as well as its roles.
- `github/`: dev's Neo may read its own keys from Parameter Store when it starts, so they can leave its settings.
- `github/`: dev's bright may read its sign-in client's secret from Parameter Store when it starts.
- `github/`: Neo's dev deploy role may read one more of dev Neo's own parameters, for its plan.

## v0.21.1 - 2027-01-02

- `github/`, `dev-guard/`: 1NEON, bright, and Neo no longer use AI credit, so none of their roles may touch its ledger, bright's may not read Stripe keys, and the free AI budget is no longer counted. The dev table and its rows stay.
- `edge-dev/`: the dev gate lets only 1NEON's Stripe webhook past without the cookie. bright's is gone with its AI credit.

## v0.21.0 - 2027-01-01

- `account/`: the daily backup and its copy to the backup account also take Terraform's state bucket, whose versioning is now set here, and the production tables of admin, Amplify, and the shared sign-up guard.
- `account/`: every five minutes, 1NEON, bright, Neo, admin, and the sign-in domain are asked whether they answer, and an alarm emails when one stops or the check does.
- `account/`: once a day, each product's settings in production are compared with its last apply, and what changed since is emailed by name, never with a value.
- `github/`: the plan role may read the settings of those two checks.
- `github/`: 1NEON's boundaries let its API invoke its own `1neon-<env>-worker`, list the people in its own pool, and take someone out of a sign-in group there.
- `github/`: bright's boundaries let it write rows in batches to its own table and invoke `1neon-<env>-erased`, the 1NEON function that ends a sign-in, and no other 1NEON function.
- `github/`: admin's dev deploy role may list the clients of admin's dev sign-in pool, which the AWS provider now asks for in a plan.
- `github/`: Neo's Terraform role may manage its own `neon1-chat-prod-*` schedules.
- `dev-guard/`: the spend estimate counts table indexes, and a request sent twice counts once.
- `dev-guard/`: the stop and the estimate cover the new functions of 1NEON and bright, 1NEON's audit copy, bright's upload scan, and the Azure copy, all in development. `make dev-guard-check` no longer takes a production role whose name only contains "-dev" for a development one.
- `dev-guard/`: what the guard watches ships with its code, because the lists no longer fit in the 4 KB of settings Lambda allows, and a test measures each function's settings the way Lambda does.
- `dashboards/`: a new stack draws CloudWatch dashboards for production, development, and cost and security. CI checks it and doesn't plan it.
- The AWS provider is 6.75.0 in every stack, and the workflows' AWS sign-in action is v6.3.3.
- The order for building an empty account is written out (`docs/runbooks/build-from-nothing.md`).

## v0.20.2 - 2027-01-01

- `github/`: the same ceiling and calls for production's after-report function.

## v0.20.1 - 2027-01-01

- `github/`: on dev, 1NEON's after-report function gets a permission ceiling of its own, and 1NEON's API may call it and bright's API.

## v0.20.0 - 2027-01-01

- Going back to a release is no longer stopped by a new advisory about the build tools: it warns and goes on (`scripts/audit.sh`). Any other deploy still stops, and every other check still applies.
- `site/`, `edge-dev/`: Neo's route passes on five more request headers. It is never cached, so nothing about caching changes.
- `github/`: bright, Neo, and dev Amplify may read their own `request_signs` setting.
- `site/`, `edge-dev/`: Neo's route passes the browser's name on, as 1NEON's does.
- `account/`: a new role that machines outside AWS may use is emailed, and the watch over the alert rules is a rule of its own. Both are kept simple enough for EventBridge, which refuses a complex rule only when it is made.
- `account/`: two alarms for too much bounced mail or too many spam complaints, long before AWS would pause sending, went live with v0.19.0 and were left off its list.
- The router tests run on the code CloudFront is sent, and stop any router at 9 KB, so an urgent fix still fits under its 10 KB limit.
- Going back is faster: `scripts/edge-functions.sh` saves the live CloudFront Functions before an apply and restores them with AWS alone.
- `account/`: an alert the uptime or cost function couldn't pass on is kept in a queue for 14 days. Changing an alert rule or where it sends is emailed, and removing a rule's target now is too (that call names the rule differently, so it was never matched). More sign-in changes are emailed: a password reset by an administrator, a changed sign-in address, and changed risk settings, groups, or attributes. So is a new role for machines outside AWS.
- `account/`: the hourly check that alerts can still go out now takes the road every alarm takes (the shared topic, the uptime function, then neon1-notify), so a break anywhere along it is noticed. neon1-notify's own schedule is turned off in the same release.

## v0.19.0 - 2026-12-31

- `account/`: a new role that an outside sign-in provider or anyone at all may use is emailed, as one for another AWS identity already is. So is a change to how people sign in to 1NEON and bright in production. An alarm emails when no backup has finished for more than a day.
- This page no longer says "Not applied" beside changes that went live with their release.
- `edge-dev/`, `dev-guard/`: development may spend $30 in January 2027, $15 of it on deploys. February goes back to $5 and $2.50.
- `site/`, `edge-dev/`: any of the site, 1NEON, Neo, and bright can be put under maintenance with no deploy: `scripts/maintenance.sh dev|prod PRODUCT on until=…` sends its pages to /maintenance/PRODUCT/ and answers its API with 503, and `off` opens it. Every router function now leaves comments out, to stay under CloudFront's 10 KB. Not applied.
- The daily live header check reads bright's pages too, and checks more of each policy.
- `dev-guard/`: AI evals may spend $5.54 in December 2026, for one full test of Neo's next version capped at $3. January goes back to $3.
- `LICENSE` is the exact license text, and `NOTICE` says what each license covers. No terms changed. Names and logos, and security reports, follow neon1's [shared pages](https://github.com/neon1llc/.github).
- `site/`, `edge-dev/`: `/knowledge/products/deploy-ops/` opens the DeployOps repository on GitHub, which is archived.
- `github/`: bright's and Amplify's functions may read the parameters their next releases name.
- `account/`: each rule behind the account's security emails has an alarm for an event it could not deliver, the alert key's policy follows AWS's guidance for EventBridge and encrypted topics, and the daily role's limits cover the topic's subscriptions and that key.
- `github/`: admin's, notify's, and neon1-verify's dev deploy roles may ask the function they just shipped for an answer, as production's may.
- `github/`: bright's uploads can be scanned for malware. The scan's role has its own permission ceiling, and bright's API may read a file's verdict and never write one.
- `github/`: neon1-site's deploy role leaves bright's files under `bright/` alone; bright's own release writes them.
- `account/`: lifting a lock on a stored record and changing the backup plan move from daily work to a `records-keeper` role, taken by name for an hour, with an email each time. Daily work also can't give a function a public address. New roles that other AWS identities may use, and changes to point-in-time recovery, are emailed.
- `github/`: neon1-verify's function role has a permission ceiling to attach, like the other products'.
- `github/`: development's function ceilings name only development's resources, and mail from development carries `[DEV]` in the sender's name. Applied December 29, 2026.
- `dev-guard/`: the stop covers the new dev deploy roles, and a paused job's alert no longer quotes the job. Applied December 29, 2026.
- The `deploy` workflow replaces `release`. Production takes two runs on `main`: one plans `site` and `dns` and prints an approval, and one applies exactly that plan and then tags the version. Before, the apply made its own plan that nobody had seen, and the tag came first.
- `github/`: the role that plans pull requests reads only the functions and distributions its own stacks make.
- `github/`: Neo gets a dev deploy role, and neon1-verify one for dev and one for production. Production's app roles and ceilings arrive with this release, now that `app_envs` names `prod`. Dev's are applied.
- `github/`: bright, admin, Amplify, and notify each get a deploy role for dev and one for production, so their workflows can deploy without the Mac. A role ships code, routes, and web files, and for all but admin also new functions, function permissions under a boundary, and in production schedules and alarms. Nothing it can do deletes data or changes sign-in, DNS, mail, or a bucket's rules. bright's and notify's functions get permission boundaries, as 1NEON's and Amplify's have. Apply before the releases of bright and notify that attach them. Dev's part was applied December 29, 2026.
- `account/`: the two functions that send alerts have an alarm of their own, emailed without them, and neon1-notify's production alarms may use the same topic.
- The daily check fails, so GitHub emails, when a stack in AWS differs from the code on main. Before, it only noted the difference in the run's summary.
- `site/`: bright's pages may connect to one LiveKit project, named in `bright_rooms_host`, and to none while rooms are off.
- `site/`, `edge-dev/`: Neo's route forwards the two cookies that say a browser proved an email address, for the human check's emailed code.
- `backup-account/`: a console sign-in is emailed too, with the address it came from. Applied December 29, 2026.
- `backup-account/`: a role opened by one Google Workspace account can restore a copy and read it, for an hour at a time, with no stored key. Each sign-in and restore is emailed. Applied December 29, 2026.
- `account/`: both alert topics share one encryption key, and one alarm watches every function for refused calls. The uptime topic's old key stays until the owner agrees to delete it.
- `account/`: the daily operator role works only in us-east-1 and us-east-2. Elsewhere it may tend Lambda@Edge log groups, look without changing anything, and reach Bedrock's US inference regions.
- `account/`: root in use, new users, keys, and sign-in sources, lost second factors, lifted boundaries, organization changes, and changes to the audit trail, its bucket, the state bucket, backups, keys, and the stop policies email the owner directly from topic `neon1-account-security`. The daily operator role can't switch the rules or the topic off. Each address confirms once by email.
- `site/`, `edge-dev/`: admin's own address may load the site's fonts, so its replay of a recorded visit draws in the page's font. No other origin is named. Apply `edge-dev/` for dev; `site/` goes with a production deploy.

## v0.18.0 - 2026-12-29

- `github/`: production 1NEON's and Neo's ceilings let them call neon1-verify's production function, for the human check. Neither uses it yet.
- `github/`: Amplify's production ceiling lets its functions call neon1-verify's production function, for **connect this browser**. Apply after neon1-verify's production stack and before Amplify's.
- `account/`, `edge-dev/`: development's spending has one definition, the cost category's `development` value, which the $15 budget leaves out and the `neon1-dev` budgets count. It now holds rented job machines and model calls made by hand or by a dev function, as well as the `Environment=dev` tag. About $6 of December 2026 moves. Applied.
- `dev-guard/`: dev deploys may spend $10 in December 2026. January goes back to $2.50, and December's $60 total stays.
- `github/`: Neo's production deploy role may set up the API's access log. Apply before Neo turns it on.
- `github/`: Amplify's production ceiling covers the visit analysis: the site's own request logs, its lists, evidence, pipeline, and the queue for a failed rebuild.
- `site/`, `edge-dev/`: the maintenance page and the dev sign-in keep their colors when a browser forces Dark Reader.
- `github/`: 1NEON's functions may read their own table's change stream, on dev and in production, and its Terraform role may connect that stream to 1NEON's own functions. Apply before the 1NEON release that copies its audit trail to a locked bucket.
- `credits-dev/`: AI credit entries over seven years old expire, once 1NEON has carried paid balances forward.
- `github/`: neon1-site's two deploy roles may read the site's own stylesheets, so a release can carry earlier ones for recorded visits.

## v0.17.0 - 2026-12-29

- CI applies `site` and `dns` only when a version is released: `release.yml`, started by hand on `main`, tags the changelog's newest version and starts the run that applies it. A push to `main` only plans, and a tag starts nothing. An old release can't be run again over a newer one. No Mac is needed, and the roles' trust doesn't change.
- `account/`: an alarm that goes off, clears, and goes off again within ten minutes sends every notice. The second one was dropped as a repeat.
- `account/`: bright production's table joins the daily backups, and the backup vault takes copies sent back from the backup account.
- `backup-account/`: its restore role may send a copy back to the main account's vault.
- `docs/runbooks/recovery-targets.md`: how long a restore from an AWS Backup took.
- `site/`, `edge-dev/`: /bright/live opens bright's walkthroughs. Apply it before the bright release that adds the page.
- `site/`, `edge-dev/`, `github/`: each large `main.tf` is split into files named for their purpose, with every block unchanged. Plans are the same as before.
- `credits-dev/`, `signup-guard-dev/`: they take the expected account like every other stack, so `make plan` works on them. It refused their missing variable before.
- CI plans every stack but `backup-account`, six more than before, with the read-only role. Apply `github/` before this reaches `main`, or those six plans are refused.
- `make test` fails when the two sign-up guard stacks differ by more than their environment.
- `github/`: the site's production deploy role can switch the live release store and no other edge store, and the dev deploy roles refuse Dependabot's branches, whose new action versions nobody has read yet. Dev Neo's permission ceiling allows one write to dev's credit ledger.
- `site/` and `edge-dev/`: the 1NEON API receives `origin`, `sec-fetch-site`, and the viewer's rough place in production as well as on dev, so its check on forms sent from another site works, and a sign-in notice can name a place. Neo's API receives `sec-fetch-site`.
- `account/`: another stack's alarm sent to the uptime topic is emailed under its own name. Before, any alarm but the API's said "neon1.tech is down".

## v0.16.0 - 2026-12-28

- `edge-dev/`: signed-out dev pages load `/shared/pause-banner.mjs` and any module in `/shared/ui/`, so settings open before sign-in and a new module there needs no change here.
- `dev-guard/`: the dev stop and the spend estimate cover every dev role, schedule, table, and function in the account, 18 roles more than before (Neo, the human check, Amplify's pipeline, admin's keys and lock). A listed role that no longer exists doesn't stop the rest from being stopped.
- `account/`: the monthly Bedrock limit's description says whom it stops and that the apps have their own caps.
- `account/`: the $15 account budget leaves development out. Spend tagged `Environment=dev` has its own value in the cost category and its own budget.
- `account/`, `dev-guard/`: the operator sign-in now steps into an ordinary role, `daily-operator`, with the same limits, so the monthly Bedrock stop and the dev spend stop reach daily work and not only `break-glass-admin`. That role can't detach the Bedrock stop, change its budget, or change `neon1-eval` or the role that attaches the stop, and can't rewrite the tools boundaries. `neon1-eval` trusts it. A stop now denies the admin user and the daily role even when a dev role refuses. A new user, `neon1-mac-jobs`, can write Tally's rows and metrics and read job machine state, for the Mac's unattended jobs. Alarms email when the operator sign-in has a day left, has lapsed, or has sent no count for three days. Apply `account` before `dev-guard`.
- `account/`: the look-only role can no longer list files in buckets, read queued messages, or read CloudFront's key-value stores.
- CI checks the live security headers every day and after each apply (`scripts/check-headers.sh`), audits the build tools, and limits every job in time. `make apply` writes the stack and commit to a local log.
- CI: a newer push to a pull request replaces its older checks. Pushes to main and manual runs are never cancelled.
- `dev-guard/`: the monthly total and its alert follow AWS's bill for dev once that is higher than the estimate, which counts six kinds of use and missed about a quarter of December's bill.
- `github/`: Amplify's production ceiling allows asking admin's gate function about owner requests. Apply once admin's production stack has passkey sign-in.
- `docs/runbooks/recovery-targets.md`: how soon each service should be back, how much data a failure could cost, and what the drills measured.
- `account/`: a failed backup or copy job emails the alert addresses. Apply by hand.
- `site/functions/`: with the standby switch off, standby.neon1.tech's not-found page loads its own styles instead of showing as plain text.
- `site/`, `edge-dev/`: bright's simulations run sandboxed with an origin of their own, framed or opened directly, so a script in one has no cookies, no storage, and no way to call 1NEON or bright as the person signed in. The dev gate passes their script files without its cookie, which a sandboxed page can't send.
- `site/`: bright at neon1.tech/bright, behind a `bright` switch that is off by default. Its API at `/bright/api/*` with its secret header and the standby guard, and its app and sims from `bright/` in the site bucket with `functions/bright-router.js` and their own headers, as on dev without the gate. `github/` lets the CI roles read bright's two production parameters by name.
- `access-logs/`: its own private bucket for log lines that show an attack, expiring after a year. The runbook copies them there, not to a bucket the dev role can read.
- Amplify's paths receive the cookie that counts how many codes one browser asked for, and its dev functions may queue failed summary rebuilds.
- `tally/`: an email when Tally has not reported for 12 hours.
- `site/`, `edge-dev/`: a bright address typed without its last slash goes to the page instead of the not-found page.
- `site/`: neon1.tech/bright shows a maintenance page with its window, a 503 on every address under it, until bright opens. /bright/signin/ is a read-only login that isn't open yet and sends nothing, and /maintenance/ lists scheduled work, with no line under a card's heading in any theme. `scripts/maintenance.sh` moves the window at once.
- `site/`: the maintenance page has text and a mark for the site, 1NEON, Neo, and admin. None of their paths are routed to it; dev shows each at /maintenance/<product>/.

## v0.15.0 - 2026-12-28

- `edge-dev/`: records two things dev already runs: the viewer's rough location for the 1NEON API, and Cloudflare's script for the bot check on Neo's chat.
- `site/functions/` and `edge-dev/`: the dev sign-in stands in the site's own bar, footer, and landing background, in the saved theme (`/shared/site-frame.js`). Apply `edge-dev/` after the site ships that file.
- `docs/runbooks/keep-attack-evidence.md`: the only place a log is kept past 90 days, expiring after a year.
- With the standby switch on in dev's store, the dev portal goes to standby-dev instead of production's screen. The switch for dev is in admin-dev.
- `backup-account/`: a second AWS account in neon1's organization that holds only backup copies, in a vault locked in governance mode. A service control policy stops it deleting copies, using its root, or making users and keys, and only the full administrator can assume into it. A $3 monthly budget emails. Applied.
- `tools/`: permission ceilings for the short-lived job machines, applied; CI plans the stack and reads its two parameters.
- 1NEON's permission limit allows deleting a sign-in account, so account deletion can finish.

- `site/` and `edge-dev/`: Amplify's collector receives the `neon1_privacy` cookie along with `amplify_consent`.
- `site/`: neon1.tech serves visitor monitoring at `/amplify/v1/*` from Amplify's production collector, with the viewer's location, network, and TLS fingerprint passed to it.
- `access-logs/`: CloudFront access logs for both production distributions, kept 90 days in a private bucket, without query strings or cookies.
- `github/`: a permission ceiling for Amplify's production roles, and the CI roles read its two edge parameters.
- `account/`: daily AWS Backup of 1NEON production's table and both document buckets, kept 35 days in a vault locked in governance mode, so no backup is deleted early. The daily operator role can't lift the lock. Each backup is copied to the backup account. On since December 28, 2026.
- `account/`: an outside check of the 1NEON API (`/1NEON/api/health`), alerting by email like the home page's. Apply by hand with the next release.
- `signup-guard-prod/`: the production table of who may not sign up, applied by hand before 1NEON.
- `github/`: CI may change the not-found function's settings, so the release can move it to Node 24 instead of stopping partway through `site/`. Apply `github/` before the merge.
- neon1.tech serves visit counting at `/amplify/v1/*`: only the consent and events routes, under the collector's own path, never cached, with the consent cookie, content type, and origin forwarded and a secret header added at the edge. Amplify prod functions get their own permissions boundary.
- `account/`: the daily operator role can no longer edit the dev-stop or Bedrock-ceiling policies, which are attached to identities with no boundary, or change the audit-trail bucket, and the look-only connector can no longer read CloudFront's configuration, which returns origin secrets.
- `catchall/`: the not-found page's links go to neon1.tech instead of back to itself.
- `dev-guard/`: a refusal alert the phone never got is sent on the next refusal, a cut-short weekly bill check can't lower the spend twice, and `make dev-guard-check` fails when it can't list the roles.
- `dev-guard/`: a spending meter with four monthly budgets: test replays $1.50, AI evals $3, free AI use $15, and dev deploys $2.50. Work asks for room first, and at a limit only that kind pauses; dev, production, and paid AI credit never do. An urgent deploy goes past the limit and still counts. The owner can add up to $10 a month in neon1-admin, each addition for a set time and signed with a passkey. `n1 budget` shows what's left. Free AI use alerts the phone at 80% and when it runs out. Applied.
- `dev-guard/`: `make dev-stop` saves which schedules are on before it pauses them, so `make dev-lift` restores them after a stop that failed partway. Applied.
- `dev-guard/` (new): a function estimates dev's spend from usage counts every five minutes and alerts the phone at $0.25, $0.50, and $1.00 in a day, and at the monthly limit. It never stops dev by itself; `make dev-stop` and `make dev-lift` do that by hand. Applied.
- December 2026's dev limit is $41, raised from $31 (`edge-dev/` budget and `dev-guard/`). Applied to dev.
- `edge-dev/`: the dev budget is $5 a month from January 2027 and $31 for December 2026, which had already spent $25.82. A second budget emails when a day passes $1.50. Applied to dev.
- `site/functions/`: `make dev-router` minifies dev.neon1.tech's function with esbuild (whitespace only, pinned in `package-lock.json`), from 10,225 to about 9,100 bytes of CloudFront's 10,240, and the build fails once it comes within 1 KB of the limit. `make test` installs it with `npm ci`.
- `edge-dev/`: Stripe's test-mode webhook reaches 1NEON dev. The dev gate lets one request through without the sign-in cookie: `POST /1NEON/api/billing/stripe`, exact path, which 1NEON accepts only with Stripe's signature. Every other unsigned request is still the not-found page. Production needs no change: its API path has no gate. Applied to dev.
- `github/`: CI roles read only the parameters they use: the main Terraform role names the five site-stack values instead of all of `/1neon/prod/` and `/neon1-chat/prod/` (which hold Stripe's keys), and neither CI role can read the dev gate's sign-in or session keys. The plan role is denied edge store key reads. The 1NEON and chat Terraform roles can no longer rewrite a function role's trust, grant invoke to anything but the AWS services they wire up, or make a function URL. Production 1NEON's permission ceiling names `-prod` buckets and `/1neon/prod/` parameters, so it no longer matches dev's. `scripts/test-iam-guards.py` checks each.
- `edge-dev/`: dev.neon1.tech serves visit counting at `/amplify/v1/consent` and `/amplify/v1/events`, behind the dev sign-in, from Amplify's dev collector. Applied to dev.
- `edge-dev/`: the config matches the live dev stack again: the two Lambdas run `nodejs24.x`, the bucket policy carries `DenyInsecureTransport`, the budget notifies the account cost-alert topic, and the existing `standby-dev` records are in state. `make plan STACK=edge-dev` shows no changes.
- `github/`: the infra and plan roles trust this repository by GitHub's immutable subject (owner and repository ID), like 1NEON and chat. GitHub switched `neon1-aws-core` to it at the rename, which the name-based trust did not match, so every CI role assumption failed until now. `infra_repo` and `infra_repo_previous` are gone. In-place update. Applied.
- `github/`: 1NEON dev's permission ceiling allows texts from its dedicated sender, read from `/1neon/dev/sms/sender_arn` (or `portal_dev_sms_sender_arn`). The plan role may read that one parameter. In-place update. Applied.
- `site-dev/` is now `edge-dev/` (state key `edge-dev/terraform.tfstate`, copied from `site-dev/`; resource names unchanged). Its plan matches the old stack's, no new differences. The plan role's state list follows. The old state object stays for now. Applied `github`.
- Repository renamed from `neon1-aws-infrastructure` to `neon1-aws-core`; the `github/` roles trust only the new name. README says what the repository holds and what moved to neon1-app-core. Applied.
- `github/`: the infra and plan roles trust the repository under both names during its rename to `neon1-aws-core`; the old name is then dropped. In-place updates only. Applied.
- `account/`: budget alerts also go through neon1-notify, because AWS's own budget emails never reached either inbox. Applied.
- `site/` and `site-dev/`: the site buckets refuse requests without TLS.
- `account/`: the Bedrock spend block also denies two-way streaming and `bedrock-mantle` inference, and both Bedrock budgets count every model AWS bills separately, not only Sonnet 4.6.
- `site-dev/`: fixed the CloudFront 503 after a dev sign-in step. The sign-in function ran out of a viewer request's five seconds, so it is now an origin-request function with 512 MB and 15 seconds. Passkeys now sign in on the same page, with 1NEON's steps: an email with a passkey offers it or a code. The hosted passkey page is no longer used (its address can't use `dev.neon1.tech` passkeys). Applied to dev.
- `github/`: 1NEON dev's permission ceiling also allows reading neon1-notify's dev reply secret, so the portal can sign the Reply-To on project messages. Applied. Production's ceiling allows its own reply secret, applied with this release.
- `site/` and `site-dev/`: `/contact` and `/contact/` redirect to the home page's contact form. Applied to dev.
- CI plans all six stacks on pull requests, manual runs, and a daily schedule, and its summary lists only resource addresses and actions. Main still applies only `site/` and `dns/`, and only when their plan has changes.
- `github/`: a read-only plan role, `github-neon1-infra-plan`, for branches and pull requests. It reads every stack and takes their lock files, and changes nothing. Applied.
- `site-dev/`: the dev sign-in asks for the email and code on neon1's own pages, so password managers can fill them, and draws them like 1NEON's. The emailed link finishes sign-in in the browser that asked. Applied to dev.
- `docs/runbooks/`: operator runbooks for the site and account stacks, and READMEs for `account/` and `catchall/`.
- `make check` runs Terraform tests; the first covers the expected-account check.
- `account/`: the $15 budget counts recurring spend only, now with its tax, and a new `neon1-one-time` budget emails in any month one-time fees (domain registration and renewal, upfront purchases) pass $1. Charges nobody has sorted yet count as recurring. Applied.

## v0.14.0 - 2026-11-25

- `account/`: an outside check of neon1.tech. A Route 53 health check asks the home page every 30 seconds, and a CloudWatch alarm emails when it fails three checks in a row or stops reporting. Apply by hand. The alert topic is encrypted with its own key. A small function turns each change into a short email through neon1-notify, saying the site is down or back up, with a link.
- `catchall/` (new): every other `neon1.tech` name, such as `test.neon1.tech`, shows the not-found page with a 404 through a wildcard record and its own distribution, instead of the browser's own error. Exact names are unchanged.
- `site/` and `site-dev/`: one error page. A server error from the site's files is the same page as a 503, `/1NEONx` shows the same 404 as any unknown address, and its link goes to `https://neon1.tech/`. Applied to dev.
- `site-dev/`: signed out, every dev address shows that page instead of bare text. Sign-in starts at a private link, `/__signin?k=<key>`, that no longer rotates in everyday use; without the key it's the same 404. It shows a neon1 sign-in card, and the Cognito pages use neon1's colors and mark. Applied to dev.
- `site/` and `site-dev/`: a missing file, dotfile, or sourcemap (`/.env`, `/x.js`, anything with a dot in its last segment) now returns the not-found page with a 404 instead of S3's XML error, which named the release folder and carried request IDs. An origin-response Lambda@Edge on the two S3 behaviors replaces every S3 client error, and the headers policies drop `Server`, `x-amz-version-id`, and `x-amz-server-side-encryption`. API errors pass through unchanged. Applied to dev.
- `github/`: the dev 1NEON boundary grants texts only when `portal_dev_sms_sender_arn` is set, and the CI plan no longer reads an SSM parameter for it. With no sender set, dev can send no texts, as before.

## v0.13.0 - 2026-11-17

- `site/`: `/feedback` serves the feedback page (`/feedback/index.html`), adding the trailing slash and keeping the query, as `/report-bug` does.

## v0.12.0 - 2026-11-16

- `site/`: the knowledge documents that moved to the Engagement shelf (services, pricing, process, capabilities, contact, publishing client work, and the service agreement) redirect from their old addresses, page and PDF, and the old services shelf address goes to the Engagement shelf.
- `site/`: `/report-bug` serves the report-a-bug page (`/report-bug/index.html`), adding the trailing slash and keeping the query, so `?from=` survives.

## v0.11.1 - 2026-11-16

- `account/`: account-wide guardrails no app stack owns. A CloudTrail trail records every management event in every region into `neon1-audit-trail`, a private bucket where each file is locked for a year (governance mode) and expires after 400 days. A $15 monthly budget covers the whole account, tagged or not, and cost anomaly emails now start at $5 instead of $100 and 40%. Created by hand on 2026-11-16 and imported here; applied by hand like `github/`.

## v0.11.0 - 2026-11-16

- The old releases address, /knowledge/releases/, goes to the releases page (/knowledge/company/releases/) instead of the Knowledge Center's front page. On dev and production.
- The 1NEON API origin (production and dev) gets the portal's secret header from `/1neon/<env>/origin_secret`, so the API can refuse anything that skips CloudFront. Apply 1NEON's Terraform first; it creates the parameter.
- The 1NEON API's own origin request policy forwards cookies, query strings, the headers the API reads, and CloudFront's viewer address, which CloudFront sets itself. Sign-up and contact limits and signature records now see the real visitor address.

## v0.10.0 - 2026-11-15

- 1NEON's Terraform role may manage API Gateway access-log delivery, so a change to the API's stage (the sign-up route's throttle) can apply. The 1NEON v0.13.0 deploy stopped there without it.
- The 1NEON boundaries (production and dev) let the portal send mail to @neon1.tech addresses. SES also checks a recipient's identity when it's verified in the account, so notifications to the operators were refused.
- Each release's changelog entry is published as its GitHub release notes.
- Cut wording that repeats a table, list, or linked page.

## v0.9.0 - 2026-11-15

- The 1NEON portal's content security policy lets Cloudflare Turnstile (`https://challenges.cloudflare.com`) load its script and frame, for the bot check on the portal's new sign-up form. On dev and production; the marketing site's policy is unchanged.

## v0.8.1 - 2026-11-15

- Shorter, plainer wording in the READMEs.

## v0.8.0 - 2026-11-13

- dev.neon1.tech sign-in: the secret link starts a sign-in at the 1NEON dev pool (auth-dev.neon1.tech), and only members of its new dev-access group get the cookie, after a passkey or email code. A Lambda@Edge function (`site/functions/dev-auth.mjs`) runs on `/__signin` and `/__auth` only; every other request is still checked by the CloudFront Function alone. The link key and the cookie key are now separate, so a new link no longer signs devices out.

## v0.7.0 - 2026-11-13

- `site-dev/`: dev.neon1.tech, a private copy of the site with its own bucket, distribution, release store, and a $5 dev budget alert. One CloudFront Function (`site/functions/dev-router.js`, built by `make dev-router` from the two live routers and `dev-gate.js`) serves nothing without a signed 30-day cookie from the sign-in link.
- `github/dev.tf`: dev deploy roles for neon1-site and neon1-1NEON (any branch, dev resources only) and the `neon1-boundary-1neon-dev` permission ceiling.
- The site router reads its release key from `RELEASE_KEY` (still "release"), so the dev router can point it at a branch preview. No change on neon1.tech.

## v0.6.0 - 2026-11-12

### Changed
- 1NEON's function boundary lets its API read Stripe's keys from SecureString parameters under /1neon/ (decrypted only through SSM) and set the retention date on locked copies of signed and billing records.

## v0.5.2 - 2026-11-12

### Fixed
- A knowledge center shelf's address trimmed back by hand, such as neon1.tech/knowledge/faq/, goes to that shelf on the knowledge center's front page instead of a bare storage error.

### Changed
- HTTP/2 only is now the settled setting for neon1.tech rather than a test.

## v0.5.1 - 2026-11-12

### Added
- The `_gh-neon1llc-o` record, so GitHub can verify that the neon1llc organization owns neon1.tech.

## v0.5.0 - 2026-11-12

### Added
- neon1.tech/blog/ serves its folder pages the way the knowledge center does: a folder path serves its index page, and a path without its final slash gets one.

## v0.4.1 - 2026-11-12

### Changed
- neon1.tech's CloudFront distribution serves HTTP/2 only (HTTP/3 off), as a test of whether HTTP/3 causes the occasional "network connection was lost" in DuckDuckGo on iPhone. Visitors see no difference; turning it back on is the same one line.

## v0.4.0 - 2026-11-11

### Added
- A release switch for neon1.tech: the `neon1-site-release` key value store names the live release folder, and the site router serves pages, scripts, and styles from `releases/<id>/`, so a deploy moves every visitor to a new release at once. Fonts, media, and `.well-known` stay shared at the bucket's top. With no release set, the top level serves as before.

### Changed
- The site deploy role may read and switch the live release; the Terraform role may manage and tag the release store.

## v0.3.0 - 2026-11-11

### Added
- DNSSEC: the zone's signing, turned on by hand, is imported into the dns stack, with alarms for a signing failure or a signing key that needs attention.
- MTA-STS in testing mode: the `_mta-sts` record, and mta-sts.neon1.tech on the site's distribution, serving only the policy file.

### Changed
- HSTS on the site and the portal carries the preload directive, so neon1.tech can join browsers' preload lists.
- The Terraform role may read DNSSEC signing and its KMS key, manage the dns stack's alarms, and change the `_mta-sts` record.

## v0.2.0 - 2026-11-11

### Added
- The dns stack, applied on each push to main: a dated SOA serial, CAA records that let only Amazon's CA issue certificates for neon1.tech, TLS reporting to dmarc@, and a BIMI record for the neon1 logo.
- The apex mail records (Google Workspace MX, SPF, DKIM, and DMARC), created by hand when Workspace went live, are now managed in that stack.

### Changed
- DMARC for neon1.tech and its subdomains moves from monitoring (`p=none`) to `p=quarantine`, so mail that fails authentication goes to spam instead of the inbox.
- The Terraform role may change the dns stack's record names and types, and its state.

### Removed
- The `autodiscover` record left from an Amazon WorkMail setup that was never used; mail is on Google Workspace.

## v0.1.0 - 2026-11-10

The first tagged release. These stacks had been applied from main without version numbers; this entry records what that release holds.

### Added
- The site stack: neon1.tech on S3 and CloudFront with its certificate, DNS in Route 53, the www redirect, the knowledge center's routes, and the /faqs redirect.
- The github stack: GitHub OIDC roles for each repository, and the permission boundaries that limit the roles 1NEON and neon1-chat create, including Bedrock model access for Neo and the portal.
- Checks before any change: formatting, validation, lint, misconfiguration, secret scanning, and a refusal to plan or apply against any account but the expected one.

## Before v0.1.0

These stacks were applied from main for about a week before releases were tagged. These pre-releases mark the points in that history where a meaningful piece landed, on the commits as they are on main. They were tagged on 2026-11-10; the dates below are when each one was applied.

### v0.1.0-alpha.9 - 2026-11-10
- 1NEON's functions may call Neo's model on Bedrock.

### v0.1.0-alpha.8 - 2026-11-09
- The knowledge center's folder pages and the /faqs redirect, and the chat may call Qwen3 Next.

### v0.1.0-alpha.7 - 2026-11-09
- A refusal to plan or apply against any other account, model and service access scoped to each stack, pinned check images, and branch rules on main.

### v0.1.0-alpha.6 - 2026-11-08
- Permission boundaries for the roles 1NEON and neon1-chat create, and 1NEON's toll-free number and texting.

### v0.1.0-alpha.5 - 2026-11-08
- neon1.tech/chat/api routed to the assistant, and a Terraform role for neon1-chat.

### v0.1.0-alpha.4 - 2026-11-07
- A real 404 page, a strict CSP and shared headers, and www redirected to the apex.

### v0.1.0-alpha.3 - 2026-11-06
- The 1NEON portal at /1NEON with edge routing, and its Terraform role scoped to what it needs.

### v0.1.0-alpha.2 - 2026-11-05
- GitHub OIDC roles, checks, and the Terraform pipeline.

### v0.1.0-alpha.1 - 2026-11-05
- The Terraform stack for the neon1.tech static site.
