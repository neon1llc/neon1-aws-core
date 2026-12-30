# site

Static hosting for neon1.tech: private S3 origin, CloudFront with Origin Access Control, an ACM certificate for `neon1.tech` and `*.neon1.tech`, and Route 53 A/AAAA aliases for the apex and `www`. The hosted zone and mail records are outside this stack.

```bash
export AWS_PROFILE=neon1
terraform init
terraform plan
terraform apply
```

State is in `s3://neon1-tfstate/site/terraform.tfstate` (versioned bucket, S3-native lock file). The state bucket was created once with the AWS CLI before the first `init`.

To deploy content, sync the site build into the `bucket` output and invalidate the `distribution_id` output.

## 1NEON at /1NEON

The distribution also serves the 1NEON portal (neon1llc/neon1-1NEON):

- `/1NEON/api/*` goes to the portal's HTTP API, uncached, with cookies and query strings forwarded.
- `/1NEON*` goes to the portal's private bucket. `functions/portal-router.js` serves the app shell for app routes.
- Both routers send `www.neon1.tech` to the same path and query on the apex with a 301, so neon1.tech is the one canonical host.
- The default behavior uses `functions/site-router.js` for page paths. It replaces the old distribution-wide error pages that sent 403 and 404 to `/index.html`, which would have turned portal API errors into the marketing page.
- Releases: neon1-site's deploy uploads each release whole under `releases/<id>/`, then sets the `release` key in the `neon1-site-release` key value store. The site router reads it and serves pages, scripts, and styles from that folder, so every visitor moves to the new release at once, with no invalidation (new paths mean new cache keys). Fonts, media, and `.well-known` stay shared at the bucket's top. With no valid release set, the top level serves, as before releases.

The portal's origin domains come from SSM parameters `/1neon/prod/app_bucket_domain` and `/1neon/prod/api_domain`, which the 1NEON stack publishes. Apply that stack before this one.

## bright at /bright

With `bright = true` the distribution also serves bright (neon1llc/neon1-bright, `infra/envs/prod`), the way `edge-dev/` serves it on dev but without the dev gate or noindex (`bright.tf`):

- `/bright/api/*` goes to bright's HTTP API with its secret header, uncached, with the portal API's request policy and the standby guard.
- `/bright/sims/phet/*`, `/bright/sims/*`, and `/bright*` serve bright's files from `bright/` in this bucket, outside the site's releases, each with its own headers. `functions/bright-router.js` lets through the same paths as the dev gate and gives app routes the shell. The order matters, and a test checks it.

`bright` is off by default, because the plan reads `/bright/prod/api_domain` and `/bright/prod/origin_secret`. Apply bright's production stack first, then turn it on. The CI roles in `github/` may read those two names.

## MTA-STS host

`mta-sts.neon1.tech` is an alias on the same distribution, covered by the wildcard certificate. Both routers send every path on it except `/.well-known/mta-sts.txt` to the apex, so it serves only the MTA-STS policy (from neon1-site). The `_mta-sts` record that versions the policy is in `dns/`.

## Standby

`standby.neon1.tech` is an alias on this distribution that serves the standby screen only while the switch is on (off, every address on it is not found), a page in neon1-site's release at `/0.02114327026183836867574769946219965694743118463914`: the neon1 mark on off-black, and nothing else. It serves all the time. The `standby` key in the release store turns it on for every address:

```bash
AWS_PROFILE=neon1 scripts/standby.sh on        # every address goes to standby.neon1.tech/0.02114327026183836867574769946219965694743118463914
AWS_PROFILE=neon1 scripts/standby.sh off
AWS_PROFILE=neon1 scripts/standby.sh status
```

While it's on, the apex, `www`, `mta-sts`, and `/1NEON` redirect (302, never cached) to the screen, the unclaimed names in `catchall/` do the same from their own store (the script sets both), and `/1NEON/api/*`, `/chat/api/*`, and `/bright/api/*` answer 503. `.well-known` (mail servers and scanners) and the MTA-STS policy file still answer. `auth.neon1.tech` is Cognito's own domain and can't redirect, and it has no page of its own to find. The value `on` picks the screen; another reason (say `/maintenance`) is a line in `standbyPage` and `standbyFile`, a page under neon1-site's `standby/`, and its name as the key's value.

Before the first `on`: neon1-site's release with the `standby/` folder is live, and this stack is applied. `standby-dev.neon1.tech` (behind the dev sign-in) always shows the screen on dev, with no switch; it is where to look at the screen while production's is off.

### Maintenance page

A product that isn't up shows one page at every address under its path: what it is, why it's down, the window, and links, with a 503, `Retry-After`, `no-store`, and `noindex`. `functions/maintenance.js` holds each product's text and window, `functions/maintenance-files.js` its styles and the logo's flicker, and `maintenance.tf` says which paths show it. A live product (`neon1` for the site, `1NEON`, `neo`, or `bright`) is switched with no deploy: its router sends its pages to `/maintenance/<product>/`, and its API answers 503. Once the window is over, the page says the work is taking longer and shows no times. To move the end without a deploy:

```bash
AWS_PROFILE=neon1 scripts/maintenance.sh dev 1NEON on until=2027-01-02T03:00-05:00   # closes it on dev; Eastern, with its offset
AWS_PROFILE=neon1 scripts/maintenance.sh dev 1NEON set until=2027-01-02T05:00-05:00  # moves the end; stays closed
AWS_PROFILE=neon1 scripts/maintenance.sh dev 1NEON off                               # opens it
AWS_PROFILE=neon1 scripts/maintenance.sh prod 1NEON status
AWS_PROFILE=neon1 scripts/maintenance.sh prod 1NEON clear --confirm-production       # opens it and drops the key
```

Name `dev` or `prod` every time, and add `--confirm-production` to anything that changes production. `on` writes the window, waits for it to reach CloudFront's edges, and then switches on. For up to a minute after any change, edges disagree: a visitor can see the product on one load and the maintenance page on the next. The script waits and prints `Settled` when that has passed. `on` waits twice, so it takes about 3 minutes; `off` takes about 90 seconds. While 1NEON or bright is closed on production, its payment webhooks get the 503 too, and the payment service delivers them again later. admin has no switch: it has one user, who must always get in.

`on` and `set` also take `from`, `reason`, and `about`. `on` starts afresh; `set` changes what it names and keeps the rest. A window set while a product is open is listed ahead of time. `/maintenance/` explains a window and lists what's scheduled; `off` takes a product off the list. `/<product>/signin/` shows a read-only login. No read-only sign-in exists yet, so its form sends and keeps nothing, and says it isn't open. After a change to either function, run CloudFront's `test-function` on dev: its runtime refuses some JavaScript that Node accepts.

## Response headers

The site (`neon1-site-headers`) and the portal (`neon1-1neon-headers`) each send a Content Security Policy, two-year HSTS with subdomains and preload (neon1.tech is on browsers' preload lists, so every subdomain must keep serving HTTPS), `nosniff`, `DENY` framing, a strict referrer policy, and a Permissions-Policy that turns off device and payment access. The HSTS and Permissions-Policy values are shared locals, because HSTS applies to the whole host. The site's policy allows only same-origin scripts, styles, fonts, and connections, plus `data:` images, so neon1-site has no inline scripts or styles.

The bucket policy also lets CloudFront list the bucket, so a missing file comes back as 404 rather than 403. Query strings aren't forwarded to S3, so a listing can't be requested through the CDN.
