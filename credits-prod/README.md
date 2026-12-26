# Credits production stack

The `credits-prod/` stack creates `neon1-credits-prod`, the append-only AI-credit ledger that Bright, 1NEON and admin share through `@neon1llc/credits`. Entries are keyed by the neon1 account id, so one balance covers every portal. Each portal grants its own API role access to this table in its own stack.

```sh
export AWS_PROFILE=neon1
cd credits-prod && terraform init && terraform plan -out=tfplan && terraform apply tfplan
```
