# account/tests/variables.tftest.hcl - Offline input checks for the account stack.
# Usage: terraform -chdir=account test


mock_provider "aws" {}

# A malformed account ID fails at plan, before anything reaches AWS
run "rejects_non_account_id" {
  command = plan

  variables {
    expected_account_id = "not-an-account-id"
  }

  expect_failures = [var.expected_account_id]
}
