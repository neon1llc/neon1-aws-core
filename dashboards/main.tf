# dashboards/main.tf - Three CloudWatch dashboards: production, development, and cost and security.
# SEARCH expressions find resources by name, so a new function, table, or queue appears by itself. Development is
# every name with the word "dev"; production is every other name. Only free metrics are read, and no log queries.

locals {
  region = "us-east-1"
  home   = "https://us-east-1.console.aws.amazon.com/cloudwatch/home?region=us-east-1#"

  environments = {
    production  = { filter = "NOT dev", is_dev = false }
    development = { filter = "dev", is_dev = true }
  }

  # Metrics neon1's own code and log filters publish. A new one needs one line here. Set in_dev = false where only
  # production has the log filter, or the development graph would stay empty
  own_metrics = [
    { title = "Errors the apps logged", in_dev = false, schema = "{1NEON}", match = "(LoggedErrors OR MoneyErrors OR PagesCrashed)", stat = "Sum" },
    { title = "1NEON sign-in and access refusals", in_dev = true, schema = "{1NEON,Env}", match = "(MetricName=\"SignInFailed\" OR MetricName=\"RequestDenied\" OR MetricName=\"InspectionOpened\")", stat = "Sum" },
    { title = "1NEON outbox and timed passes", in_dev = true, schema = "{1NEON,Env}", match = "(MetricName=\"OutboxFailed\" OR MetricName=\"TimedStepsNotRun\")", stat = "Sum" },
    { title = "1NEON oldest waiting message (seconds)", in_dev = true, schema = "{1NEON,Env}", match = "MetricName=\"OutboxOldestAgeSec\"", stat = "Maximum" },
    { title = "bright pages crashed", in_dev = false, schema = "{bright}", match = "PagesCrashed", stat = "Sum" },
    { title = "Neo failures and daily cap", in_dev = false, schema = "{neon1-chat}", match = "(Failures OR CapReached)", stat = "Sum" },
  ]

  # One graph per line: the ten largest series of one metric across every resource of that kind
  service_graphs = [
    { title = "Lambda errors", schema = "{AWS/Lambda,FunctionName}", match = "MetricName=\"Errors\"", stat = "Sum" },
    { title = "Lambda throttles", schema = "{AWS/Lambda,FunctionName}", match = "MetricName=\"Throttles\"", stat = "Sum" },
    { title = "Lambda slowest 5% (ms)", schema = "{AWS/Lambda,FunctionName}", match = "MetricName=\"Duration\"", stat = "p95" },
    { title = "Lambda requests", schema = "{AWS/Lambda,FunctionName}", match = "MetricName=\"Invocations\"", stat = "Sum" },
    { title = "DynamoDB throttled requests", schema = "{AWS/DynamoDB,TableName,Operation}", match = "MetricName=\"ThrottledRequests\"", stat = "Sum" },
    { title = "DynamoDB read units", schema = "{AWS/DynamoDB,TableName}", match = "MetricName=\"ConsumedReadCapacityUnits\"", stat = "Sum" },
    { title = "DynamoDB write units", schema = "{AWS/DynamoDB,TableName}", match = "MetricName=\"ConsumedWriteCapacityUnits\"", stat = "Sum" },
    { title = "Queued messages", schema = "{AWS/SQS,QueueName}", match = "MetricName=\"ApproximateNumberOfMessagesVisible\"", stat = "Maximum" },
    { title = "Failed workflow runs", schema = "{AWS/States,StateMachineArn}", match = "MetricName=\"ExecutionsFailed\"", stat = "Sum" },
    { title = "Scheduled rules that couldn't deliver", schema = "{AWS/Events,RuleName}", match = "MetricName=\"FailedInvocations\"", stat = "Sum" },
    { title = "Notifications that failed", schema = "{AWS/SNS,TopicName}", match = "MetricName=\"NumberOfNotificationsFailed\"", stat = "Sum" },
  ]

  # HTTP APIs by name, and distributions by alias, split by the same word
  apis = { for env, e in local.environments : env => {
    for id, api in data.aws_apigatewayv2_api.each : api.name => id if strcontains(api.name, "dev") == e.is_dev
  } }
  distributions = { for env, e in local.environments : env => {
    for name, id in data.external.distributions.result : name => id if strcontains(name, "dev") == e.is_dev
  } }

  # Graph specs: title, stat, and the metrics rows CloudWatch reads
  environment_graphs = { for env, e in local.environments : env => concat(
    [for name, spec in {
      "API server errors (5xx)" = { metric = "5xx", stat = "Sum" }
      "API requests"            = { metric = "Count", stat = "Sum" }
      "API slowest 5% (ms)"     = { metric = "Latency", stat = "p95" }
      } : {
      title   = name
      stat    = spec.stat
      metrics = [for api, id in local.apis[env] : ["AWS/ApiGateway", spec.metric, "ApiId", id, { label = api }]]
    } if length(local.apis[env]) > 0],
    [for name, metric in { "Site requests" = "Requests", "Site server errors (% 5xx)" = "5xxErrorRate" } : {
      title                                = name
      stat                                 = metric == "Requests" ? "Sum" : "Average"
      metrics                              = [for site, id in local.distributions[env] : ["AWS/CloudFront", metric, "DistributionId", id, "Region", "Global", { label = site }]]
    } if length(local.distributions[env]) > 0],
    # AWS's metrics are labelled by resource name. Otherwise a lone series shows only the metric's name
    [for g in concat(
      [for s in local.service_graphs : merge(s, {
        names = { label = join(" ", [for d in slice(split(",", trim(s.schema, "{}")), 1, length(split(",", s.schema))) : "$${PROP('Dim.${d}')}"]) }
      })],
      [for s in local.own_metrics : merge(s, { names = {} }) if !e.is_dev || s.in_dev],
      ) : {
      title = g.title, stat = g.stat
      metrics = [
        [{ expression = "SEARCH('${g.schema} ${g.match} ${e.filter}', '${g.stat}')", id = "all", visible = false }],
        [merge({ expression = "SORT(all, ${g.stat == "Sum" ? "SUM" : "MAX"}, DESC, 10)", id = "top" }, g.names)],
      ]
    }],
  ) }

  cost_graphs = [
    { title = "Month's estimated charges (USD)", schema = "{AWS/Billing,Currency}", match = "MetricName=\"EstimatedCharges\"", stat = "Maximum", period = 21600 },
    { title = "Bedrock input tokens", schema = "{AWS/Bedrock,ModelId}", match = "MetricName=\"InputTokenCount\"", stat = "Sum", period = 3600 },
    { title = "Bedrock output tokens", schema = "{AWS/Bedrock,ModelId}", match = "MetricName=\"OutputTokenCount\"", stat = "Sum", period = 3600 },
    { title = "Log bytes taken in", schema = "{AWS/Logs,LogGroupName}", match = "MetricName=\"IncomingBytes\"", stat = "Sum", period = 3600 },
    { title = "Stored bytes by bucket", schema = "{AWS/S3,BucketName,StorageType}", match = "MetricName=\"BucketSizeBytes\"", stat = "Average", period = 86400 },
    { title = "Job machines' CPU (%)", schema = "{AWS/EC2,InstanceId}", match = "MetricName=\"CPUUtilization\"", stat = "Average", period = 300 },
    { title = "Sign-ins", schema = "{AWS/Cognito,UserPool,UserPoolClient}", match = "(MetricName=\"SignInSuccesses\" OR MetricName=\"SignInThrottles\")", stat = "Sum", period = 3600 },
    { title = "Email sent, bounced, and complained", schema = "{AWS/SES}", match = "(MetricName=\"Send\" OR MetricName=\"Bounce\" OR MetricName=\"Complaint\")", stat = "Sum", period = 3600 },
    { title = "Email bounce and complaint rates", schema = "{AWS/SES}", match = "(MetricName=\"Reputation.BounceRate\" OR MetricName=\"Reputation.ComplaintRate\")", stat = "Maximum", period = 3600 },
    { title = "Edge function errors and throttles", schema = "{AWS/CloudFront,FunctionName,Region}", match = "(MetricName=\"FunctionExecutionErrors\" OR MetricName=\"FunctionThrottles\")", stat = "Sum", period = 300 },
    { title = "Backup jobs", schema = "{AWS/Backup,BackupVaultName}", match = "(MetricName=\"NumberOfBackupJobsCompleted\" OR MetricName=\"NumberOfBackupJobsFailed\")", stat = "Sum", period = 86400 },
    { title = "Health checks (1 is up)", schema = "{AWS/Route53,HealthCheckId}", match = "MetricName=\"HealthCheckStatus\"", stat = "Minimum", period = 300 },
    { title = "Tally and operator sign-in", schema = "{Tally}", match = "(Refreshed OR OperatorSigninDaysLeft)", stat = "Minimum", period = 3600 },
  ]

  graphs = merge(local.environment_graphs, {
    "cost-security" = [for g in local.cost_graphs : {
      title = g.title, stat = g.stat, period = g.period
      # AWS publishes billing and health check metrics only in us-east-1, like everything else here
      metrics = [[{ expression = "SEARCH('${g.schema} ${g.match}', '${g.stat}', ${g.period})", id = "all" }]]
    }]
  })

  # Full width, one above the next, which is how a phone shows them
  intro = {
    type       = "text"
    x          = 0
    y          = 0
    width      = 24
    height     = 3
    properties = { markdown = "[Alarms](${local.home}alarmsV2:) · [AWS's own dashboards, one per service](${local.home}home:) · [All dashboards](${local.home}dashboards/)\n\nEach graph shows the ten largest. A graph with no data has had nothing to report in this time range." }
  }
}

resource "aws_cloudwatch_dashboard" "this" {
  for_each       = var.dashboards
  dashboard_name = "neon1-${each.value}"
  dashboard_body = jsonencode({
    start = each.value == "cost-security" ? "-P14D" : "-P1D"
    widgets = concat([local.intro], [for i, g in local.graphs[each.value] : {
      type = "metric", x = 0, y = 3 + i * 6, width = 24, height = 6
      properties = {
        title   = g.title
        region  = local.region
        view    = "timeSeries"
        stat    = g.stat
        period  = lookup(g, "period", 300)
        metrics = g.metrics
      }
    }])
  })
}
