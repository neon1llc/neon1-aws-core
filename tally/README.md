# tally

One alarm for Tally, the record of timed work kept on the Mac. While Tally is healthy the Mac sends a reading (`Tally` / `Refreshed`) about every 15 minutes. Twelve hours without one sends an email through the topic `neon1-admin-prod-alerts`: Tally stopped, or the Mac has been asleep or off. A second email says when it is back.

It costs at most $0.40 a month. Apply by hand: `make plan STACK=tally`, then `make apply STACK=tally`.
