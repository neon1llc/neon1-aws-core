# credits-dev/main.tf - The one AI-credit ledger for dev, shared by Bright, 1NEON and admin (@neon1llc/credits).
# Entries are append-only and keyed by the neon1 account id (the Cognito sub), so one balance spans every portal.
# Each portal's API role is granted this table in its own stack; this stack only creates the table.

locals {
  name = "neon1-credits-dev"
}

# pk CREDITS#<sub> holds one account's entries; gsi1 groups entries by month for admin's cost-versus-collected view
resource "aws_dynamodb_table" "credits" {
  name                        = local.name
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "pk"
  range_key                   = "sk"
  deletion_protection_enabled = true

  attribute {
    name = "pk"
    type = "S"
  }
  attribute {
    name = "sk"
    type = "S"
  }
  attribute {
    name = "gsi1pk"
    type = "S"
  }
  attribute {
    name = "gsi1sk"
    type = "S"
  }

  global_secondary_index {
    name            = "gsi1"
    projection_type = "ALL"

    key_schema {
      attribute_name = "gsi1pk"
      key_type       = "HASH"
    }
    key_schema {
      attribute_name = "gsi1sk"
      key_type       = "RANGE"
    }
  }

  # Entries over seven years old expire here, set by 1NEON through @neon1llc/credits, which carries paid balances forward first
  ttl {
    attribute_name = "ttl"
    enabled        = true
  }

  # A money ledger: recoverable to any second in the last 35 days
  point_in_time_recovery {
    enabled = true
  }
}

output "table_name" {
  description = "Name of the table"
  value       = aws_dynamodb_table.credits.name
}

output "table_arn" {
  description = "ARN of the table"
  value       = aws_dynamodb_table.credits.arn
}
