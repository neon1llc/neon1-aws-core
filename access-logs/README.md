# Access logs

CloudFront access logs for neon1.tech and the catch-all distribution, kept 90 days in a private bucket for security. Query strings and cookies are never logged.

Applied by hand:

```sh
make plan STACK=access-logs
make apply STACK=access-logs
```
