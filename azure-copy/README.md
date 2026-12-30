# azure-copy

Copies 1NEON data and chosen logs to Azure Blob Storage. Everything is encrypted with
an [age](https://github.com/FiloSottile/age) public key before it leaves AWS. The job signs in to Azure with a
short-lived AWS token, so no secret is stored. `azure-copy/` is the module; `azure-copy-dev/` and `azure-copy-prod/` are the stacks. Dev holds made-up data only and
copies every six days. Production copies data daily, keeps it 35 days (locked once a restore is proven), and waits for a "deploy".

Files are packed into blobs of about 64 MB, and the manifest says where each one starts.

Applied by hand, and not planned in CI, which has no Azure sign-in.

```bash
az login
cd azure-copy-dev          # or azure-copy-prod
(cd ../azure-copy/job && npm ci --omit=dev)
export AWS_PROFILE=neon1
for p in Storage ManagedIdentity Consumption; do az provider register --namespace Microsoft.$p --wait; done
terraform init
# The budget alert first
terraform apply -target=module.copy.azurerm_consumption_budget_resource_group.copy
terraform apply
```

The variables with no default go in an untracked `terraform.tfvars`. That includes two Healthchecks ping addresses
per environment: production data daily with 6 hours' grace, and logs (and dev data) every 6 days with 1 day's grace.
Healthchecks emails when a copy is late.

Production's recovery key is made with `./recovery-key.sh`, which keeps it in Bitwarden and on paper only.

`restore.mjs` has two uses, both explained at the top of the file. A check loads the table into a new one,
compares it and the files with the originals, and deletes it. A restore writes the table and files and keeps them,
without needing the originals. After a restore, adopt the new table into the 1NEON stack (`terraform import`, then
apply) to get back its expiry, point-in-time recovery, and deletion protection, and rebuild sign-ins with 1NEON's
`scripts/rebuild-sign-ins.mjs`. Cognito users are not in the copy.

Files the app won't let anyone download (infected, or not yet scanned) are left out and listed in the manifest.

| Container | Holds | Kept |
|---|---|---|
| `data` | Table export, documents, records, and a manifest with checksums, tags, and keys | 35 days; unlocked on dev, locked on prod after the first proven restore |
| `logs` | Selected log groups, with addresses, tokens, and emails removed | 75 days on prod, 90 on dev; the same 35-day lock as data |

## Looking at the logs

`viewer/view.sh local <storage-account>` fetches the log copies, starts Elasticsearch, Logstash, and Kibana, and
writes the dashboard. `viewer/view.sh azure <storage-account>` does the same on an Azure VM that deletes its own
resource group after 3 hours. The private key never leaves the Mac. The VM holds readable server logs while it lasts, as the privacy
policy says.
