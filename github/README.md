# github

Lets GitHub Actions reach AWS without stored keys. It holds the account's GitHub OIDC provider, the roles below, and the permission boundaries those roles must put on any function role they create. A production role is trusted only for `main` of one repository, matched by owner and repository ID as well as name.

| Role | Repository | What it can do |
|---|---|---|
| `github-neon1-site-deploy` | neon1llc/neon1-site | List and write the site bucket, and invalidate the site distribution. |
| `github-neon1-infra-terraform` | neon1llc/neon1-aws-core | Manage the `site` stack, read and write its state, and read this stack so CI can plan it. |
| `github-1neon-deploy` | neon1llc/neon1-1NEON | Write the app's files under `1NEON/`, upload code to the `1neon-prod-*` functions, and invalidate the CDN. |
| `github-1neon-terraform` | neon1llc/neon1-1NEON | Apply 1NEON's `infra/envs/prod`: its buckets, table, functions, user pool, HTTP API, schedule, alarms, texting number, and mail identity, each scoped to 1NEON's names or IDs. |
| `github-neon1-chat-terraform` | neon1llc/neon1-chat | Apply the assistant's `infra/`, which also ships its code: table, function, HTTP API, schedules, alarms, and budget. |
| `github-<app>-<env>-deploy` | neon1llc/neon1-bright, neon1-admin, neon1-amplify, neon1-notify, neon1-verify; on dev also neon1-chat | Plan one app's stack in one environment and ship its code. The `dev` role trusts the `dev` branch, the `prod` role `main`. See below. |

Roles that create function roles must attach their boundary (`boundaries.tf`) and can never remove it. The IDs that scope the user pool, the HTTP APIs, and the assistant's model are variables (`portal_user_pool_id`, `portal_api_id`, `chat_api_id`, `chat_model_id`). If one of those resources is replaced, put its new ID there and apply this stack before the other stack touches it. 1NEON's boundaries let its API invoke its own `1neon-<env>-worker`, and no other worker. bright's let it invoke `1neon-<env>-erased` and no other 1NEON function.

`app_envs` in `variables.tf` names the environments whose app roles and boundaries exist. Never take `prod` out: the next apply would remove production's.

The Terraform role can't change IAM, so a bad workflow can't grant itself more access. This stack is always applied by hand:

```bash
export AWS_PROFILE=neon1
make plan STACK=github
make apply STACK=github
```

An account can have only one provider for `token.actions.githubusercontent.com`. If one already exists, import it before the first apply:

```bash
terraform -chdir=github init
terraform -chdir=github import aws_iam_openid_connect_provider.github \
  arn:aws:iam::<account-id>:oidc-provider/token.actions.githubusercontent.com
```

After applying, store the role ARNs as repository variables:

```bash
gh variable set AWS_DEPLOY_ROLE_ARN --repo neon1llc/neon1-site \
  --body "$(terraform -chdir=github output -raw site_deploy_role_arn)"
gh variable set AWS_TERRAFORM_ROLE_ARN --repo neon1llc/neon1-aws-core \
  --body "$(terraform -chdir=github output -raw terraform_role_arn)"
```

## App deploy roles

`apps.tf` gives bright, admin, Amplify, notify, and neon1-verify a deploy role each for dev and for production, and Neo one for dev, all from `modules/app-deploy`. Their workflows run `terraform plan` and `apply`, so each role reads its own stack's settings and writes its own state, but it changes only part of the stack:

| Through GitHub | By hand on the Mac |
|---|---|
| Function code and settings, API routes and stages, web files, cache clearing | Tables, buckets and their rules, parameters, budgets, topics |
| bright, Amplify, and notify only: new functions, function permissions under their boundary, schedules, alarms, log settings, workflows | New roles and queues, sign-in pools and clients, API authorizers, DNS, mail, CloudFront, a role's trust, any boundary |
| | Everything in admin but function code, routes, and web files |
| | Anything deleted or replaced |

Each app's `scripts/apply-stack.mjs` reads the plan first and stops before any change when it holds something from the second column.

A role finds its API by name and admin's distribution by tag, so if one is replaced, apply this stack again. Each role trusts one workflow, `deploy.yml`, as it is on `dev` or `main`. So whoever can push to that branch can deploy, and function code runs with the function's own rights. After the first apply, set the secrets `AWS_DEV_DEPLOY_ROLE_ARN` and `AWS_PROD_DEPLOY_ROLE_ARN` in each repository from the `app_deploy_role_arns` output (secrets, because GitHub prints a variable's value and these hold the account number), and store the stack's private values, which only its deploy role reads:

```bash
aws ssm put-parameter --type SecureString --overwrite --name /neon1/deploy/bright-dev \
  --value file://infra/envs/dev/private.auto.tfvars
```

The bucket and distribution IDs default to the `site` stack's current values. Update them here if either one is replaced.
