# dev-guard/tests/scope.tftest.hcl - The guard watches and can stop only dev, never production.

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

  # Lambda takes 4 KB of settings in all, and IAM 6,144 characters in a managed policy
  assert {
    condition     = length(join(",", concat(local.roles, local.rules, local.tables, keys(local.functions)))) < 2900 && length(aws_iam_policy.operator.policy) < 6144
    error_message = "The guard's lists no longer fit in the function's settings or the operator's stop policy."
  }
}
