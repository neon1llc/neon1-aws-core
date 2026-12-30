# Recovery targets

How soon each service should be back, and how much recent data a failure could cost at most. Time counts from when neon1 starts on it, not from when it broke: neon1 is one person, so an outage overnight waits until morning. These are neon1's own aims, not a promise to clients.

| Service | Back within | Most data lost | How | Measured |
|---|---|---|---|---|
| neon1.tech | 15 minutes | None | [Roll back the release](rollback-site-release.md), or [restore one file](restore-site-object.md) | About 30 seconds to serve the earlier release (dev, December 25, 2026) |
| 1NEON, a bad release | 1 hour | None | Pause or cut off first, then ship the earlier release | Pause 17 seconds, cut off 13 seconds, earlier release live in 20 seconds after a 16-minute check run (dev, December 25, 2026) |
| 1NEON, damaged or deleted data | 4 hours | 5 minutes | Point-in-time restore to a side table, compare, then switch | Under 12 minutes for 398 MB and 282,000 items (dev, December 25, 2026). A production copy was restored on December 26, 2026 |
| 1NEON, the table or a bucket lost | 1 day | 1 day | Restore the daily backup, or its copy in the backup account (`account/backups.tf`) | From an AWS Backup: 8 minutes for a table of 104 MB and 289,594 items, 16 minutes for 300 files, 368 MB (dev, December 29, 2026) |
| bright, damaged data | 4 hours | 5 minutes | Point-in-time restore to a side table, compare, then switch | Not measured. Same method as 1NEON |
| bright, the table lost | 1 day | 1 day | Restore the daily backup (`account/backups.tf`) | Not measured |
| Sign-in accounts, all of them | 1 day | Passkeys, passwords, and authenticator codes: AWS can't export them | Make a new pool, then every account from the backed-up tables (1NEON's `scripts/rebuild-sign-ins.mjs`) | Accounts only: 4 made-up people in 6 seconds (dev, December 29, 2026) |
| Neo's chat | 1 hour | None: it keeps no conversations | Ship the earlier release | 11 seconds each way (dev, December 25, 2026) |
| Email and phone alerts (notify) | 1 hour | Alerts sent while it's down, and its log | Apply the earlier release | 32 seconds to apply, 55 seconds to go back (dev, December 25, 2026) |
| Admin | 1 day | 5 minutes | Ship the earlier release, or a point-in-time restore | Not measured |
| Visitor monitoring | 1 day | Up to all of it, 90 days at most | Ship the earlier release | Not measured |
| DNS and the certificate | 4 hours | None: kept as code | [Recover DNS or the certificate](recover-dns-certificate.md) | Not measured. Name servers elsewhere can hold an old answer longer |

Five minutes is how far DynamoDB's point-in-time recovery can lag. The daily backup runs at 5 AM Eastern and is kept 35 days, so a day is the most it can miss.

## When to look at this again

- After a drill or a real recovery: write the measured time in the table. If it ran past the target, fix the way back or change the target.
- Before the first client depends on something new, and when 1NEON's table passes ten times the size measured here.
- Twice a year, rehearse a restore: once from point-in-time recovery, and once from an AWS Backup (1NEON's `scripts/restore-drill.mjs`).
