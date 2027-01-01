# dashboards/dashboards.tftest.hcl - The bodies render, keep development and production apart, and stay inside
# CloudWatch's limits. No AWS access.

mock_provider "aws" {
  mock_data "aws_apigatewayv2_apis" {
    defaults = { ids = ["a1", "a2"] }
  }
}

mock_provider "external" {
  mock_data "external" {
    defaults = { result = { "neon1.tech" = "SITE", "dev.neon1.tech" = "DEVSITE" } }
  }
}

override_data {
  target = data.aws_apigatewayv2_api.each["a1"]
  values = { name = "example-prod" }
}

override_data {
  target = data.aws_apigatewayv2_api.each["a2"]
  values = { name = "example-dev" }
}

variables {
  expected_account_id = "000000000000"
}

run "bodies" {
  command = plan

  assert {
    condition     = length(aws_cloudwatch_dashboard.this) == 3
    error_message = "There are three dashboards."
  }
  assert {
    condition     = strcontains(aws_cloudwatch_dashboard.this["production"].dashboard_body, "example-prod") && !strcontains(aws_cloudwatch_dashboard.this["production"].dashboard_body, "example-dev") && !strcontains(aws_cloudwatch_dashboard.this["production"].dashboard_body, "DEVSITE")
    error_message = "Production shows production only."
  }
  assert {
    condition     = strcontains(aws_cloudwatch_dashboard.this["development"].dashboard_body, "example-dev") && !strcontains(aws_cloudwatch_dashboard.this["development"].dashboard_body, "example-prod")
    error_message = "Development shows development only."
  }
  assert {
    condition     = !strcontains(aws_cloudwatch_dashboard.this["development"].dashboard_body, "Errors the apps logged") && strcontains(aws_cloudwatch_dashboard.this["production"].dashboard_body, "Errors the apps logged")
    error_message = "A graph that only production can fill stays off development."
  }
  assert {
    condition     = strcontains(aws_cloudwatch_dashboard.this["development"].dashboard_body, "PROP('Dim.TopicName')")
    error_message = "AWS's metrics are labelled by resource name."
  }
  assert {
    condition     = alltrue([for d in aws_cloudwatch_dashboard.this : length(jsondecode(d.dashboard_body).widgets) <= 500])
    error_message = "CloudWatch takes at most 500 widgets."
  }
  assert {
    condition     = alltrue(flatten([for d in aws_cloudwatch_dashboard.this : [for w in jsondecode(d.dashboard_body).widgets : [for m in try(w.properties.metrics, []) : try(length(regex("SEARCH\\('[^']*'", m[0].expression)) <= 1024, true)]]]))
    error_message = "A search is at most 1024 characters."
  }
}
