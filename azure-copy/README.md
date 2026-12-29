# azure-copy

Copies 1NEON data and chosen logs to Azure Blob Storage. Everything is encrypted with
an [age](https://github.com/FiloSottile/age) public key before it leaves AWS. The job signs in to Azure with a
short-lived AWS token, so no secret is stored. `azure-copy/` is the module; `azure-copy-dev/` and `azure-copy-prod/` are the stacks. Dev holds made-up data only and
copies every six days. Production copies data daily, locks it for 35 days, and waits for a "deploy".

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

The variables with no default go in an untracked `terraform.tfvars`.

`restore.mjs` brings the latest copy back, loads the table into a new one, compares it and the files with the
originals, and deletes the new table.

| Container | Holds | Kept |
|---|---|---|
| `data` | Table export, documents, records, and a manifest with checksums, tags, and keys | 35 days, unlocked retention on dev |
| `logs` | Selected log groups, with addresses, tokens, and emails removed | 90 days |

## Looking at the logs

`viewer/view.sh local <storage-account>` fetches the log copies, starts Elasticsearch, Logstash, and Kibana, and
writes the dashboard. `viewer/view.sh azure <storage-account>` does the same on an Azure VM that deletes its own
resource group after 3 hours. The private key never leaves the Mac.
