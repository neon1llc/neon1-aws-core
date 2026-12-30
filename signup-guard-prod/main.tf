# signup-guard-prod/main.tf - Who may not sign up in production: blocked addresses, flagged domains, the refreshed public lists,
# and review requests (@neon1llc/signup-guard). Shared by 1NEON, Bright, and admin; each portal's role is granted it
# in its own stack.

resource "aws_dynamodb_table" "guard" {
  name                        = "neon1-signup-guard-prod"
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

  # Review requests expire after a year
  ttl {
    attribute_name = "ttl"
    enabled        = true
  }

  # The owner's lists can't be rebuilt from anywhere else
  point_in_time_recovery {
    enabled = true
  }
}

output "table_name" {
  description = "Name of the table"
  value       = aws_dynamodb_table.guard.name
}
