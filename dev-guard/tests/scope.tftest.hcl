# dev-guard/tests/scope.tftest.hcl - The guard can stop dev and never production.

mock_provider "aws" {
  mock_data "aws_apigatewayv2_apis" {
    defaults = { ids = ["abc123"] }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
}

run "names_only_dev" {
  command = plan

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition     = alltrue([for name in concat(local.roles, local.rules, local.tables, keys(local.functions), local.apis) : strcontains(name, "dev") && !strcontains(name, "prod")])
    error_message = "Everything the guard watches or stops must be a dev resource."
  }

  assert {
    condition     = toset(one(one(aws_budgets_budget_action.stop["dev"].definition).iam_action_definition).roles) == toset(local.roles)
    error_message = "The billing stop and the usage stop must cover the same roles."
  }
}
