# Migrating `site/` to `edge/` in production (not done)

This branch renames the folder and moves the state key to `edge/terraform.tfstate`. Production state has not been moved.

1. Back up: `aws s3 cp s3://neon1-tfstate/site/terraform.tfstate ~/.backup/neon1/`.
2. Copy: `aws s3 cp s3://neon1-tfstate/site/terraform.tfstate s3://neon1-tfstate/edge/terraform.tfstate`.
3. `make plan STACK=edge`. It must show the same plan as `site` on main, with no new differences.
4. Merge only after step 3, apply `github` by hand (the apply role's state list already allows both keys), and watch the push run.
5. Later, drop `site/*` from the state ARNs in `github/main.tf` and delete the old state object.

Delete this file when the migration is done.
