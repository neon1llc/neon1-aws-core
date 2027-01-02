# Credits dev stack

The `credits-dev/` stack keeps `neon1-credits-dev`, the ledger of dev's AI credit. AI credit was removed from bright and 1NEON, so neither reads or writes it. Admin's dev portal may still read it. The table and its rows stay until Pradeep says to delete them. `dev-guard`'s test role still reads the table's status to prove a stop works.

```sh
export AWS_PROFILE=neon1
make plan STACK=credits-dev
make apply STACK=credits-dev
```
