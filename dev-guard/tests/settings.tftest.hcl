# dev-guard/tests/settings.tftest.hcl - The guard's settings, with every ARN and ID at its real length, fit in the 4 KB Lambda allows.

mock_provider "aws" {
  mock_data "aws_apigatewayv2_apis" {
    defaults = { ids = ["abc1234567"] }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
  mock_resource "aws_iam_policy" {
    defaults = { arn = "arn:aws:iam::000000000000:policy/neon1-dev-spend-stop-operator" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::000000000000:role/neon1-dev-guard" }
  }
  mock_resource "aws_cloudwatch_event_rule" {
    defaults = { arn = "arn:aws:events:us-east-1:000000000000:rule/neon1-dev-guard" }
  }
  mock_resource "aws_lambda_function" {
    defaults = { arn = "arn:aws:lambda:us-east-1:000000000000:function:neon1-dev-guard" }
  }
}

run "settings_fit" {
  command = apply

  variables {
    expected_account_id = "000000000000"
  }

  assert {
    condition     = length("CONFIG${aws_lambda_function.guard.environment[0].variables.CONFIG}") < 4096
    error_message = "The guard's settings no longer fit in a function's 4 KB."
  }
}
