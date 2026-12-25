# Next production release: changelog entries

Drafted 2026-12-23 and refreshed 2026-12-24 from each repository's release branch against `main`. Production is unchanged since Dec 23: no repository's `main` has moved. Each section gives the proposed version, the branch it comes from, and the entries for that repository's `CHANGELOG.md` under `## Unreleased`. At release, the heading becomes `## vX.Y.Z - YYYY-MM-DD` (neon1-site: no date on the heading line; neon1-notify: the apply date, since it has no version numbers).

The entries follow [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning 2.0.0](https://semver.org/), as neon1's [versioning standard](https://github.com/neon1llc/neon1-corpus/blob/main/corpus/standards/versioning.md) applies them: before v1.0.0, new capability or a breaking change bumps the minor number, and a release of polish, copy, and fixes is a patch however large. Where a repository's own `CHANGELOG.md` preamble narrows that rule, its rule is quoted and used.

Every entry was checked against the commits on its branch. Entries that later commits superseded were dropped, duplicates were merged, and user-facing commits without an entry got one. Each repository's own Unreleased section is longer and still holds superseded and duplicated lines (1NEON's has two Fixed headings, a repeated Search line, and the retired Workbench and Potentials lines), so these blocks are meant to replace those sections at release.

The [deploy runbook](runbook.md) says in what order these ship and what each needs first.

| Repository | From | Ahead of main (Dec 24) | Now | Proposed | Why |
|---|---|---|---|---|---|
| neon1-aws-core | `release/next-dec24` (merges `release/next`, `release/next-dec21`, and `dev`) | 48 | v0.14.0 | **v0.15.0** | New stacks (`credits-dev/`, `dev-guard/`, `edge-dev/` rename), Identity Center sign-ins, roles |
| neon1-corpus | `release/v0.55.0` at `17c5a89`, cut from `content-clean` (no `dev` branch) | 277 | v0.54.1 | **v0.55.0** | 17 new documents; 6 removed |
| neon1-chat (Neo) | `release/next` (no `dev` branch) | 82 | v0.5.0 | **v0.6.0** | New command and options; Neo stops giving price ranges |
| neon1-notify | `dev` | 36 | no versions | dated entry | The repository records each production apply by date |
| neon1-site | `dev` | 484 | v0.89.0 | **v0.90.0** | Settings, forms edited on their PDF pages, visit counting |
| neon1-1NEON | `dev`, candidate `15c34d00` (Dec 25), plus `fix/signup-guard-prod` | 1,190 | v0.29.1 | **v0.30.0** | Work and Plan views, saved payment methods, billing details, agreement 2.6 |
| neon1-admin | `dev` | 301 | no tags | **v0.1.0** | First tagged release; no production stack yet |
| neon1-bright | `dev` | 641 | no tags | **v0.1.0** | Not in this release; entries not refreshed |

The neon1 project's own release runbook names Neo **v0.5.1**. The standard gives v0.6.0: the release adds a command (`check:corpus`) and two options (`credits_table`, `env`), and Neo stops giving price ranges, which counts as breaking before v1.0.0. If v0.5.1 stands, the `neon1-chat@v0.5.1` key in neon1-site's `scripts/whats-new-notes.json` stays; with v0.6.0 it changes in the site release.

## neon1-aws-core: v0.15.0

Rule (preamble): "`v0.MINOR.PATCH` until the first complete release, v1.0.0. Each release is tagged on the commit that was applied, once every stack's run has passed."

`release/next-dec24` (Dec 24) is the one branch that holds everything: `release/next`'s 15 commits from Dec 9 (some applied by hand), `release/next-dec21`'s visit-counting route for production, and `dev`. `release/next-dec21` sets the Bedrock budgets back to $1 a day and $10 a month (live: $2 and $25), and lacks the Identity Center, ledger, and account-deletion grants, so it is not the branch to release from.

