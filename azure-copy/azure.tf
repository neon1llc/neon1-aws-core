# azure-copy/azure.tf - The Azure side: a budget, a storage account that takes no keys, two containers, and the
# identity the copy job signs in as.

resource "azurerm_resource_group" "copy" {
  name     = "neon1-copy-${var.env}"
  location = var.location
}


# Alerts only; Azure budgets don't stop anything
resource "azurerm_consumption_budget_resource_group" "copy" {
  name              = "neon1-copy-${var.env}"
  resource_group_id = azurerm_resource_group.copy.id
  amount            = 2
  time_grain        = "Monthly"

  time_period {
    start_date = var.budget_start
  }

  notification {
    operator       = "GreaterThan"
    threshold      = 50
    contact_emails = [var.alert_email]
  }

  notification {
    operator       = "GreaterThan"
    threshold      = 100
    contact_emails = [var.alert_email]
  }
}


resource "random_id" "account" {
  byte_length = 4
}

resource "azurerm_storage_account" "copy" {
  name                            = "neon1copy${var.env}${random_id.account.hex}"
  resource_group_name             = azurerm_resource_group.copy.name
  location                        = azurerm_resource_group.copy.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  shared_access_key_enabled       = false
  allow_nested_items_to_be_public = false
}

resource "azurerm_storage_container" "copy" {
  for_each           = toset(["data", "logs"])
  name               = each.key
  storage_account_id = azurerm_storage_account.copy.id
}

# Unlocked on dev, and on prod until a copy has been restored. Locking cannot be undone
resource "azurerm_storage_container_immutability_policy" "copy" {
  for_each                              = azurerm_storage_container.copy
  storage_container_resource_manager_id = each.value.id
  immutability_period_in_days           = 35
  locked                                = var.locked
}

moved {
  from = azurerm_storage_container_immutability_policy.data
  to   = azurerm_storage_container_immutability_policy.copy["data"]
}

# 35 days for data, as the privacy policy says of backups
resource "azurerm_storage_management_policy" "expire" {
  storage_account_id = azurerm_storage_account.copy.id

  dynamic "rule" {
    for_each = { data = 35, logs = var.log_days }
    content {
      name    = rule.key
      enabled = true

      filters {
        blob_types   = ["blockBlob"]
        prefix_match = ["${rule.key}/"]
      }

      actions {
        base_blob {
          delete_after_days_since_creation_greater_than = rule.value
        }
      }
    }
  }
}


# The job's identity trusts one AWS role, through the account's own token issuer
resource "azurerm_user_assigned_identity" "job" {
  name                = "neon1-copy-${var.env}-job"
  resource_group_name = azurerm_resource_group.copy.name
  location            = azurerm_resource_group.copy.location
}

resource "azurerm_federated_identity_credential" "job" {
  name                      = "aws-lambda"
  user_assigned_identity_id = azurerm_user_assigned_identity.job.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = var.issuer
  subject                   = aws_iam_role.job.arn
}

# Adds new blobs; reads, replaces, and deletes nothing
resource "azurerm_role_definition" "writer" {
  name  = "neon1-copy-${var.env}-writer"
  scope = azurerm_storage_account.copy.id

  permissions {
    data_actions = [
      "Microsoft.Storage/storageAccounts/blobServices/containers/blobs/add/action",
    ]
  }

  assignable_scopes = [azurerm_storage_account.copy.id]
}

resource "azurerm_role_assignment" "job" {
  scope              = azurerm_storage_account.copy.id
  role_definition_id = azurerm_role_definition.writer.role_definition_resource_id
  principal_id       = azurerm_user_assigned_identity.job.principal_id
}

# Whoever applies this can read the copies back, to restore
data "azurerm_client_config" "current" {}

resource "azurerm_role_assignment" "restore" {
  scope                = azurerm_storage_account.copy.id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = data.azurerm_client_config.current.object_id
}


output "storage_account" {
  value = azurerm_storage_account.copy.name
}
