# dev-guard/tests/settings.tftest.hcl - Each function's settings, with every ARN and ID at its real length, fit in the 4 KB Lambda allows.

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

  # Lambda measures the settings as JSON, where each quotation mark inside a value takes two characters. A plan doesn't
  # check it, so an apply would fail. 3,072 leaves a quarter of the 4,096 free
  assert {
    condition     = alltrue([for f in concat([aws_lambda_function.guard], values(aws_lambda_function.budgets)) : length(jsonencode(f.environment[0].variables)) <= 3072])
    error_message = "A function's settings take more than 3,072 of Lambda's 4,096 characters: ${jsonencode({ for f in concat([aws_lambda_function.guard], values(aws_lambda_function.budgets)) : f.function_name => length(jsonencode(f.environment[0].variables)) })}"
  }

  # The lists ship with the code, so the guard must be told where they are
  assert {
    condition     = contains([for s in data.archive_file.guard.source : s.filename], aws_lambda_function.guard.environment[0].variables.LISTS)
    error_message = "The guard's lists aren't in its package."
  }
}
