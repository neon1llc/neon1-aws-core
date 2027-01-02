# dashboards/data.tf - The resources whose metrics carry only an ID, looked up by name, so no list is kept by hand.


# Every HTTP API and its name
data "aws_apigatewayv2_apis" "all" {
  protocol_type = "HTTP"
}

data "aws_apigatewayv2_api" "each" {
  for_each = data.aws_apigatewayv2_apis.all.ids
  api_id   = each.value
}

# Every distribution as { alias or domain name = ID }
data "external" "distributions" {
  program = ["sh", "-c", <<-EOT
    aws cloudfront list-distributions --output json --query 'DistributionList.Items[].[Aliases.Items[0] || DomainName, Id]' |
      python3 -c 'import json, sys; print(json.dumps(dict(json.load(sys.stdin) or [])))'
  EOT
  ]
}