```markdown
## Unreleased

- `site/`: neon1.tech serves visit counting at `/amplify/v1/*`: only the consent and events routes, under the collector's own path, never cached, with the consent cookie, content type, and origin forwarded and a secret header added at the edge. Anything else under `/amplify` is the not-found page, and the standby switch answers 503. The site stack reads the collector's domain and header from neon1-amplify production's two parameters, so that stack and both parameters come first. Amplify prod functions get their own permissions boundary, and the main Terraform role may read those two parameters.
- `site/` and `catchall/`: the not-found page offers four ways on (Home, Knowledge Center, 1NEON, Contact), linked on the host that served it, so dev stays on dev.
- `site/`: a standby screen. `standby.neon1.tech` serves it, and a switch in the release store sends every neon1.tech address there (`scripts/standby.sh`). Off, `standby.neon1.tech` is the not-found page. `standby-dev.neon1.tech` does the same on dev behind the dev sign-in, which carries over with a one-minute pass.
- `site/`: `/contact` and `/contact/` redirect to the home page's contact form. Applied to dev.
- `site/` and `site-dev/`: the site buckets refuse requests without TLS.
- `account/`: budget alerts also go through neon1-notify, by the `neon1-cost-alerts` topic and a small function, because AWS's own budget emails never reached either inbox. Applied.
- `account/`: the Bedrock budgets are $2 a day and $25 a month, the amounts already live, so applying the account doesn't lower them. $25 is the one AI ceiling shared by Neo, Trin, bright, and evals. Past it, model calls from the admin user and the evaluation role are denied.
- `account/`: two ways in through IAM Identity Center that aren't root or the break-glass key: a look-only role for the AWS MCP connector (configuration, never client records, secrets, or logs) and an operator role for daily command-line work (everything but identity, account, and audit controls). Both belong to the `neon1-operators` group; its member is added by hand in the console.
- `account/`: the state bucket's TLS-only policy and the `Project` billing tag are written in Terraform. The account keeps its one external-access analyzer, which neon1-admin runs; an account allows only one.
- `account/` and `site/`: the uptime, cost-alert, and not-found Lambdas run on Node.js 24 (Lambda ends Node.js 22 support on 2027-05-30).
- `account/`: the Bedrock spend block also denies two-way streaming and `bedrock-mantle` inference, and both Bedrock budgets count every model AWS bills separately, not only Sonnet 4.6.
- `account/`: the $15 budget counts recurring spend only, now with its tax, and a new `neon1-one-time` budget emails in any month one-time fees (domain registration and renewal, upfront purchases) pass $1. Charges nobody has sorted yet count as recurring. Applied.
- `dev-guard/` (new): dev's spending guard. It estimates dev's spend every five minutes and alerts the phone at $0.25, $0.50, and $1.00 in a day and at the monthly amount ($5, $31 for December 2026). It never stops dev by itself; `make dev-stop` and `make dev-lift` do that by hand, and `dev-stop` saves which schedules were on so `dev-lift` restores them. Applied.
- `dev-guard/`: a spending meter with four monthly budgets: test replays $1.50, AI evals $3, free AI use $15, and dev deploys $2.50. Work asks for room first, and at a limit only that kind pauses; dev itself, production, and paid AI credit never do. An urgent deploy goes past the limit and still counts. The owner can add up to $10 a month in neon1-admin, each addition for a set time and signed with a passkey. `n1 budget` shows what's left. Free AI use alerts the phone at 80% and when it runs out. The site and 1NEON dev deploy roles may ask the meter. Applied.
- `edge-dev/`: the dev budget is $5 a month from January 2027 and $31 for December 2026, which had already spent $25.82. A second budget emails when a day passes $1.50. Applied to dev.
- `edge-dev/`: dev.neon1.tech's chat reads Neo's own dev copy (`/neon1-chat/dev/`), and the chat permission ceiling covers that copy's table and logs.
- `credits-dev/` (new): `neon1-credits-dev`, the AI credit ledger Bright, 1NEON, and the admin console share on dev. 1NEON dev's role reaches it, and both 1NEON ceilings allow reads and appends on the ledger tables. Applied to dev.
- `edge-dev/`: Bright at dev.neon1.tech/bright, behind the dev sign-in: its API and app paths, its own content security policy with its private materials bucket, sims framed only by Bright pages, pinned PhET sims under their own policy, camera and microphone for the room with LiveKit Cloud, the lesson previews, and Stripe's credit webhook through the gate. Applied to dev.
- `edge-dev/`: the keyed sign-in address also takes the 1NEON dev pool's machine challenge, so automation passes the gate without an email code. Dev only. Applied to dev.
- `edge-dev/`: Stripe's test-mode webhook reaches 1NEON dev. The dev gate lets one request through without the sign-in cookie: `POST /1NEON/api/billing/stripe`, exact path, which 1NEON accepts only with Stripe's signature. Every other unsigned request is still the not-found page. Production needs no change: its API path has no gate. Applied to dev.
- `edge-dev/`: dev.neon1.tech serves visit counting at `/amplify/v1/consent` and `/amplify/v1/events`, behind the dev sign-in, from Amplify's dev collector. Applied to dev.
- `edge-dev/`: the config matches the live dev stack again: the two Lambdas run `nodejs24.x`, the bucket policy carries `DenyInsecureTransport`, the budget notifies the account cost-alert topic, and the existing `standby-dev` records are in state.
- `github/`: both 1NEON permission ceilings may delete a sign-in account in their own pool, so deleting an organization can finish.
- `github/`: production 1NEON's permission ceiling allows reading neon1-notify's production reply secret, so project messages can carry a signed Reply-To. Apply `github` by hand with this release, before 1NEON.
- `github/`: 1NEON's permission ceilings allow Trin's answering and embedding models (Qwen3 Next 80B). Production uses them only once Trin is switched on there. Applied.
- `github/`: a permission ceiling for neon1-amplify's dev function roles. Applied.
- `github/`: CI roles read only the parameters they use: the main Terraform role names the site stack's values instead of all of `/1neon/prod/` and `/neon1-chat/prod/` (which hold Stripe's keys), and neither CI role can read the dev gate's sign-in or session keys. The plan role is denied edge store key reads. The 1NEON and chat Terraform roles can no longer rewrite a function role's trust, grant invoke to anything but the AWS services they wire up, or make a function URL. Production 1NEON's permission ceiling names `-prod` buckets and `/1neon/prod/` parameters. `scripts/test-iam-guards.py` checks each.
- `github/`: the infra and plan roles trust this repository by GitHub's immutable subject (owner and repository ID), like 1NEON and chat. GitHub switched `neon1-aws-core` to it at the rename, which the name-based trust did not match, so every CI role assumption failed until now. `infra_repo` and `infra_repo_previous` are gone. Applied.
- `github/`: 1NEON dev's permission ceiling allows texts from its dedicated sender, read from `/1neon/dev/sms/sender_arn` (or `portal_dev_sms_sender_arn`), and reading neon1-notify's dev reply secret, so the portal can sign the Reply-To on project messages. The plan role may read the sender parameter. Applied.
- `github/`: a read-only plan role, `github-neon1-infra-plan`, for branches and pull requests. It reads every stack and takes their lock files, and changes nothing. Applied.
- `catchall/`: unclaimed names send the site's Permissions-Policy.
- `site-dev/` is now `edge-dev/` (state key `edge-dev/terraform.tfstate`, copied from `site-dev/`; resource names unchanged). The plan role's state list follows. The old state object stays for now. Applied.
- `site-dev/`: the dev sign-in asks for the email and code on neon1's own pages, so password managers can fill them, and draws them like 1NEON's. Passkeys sign in on the same page, with 1NEON's steps. The emailed link finishes sign-in in the browser that asked. The CloudFront 503 after a sign-in step is fixed: the sign-in function is now an origin-request function with 512 MB and 15 seconds. Applied to dev.
- `site/functions/`: `make dev-router` minifies dev.neon1.tech's function with esbuild (whitespace only, pinned in `package-lock.json`), from 10,225 to about 9,100 bytes of CloudFront's 10,240, and the build fails once it comes within 1 KB of the limit. `make test` installs it with `npm ci`.
- Repository renamed from `neon1-aws-infrastructure` to `neon1-aws-core`; the `github/` roles trust only the new name. README says what the repository holds and what moved to neon1-app-core. Applied.
- CI plans six stacks (`account`, `catchall`, `dns`, `edge-dev`, `github`, `site`) on pull requests, manual runs, and a daily schedule, and its summary lists only resource addresses and actions. Main still applies only `site/` and `dns/`, and only when their plan has changes.
- `docs/runbooks/`: operator runbooks for the site and account stacks, and READMEs for `account/`, `catchall/`, and `dev-guard/`. `make check` runs Terraform tests, and `make test` runs dev-guard's function tests.
```

## neon1-corpus: v0.55.0

Rule (preamble): "a new document is a minor release, and a correction or clarification is a patch." The corpus has no `dev` branch; `content-clean` is the line neon1-site's dev build reads (`.dev-corpus-ref`). The neon1 project cut `release/v0.55.0` from it; at `164fb0c` (Dec 24, 7:51 PM ET) it holds both `content-clean` and `feat/signup-guard-privacy`, which the Dec 24 third release review confirmed, and its head is `17c5a89` (Dec 25, privacy 6.13). Lint and tests pass on the head (`a9e1c1d`) since `4c54b60`; the Dec 23 lint failure is fixed.

```markdown
## Unreleased

### Added
- bright (edition 1.7), neon1's place to learn and be tutored, in development and not open yet: free courses, tutoring with sessions, assignments, messages, and levels, what each skill level means, what a parent sees, and graded practice in five courses. Anyone 13 and up signs up, and a child under 13 joins through a parent's account, signing in with a code, a printed card, or a PIN. A parent can invite the child's other parent, by email or a one-use parent code, and from 13 can move the child to their own account. Nothing is timed, with no day streaks, points, or leaderboards. The name is written lowercase, like neon1, and the glossary names it.
- Ways to engage (edition 1.1): the five ways to work with neon1, from a quick fix to a project in parts, when to choose each, and where to start. Services and Contact point to it.
- Saga (edition 1.6): neon1's dated history from August 2024 to today, newest first, with every credential dated, bright, and the decision to keep neon1's design public. Where neon1 started is now part of it, and a new case study covers the free work before neon1.
- Three service guides: Custom software, Modernization, and General tech support.
- Eight guides for small offices: A security baseline for a small office, Stop fake invoices and payment changes, The first hour after something goes wrong, Stop others sending email as you, Own your domain, accounts, and records, When someone joins or leaves, Keep cloud bills from surprising you, and Using AI tools at work. Security readiness and Where neon1 learns from point to them.
- Blog: Turning on multi-factor authentication in a small office.
- 1NEON page help (edition 1.17): what each portal page and control does, from Home and All clients to the status report, closeout record, bell, archive, requests, constraints, incidents, billing details, and AI credit. The Project page opens with six task-led lines. The portal and Neo read it.
- Saved cards and bank accounts in 1NEON: a client admin can save one under a payment authorization. A quick fix needs one. Its price is held on a card when the finished fix is accepted, and its reviewed invoice is charged when issued, never for more than the quote plus approved extras and tax. Other invoices except deposits are charged three business days after issue unless paid another way, and an invoice taken off its automatic charge is due 15 days after issue. Nothing is charged while a Stripe payment page is still open for the invoice. Service agreement (edition 2.6), pricing (edition 1.18), projects, page help, and the FAQ.
- Billing details for payables teams: an admin can add a PO number, an accounts-payable address, and a tax ID under **Settings**. New invoices carry the PO number, the address gets a copy of each invoice and any voiding (a member's own address gets their usual notices instead), and only the organization's admins and neon1 see the tax ID.
- A quick fix that turns out bigger grows into a project in place, keeping its key, signed quote, hours, and history.
- Approval limits: a decision maker can let a sponsor, stakeholder, or tech contact approve changes and purchases up to a dollar amount.
- AI credit: one balance per account pays for Neo in 1NEON and bright's AI tools. Each adult account gets $0.75 of free credit a month while neon1's monthly free total lasts, and more is added on your 1NEON profile under **AI credit**, by bank or card at cost, refundable and never expiring. Neo shows about what a question costs before you ask, and **AI credit** lists every use with a running balance. How neon1 uses AI (edition 2.7), privacy, and the FAQ.
- Security disclosure (edition 1.7) adds Secure in the open: Kerckhoffs's principle, why publishing neon1's design is safe, and what stays secret.
- Document blocks from plain Markdown: steps, key figures, bar lists, right-aligned number columns, before-and-after bars, and `important` and `caution` callouts. The Markdown export carries section reading notes, so Neo keeps the signed agreement apart from the blank form.
- Fields the home page draws from its pages: service cards, product rows, contact steps and facts, the articles list, the other-work list, and each client case's figure, service, way of engaging, highlights, and the client's own approved words. The schema describes each.
- A drift check (`npm run drift`) finds sentences in neon1.tech, 1NEON, and Neo that copy the corpus by hand.

### Changed
- Less first person across 60 documents: "you" first, neon1 as the actor, and "I" only in About, the founding story, blog posts, and case-study role lines. How I price my work is now How neon1 prices its work, How I work with AI is How neon1 uses AI, and Where I learn from is Where neon1 learns from. Addresses are unchanged. The service agreement, privacy policy, terms, and cookie notice keep their wording for legal review.
- One assistant, Neo. On neon1.tech it answers about neon1 from public pages, reads every guide, blog post, and education product in full, links the page it answers from, and links the privacy policy and cookie notice rather than guessing at them (Neo's directives, edition 3.19). Inside 1NEON, Neo's **Project** tab answers about your organization's work and how to use 1NEON, and says where to look for what it doesn't read. The name Trin is gone. The 1NEON guide, FAQ, How neon1.tech works, How neon1 is built, How neon1 uses AI, privacy, terms, and the glossary say the same.
- Privacy and data policy (edition 6.13; this line was written from 6.9, and later editions add the business LinkedIn page among the profile links, blocked email addresses at sign-up with review requests kept one year, what keeps a free account longer, and which drafts aren't shown): bright, with children's and teens' information, who sees what, withdrawing consent and erasure, inactive learners, sign-in cards, PINs, and parent codes, a second parent and how a parent leaves, a teen's own account from 13 and who deletes a teen's data, and what an erasure keeps (the consent record, a note, and the security log). AI drafts about a child need the parent's choice at consent, and about a teen a linked parent's yes, which the teen can stop. Also visit counting on neon1.tech (on unless turned off, Yes or No for each kind, never with Global Privacy Control), what goes to Neo's model in 1NEON and its 120-day search index, chat (who reads messages, edit history up to 20 versions, moderation), saved cards and bank accounts, billing details, the bug report and feedback forms, replies to 1NEON by email, neon1's list of inquiries, records of who opened what, text and phone-alert contents with Pushover and LiveKit as providers, AI credit records, archive-first deletion, what deleting an account removes, the 30-day keyed mobile identifier, LinkedIn and website profile fields, and seven-year retention. **Download everything** holds the chat and billing details.
- Terms of use (edition 1.17): chat conduct and moderation, acceptance kept apart from payment, free accounts (two more editors and five viewers, the assistant, and signing, approving, and accepting after a fresh confirmation), neon1's access after the work, turning an account off and a read-only pause, the two automatic suspensions and how to ask to recommission, and a new bright section drafted for legal review: a child's own account from 13, a second parent, keeping a sign-in card or PIN like a key, and AI drafts about a learner under 18 only once a parent allows them.
- Cookie and browser storage notice (edition 3.6; this line was written from 3.5): visit counting with OK and Settings on the first visit, the shared `n1_look` choice and **Use here only**, Knowledge Center form drafts kept until **Start over** and the one-column choice, and every cookie and browser item bright keeps, with how long each lasts. Settings (theme, light or dark, size, motion) replaces the footer theme picker on neon1.tech.
- Service agreement (edition 2.6): delivery, acceptance, and payment are separate, with review after a recorded handover and silence never counting as acceptance. Deposits, invoice disputes, pauses, client delays, ending, confidentiality, and case-study and name choices with no default. The page also holds the blank agreement and partner responsibilities as sections.
- The 1NEON guide, page help, and FAQs match the portal: a project's views (Overview, Page, Updates, Work, Plan, NEON), Phases and Lanes, the built-in workflows including Quick list, the Custom software and Modernization templates, All clients with Clients and Settings (Pause 1NEON, Suspended and Off), free accounts (files up to 25 MB, Neo, inviting people), client request decisions, parallel parts, constraint blockers, incident reports, More menus, notifications, and ending on written notice after 14 days. Also: **Needs you** asks for the review of handed-over work, a client's bell keeps to what they act on, a delivered project ends with a closing email, a client sees no health until neon1 sets one, a requested change waits on neon1 until its effect on time and cost is written, and neon1 archives a project while work is under way.
- Invoices in 1NEON: they are listed on Files, show **Total**, **In dispute**, and **Balance due**, and only the balance can be overdue. An agreed dispute comes off as a credit in neon1's answer, and neon1 can delete an invoice while it is a draft.
- Services are the seven neon1 books calls for, named the same everywhere: Custom software, Workflow automation, Cloud, DevOps, and AI, Modernization, Networks, connected devices, and IoT, Security readiness and awareness, and General tech support. A project runs in four phases, Needs, Execute, Observe, and Normalize, in place of five steps, and larger work comes in parts. Pricing lists deposit, billing, invoices, and a saved card or bank account one by one.
- Working with neon1 answers "Do you tutor?": with bright, booked through a first call.
- About neon1 (edition 2.17) gathers the about pages and adds recent AI evaluation and operations work. The capability statement adds the UT Austin AI and machine learning program, and Contact (edition 1.22) carries the three steps from first call to the work.
- Case studies: client work first, each naming how it ran, its service, and two to four highlights. Approved figures return, rounded, with how they were measured, the shop case joins two systems (point-of-sale and order tracking), and the accounting firm owner's words appear as approved in writing. Where the business acts, the cases name neon1, not "I".
- How neon1 is built (edition 1.17), How neon1.tech works (edition 1.28), and Architecture decisions describe the home page as it is now, bright, neon1-aws-core and its `edge-dev/` stack, costs and limits without dollar amounts, and bug-report screenshots kept 90 days.
- Accessibility statement (edition 1.4) covers bright, says which pages still lack a skip link, and names the site's Motion setting.
- Forms open with who or what they are for, any number, and the date on one row. Signatures are per party, line first, and the signer's identity stays private. Intake and discovery ask about a business, team, or household and its providers.
- Where else to get help (edition 2.4) sorts its twelve options into three groups and names its sources. Six long summaries are shorter, so search shows them whole.
- Versioning and releases (edition 1.10): reworded copy and layout polish are patches, and a minor release before v1.0.0 needs new capability.

### Removed
- Knowledge Center cuts approved December 15, 2026. Each folds into a sibling: publishing client work into the working-with-neon1 questions, the first-call guide into Contact, the tool and architecture decision form into Decision review, security awareness into Security readiness and awareness, and the services agreement template and partner responsibilities sheet into the Service agreement.
- Mission and promise, The names, the glossary, Sources, the open-source shortlist, and the metric record leave the Knowledge Center and stay for Neo. The landing's about section and its `landing_about` field are gone.

### Fixed
- Booking links go to calendly.com/book-neon1/initial. The old link stopped working.
- On-site work reads "on site by arrangement" everywhere, no page names a place beyond the public registered address, and the early school case no longer names the school.
- Search descriptions run 50 to 160 characters, and the tax preparers post has a shorter title.
- A diagram that scrolls sideways can be reached and scrolled from the keyboard.
- The security guide's link to its own renamed section works.

### Security
- The release workflow's actions are pinned to full commit SHAs.
```

Legal editions in this release, from v0.54.1: privacy 3.9 to 6.13, terms 1.7 to 1.17, cookie notice 1.11 to 3.6, service agreement 2.3 to 2.6, accessibility 1.3 to 1.4. `CHANGES-LEGAL.md` doesn't record privacy 4.1, 6.2, and 6.5, terms 1.13 and 1.16, cookies 1.12, 3.2, and 3.3, accessibility 1.4, or several AI use editions, and none of its December entries says a lawyer reviewed it. The release ships them unreviewed; legal review is considered at or near v1.0.0. The "what changed" lines in privacy and terms are one edition behind.

## neon1-chat (Neo): v0.6.0

Rule (preamble): "`v0.MINOR.PATCH` until the first complete release, v1.0.0 … Corpus refreshes that change no code ship under the current release." The bundle is pinned to corpus `content-clean` commit `a9e1c1d`, which no tag holds; it is rebuilt from the corpus tag before release, and `vX.Y.Z` in the corpus line is that tag.

```markdown
## Unreleased

### Added
- `npm run check:corpus` compares Neo's bundled corpus with a neon1-corpus ref. CI fails when the bundle doesn't match the ref its manifest names, and shows, without failing, how it differs from the corpus's working branch.
- Spend metering: with `credits_table` set, each answered question adds a zero-charge `meter` line (tokens and cost, no visitor) to the shared credits ledger, so the admin's AI spend card shows Neo's exact share. A failed write never delays or changes the answer. Off by default; the function's role gets write-only access to that one table.

### Changed
- Neo gives no dollar figures, ranges, or rates for neon1's work. A cost question gets how a price is set, as the pricing page explains it, and what drives the cost; a request for a quote gets the proposal after the first call and a link to the pricing page.
- Neo is the assistant's only name. Questions about a visitor's own 1NEON work go to Neo's Project tab there, or to neon1. Asked about any other name for the assistant or that tab, Neo gives one fixed reply and repeats no other name.
- Asked whether neon1 offers tutoring, Neo says yes, through Bright, and that Bright isn't open to the public yet.
- Neo follows the seven services, the reworded case studies, agreements, privacy policy, publication form, and the 1NEON guide. Asked about setting up a computer, phone, or printer, Neo says general tech support covers it.
- Neo's rules no longer list the services or case-study titles; it names them from its sources, so a change there needs no change here.
- Neo says "first call" where it said "free call".
- The bundled corpus is rebuilt from neon1-corpus vX.Y.Z. Neo now reads every guide, blog post, and education product in full and links each document's own Knowledge Center or blog page on its title line. New to it: company history, ways to engage, Bright, the fuller service agreement, the custom software, modernization, and tech support guides, Neo's own page, and the corpus's current pricing and project wording. The total bound rises to 340,000 characters (about 283,000 now, some 71,000 tokens, at most about 1.1 cents a question), and the README's prompt size and cost match. The corpus names the infrastructure repository `neon1-aws-core`.
- The whole site may ask 70 questions a day, up from 60, and the Bedrock budget alert is $25 a month, up from $5, so a month stays under $25 at worst.
- Neo runs on Node.js 24 (Lambda ends Node.js 22 support on 2027-05-30), with the AWS SDK at 3.1179.0.
- The Bedrock budget alert also goes through neon1-notify, by the account's cost-alert topic.
- Eval: expectations follow the published hours, the first call, the current case study, the services, the renewed certification, and on-site work by arrangement with no place names, with new cases for the booking link, tutoring, Bright, how a project runs, and Neo's name. A run that calls a model takes room from the month's eval budget first and doesn't start without it. The gate rejects an incomplete run.
- Chore: a newer push replaces older queued checks on the same branch or pull request; releases and deploys are never cancelled.

### Fixed
- Booking links go to calendly.com/book-neon1/initial. The old link stopped working.
- The price check finds the pricing page under its new title.
- The weekly corpus refresh runs again: it pushes its branch and opens an issue linking to the pull request.

### Security
- Neo answers only requests sent as JSON; anything else gets a 415. Another site can make a visitor's browser send plain text without asking, but not JSON, so it can't use up that visitor's messages.
```

## neon1-notify: dated entry

Rule (dev preamble): "neon1-notify has no version numbers yet. Each prod apply is recorded here under the date it shipped; work on `dev` waits under Unreleased."

```markdown
## Unreleased

### Added
- Replies to 1NEON project messages arrive back in the project. Anyone on the project may reply; 1NEON checks the sender against the project.
- A notice marked `test` (a test organization's) is logged as a test and sent nowhere.

### Changed
- A reply counts only when its sender's domain passes DMARC. This applies to chat replies too, which used to need SPF or DKIM.
- Alert emails carry the neon1 mark, the same type as 1NEON's mail, and a button that names where it goes and fills the width on a phone. An email without its own HTML gets the default card.
- Push and text may name the person, the organization, and the kind of request or project, never an address, an amount, or anyone's words.
- The Lambdas and CI run on Node.js 24 (Lambda ends Node.js 22 support on 2027-05-30). CI runs on the self-hosted Mac runner, installs packages without their install scripts, and fails a push with a commit under another author's name. Dependabot proposes monthly updates against dev.
- Dev and prod share one Terraform module, and a deployment refuses to start without its private inputs: the account, domain, hosted zone, operator and allowed addresses, reply domain, 1NEON function, and the state bucket. Dev's Lambdas run on arm64; production's stay on x86_64.
- Dev notices go to the test inbox, and tagged addresses at approved Gmail inboxes are accepted.

### Security
- An emailed reply whose From line names more than one sender is dropped, since DMARC vouches for one address only.
- The inbound mail bucket accepts TLS connections only, on dev and prod.
- Mail may be sent only from the notify subdomain; the neon1.tech identities stay as recipients only.
- The mail parser's HTML parsing is patched (domutils 4.1.2, htmlparser2 12.0.0).
```

## neon1-site: v0.90.0

Rule (preamble): "A patch fixes, rewords, or polishes what exists (copy, layout, styling, UI states); a minor release needs a capability people didn't have before." The repository's own entry still says forms offer Save as PDF, Preview, and Blank PDF, which has been wrong since Dec 10; forms have one Download PDF button. The PDF accessibility fix (`fix/pdf-ua`) is not on `dev`. If visit counting stays off in production, drop its line and reword the `neon1-site@v0.90.0` note in `scripts/whats-new-notes.json`.

```markdown
## Unreleased

### Added
- Settings, a gear in the footer: theme (Sentinel, Matrix, and four new ones, Harbor, Ember, Dusk, and Ink, each with a light and a dark side), light, dark or system, two sizes (one for bars, menus, buttons, and Neo's button, one for what you read, each 50 to 150 percent), motion, and cookies. One choice applies on every neon1 site and portal, and "use these settings only on neon1.tech" keeps this site's own. A look or size chosen before carries over.
- Visit counting, with no third party involved, on unless a visitor chooses No: a notice with OK and Settings, and Yes or No for each kind of count, also under privacy settings at the foot of each page. A browser that sends Global Privacy Control is never counted. Counts go in batches, and a click on a booking link counts as a booking. Production shows it only while the `VISIT_COUNTING` repository variable is on.
- Knowledge Center forms and templates are written on the PDF's own pages: the letterhead, footers, and page breaks of the PDF, every word and line where the PDF prints it, on a phone too. The blank PDFs break where the screen does. Write on any of it, format it, and add or remove headings, fields, tables, rows, columns, and lists in each printed style (bullets, numbers, joined steps, and checklists, answers included); the pages reflow as you write, and long writing runs onto more lines or the next page instead of being cut off. A draft stays in the browser. Download PDF saves exactly those pages through the browser's own Save as PDF, so nothing leaves the device, and Start over clears the draft with a moment to undo. On a phone the pages fit the screen, a press brings them to print size and keeps that field in view, and One column shows large text instead.
- Example buttons show a filled-in example's pages in place of yours, with a way back. The separate example pages are gone, and their old addresses open the example PDF.
- The Sentinel first screen says "engineering for" and a word that turns through small businesses, teams, offices, teachers, students, parents, and families, ending on "you". Swipe, drag, or use the arrow keys to move it. It sits on a pool of dots that the moving words send waves through; a cursor or finger leaves a wake and a tap a ring. At "you" a line opens to say what you need, and Enter takes it to the contact form's message. Email, schedule, and portal sit in one row under it. With motion off, in the system or in Settings, the words and the dots hold still.
- A red pill at the bar's right end (a blue one in Matrix) switches the look: the old page fades into the new while waves run out from the middle of the screen. Reduced motion, and browsers without view transitions, change at once.
- Each service card opens with a small drawing of what you have (gray) and what the service adds (green), again above the title in the opened card. On a phone the seven cards are a wheel you spin with a finger, and the arrow under it unrolls the full list like a shade.
- Under services, "Start wherever you are": four situations, each drawn on a thin rail, with the usual first engagement linked to the new Ways to engage page. Contact links it too.
- Each client case leads with its result drawn to scale and its highlight facts, names how the engagement ran, and plays its drawing above the title when opened. Under the cases are a client's own words, approved in writing (`corpus:quote`), and an other work list of community education and the work before neon1 (`corpus:other-work`).
- An articles section lists five posts and guides chosen in the corpus (`landing_read`, `corpus:articles`), and contact opens with three numbered steps: first call, written proposal, and work in 1NEON (`corpus:steps`).
- 1NEON's five current screens sit in a row that loops both ways. A press, Enter, or the button between the arrows opens one across the whole page: swipe or arrow between them, double press or pinch to zoom, and Esc, Back, or close to leave.
- A Knowledge Center case study opens with its drawn result and ends with Read next cards that say why to open each one. The case shelf shows each case's headline result. Saga, neon1's history, is one timeline, newest first, under a strip of months drawn from its dated rows.
- Knowledge Center search finds an FAQ's questions and links to the section that answers, and its snippets skip buttons and blanks. On this page lists an FAQ's questions under their section. Every Knowledge Center and blog page ends with "Was this page helpful? Send feedback".
- On a Knowledge Center or blog page, Neo's first starting question is about that page.
- bright is a choice on the bug report and feedback pages.
- While 1NEON is paused, every page shows its notice and when it ends.
- A standby screen, served only on standby.neon1.tech while neon1.tech is on standby.
- Wide desktop screens read larger: from 1440px the text, spacing, and headings grow with the window, and from 1600px the content column widens to 80rem (`--wrap`). Phones, tablets, laptops, and the 1NEON screens are unchanged.
- `docs/design/motion.md`: 22 group-motion patterns with sources, browser support, and five phone studies.

### Changed
- The landing runs services, craft (`#craft`), products, articles, and contact. About moved to About neon1 in the Knowledge Center, with Pradeep's photo and links to Saga, the capability statement, how neon1 is built, how AI is used, and the state registration. Old `#work`, `#writing`, and `#why` links still land.
- Services follow the list neon1 books calls with: Custom software; Workflow automation; Cloud, DevOps, and AI; Modernization; Networks, connected devices, and IoT; Security readiness and awareness; and General tech support. The contact form's topics are the same seven.
- Service cards, case studies, products rows, articles, steps, and contact facts are written from neon1-corpus, and `make check` fails if they drift. A products row keeps the version already on the page.
- The Sentinel/Matrix switch left the bar. Themes are chosen in Settings, and the bar keeps light and dark. On a phone the menu button and the light/dark switch are one pair, the same height, pill, and border, and neither moves as the menu opens and closes. On a desktop the bar and logo grow with the window in the same steps as 1NEON and bright.
- The menu is a column of separate cards over an opaque scrim, in three groups with a thin accent line between them, swinging in from the top right and back out last card first. Less motion gives a short fade.
- The Matrix first screen is the wordmark and "1 is glad to be of service." only, centered in the room under the bar. Matrix headings elsewhere share one face.
- Contact is left aligned: ways to reach neon1 come first as ruled rows, with the facts beside them. It speaks to you: "Describe what you're working on", "Your message goes only to neon1's inbox".
- Knowledge Center cuts (corpus `redesign/kc`): some pages became sections of the pages they merged into, and others left the Knowledge Center (Neo still reads them). Every old address opens the section or page that took its place. Mission and promise, The names, and the glossary open on GitHub.
- Templates are built like forms. Printed documents carry the stacked dark green logo, and a document to read keeps Download PDF and Preview (was "Preview PDF").
- Pages load faster. The release build minifies each page's styles and scripts and joins them into fewer files (the home page went from 32 requests to 12, and its first download from about 173 KB to 132 KB). A small `css/first.css` paints each look's ground and the bar first, and stand-in fonts scaled to Figtree's and JetBrains Mono's widths show while they load.
- Cards share two depth steps and a lighter surface with 1NEON, and every corner comes from one shared scale (4, 8, and 12px and the pill). Icons and arrows sit on the text's x-height midline, and every arrow that opens or closes something is one short, bold arrow in two sizes. Tab icons have no dark square behind them, and dev.neon1.tech wears the dev mark.
- The chat window marks Neo as AI, so the tab without the mark reads as a person.
- bright is written in lowercase in links, labels, and notes.
- What's new keeps its newest seven days open and folds a long month's earlier days. A document counts as new only in its first week.
- `neon1-aws-infrastructure` is now `neon1-aws-core` in the deploy, release, and check scripts, the What's new source line, and the repository list.
- The shared stylesheet and settings modules come from the pinned `@neon1llc/tokens` 0.1.25 and `@neon1llc/ui` 0.3.11 (`tokens/package.json`, `scripts/tokens.sh`), and the site reads each theme only through their role tokens. A check fails if the copies here differ. No visible change.
- Chore: a newer push replaces older queued checks on a branch or pull request. Production deploys are never cancelled.

### Removed
- From the home page: the process and questions sections (now linked from contact), the Book a call button, and the Sentinel first screen's slogan (it stays on Matrix and in the footer).
- From the footer: the state registration link, the version number, and the LinkedIn link.
- The Matrix look's drawn cursors in text fields. Fields show the browser's own.
- The Inter font and one carpet texture, which no page loaded (about 170 KB).

### Fixed
- Booking links go to calendly.com/book-neon1/initial. The old link stopped working.
- The releases page and What's new list neon1-aws-core's releases again. They dropped out at the rename.
- Every page prints on white paper in readable colors, without the bar, the footer, the visit-counting notice, or shadows that some PDF viewers draw as gray blocks. A dark theme printed dark sheets, and the home page cut cards in two.
- On phones the page no longer jumps when the browser's toolbars hide or come back, and the first screen is centered above the bottom toolbar. In a form, the line being typed stays above the toolbar. Neo's button slides away while you scroll down or when it would cover a field, and comes back once the field moves away.
- On a slow connection the menu answers a tap as soon as its button shows, and a page no longer shows a bare light page or an unstyled bar first. Nothing on the home page changes once it has loaded.
- No page scrolls sideways at a large text size (175% and up) or at 400% zoom, and the footer stays inside its gutters. Opening Settings no longer shifts the page by a scrollbar's width.
- Touch targets hold at every size setting: the bar's switch and menu button, the pill, Neo's button, and the rain controls keep a 44px area. Neo's window controls, the 1NEON screens' dots, the help links, and the Knowledge Center's contents and shelf links are 44px on a phone or tablet; what's new, saga, and privacy settings are 24px. The skip link no longer peeks out.
- A screen reader's name for the chat button includes the count it shows past nine, and a screen reader no longer reads the landing's looping copy of the words, the 404 page's glitch copies, or the Knowledge Center's shelf counts. A long Neo answer opens at its first line. Leaving a form's example with the keyboard keeps your place. The focus ring sits 2px from the control, as in 1NEON and bright.
- Matrix in light mode no longer shows pale green text on a pale page, and its links and small labels are the dark green that reads on light. Matrix's rain controls have a backing and a visible edge. `make static` now fails on a stylesheet with an unpaired brace.
- Knowledge Center and blog pages start at one left edge, with or without On this page. On this page lands each section's title under the bar and marks the right section. A drawing that fits the text column stays beside the page index, Start here is two across on a tablet, and tables, card grids, and blog cards fit a phone.
- A one-page policy or read no longer spills onto a second PDF page, and a printed form's lines stay level and inside the margin.
- Forward to a link's entry returns to that section, even when Back was pressed mid-scroll. A page or look change that skips its fade no longer logs a browser error.
- The feedback page's lead names its four kinds, and the bug report page and the note when a form can't confirm it sent no longer speak in the first person. Both pages pick the page you came from in their Where list.
```

## neon1-1NEON: v0.30.0

Rule (preamble): "A patch fixes, rewords, or polishes what exists (copy, layout, styling, UI states)"; new capability is a minor release. This is what production gets from `infra/envs/prod` as written on `dev`. Neo's Project tab (formerly Trin) and AI credit ship switched off there (no `trin_model`, no `credits_table_*`), so their entries are in a second block, to add only if they are switched on. Sign-up blocking reaches production only once `fix/signup-guard-prod` (`9648b4ca`, `7ec4a132`), which names the production table, is merged into `dev`; the Dec 25 candidate `15c34d00` doesn't hold it yet.

```markdown
## Unreleased

### Security
- Signing out ends the session at once. A copied access cookie no longer works for up to 15 minutes after. Signing out also clears unsent chat drafts from the browser.
- A suspension or Off switch set by super stays when a client admin deactivates and re-invites the person. Replies by email are refused for an organization that is off, archived, or paused.
- Invoice drafts, and comments on them, stay with neon1. They no longer show in Updates, activity, the bell, or the history download. neon1's own account numbers stay out of notices, activity, and the download too.
- Someone with an approval limit can't approve a change or purchase whose dollar amount they set themselves. The API records who set each amount and leaves those to the decision maker.
- Once a client admin removes neon1's access, inviting neon1's address doesn't bring it back. Only Restore, with a fresh confirmation, does.
- Health and Archive are for a client's admins and neon1, not every editor. A client archives a project only before the work starts or after it closes; neon1 archives work under way. A client's change panel no longer shows neon1's planning fields.
- Editing a calendar event can only link it to a project in the same organization, as adding one already did.
- Deleting an organization also removes the sign-in accounts that belonged only to it. The deletion used to stall there.
- Opening a project, an item, an invoice, or the service agreement is recorded in the organization's access history, including sensitive projects and neon1's own reads. The organization's download keeps that history.
- Bug-report screenshots are deleted after 90 days.
- Reference codes are drawn without bias. Error text stays out of the logs, and AWS's own error messages are logged without email addresses.
- The API's web framework, Hono, is patched to 4.13.26.

### Added
- Sign-up refuses blocked, temporary, and malicious email addresses, and a refused person can ask neon1 to review it.
- **Work**, a project view that lists its work in sections, with state, labels, priority, assignee, dates, deliverable, part, and sub-item progress on each row. It has five layouts: List, Board (drag, or Alt and the arrows), Spreadsheet (edit in place), Calendar, and Timeline. The Timeline opens on today or the nearest bar. Filters, grouping, ordering, and shown properties stay in the address, so a link opens the same view. The old Board and Timeline addresses open Work on that layout.
- **Plan**, a project view of its deliverables and parts. Each deliverable shows its due date and "3 of 8 done". The current part is at the top with its days left, and Upcoming and Past are below. Overview shows the current part and the next deliverable. Clients read it; neon1 changes it.
- Work items take a priority, a start date, and labels. A project's labels can nest, and Manage labels renames, recolors, nests, and deletes them. Work statuses add Backlog and Cancelled. Cancelled work is never open, late, or counted as progress. Earlier items read as priority none with no labels.
- Sub-items, down five levels, with a count of how many are done. Relations: blocks, blocked by, relates to, and duplicate of, read from both items. A blocked item says what it waits on, and a constraint can block work. neon1 records estimated and logged hours on items, and they add up through parents to the option.
- Parts are time-boxed slices of work, like sprints, and can run side by side. Deliverables group a project's items with their progress. Only neon1 sets them, and the API refuses with a reason the form shows.
- An item opens in its own panel with its own address (`#item-<id>`), which links from Home, the calendar, the bell, and emails. Status, owner, and due date save as they change. A write that loses to someone else's save says so and shows the latest.
- Request triage, as Work's first tab: accept, snooze to a day, decline with a reason, or mark a duplicate. neon1 and the project's decision maker can decide (the client's admins when no decision maker is named). The person who asked reads the decision.
- Saved views (a filter, grouping, and sort): personal, or shared with everyone on a project as read-only tabs.
- neon1 can archive done or cancelled work. It stays in the project and its export, and comes back on restore.
- **Move to project** and **Duplicate to project**, from an item's menu or a board card's.
  - A move keeps the item's id, comments, files, and history, takes its sub-items along, and carries its labels by name.
  - A copy gets new ids, starts as to do, and has no hours, comments, or files.
  - Both are written in each project's activity. Editors, admins, and neon1 can use them; viewers can't.
- Search (Ctrl or ⌘ K) finds work items, including by their details, as well as people and files, grouped by type. On an open item or project it also runs actions:
  - Assign to me, Set status, Set due date, Set priority
  - Move to project, Duplicate to project
  - Log hours (neon1), New work item
  - going to Work, Plan, or Overview
  
  Readers see only the ways around.
- Home's Needs you leads with **Assigned to you**: your late work and work due within a week, soonest first.
  - On business days, one email names what is overdue or due tomorrow. It's on by default; turn it off under Work due in Notifications.
  - Work assigned to you is announced in the bell and by email. Assigning yourself sends nothing.
- Needs you also asks:
  - the client's decision maker to review handed-over work, until the review date
  - neon1 to price a change nobody has priced yet, to answer an open invoice dispute, and to post an update when work in Execute has gone 14 days without one
  
  A change that now carries a time or cost to approve tells the decision maker at once.
- neon1's own people can be assigned work in client organizations.
- Anyone on a project, viewers too, can report an incident.
- Each project has six views: Overview, Work, Plan, NEON, Page, and Updates. A project opens on Overview, then on the view you used last. Overview reads in this order:
  1. next step
  2. plan
  3. due dates
  4. summary
  5. the approved option
  6. kickoff
- The NEON path leads every project: Needs, Execute, Observe, and Normalize in one row, with the current phase lit, how long it's been there, and each phase's progress.
- Kickoff, on Overview once an option is approved, lists what's still to settle before the work is under way. It ends once hours are logged.
- Risks, under Execute, have likelihood, impact, the response, an owner, and a next review date. They show on the calendar and in `risks.csv`.
- **Status report** and **Closeout record**. Each is one page to print or download as Word.
- A change that moves the agreed time or cost waits for the decision maker's initials before it can be done. The decision maker can let a sponsor, stakeholder, or tech contact approve changes and purchases up to a dollar limit.
- Care hours: a care plan can carry the hours it includes each month, shown against the hours logged.
- Who owns what names who holds each system. Closing a project with systems nobody owns gives a warning.
- Workflows: Core, Established, Full, and Quick list come with 1NEON and are read-only. Duplicate one in Settings to make your own lanes under the four phases. You can choose a default workflow, one per project type, or one per project. Lanes an organization had already changed are kept as a workflow of its own, called Custom.
- Blueprints set what a project of each type starts with in each workflow: starter questions, measures, checks, handover steps, people and roles, and a default target date. Boards switch between Phases and Lanes.
- Project types follow neon1's seven services, plus Blank. New templates cover Custom software (APP) and Modernization (MOD). Earlier projects keep their type.
- New project is one screen. It starts with the kind of project, then asks for a name, a sentence, and a target date. Quick fix is one of the kinds.
- A quick fix that turns out bigger can grow into a project (neon1 only, until the fix is accepted). It keeps its key, quote, signature, hours, and history, and the signed quote holds until the client approves revised terms.
- Hours near an estimate's high end say so. From 80% there's a line and an amber bar on Hours and the status report, and red at the end. neon1 and the decision maker are told once.
- Hours can be logged at no charge (defect, warranty, or goodwill). Billing lists approved changes that aren't in the price yet.
- A measure's target can be a limit (at most or at least). A reading can carry an earlier date. Work moved to a later part still counts on the part it left, as carried forward.
- Sensitive-data flags (personal, health, payment card) can be set from a project's Edit, and changes show in activity. A password or key typed into details or a comment brings a warning.
- Delivery and review:
  - neon1 records the handover. That asks the client to review within 10 business days and starts the 30-day defect period.
  - neon1 also records when it's waiting on the client, a pause, and an ending. Each is emailed.
  - Ending on written notice needs the notice date and the 14 days to have passed.
  - Acceptance is still only the client's signature, never silence.
- When a project closes, the client's people get one email instead of the lane-move notice. It thanks them, lists what was delivered, links the project, and asks for a Google review. Reopening a project sends nothing.
- **Updates**, a project's conversation. Messages, status updates, comments on its items, and changes appear in one stream. Everyone else gets each message by email and can answer by replying, only from their own address and only while still in the organization.
- Shared pages that several people write at once. In a page:
  - **Make a to-do** turns a line into a task, shown as a live chip.
  - **Add call notes** starts a call's notes.
  - `#` links an item.
  
  **Save to Files** keeps one file per page, updated in place.
- **Save a card or bank account** (service agreement 2.6). An admin saves one under Settings through Stripe.
  - **Quick fix:** accepting it holds the price on the card. The reviewed invoice is charged when issued, up to the quote plus what was agreed in writing.
  - **Other invoices** (not deposits) are charged three business days after they're issued. No overdue reminder goes while that charge is still to come.
  - **Pay another way** before then makes the invoice due 15 days from issue.
  - A disputed amount is never charged, and a failed charge is tried once more. neon1 can charge what's left when a charge, a dispute, or a failed bank transfer took only part.
- **Billing details** in Settings, for an organization's admins:
  - a PO number shown on new invoices
  - an accounts-payable address that gets a copy of each issued and voided invoice, saying when a saved card or account will be charged
  - a tax ID that only admins and neon1 see
- A client can dispute part of an issued invoice, with the amount and why. Admins, editors, and the decision maker can do this. The undisputed amount stays due, and one reminder goes the business day after it's due. neon1's answer can agree to part or all of it, which issues a credit in the same step, so only the rest is charged.
- neon1 can delete a draft invoice from the project's Invoices.
- A fixed-price option can state what's due if it ends early. New options state a 30% deposit unless another share is agreed.
- Suspensions: super can suspend an organization or one person, with a message. A suspended person can still sign in, read, edit their profile, and use chat (unless suspended for abuse). They can ask to be recommissioned, with a reason.
  - An organization nobody opens for 60 days is suspended after emails at 30, 45, and 53 days.
  - A third automatic chat mute in 30 days suspends for abuse.
- Access can be **Off** as well as Suspended, for an organization or one person. Either can end on a date.
- Super's **All clients** has three pages:
  - **Projects** (with Show test for test organizations)
  - **Clients**: every organization with alert counts, kind, tags, access, people, and last active. It has filters, search inside every organization, actions on many rows at once, each person's activity, and New organization.
  - **Settings**: **Pause 1NEON** (read only for everyone but neon1, with a message, also shown on neon1.tech from `/1NEON/api/status`), free sign-up, and every timer, each linked to where it's stated.
- Delete and Reset archive first. super can restore until the purge date: up to 30 days for a real organization, and up to 90 days for a test organization. A legal hold stops both. An Archived list shows what can still be restored, after a fresh confirmation. Signed and billed records still go to the locked store.
- super can make a client a free account (it keeps its work and client ID) and promote it back.
- A free account's admin can sign the service agreement. After confirming it's them, the decision maker can approve an option, initial a change, agree to a purchase, and accept a handover.
  - Its admin can invite up to two editors and five viewers.
  - Files can be up to 25 MB each, and the account shows how much room is used.
- Once every project is closed or archived, a client admin can remove neon1's access from People, and give it back. Both changes are recorded.
- Invitations can carry each person's name, title, and access.
- **Download everything** adds the organization's chat with neon1 (`chat.csv`) and its billing details. Private messages between someone else and neon1 stay out.
- Home is a grid of cards you arrange:
  - Hold a card to move it, and drag an edge to resize it. Sizes snap to each card's presets, which differ on a phone.
  - **View** shows or hides cards and counts what hidden cards hold, by urgency. **Tidy up** and **Reset** sit under View.
  - Home starts with Needs you, Coming up, and Project updates. Overdue and blocked, Projects by layer, Shortcuts, and the old Insights charts wait under View.
- Zoom on every board (pinch, Ctrl or Cmd with the wheel, or a percent menu with Fit). The Projects board has the list's search, phase, and health filters, and both lists filter by health.
- **Settings**, a gear in the menu and on the sign-in bar, sets:
  - the theme: Sentinel, Matrix, Harbor, Ember, Dusk, or Ink, each with a light and a dark side
  - light, dark, or system
  - size, with Controls and Content set apart, each from 50 to 150%
  - motion
  
  The choice is shared with neon1.tech. **Use here only** keeps 1NEON's own.
- Your profile takes LinkedIn, a business LinkedIn page, and a website. Organization settings take a LinkedIn company page.
- Notifications open the exact thing they're about and are tagged by kind. Opening one marks only that one read, and Mark all read clears the rest.
- The calendar's month has a key that names each mark.
- The demo's Harborline shows a project in care with its closeout record and care hours, an open risk, a change waiting on approval, and a plan. The walkthroughs show Plan, Updates, Kickoff, and the closeout record.
- Chore: CI adds checks for:
  - layout: every screen, role, window, look, and size, including pressing every control, baseline pictures, chaos, sweeps, print, first load, motion, corner radii, rendered arrow ink, and matching controls in a row
  - keyboard and screen-reader journeys
  - a first-download size budget, a theme lint, the tokens the site serves, and that every pushed commit carries the owner's name
  
  Also added: a scripted restore drill for the dev table and documents bucket (`docs/restore.md`), case replays (`docs/cases/`), and MATRIS, Inc., a dev client that holds every portal state.

### Changed
- **Service agreement edition 2.6** combines 2.4 to 2.6:
  - Payment follows the billing schedule and never depends on recorded acceptance.
  - Deposits are due before work begins.
  - Review takes 10 business days, and client delays are covered.
  - Work can pause over an overdue amount after 7 days and 2 business days' notice.
  - Either side can end for a delay on 14 days' notice.
  - One confidentiality clause, and clearer limits and law.
  - Saved cards and bank accounts.
  
  Approvals under earlier editions keep those terms, and the next approval needs a 2.6 signature. Signing records the organization's legal name, mailing address, and the signer's authority, and each signature can be downloaded with its exact text. Invoices are billed to that legal name and address.
- Terms of use, privacy policy, and cookie notice are updated December 24, 2026, from neon1's corpus. They add:
  - bright and AI credit, including a child's sign-in cards, PINs, and parent codes, a parent inviting the other parent, a parent leaving, and a parent, not the teen, allowing AI drafts for a teen
  - saved cards and bank accounts, and billing details
  - suspensions
  - archive before deletion
  - the shared Settings record
  - the bug-report and feedback forms, replies by email, and the record of who opened what
  
  New free accounts accept terms dated 2026-12-24, and sign-up states you're 18 or older.
- Approving an option, a change, or a purchase, accepting a handover step, and signing the agreement need a confirmation from the last 10 minutes. An emailed code works for these. Whoever approves an option is added to the project's people.
- A signature needs the last name and the first name or its initial. When a decision maker is deactivated, their approvals pass to the admins.
- Business days skip US federal holidays. Nothing falls late while a project is paused or after it ends, and an ended project takes no new work.
- One lateness rule counts overdue work everywhere. A project with late work never reads On track. A client sees no health until neon1 has assessed it.
- The inactivity clock holds while a project is paused, a care plan is open, or an invoice is unpaid. It counts any person's activity, not only sign-ins.
- Milestones are now deliverables. Existing ones move over with their dates and sub-items, and the old milestone is archived. Execute shows a task count that opens Work.
- Closing a project cancels its unused template items, and reopening restores them. An archived or ended project asks for nothing and reads only.
- A client chooses a project's workflow only while it's in Needs. After that, only neon1 changes it.
- One set of words: **phase** for Needs, Execute, Observe, and Normalize; **lane** for a board column; **health** for how a project stands. Phases read as words, with no letter badges. Normalize reads as "the normal way you work". bright is written in lowercase.
- Project lists say whose move each project is and who owns it, and put off track, at risk, and late first. A late date reads the same everywhere ("Dec 13 · 3d late").
- All clients opens as a list. The stage board is the Board view of Projects. Potentials is the Free filter in Clients, and its old address opens it. Contact neon1 is no longer in super's menu.
- Files lists every issued invoice, unpaid first. A change waiting for approval shows its whole description.
- An invoice shows its total, what's in dispute, and the balance due from one calculation. Only the balance can be overdue, and a credit alone doesn't make an invoice read partly paid. A credit's notice and email say what it takes off, with no due date.
- Stripe's payment page for an invoice or a saved method offers card and bank only, without Link.
- The bell keeps a client to what they'd act on: becoming a client and signing the agreement are one welcome, options wait for the proposal that issues them, logged time stays on the project, and a paid invoice is said once. A run of lane moves is one notice. Someone who just joined has nothing unread from before.
- Help, FAQs, the tour, and Neo's guide come from neon1's corpus, so the portal and neon1.tech say the same thing. Neo in 1NEON is the public Neo.
- Emails use one layout: a sans headline, one figure, the quote before the facts, and one line of small print. Dates are written out, and one line opens Notifications. Budget alerts also reach the inbox through neon1-notify.
- The proposal, quote, invoice, status report, closeout record, and Word files share one white sheet with a running footer and one toolbar. Pages print on the theme's light side, and Home prints every card whole.
- One pattern for each job across the portal:
  - two control heights (44px on touch)
  - corners from one scale
  - one segmented switch
  - one card head
  - one close button
  - one row pattern for lists
  - round action buttons that open to their name
  - one short, bold arrow for every disclosure
  
  On a desktop with a mouse, the bar, menu, rail, and page column grow with the window. Page titles drop the "> " prefix, and each project view names itself in the browser tab.
- The menu's rows scroll between the 1NEON and neon1 rows. Up, Down, Home, and End move through them. Your profile sits above the line at the foot. The Sentinel and Matrix switch is gone (themes are in Settings), and the light and dark switch stays.
- On phones: the tab bar only (the Mini rail starts at tablet width), one Menu button, the page name on one line, filters that wrap instead of scrolling sideways, and menus and lists that end on screen above the tab bar or keyboard.
- 1NEON loads faster. Sign-in and the frame download about 25% less CSS, and Home's reads start beside the organization's. Home waits in place with still cards instead of a blank page. Loading words and bars wait 400ms, so a quick load doesn't flash them, and Neo's launcher waits for the portal instead of jumping across.
- The API runs on Node.js 24 (AWS ends Node.js 22 on Lambda on 2027-05-30).

### Removed
- The signed-in Neo, with its plans, tours, and model setting. It was off in production.
- The round start and done button under each Board card. Drag the card, or open it and set its status.
- The Matrix look's green block caret in text fields.
- The four layers in the menu and rail. Old layer addresses open Projects filtered to that layer.

### Fixed
- Production v0.29.1 has these today, so it needs them. A handover step can't be accepted twice, two acceptances at once make exactly one final-invoice draft, and the draft waits until every step is accepted. A hand payment sent twice is recorded once.
- The outbox is no longer read whole on every write and every minute. That had cost millions of read units a night once a backlog built up. The worker now delivers up to 200 due rows a pass, eight at a time.
- Every Stripe call names the API version it was tested on, so a Stripe account upgrade can't break Pay again.
- An invoice bills exactly the hours in its draft, and voiding it frees them. A credit that covers what's left settles the invoice, and voiding that credit opens the invoice again. An invoice taken off its automatic charge is due on the agreement's terms.
- Invoices and payments that meet at the same moment:
  - Payments, credits, and voids are worked out one after another, so credits can't add up to more than the invoice, and an invoice paid in full is marked paid.
  - While a saved card or account is being charged, the invoice can't be paid, credited, voided, or disputed.
  - Two invoices issued at once can't share a number.
  - A draft can't bill hours or a balance another invoice has billed since, or too little after a void.
  - Answering a dispute with a credit saves both or neither.
- Lost answers from Stripe:
  - A charge whose answer was lost is looked up at Stripe before anything is charged again, and the invoice opens after 10 minutes, saying the charge isn't confirmed.
  - Paying another way, recording a payment, and voiding check Stripe first too.
  - An open Stripe payment page is closed before the saved method is charged, and when the invoice is voided, credited, disputed, or paid by hand. An invoice has one payment page open at a time.
- A payment is recorded even when Stripe's notice never arrives. 1NEON checks Stripe every five minutes, bank transfers that cleared or failed included. A payment neon1 already recorded by hand isn't added twice. neon1 gets one alert when a payment can't be recorded for an hour, or may be there twice.
- An approval no longer shows an error when someone else saved the project at the same moment. Repricing a change records what it replaced.
- While part of an invoice is in dispute, Next step, Home, the status report, and Pay ask only for the rest.
- A client editor no longer sees controls the server would refuse. One shared permission check, the API's own, decides what shows.
- Inviting someone again with more access gives them that access. Someone already in the organization is reported as already in it.
- A purchase with the same title as an open one isn't added twice, and a closed change can't be approved. A revised option, and a change or purchase waiting on initials, get reminders.
- Work left open on a closed or ended project no longer counts as overdue, and neither do decided requests and options. Days late count from the organization's day, so every view agrees in every time zone.
- Dates of signing, approvals, and proposals show in the reader's own time zone.
- A tab left open past midnight redraws its dates. A screen whose data or code can't load says so and offers Try again. A part of a page cut off while a file opens is asked for again.
- An item opens every time it's pressed. Escape no longer closes an item's panel over unsaved words.
- Search keeps the first keystrokes typed after Ctrl or ⌘ K. A sign-in error clears while the next answer is checked. Confirm it's you has a Close button.
- Deleting an account also removes its sign-in records, queued notices, reply-by-email addresses, pending file checks, and waiting requests. A deleted account's confirmed number is held for 30 days as a keyed identifier, and a STOP reply releases it.
- Accessibility:
  - 400% zoom and wider text spacing fit the screen.
  - Focus stays visible and in place, and Tab stays inside open dialogs.
  - Timelines, tables, and the board have names.
  - Ticking off a task is announced.
  - Targets are 24px, or 44px on touch, at every size setting.
  - Muted text keeps its contrast.
- Layout fixes across Home, Work, Plan, People, Clients, Files, the calendar, the public pages, and the NEON path on phones and in Safari: nothing runs past its edge, rows line up, cards keep one gap, and arrows sit on their label's midline.
- Booking links go to calendly.com/book-neon1/initial. The old link stopped working.
- neon1's own person, added to an organization automatically, shows a name.
```

Add only if Neo's Project tab and the shared AI credit are switched on in production:

```markdown
### Added
- Neo has a **Project** tab inside an organization. It answers questions about the organization's projects, items, and pages, and how to do things in 1NEON. It links where it found each answer and changes nothing. It leaves out projects with sensitive-data flags. Asked about invoices, files, comments, chat, or proposals, which it doesn't read, it says where to find them. Free accounts can ask too.
- AI credit on your profile:
  - It shows what's left, about what a Neo question costs, a low-credit notice, and the full history with balances.
  - You add more by bank or card at cost, with the credit, the fee, and the total shown before you pay.
  - It's the same balance and prices as bright.
  
  The Project tab draws on it: $0.75 free a month, then credit. Each answer shows what it cost and what's left. If the connection drops before an answer arrives, asking again within 10 minutes, before reloading, is answered at no extra cost, up to twice. Refused tries aren't counted.
```

## neon1-admin: v0.1.0

Rule: "Versions follow Semantic Versioning." `dev`'s heading `## v0.1.0 (unreleased)` becomes `## Unreleased` until the release, as the standard has it. Admin has no production stack on `dev`; a separate branch, `feat/admin-prod`, adds one and is not merged. A tag here records what runs on admin-dev.

```markdown
## Unreleased

### Added

- Owner console for repository activity, service health, spend, releases and leads.
- Overview is a configurable card dashboard, like 1NEON Home.
- A bell lists the owner's events (suspensions, security findings, release token warnings, budget and spend notices, a free account becoming a client, a signed service agreement, a client's payment), each opening its source. Repeats fold into one row with a count, development ones can be hidden, and notices from test organizations stay out. Each row has a dot colored by level and its own **Mark read**; **Unread** filters the list, and **Mark all read** takes one press.
- Security alerts for phishing mail, AWS sign-ins and permission changes, AWS access findings, and new GitHub secret or dependency alerts. Anything unusual, and a critical watch condition, also reaches the owner through neon1-notify.
- Search finds cards, release parts (by id, repository, or words such as promote, rollback and deploy), accounts, open leads, work, and prospects by name. Release pages name the part in their crumbs.
- **Settings**, a gear in the menu's top row, has one **Appearance** row that opens the settings shared across neon1.tech and the other portals: theme (Sentinel, Matrix, or Harbor, Ember, Dusk, Ink), light, dark or system, separate **Controls** and **Content** sizes, and motion. **Use here only** keeps the admin's own.
- Signals: production and development availability side by side, with a 30-day strip for each part and a list of recent incidents (when each went down and came back), 1NEON service status, and firing alarms above the build list.
- Growth: GitHub figures with their change over a month, and visit counts from visitors who consented (development counts until production visit counting is routed).
- Outreach: an approval outbox, a prospect pipeline, and post drafts from neon1-amplify. **To approve** lists the worst first and shows each message's state (Ready, Queued, Sending, Sent, or Not sent with Gmail's reason). It offers **Approve**, **Skip**, save and approve, **Approve all** for every ready message, undo after an approve or skip, and the keys J, K, A and S. A queued message can be sent now and a failed one tried again. Prospects' name, firm, email and reason can be edited in place, and activity rows open their prospect. **Sending** and **Replies and opt-outs** cards pause sending, set limits, send a test to the owner's own inbox, and keep a do-not-contact list. Failed sends and replies to label also appear in the bell and in Needs a look. Sending reaches only test inboxes until neon1-amplify v1.0.0.
- Financials: an **AWS spend** card (spend against its budgets, the forecast, and the last invoices), and on the Stripe card this month's payments, refunds, fees and net, disputes waiting for an answer, failed payments, and the last or next payout. Also the AI credit books (collected, fees, cost, held, margin) and AI spend against the shared Bedrock ceiling, by product, from the development credit ledger.
- Financials has **Budgets**, the development spending meter: what each kind of work (dev deploys, AI evals, free AI use, test replays) has used this month, its forecast, what is paused and what is waiting, and a log. All of development shows too; it only alerts and never pauses. **Add** gives one budget more for a day or a chosen time, up to the month's addition limit, and is signed with the owner's passkey. What isn't used goes back when the time ends.
- Planning: a work item's title and next step can be edited in place.
- Surfaces lists the business accounts, grouped by use.
- Leads from test organizations stay behind **Show test** and out of every count; any lead can be marked as a test.

### Changed

- Sign-in runs in the admin's own card, drawn in the chosen theme: password, authenticator setup with a QR code phones can read, code, new password, and reset. The hosted Cognito pages are no longer used.
- Drawn with 1NEON's frame, menu, components, and shared scale; sign out is a two-press control in the top row. Corners come from one shared scale (8px for controls, cards and boxes, 4px for small parts, 12px for dialogs). On a phone the icon rail is gone, as in 1NEON: the gear leads the top bar, the tab bar spans the screen, and **Menu** opens the full menu. Page titles drop the "> " prefix.
- Every section opens on its own live figures. Releases shows what is live with its date and what is waiting; Surfaces, Architecture, Financials, Planning and Outreach follow 1NEON's card rhythm.
- On a desktop with a mouse the top bar, menu, rail, and page column grow with the window in the shared steps, as 1NEON does, so a wide screen holds less empty space either side. The business-model boxes use 16px type on a phone, so the page no longer zooms when one is tapped.
- The Sentinel/Matrix switches are gone; Sentinel and Matrix are themes like the rest, chosen in Settings (the sign-in screen's footer has a Settings button too). The menu keeps its light/dark switch.
- Needs a look rows say how long a failing build or firing alarm has been so and what the row opens; Home shows at most three messages to approve; Overview's Views figure compares the last 7 days with the 7 before when both are fully measured.
- AWS spend moved from Signals to Financials. Recurring spend reads against the monthly budget; one-time fees show apart and never as an overrun.
- Releases reads GitHub through the admin's API, so the page no longer runs out of GitHub's hourly allowance.
- Pages load on phones with less than half the download: files and large replies are sent compressed, and each section loads the first time it opens.
- Outbound arrows sit on the text's midline, on the capital's midline beside labels that start with a capital, from the shared tokens (0.1.25).
- The API runs on Node.js 24, on arm64.

### Fixed

- Spend, alarms, and lead counts refresh every half hour, not once a day.
- A signed-in owner no longer sees the sign-in form flash by while the session is checked.
- Dates and times read the same way everywhere.
- Keyboard focus stays in place after a press such as Approve, and is never left hidden under the top bar. Escape in a dialog opened from the menu closes only the dialog.
- At 400% zoom the top bar scrolls away, leaving the screen to the page, and long link names wrap. Add buttons say they open a dialog, the bell's name includes its count, and touch targets stay 44px on narrow phones, at the smallest Controls size too.
- At the largest Content size, card heads wrap inside their card and Home's tile heads stay over their own card. On a phone the tab bar, account rows, and the menu drawer stay within the screen, and narrow incident and bell rows no longer overflow.
- The first press of a theme switch no longer shifts reds and text color, and Matrix text no longer moves while its font loads.
- Financials holds its layout while Budgets loads, and a job the meter refused never reads as spending.
- **Approve all**, and save and approve, stop at the first failure.
- A section prints on white paper from any theme, without the menu, bars, open dialogs or shadows, and cards print whole. Dark themes printed black sheets before.

### Security

- Only the owner's Cognito accounts may use the admin's API.
- Adding to a budget needs a passkey signature that verifies the person. A challenge works once, for five minutes, and only for the exact addition shown. The first passkey can be created only after a sign-in from the last ten minutes, and a second one can't be added from the console.
- The app bucket refuses requests without TLS, the API has a request ceiling, and every response sends neon1's Permissions-Policy and a two-year HSTS.
- Mail that forges a known brand is closed, not counted as a new lead.
```

## neon1-bright: not in this release

Bright has never run in production, and neither runbook includes it. Its entries below are from Dec 23 and were not refreshed; `dev` has 309 more commits since (parent codes, teen AI consent, the portal redesign).

```markdown
# Changelog

Notable changes to bright, newest first, following [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/) and neon1's versioning standard. Before v1.0.0, a release that adds or breaks something bumps the minor number, and a patch is fixes only.

## Unreleased

The first production release. bright isn't promoted until v1.0.0.

### Added
- Free courses at neon1.tech/bright/courses/, open without an account: Math, Electromagnetism, Physics, The invisible world, Coding, Logic and circuits, Robots, Security, and Study skills. They come from the pinned Chalk & Code lessons, and each lesson has Learn, Explore, and Practice views, simulations (pinned PhET sims among them), readings from openly licensed textbooks, printable course guides and unit worksheets, and grade bands. Public pages send nothing about the reader to bright.
- Sign in with your neon1 account (the one 1NEON uses) by emailed code or passkey. Anyone 13 or older can create one. Sign-in tries are limited.
- Families: a parent adds a child under 13, reads the notice, and agrees purpose by purpose (Learning, Teaching, AI drafts). The child signs in on their own device with a one-time code or QR code. The parent sees each device and can sign one out. Withdrawing consent signs the child out everywhere and erases their data 30 days later, with a reminder 7 days before.
- Graded practice, one question at a time, with hints and worked answers. Also quizzes, unit tests, course challenges, a placement to find where to start, a mastery level for every skill, spaced review, self-checks, review cards, and a private notebook with highlights.
- Home leads with one next step for each person. A first run picks a subject and a weekly rhythm. Search finds courses, lessons, people, and pages.
- Tutoring, which the tutor turns on: a minor's once a guardian has linked, an adult's only when they accept an invitation. It holds sessions with recaps and a private tutor note, assignments (written, on paper, out loud, or a practice or quiz target), messages that a minor's parent always sees, subjects and goals with levels beside the learner's own rating, homework uploads and problem intake, trouble spots, booking from the tutor's open times with an hours record, reports, and a calendar feed.
- Supporters, teachers, onlookers, and colleagues see only what they're granted. A colleague sees nothing of a learner under 18 until the guardian approves.
- A session room with audio, video, Teach mode, and screen share, where a parent can watch only or limit camera and microphone. Nothing is recorded.
- AI help: the tutor can draft recaps and messages from their own notes, adults get a course assistant, and lessons get "Make it interactive". Use draws on the neon1 account's AI credit, which has a free monthly allowance, and top-ups go through Stripe Checkout. Drafts about a child under 13 need the parent's opt-in. Drafts about a teen need the teen or a guardian to turn them on.
- Email: an optional weekly summary, and nudges after 7, 21, and 45 days without study (a minor's guardian gets a copy). Each can be switched off.
- Your data: download it or ask to erase it from Account or Family, with a 14-day grace. Accounts unused for 12 months are erased after a warning at 11.
- The tutor's views: All learners, a mastery grid, the written-answer queue, and review of draft practice items.
- Reading and display settings, and the theme and settings dialog shared with the other neon1 portals.
```
