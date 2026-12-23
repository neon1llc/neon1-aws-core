# Next production release: changelog entries

Drafted 2026-12-23 from each repository's release branch against `main`. Each section gives the proposed version, the branch it comes from, and the entries for that repository's `CHANGELOG.md` under `## Unreleased`. At release, the heading becomes `## vX.Y.Z - YYYY-MM-DD` (neon1-site: no date on the heading line; neon1-notify: the apply date, since it has no version numbers).

The entries follow [Keep a Changelog 1.1.0](https://keepachangelog.com/en/1.1.0/) and [Semantic Versioning 2.0.0](https://semver.org/), as neon1's [versioning standard](https://github.com/neon1llc/neon1-corpus/blob/main/corpus/standards/versioning.md) applies them: before v1.0.0, new capability or a breaking change bumps the minor number, and a patch is fixes only. Where a repository's own `CHANGELOG.md` preamble narrows that rule, its rule is quoted and used.

Every entry was checked against the commits on its branch. Entries that later commits superseded were dropped, duplicates were merged, and user-facing commits without an entry got one. Dev-only tooling (test clocks, machine sign-in, dev mail sinks) is left out unless the repository lists dev changes itself, as this one does.

The [deploy runbook](runbook.md) says in what order these ship and what each needs first.

| Repository | From | Ahead of main | Now | Proposed | Why |
|---|---|---|---|---|---|
| neon1-aws-core | `dev` (1 ahead of `main`), plus `release/next` | 77 commits since v0.14.0; `release/next` holds 15 more | v0.14.0 | **v0.15.0** | New stacks (`credits-dev/`, `edge-dev/` rename) and roles |
| neon1-corpus | `content-clean` (no `dev` branch) | 239 | v0.54.1 | **v0.55.0** | 17 new documents; 6 removed |
| neon1-chat (Neo) | `release/next` (no `dev` branch) | 58 | v0.5.0 | **v0.6.0** | Neo stops giving price ranges; new corpus check |
| neon1-notify | `dev` | 32 | no versions | dated entry | The repository records each production apply by date |
| neon1-site | `dev` | 397 | v0.89.0 | **v0.90.0** | Settings, visit counting, forms you write on |
| neon1-1NEON | `dev` | 986 | v0.29.1 | **v0.30.0** | Work and Plan views, saved payment methods, agreement 2.6 |
| neon1-admin | `dev` | 208 | no tags | **v0.1.0** | First tagged release; no production stack yet |
| neon1-bright | `dev` | 332 | no tags | **v0.1.0** | First release; not cleared for production (see the runbook) |

## neon1-aws-core: v0.15.0

Rule (preamble): "`v0.MINOR.PATCH` until the first complete release, v1.0.0. Each release is tagged on the commit that was applied, once every stack's run has passed."

`dev` is one commit ahead of `main` (`ccacb9a`, 2026-12-23: 1NEON may delete a sign-in account). Pushes to `main` apply `site/` and `dns/`, and `account/`, `github/`, `edge-dev/`, and `credits-dev/` are applied by hand, so most of these entries already run; the release tags them. `release/next` (2026-12-09) carries 15 commits that never reached `main`, some of them applied by hand: the `neon1-cost-alerts` topic, the production reply-secret grant, TLS-only site buckets, `/contact`, and Node.js 24. Its `site-dev/` changes must be carried to `edge-dev/`, where most already are. The entries below assume `release/next` is merged first (runbook step 1).

```markdown
## Unreleased

- `docs/releases/`: the next production release across the neon1 repositories: each one's changelog entries and version, and one deploy runbook in order (infrastructure, corpus and Neo, notify, site, 1NEON, admin, Bright) with its migrations, parameters, and smoke checks.
- `site/`: a standby screen. `standby.neon1.tech` serves it, and a switch in the release store sends every neon1.tech address there (`scripts/standby.sh`). Off, `standby.neon1.tech` is the not-found page. `standby-dev.neon1.tech` does the same on dev behind the dev sign-in, which carries over with a one-minute pass.
- `site/`: `/contact` and `/contact/` redirect to the home page's contact form. Applied to dev.
- `site/` and `site-dev/`: the site buckets refuse requests without TLS.
- `account/`: budget alerts also go through neon1-notify, by the `neon1-cost-alerts` topic and a small function, because AWS's own budget emails never reached either inbox. Applied.
- `account/`: the state bucket's TLS-only policy and the `Project` billing tag are written in Terraform. The account keeps its one external-access analyzer, which neon1-admin runs; an account allows only one.
- `account/` and `site/`: the uptime, cost-alert, and not-found Lambdas run on Node.js 24 (Lambda ends Node.js 22 support on 2027-05-30).
- `credits-dev/` (new): `neon1-credits-dev`, the AI credit ledger Bright, 1NEON, and the admin console share on dev. 1NEON dev's role reaches it. Applied to dev.
- `edge-dev/`: Bright at dev.neon1.tech/bright, behind the dev sign-in: its API and app paths, its own content security policy with its private materials bucket, sims framed only by Bright pages, pinned PhET sims under their own policy, camera and microphone for the room with LiveKit Cloud, the lesson previews, and Stripe's credit webhook through the gate. Applied to dev.
- `edge-dev/`: the keyed sign-in address also takes the 1NEON dev pool's machine challenge, so automation passes the gate without an email code. Dev only. Applied to dev.
- `github/`: 1NEON's permission ceilings allow Trin's answering and embedding models (Qwen3 Next 80B). Production uses them only once Trin is switched on there. Applied.
- `github/`: a permission ceiling for neon1-amplify's dev function roles. Applied.
- `github/`: production 1NEON's permission ceiling allows reading neon1-notify's production reply secret, so project messages can carry a signed Reply-To. Apply `github` by hand with this release, before 1NEON.
- `catchall/`: unclaimed names send the site's Permissions-Policy.
- `github/`: 1NEON's permission ceilings, production and dev, allow deleting a sign-in account, so an organization's deletion can finish. Apply `github` by hand with this release.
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
- `account/`: the Bedrock spend block also denies two-way streaming and `bedrock-mantle` inference, and both Bedrock budgets count every model AWS bills separately, not only Sonnet 4.6.
- `site-dev/`: fixed the CloudFront 503 after a dev sign-in step. The sign-in function ran out of a viewer request's five seconds, so it is now an origin-request function with 512 MB and 15 seconds. Passkeys now sign in on the same page, with 1NEON's steps: an email with a passkey offers it or a code. The hosted passkey page is no longer used (its address can't use `dev.neon1.tech` passkeys). Applied to dev.
- `github/`: 1NEON dev's permission ceiling also allows reading neon1-notify's dev reply secret, so the portal can sign the Reply-To on project messages. Applied.
- CI plans all six stacks on pull requests, manual runs, and a daily schedule, and its summary lists only resource addresses and actions. Main still applies only `site/` and `dns/`, and only when their plan has changes.
- `github/`: a read-only plan role, `github-neon1-infra-plan`, for branches and pull requests. It reads every stack and takes their lock files, and changes nothing. Applied.
- `site-dev/`: the dev sign-in asks for the email and code on neon1's own pages, so password managers can fill them, and draws them like 1NEON's. The emailed link finishes sign-in in the browser that asked. Applied to dev.
- `docs/runbooks/`: operator runbooks for the site and account stacks, and READMEs for `account/` and `catchall/`.
- `make check` runs Terraform tests; the first covers the expected-account check.
- `account/`: the $15 budget counts recurring spend only, now with its tax, and a new `neon1-one-time` budget emails in any month one-time fees (domain registration and renewal, upfront purchases) pass $1. Charges nobody has sorted yet count as recurring. Applied.
```

## neon1-corpus: v0.55.0

Rule (preamble): "a new document is a minor release, and a correction or clarification is a patch." The corpus has no `dev` branch; `content-clean` is the line neon1-site's dev build reads (`.dev-corpus-ref`). The one commit on `main` after v0.54.1 (`349ad07`, CI only) is already in `content-clean`.

Before release: `node tools/lint.mjs` fails on the head commit (`f803040`): the "How is the cost worked out?" answer in `corpus/faq/working-with-neon1.md` is 60 words and the limit is 45.

```markdown
## Unreleased

### Added
- Bright (edition 1.4), neon1's place to learn and be tutored, in development and not open yet: free courses, tutoring with sessions, assignments, messages, and levels, how children and teens join, what each skill level means, what a parent sees, and graded practice in five courses. The glossary names it.
- Ways to engage (edition 1.1): the five ways to work with neon1, from a quick fix to a project in parts, when to choose each, and where to start. Services and Contact point to it.
- Saga (edition 1.6): neon1's dated history from August 2024 to today, newest first, with every credential dated, Bright, and the decision to keep neon1's design public. Where neon1 started is now part of it, and a new case study covers the free work before neon1.
- Three service guides: Custom software, Modernization, and General tech support.
- Eight guides for small offices: A security baseline for a small office, Stop fake invoices and payment changes, The first hour after something goes wrong, Stop others sending email as you, Own your domain, accounts, and records, When someone joins or leaves, Keep cloud bills from surprising you, and Using AI tools at work. Security readiness and Where neon1 learns from point to them.
- Blog: Turning on multi-factor authentication in a small office.
- 1NEON page help (edition 1.13): what each portal page and control does, from Home and All clients to the status report, closeout record, bell, archive, requests, constraints, incidents, and AI credit. The portal and Neo read it.
- Saved cards and bank accounts in 1NEON: a client admin can save one under a payment authorization. A quick fix needs one. Its price is held on a card when the finished fix is accepted, and its reviewed invoice is charged when issued, never for more than the quote plus approved extras and tax. Other invoices except deposits are charged three business days after issue unless paid another way, and an invoice taken off its automatic charge is due 15 days after issue. Service agreement (edition 2.6), pricing (edition 1.18), projects, page help, and the FAQ.
- A quick fix that turns out bigger grows into a project in place, keeping its key, signed quote, hours, and history.
- Approval limits: a decision maker can let a sponsor, stakeholder, or tech contact approve changes and purchases up to a dollar amount.
- AI credit: one balance per account pays for Trin in 1NEON and Bright's AI tools. Each account gets $0.75 of free credit a month, and more is added on your 1NEON profile under **AI credit**, by bank or card at cost, refundable and never expiring. How neon1 uses AI (edition 2.7), privacy, and the FAQ.
- Security disclosure (edition 1.7) adds Secure in the open: Kerckhoffs's principle, why publishing neon1's design is safe, and what stays secret.
- Document blocks from plain Markdown: steps, key figures, bar lists, right-aligned number columns, before-and-after bars, and `important` and `caution` callouts. The Markdown export carries section reading notes, so Neo keeps the signed agreement apart from the blank form.
- Fields the home page draws from its pages: service cards, product rows, contact steps and facts, the articles list, the other-work list, and each client case's figure, service, way of engaging, highlights, and the client's own approved words. The schema describes each.
- A drift check (`npm run drift`) finds sentences in neon1.tech, 1NEON, and Neo that copy the corpus by hand.

### Changed
- Less first person across 60 documents: "you" first, neon1 as the actor, and "I" only in About, the founding story, blog posts, and case-study role lines. How I price my work is now How neon1 prices its work, How I work with AI is How neon1 uses AI, and Where I learn from is Where neon1 learns from. Addresses are unchanged. The service agreement, privacy policy, terms, and cookie notice keep their wording for legal review.
- One Neo, and Trin for everything inside 1NEON: Neo answers about neon1 from public pages, reads every guide, blog post, and education product in full, links the page it answers from, and links the privacy policy and cookie notice rather than guessing at them (Neo's directives, edition 3.19). Trin answers about your organization's work and how to use 1NEON. The 1NEON guide, FAQ, How neon1.tech works, How neon1 is built, and the glossary say the same.
- Privacy and data policy (edition 6.4): Bright, with children's and teens' information, who sees what, withdrawing consent and erasure, inactive learners, and AI drafts about a child or teen only when a parent or the teen turns them on. Also visit counting on neon1.tech (on unless turned off, Yes or No for each kind, never with Global Privacy Control), what goes to Trin's model and its 120-day search index, chat (who reads messages, edit history up to 20 versions, moderation), saved cards and bank accounts, text and phone-alert contents with Pushover and LiveKit as providers, AI credit records, archive-first deletion, what deleting an account removes, the 30-day keyed mobile identifier, LinkedIn and website profile fields, and seven-year retention.
- Terms of use (edition 1.15): chat conduct and moderation, acceptance kept apart from payment, free accounts (two more editors and five viewers, the assistant, and signing, approving, and accepting after a fresh confirmation), neon1's access after the work, turning an account off and a read-only pause, the two automatic suspensions and how to ask to recommission, and a new Bright section drafted for legal review.
- Cookie and browser storage notice (edition 3.1): visit counting with OK and Settings on the first visit, the shared `n1_look` choice and **Use here only**, Knowledge Center form drafts, and Bright's sign-in cookies and reading choice. Settings (theme, light or dark, size, motion) replaces the footer theme picker on neon1.tech.
- Service agreement (edition 2.6): delivery, acceptance, and payment are separate, with review after a recorded handover and silence never counting as acceptance. Deposits, invoice disputes, pauses, client delays, ending, confidentiality, and case-study and name choices with no default. The page also holds the blank agreement and partner responsibilities as sections.
- The 1NEON guide, page help, and FAQs match the portal: a project's views (Overview, Page, Updates, Work, Plan, NEON), Phases and Lanes, the built-in workflows including Quick list, All clients with Clients and Settings (Pause 1NEON, Suspended and Off), free accounts (files up to 25 MB, Trin, inviting people), client request decisions, parallel parts, constraint blockers, incident reports, More menus, notifications, invoices on Files, and ending on written notice after 14 days.
- Services are the seven neon1 books calls for, named the same everywhere: Custom software, Workflow automation, Cloud, DevOps, and AI, Modernization, Networks, connected devices, and IoT, Security readiness and awareness, and General tech support. "Phase" means one step of Needs, Execute, Observe, or Normalize, and larger work comes in parts.
- About neon1 (edition 2.17) gathers the about pages and adds recent AI evaluation and operations work. The capability statement adds the UT Austin AI and machine learning program, and Contact (edition 1.22) carries the three steps from first call to the work.
- Case studies: client work first, each naming how it ran, its service, and two to four highlights. Approved figures return, rounded, with how they were measured, the shop case joins two systems (point-of-sale and order tracking), and the accounting firm owner's words appear as approved in writing.
- How neon1 is built (edition 1.17), How neon1.tech works (edition 1.28), and Architecture decisions describe the home page as it is now, neon1-aws-core and its `edge-dev/` stack, costs and limits without dollar amounts, and bug-report screenshots kept 90 days.
- Forms open with who or what they are for, any number, and the date on one row. Signatures are per party, line first, and the signer's identity stays private. Intake and discovery ask about a business, team, or household and its providers.
- Where else to get help (edition 2.4) sorts its twelve options into three groups and names its sources. Six long summaries are shorter, so search shows them whole.
- Versioning and releases (edition 1.10): reworded copy and layout polish are patches, and a minor release before v1.0.0 needs new capability.

### Removed
- Knowledge Center cuts approved December 15, 2026. Each folds into a sibling: publishing client work into the working-with-neon1 questions, the first-call guide into Contact, the tool and architecture decision form into Decision review, security awareness into Security readiness and awareness, and the services agreement template and partner responsibilities sheet into the Service agreement.
- Mission and promise, The names, the glossary, Sources, the open-source shortlist, and the metric record leave the Knowledge Center and stay for Neo. The landing's about section and its `landing_about` field are gone.

### Fixed
- Booking links go to calendly.com/book-neon1/initial. The old link stopped working.
- On-site work reads "on site by arrangement" everywhere, no page names a place beyond the public registered address, and the early school case no longer names the school.
- Search descriptions run 50 to 160 characters.
- A diagram that scrolls sideways can be reached and scrolled from the keyboard.
- The security guide's link to its own renamed section works.

### Security
- The release workflow's actions are pinned to full commit SHAs.
```

Legal editions in this release: privacy 3.9 to 6.4, terms 1.7 to 1.15, cookie notice 1.11 to 3.1, service agreement 2.3 to 2.6. `CHANGES-LEGAL.md` does not record privacy 4.1 and 6.2, terms 1.13, cookies 1.12, several AI use editions, or security disclosure 1.7, and every December entry there reads "Not yet reviewed by a lawyer". These belong in the lawyer packet, not here.

## neon1-chat (Neo): v0.6.0

Rule (preamble): "`v0.MINOR.PATCH` until the first complete release, v1.0.0 … Corpus refreshes that change no code ship under the current release." The repository has no `dev` branch; `release/next` is its working line. `vX.Y.Z` in the corpus line is the neon1-corpus tag the bundle is rebuilt from (v0.55.0 if cut as proposed); today the bundle comes from the untagged `content-clean` branch.

```markdown
## Unreleased

### Added
- `npm run check:corpus` compares Neo's bundled corpus with a neon1-corpus ref. CI fails when the bundle doesn't match the ref its manifest names, and shows, without failing, how it differs from the corpus's working branch.

### Changed
- Neo gives no dollar figures, ranges, or rates for neon1's work. A cost question gets how a price is set, as the pricing page explains it, and what drives the cost; a request for a quote gets the proposal after the first call and a link to the pricing page.
- Neo follows the seven services, the reworded case studies, agreements, privacy policy, publication form, the 1NEON guide, and Trin. Asked about setting up a computer, phone, or printer, Neo says general tech support covers it.
- Neo's rules no longer list the services or case-study titles; it names them from its sources, so a change there needs no change here.
- Neo sends questions about a visitor's own 1NEON work to Trin or neon1, and knows Trin leaves flagged projects out.
- Neo says "first call" where it said "free call".
- The bundled corpus is rebuilt from neon1-corpus vX.Y.Z: company history, ways to engage, Bright, the fuller service agreement, the custom software, modernization, and tech support guides, and Neo's own page. Their total bound rises to 200,000 characters, and the README's prompt size and cost match. The corpus names the infrastructure repository `neon1-aws-core`.
- Neo runs on Node.js 24 (Lambda ends Node.js 22 support on 2027-05-30), with the AWS SDK at 3.1179.0.
- The Bedrock budget alert also goes through neon1-notify, by the account's cost-alert topic.
- Eval: expectations follow the published hours, the first call, the current case study, the networks service's name, and on-site work by arrangement with no place names. The gate rejects an incomplete run.
- Chore: a newer push replaces older queued checks on the same branch or pull request; releases and deploys are never cancelled.

### Fixed
- Booking links go to calendly.com/book-neon1/initial. The old link stopped working.
- The price check finds the pricing page under its new title.
- The weekly corpus refresh runs again: it pushes its branch and opens an issue linking to the pull request.
```

## neon1-notify: dated entry

Rule (dev preamble): "neon1-notify has no version numbers yet. Each prod apply is recorded here under the date it shipped; work on `dev` waits under Unreleased." `main` has no `CHANGELOG.md`; `dev` adds it.

```markdown
## Unreleased

### Added
- Replies to 1NEON project messages arrive back in the project. Anyone on the project may reply; 1NEON checks the sender against the project.
- A notice marked `test` (a test organization's) is logged as a test and sent nowhere.

### Changed
- A reply counts only when its sender's domain passes DMARC. This applies to chat replies too, which used to need SPF or DKIM.
- Alert emails carry the neon1 mark, the same type as 1NEON's mail, and a button that names where it goes and fills the width on a phone. An email without its own HTML gets the default card.
- Push and text may name the person, the organization, and the kind of request or project, never an address, an amount, or anyone's words.
- The Lambdas and CI run on Node.js 24 (Lambda ends Node.js 22 support on 2027-05-30). CI runs on the self-hosted Mac runner, and Dependabot proposes monthly updates against dev.
- Dev and prod share one Terraform module, and a deployment refuses to start without its private inputs: the account, domain, hosted zone, operator and allowed addresses, reply domain, 1NEON function, and the state bucket.
- Dev notices go to the test inbox, and tagged addresses at approved Gmail inboxes are accepted.

### Security
- The inbound mail bucket accepts TLS connections only, on dev and prod.
- Mail may be sent only from the notify subdomain; the neon1.tech identities stay as recipients only.
- The mail parser's HTML parsing is patched (domutils 4.1.2, htmlparser2 12.0.0).
```

## neon1-site: v0.90.0

Rule (preamble): "A patch fixes, rewords, or polishes what exists (copy, layout, styling, UI states); a minor release needs a capability people didn't have before." `dev`'s Unreleased section has about 165 lines, many for states later replaced; this is the reconciled list. Four standby-screen commits on `main` after v0.89.0 shipped untagged and are listed here. If `VISIT_COUNTING` stays off for this release (runbook), drop the visit counting line and reword the `neon1-site@v0.90.0` note in `scripts/whats-new-notes.json`.

```markdown
## Unreleased

### Added
- Settings, a gear in the footer: theme (Sentinel, Matrix, and four new ones, Harbor, Ember, Dusk, and Ink, each with a light and a dark side), light, dark or system, size (100, 112, or 125 percent for bars, menus, buttons, and Neo's button), motion, and cookies. One choice applies on every neon1 site and portal, and "use here only" keeps this site's own. A look chosen before carries over.
- Visit counting, with no third party involved: a notice with OK and Settings, and Yes or No for each kind of count, also under privacy settings at the foot of each page. A browser that sends Global Privacy Control is never counted. Counts go in batches, and a click on a booking link counts as a booking. Production shows it only while the `VISIT_COUNTING` repository variable is on.
- Knowledge Center forms and templates are their printed pages, on the page: the letterhead, footers, and page breaks of the PDF, scaled to the screen and zoomable. Write on any of it, format it, and add or remove headings, list and checklist items, fields, tables, rows, and columns; the pages reflow as you write. A draft stays in the browser, and Save as PDF saves exactly those pages through the browser's own Save as PDF, so nothing leaves the device. Preview shows them without the editing marks, and Blank PDF stays a click away.
- Example buttons show a filled-in example's pages in place of yours, with a way back. The separate example pages are gone, and their old addresses open the example PDF.
- The Sentinel first screen says "engineering for" and a word that turns through small businesses, teams, offices, teachers, students, parents, and families, ending on "you". Swipe, drag, or use the arrow keys to move it. At "you" a line opens to say what you need, and Enter takes it to the contact form's message. Email, schedule, and portal sit in one row under it.
- A red pill at the bar's right end (a blue one in Matrix) switches the look: the old page fades into the new while waves run out from the middle of the screen. Reduced motion, and browsers without view transitions, change at once.
- Each service card opens with a small drawing of what you have (gray) and what the service adds (green), again above the title in the opened card. On a phone the seven cards are a wheel you spin with a finger, and the arrow under it unrolls the full list like a shade.
- Under services, "Start wherever you are": four situations, each drawn on a thin rail, with the usual first engagement linked to the new Ways to engage page. Contact links it too.
- Each client case leads with its result drawn to scale and its highlight facts, names how the engagement ran, and plays its drawing above the title when opened. Under the cases are a client's own words, approved in writing (`corpus:quote`), and an other work list of community education and the work before neon1 (`corpus:other-work`).
- An articles section lists five posts and guides chosen in the corpus (`landing_read`, `corpus:articles`), and contact opens with three numbered steps: first call, written proposal, and work in 1NEON (`corpus:steps`).
- 1NEON's five current screens sit in a row that loops both ways. A press, Enter, or the button between the arrows opens one across the whole page: swipe or arrow between them, double press or pinch to zoom, and Esc, Back, or close to leave.
- A Knowledge Center case study opens with its drawn result and ends with Read next cards that say why to open each one. The case shelf shows each case's headline result. Saga, neon1's history, is one timeline, newest first, under a strip of months drawn from its dated rows.
- On a Knowledge Center or blog page, Neo's first starting question is about that page.
- While 1NEON is paused, every page shows its notice and when it ends.
- A standby screen, served only on standby.neon1.tech while neon1.tech is on standby.
- Wide desktop screens read larger: from 1440px the text, spacing, and headings grow with the window, and from 1600px the content column widens to 80rem (`--wrap`). Phones, tablets, laptops, and the 1NEON screens are unchanged.
- `docs/design/motion.md`: 22 group-motion patterns with sources, browser support, and five phone studies.

### Changed
- The landing runs services, craft (`#craft`), products, articles, and contact. About moved to About neon1 in the Knowledge Center, with Pradeep's photo and links to Saga, the capability statement, how neon1 is built, how AI is used, and the state registration. Old `#work`, `#writing`, and `#why` links still land.
- Services follow the list neon1 books calls with: Custom software; Workflow automation; Cloud, DevOps, and AI; Modernization; Networks, connected devices, and IoT; Security readiness and awareness; and General tech support. The contact form's topics are the same seven.
- Service cards, case studies, products rows, articles, steps, and contact facts are written from neon1-corpus, and `make check` fails if they drift. A products row keeps the version already on the page.
- The Sentinel/Matrix switch left the bar. Themes are chosen in Settings, and the bar keeps light and dark. On a desktop the bar and logo grow with the window in the same steps as 1NEON and Bright.
- The menu is a column of separate cards over a scrim, in three groups with a thin accent line between them, swinging in from the top right and back out last card first. Less motion gives a short fade.
- The Matrix first screen is the wordmark and "1 is glad to be of service." only, centered in the room under the bar.
- Contact is left aligned: ways to reach neon1 come first as ruled rows, with the facts beside them. It speaks to you: "Describe what you're working on", "Your message goes only to neon1's inbox".
- Knowledge Center cuts (corpus `redesign/kc`): some pages became sections of the pages they merged into, and others left the Knowledge Center (Neo still reads them). Every old address opens the section or page that took its place. Mission and promise, The names, and the glossary open on GitHub.
- On a phone, a form or template fits the screen in one column, and a table of three or more columns reads as a card for each row. Templates are built like forms. Printed documents carry the stacked dark green logo, and "Preview PDF" reads "Preview".
- Pages load faster. The release build minifies each page's styles and scripts and joins them into fewer files (the home page went from 32 requests to 12, and its first download from about 173 KB to 132 KB). A small `css/first.css` paints each look's ground and the bar first, and Arial scaled to Figtree's widths stands in while Figtree loads.
- Cards share two depth steps and a lighter surface with 1NEON. Icons and arrows sit on the text's x-height midline, and every arrow that opens or closes something is one short, bold arrow in two sizes. Tab icons have no dark square behind them, and dev.neon1.tech wears the dev mark.
- The chat window marks Neo and Trin as AI, so the tab without the mark reads as a person.
- What's new keeps its newest seven days open and folds a long month's earlier days. A document counts as new only in its first week.
- `neon1-aws-infrastructure` is now `neon1-aws-core` in the deploy, release, and check scripts, the What's new source line, and the repository list.
- The shared stylesheet and settings modules come from the pinned `@neon1llc/tokens` 0.1.12 and `@neon1llc/ui` 0.3.0 (`tokens/package.json`, `scripts/tokens.sh`). A check fails if the copies here differ. No visible change.
- Chore: a newer push replaces older queued checks on a branch or pull request. Production deploys are never cancelled.

### Removed
- From the home page: the process and questions sections (now linked from contact), the Book a call button, and the Sentinel first screen's slogan (it stays on Matrix and in the footer).
- From the footer: the state registration link, the version number, and the LinkedIn link.
- The Matrix look's drawn cursors in text fields. Fields show the browser's own.
- The Inter font and one carpet texture, which no page loaded (about 170 KB).

### Fixed
- Booking links go to calendly.com/book-neon1/initial. The old link stopped working.
- The releases page and What's new list neon1-aws-core's releases again. They dropped out at the rename.
- On phones the page no longer jumps when the browser's toolbars hide or come back, and the first screen is centered above the bottom toolbar. In a form, the line being typed stays above the toolbar. Neo's button slides away while you scroll down or when it would cover a field.
- On a slow connection the menu answers a tap as soon as its button shows, and a page no longer shows a bare light page or an unstyled bar first. Nothing on the home page changes once it has loaded.
- No page scrolls sideways at a large text size (175% and up) or at 400% zoom, and the footer stays inside its gutters.
- Neo's window controls, the 1NEON screens' dots, and the help links are 44px to tap on a phone; what's new, saga, and privacy settings are 24px.
- A screen reader's name for the chat button includes the count it shows past nine. Leaving a form's example with the keyboard keeps your place. The focus ring sits 2px from the control, as in 1NEON and Bright.
- Matrix in light mode no longer shows pale green text on a pale page. `make static` now fails on a stylesheet with an unpaired brace.
- Knowledge Center and blog pages start at one left edge, with or without On this page. On this page lands each section's title under the bar and marks the right section. Tables, card grids, and blog cards fit a phone.
- A one-page policy or read no longer spills onto a second PDF page, and a printed form's lines stay level and inside the margin.
- Forward to a link's entry returns to that section, even when Back was pressed mid-scroll. A page or look change that skips its fade no longer logs a browser error.
- The feedback page's lead names its four kinds, and the bug report page and the note when a form can't confirm it sent no longer speak in the first person.
```

## neon1-1NEON: v0.30.0

Rule (preamble): "A patch fixes, rewords, or polishes what exists (copy, layout, styling, UI states)"; new capability is a minor release. `dev`'s Unreleased section has about 380 lines; this replaces it with what production gets from `infra/envs/prod` as written. Trin and AI credit ship switched off there (no `trin_model`, no `credits_table_*`), so their entries are in a second block, to add only if they are switched on.

```markdown
## Unreleased

### Security
- Signing out ends the session at once. A copied access cookie no longer works for up to 15 minutes after.
- A suspension or Off switch set by super stays when a client admin deactivates and re-invites the person. Replies by email are refused for an organization that is off, archived, or paused.
- Invoice drafts, and comments on them, stay with neon1. They no longer show in Updates, activity, the bell, or the history download.
- Someone with an approval limit can't approve a change or purchase whose dollar amount they set themselves. The API records who set each amount and leaves those to the decision maker.
- Once a client admin removes neon1's access, inviting neon1's address doesn't bring it back. Only Restore, with a fresh confirmation, does.
- Opening a project, an item, an invoice, or the service agreement is recorded in the organization's access history, including sensitive projects and neon1's own reads. The organization's download keeps that history.
- Bug-report screenshots are deleted after 90 days.
- Reference codes are drawn without bias, and error text stays out of the logs.

### Added
- **Work**, a project view that lists its work in sections, with state, labels, priority, assignee, dates, deliverable, part, and sub-item progress on each row. It has five layouts: List, Board (drag, or Alt and the arrows), Spreadsheet (edit in place), Calendar, and Timeline. Filters, grouping, ordering, and shown properties stay in the address, so a link opens the same view. The old Board and Timeline addresses open Work on that layout.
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
- Kickoff, on Overview once an option is approved, lists what's still to settle before the work is under way.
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
- **Updates**, a project's conversation. Messages, status updates, comments on its items, and changes appear in one stream. Everyone else gets each message by email and can answer by replying, only from their own address and only while still in the organization.
- Shared pages that several people write at once. In a page:
  - **Make a to-do** turns a line into a task, shown as a live chip.
  - **Add call notes** starts a call's notes.
  - `#` links an item.
  
  **Save to Files** keeps one file per page, updated in place.
- **Save a card or bank account** (service agreement 2.6). An admin saves one under Settings through Stripe.
  - **Quick fix:** accepting it holds the price on the card. The reviewed invoice is charged when issued, up to the quote plus what was agreed in writing.
  - **Other invoices** (not deposits) are charged three business days after they're issued.
  - **Pay another way** before then makes the invoice due 15 days from issue.
  - A disputed amount is never charged, and a failed charge is tried once more.
- A client can dispute part of an issued invoice, with the amount and why. Admins, editors, and the decision maker can do this. The undisputed amount stays due, and one reminder goes the business day after it's due.
- A fixed-price option can state what's due if it ends early. New options state a 30% deposit unless another share is agreed.
- Suspensions: super can suspend an organization or one person, with a message. A suspended person can still sign in, read, edit their profile, and use chat (unless suspended for abuse). They can ask to be recommissioned, with a reason.
  - An organization nobody opens for 60 days is suspended after emails at 30, 45, and 53 days.
  - A third automatic chat mute in 30 days suspends for abuse.
- Access can be **Off** as well as Suspended, for an organization or one person. Either can end on a date.
- Super's **All clients** has three pages:
  - **Projects** (with Show test for test organizations)
  - **Clients**: every organization with alert counts, kind, tags, access, people, and last active. It has filters, search inside every organization, actions on many rows at once, each person's activity, and New organization.
  - **Settings**: **Pause 1NEON** (read only for everyone but neon1, with a message, also shown on neon1.tech from `/1NEON/api/status`), free sign-up, and every timer.
- Delete and Reset archive first. super can restore until the purge date: up to 30 days for a real organization, and up to 90 days for a test organization. A legal hold stops both. An Archived list shows what can still be restored. Signed and billed records still go to the locked store.
- super can make a client a free account (it keeps its work and client ID) and promote it back.
- A free account's admin can sign the service agreement. After confirming it's them, the decision maker can approve an option, initial a change, agree to a purchase, and accept a handover.
  - Its admin can invite up to two editors and five viewers.
  - Files can be up to 25 MB each, and the account shows how much room is used.
- Once every project is closed or archived, a client admin can remove neon1's access from People, and give it back. Both changes are recorded.
- Invitations can carry each person's name, title, and access.
- Home is a grid of cards you arrange:
  - Hold a card to move it, and drag an edge to resize it. Sizes snap to each card's presets, which differ on a phone.
  - **View** shows or hides cards and counts what hidden cards hold, by urgency. **Tidy up** and **Reset** sit under View.
  - Home starts with Needs you, Coming up, and Project updates. Overdue and blocked, Projects by layer, Shortcuts, and the old Insights charts wait under View.
- Zoom on every board (pinch, Ctrl or Cmd with the wheel, or a percent menu with Fit). The Projects board has the list's search, phase, and health filters, and both lists filter by health.
- **Settings**, a gear in the menu and on the sign-in bar, sets:
  - the theme: Sentinel, Matrix, Harbor, Ember, Dusk, or Ink, each with a light and a dark side
  - light, dark, or system
  - size: 100, 112, or 125%
  - motion
  
  The choice is shared with neon1.tech. **Use here only** keeps 1NEON's own.
- Your profile takes LinkedIn, a business LinkedIn page, and a website. Organization settings take a LinkedIn company page.
- Notifications open the exact thing they're about and are tagged by kind. Opening one marks only that one read, and Mark all read clears the rest.
- The demo's Harborline shows a project in care with its closeout record and care hours, an open risk, a change waiting on approval, and a plan. The walkthroughs show Plan, Updates, Kickoff, and the closeout record.
- Chore: CI adds checks for:
  - layout: every screen, role, window, and look, including pressing every control, baseline pictures, chaos, sweeps, and print
  - keyboard and screen-reader journeys
  - a first-download size budget and a theme lint
  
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
  
  Approvals under earlier editions keep those terms, and the next approval needs a 2.6 signature. Signing records the organization's legal name, mailing address, and the signer's authority, and each signature can be downloaded with its exact text.
- Terms of use, privacy policy, and cookie notice are updated December 22, 2026, from neon1's corpus. They add:
  - Bright and AI credit
  - saved cards and bank accounts
  - suspensions
  - archive before deletion
  - the shared Settings record
  
  New free accounts accept terms dated 2026-12-22, and sign-up states you're 18 or older.
- Approving an option, a change, or a purchase, accepting a handover step, and signing the agreement need a confirmation from the last 10 minutes. An emailed code works for these.
- A signature needs the last name and the first name or its initial. When a decision maker is deactivated, their approvals pass to the admins.
- Business days skip US federal holidays. Nothing falls late while a project is paused or after it ends, and an ended project takes no new work.
- The inactivity clock holds while a project is paused, a care plan is open, or an invoice is unpaid. It counts any person's activity, not only sign-ins.
- Milestones are now deliverables. Existing ones move over with their dates and sub-items, and the old milestone is archived. Execute shows a task count that opens Work.
- Closing a project cancels its unused template items, and reopening restores them. An archived or ended project asks for nothing and reads only.
- A client chooses a project's workflow only while it's in Needs. After that, only neon1 changes it.
- One set of words: **phase** for Needs, Execute, Observe, and Normalize; **lane** for a board column; **health** for how a project stands. Phases read as words, with no letter badges. Normalize reads as "the normal way you work".
- Project lists say whose move each project is and who owns it, and put off track, at risk, and late first. A late date reads the same everywhere ("Dec 13 · 3d late").
- All clients opens as a list. The stage board is the Board view of Projects. Potentials is the Free filter in Clients, and its old address opens it. Contact neon1 is no longer in super's menu.
- Files lists every issued invoice, unpaid first. A change waiting for approval shows its whole description.
- Help, FAQs, the tour, and Neo's guide come from neon1's corpus, so the portal and neon1.tech say the same thing. Neo in 1NEON is the public Neo.
- Emails use one layout: a sans headline, one figure, the quote before the facts, and one line of small print. Dates are written out, and one line opens Notifications. Budget alerts also reach the inbox through neon1-notify.
- The proposal, quote, invoice, status report, closeout record, and Word files share one white sheet with a running footer and one toolbar. Pages print in light colors from a dark look.
- One pattern for each job across the portal:
  - two control heights (44px on touch)
  - one segmented switch
  - one card head
  - one close button
  - one row pattern for lists
  - round action buttons that open to their name
  - one short, bold arrow for every disclosure
  
  On a desktop with a mouse, the bar, menu, rail, and page column grow with the window.
- The menu's rows scroll between the 1NEON and neon1 rows. Up, Down, Home, and End move through them. Your profile sits above the line at the foot. The Sentinel and Matrix switch is gone (themes are in Settings), and the light and dark switch stays.
- On phones: one Menu button, the page name on one line, Neo and Trin's panel beside the Mini rail, and menus and lists that end on screen above the tab bar or keyboard.
- 1NEON loads faster. Sign-in and the frame download about 25% less CSS, and Home's reads start beside the organization's. Home waits in place with still cards instead of a blank page.
- The API runs on Node.js 24 (AWS ends Node.js 22 on Lambda on 2027-05-30).

### Removed
- The signed-in Neo, with its plans, tours, and model setting. It was off in production.
- The round start and done button under each Board card. Drag the card, or open it and set its status.
- The Matrix look's green block caret in text fields.
- The four layers in the menu and rail. Old layer addresses open Projects filtered to that layer.

### Fixed
- The outbox is no longer read whole on every write and every minute. That had cost millions of read units a night once a backlog built up. The worker now delivers up to 200 due rows a pass, eight at a time.
- Every Stripe call names the API version it was tested on, so a Stripe account upgrade can't break Pay again.
- An invoice bills exactly the hours in its draft, and voiding it frees them. A credit that covers what's left settles the invoice, and voiding that credit opens the invoice again. An invoice taken off its automatic charge is due on the agreement's terms.
- While part of an invoice is in dispute, Next step, Home, the status report, and Pay ask only for the rest.
- A client editor no longer sees controls the server would refuse. One shared permission check, the API's own, decides what shows.
- Inviting someone again with more access gives them that access. Someone already in the organization is reported as already in it.
- A purchase with the same title as an open one isn't added twice, and a closed change can't be approved. A revised option, and a change or purchase waiting on initials, get reminders.
- Work left open on a closed or ended project no longer counts as overdue. Days late count from the organization's day, so every view agrees in every time zone.
- Dates of signing, approvals, and proposals show in the reader's own time zone.
- A tab left open past midnight redraws its dates. A screen whose data or code can't load says so and offers Try again.
- An item opens every time it's pressed. Escape no longer closes an item's panel over unsaved words.
- Deleting an account also removes its sign-in records, queued notices, reply-by-email addresses, pending file checks, and waiting requests. A deleted account's confirmed number is held for 30 days as a keyed identifier, and a STOP reply releases it.
- Accessibility:
  - 400% zoom and wider text spacing fit the screen.
  - Focus stays visible and in place, and Tab stays inside open dialogs.
  - Timelines, tables, and the board have names.
  - Ticking off a task is announced.
  - Targets are 24px, or 44px on touch.
  - Muted text keeps its contrast.
- Layout fixes across Home, Work, Plan, People, Files, the calendar, and the NEON path on phones and in Safari: nothing runs past its edge, rows line up, and cards keep one gap.
- Booking links go to calendly.com/book-neon1/initial. The old link stopped working.
- neon1's own person, added to an organization automatically, shows a name.
```

Add only if Trin and the shared AI credit are switched on in production:

```markdown
### Added
- Trin, the project assistant, is a tab beside Neo and the chat. It answers questions about the organization's projects, items, and pages, and how to do things in 1NEON. It links where it found each answer and changes nothing. It leaves out projects with sensitive-data flags. Free accounts can ask too.
- AI credit on your profile: what's left, and adding more by bank or card at cost, with the fee shown before you pay. It's the same balance and prices as Bright. Trin draws on it: $0.75 free a month, then credit. Each answer shows what it cost and what's left.
```

## neon1-admin: v0.1.0

Rule: "Versions follow Semantic Versioning." `dev`'s heading `## v0.1.0 (unreleased)` becomes `## Unreleased` until the release, as the standard has it. Admin has no production stack; it runs at admin-dev.neon1.tech, and admin.neon1.tech shows the standby page. A tag here records what runs on admin-dev.

```markdown
## Unreleased

### Added

- Owner console for repository activity, service health, spend, releases and leads.
- Overview is a configurable card dashboard, like 1NEON Home.
- A bell lists the owner's events (suspensions, security findings, release token warnings, budget and spend notices), each opening its source. Repeats fold into one row with a count, and development ones can be hidden.
- Security alerts for phishing mail, AWS sign-ins and permission changes, AWS access findings, and new GitHub secret or dependency alerts. Anything unusual, and a critical watch condition, also reaches the owner through neon1-notify.
- Search finds cards, release parts, accounts, open leads, work, and prospects by name.
- **Settings**, a gear in the menu's top row, sets theme (Sentinel, Matrix, or Harbor, Ember, Dusk, Ink), light, dark or system, size, and motion. The choice is the one shared across neon1.tech and the other portals; **Use here only** keeps the admin's own.
- Signals: production and development availability side by side, 1NEON service status, and the last AWS invoices beside spend.
- Growth: GitHub figures with their change over a month, and visit counts from visitors who consented (development counts until production visit counting is routed).
- Outreach: an approval outbox, a prospect pipeline, and post drafts from neon1-amplify. **Sending** and **Replies and opt-outs** cards pause sending, set limits, send a test to the owner's own inbox, and keep a do-not-contact list; sending reaches only test inboxes until neon1-amplify v1.0.0.
- Financials: the AI credit books (collected, fees, cost, held, margin) and AI spend against the shared Bedrock ceiling, by product, from the development credit ledger.
- Surfaces lists the business accounts, grouped by use.
- Leads from test organizations stay behind **Show test** and out of every count; any lead can be marked as a test.

### Changed

- Sign-in runs in the admin's own card: password, authenticator setup with a QR code phones can read, code, new password, and reset. The hosted Cognito pages are no longer used.
- Drawn with 1NEON's frame, menu, components, and shared scale; sign out is a two-press control in the top row.
- Every section opens on its own live figures. Releases shows what is live with its date and what is waiting; Surfaces, Architecture, Financials, Planning and Outreach follow 1NEON's card rhythm.
- On a desktop with a mouse the top bar, menu, rail, and page column grow with the window in the shared steps, as 1NEON does, so a wide screen holds less empty space either side. The business-model boxes use 16px type on a phone, so the page no longer zooms when one is tapped.
- The Sentinel/Matrix switches are gone; Sentinel and Matrix are themes like the rest, chosen in Settings (the sign-in screen's footer has a Settings button too). The menu keeps its light/dark switch.
- Needs a look rows say how long a failing build or firing alarm has been so and what the row opens; Signals lists failing builds always and firing alarms with how long and why; Overview's Views figure compares the last 7 days with the 7 before when both are fully measured.
- Recurring spend reads against the monthly budget; one-time fees show apart and never as an overrun.
- Releases reads GitHub through the admin's API, so the page no longer runs out of GitHub's hourly allowance.
- Pages load on phones with less than half the download: files and large replies are sent compressed, and each section loads the first time it opens.
- Outbound arrows sit on the text's x-height midline (about 1 pixel high before), from the shared tokens (0.1.10).
- The API runs on Node.js 24.

### Fixed

- Spend, alarms, and lead counts refresh every half hour, not once a day.
- A signed-in owner no longer sees the sign-in form flash by while the session is checked.
- Dates and times read the same way everywhere.
- Keyboard focus stays in place after a press such as Approve, and is never left hidden under the top bar.
- At 400% zoom the top bar scrolls away, leaving the screen to the page, and long link names wrap. Add buttons say they open a dialog, the bell's name includes its count, and touch targets stay 44px on narrow phones.

### Security

- Only the owner's Cognito accounts may use the admin's API.
- The app bucket refuses requests without TLS, the API has a request ceiling, and every response sends neon1's Permissions-Policy and a two-year HSTS.
- Mail that forges a known brand is closed, not counted as a new lead.
```

## neon1-bright: v0.1.0

No `CHANGELOG.md` exists yet; this is the first, with a preamble. Every `package.json` already reads 0.1.0. The room line holds only if production gets LiveKit keys, and the AI line only with a production credit ledger.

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
