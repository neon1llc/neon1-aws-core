# github/apps.tf - Deploy roles for bright, admin, Amplify, notify, and neon1-verify, one per environment, and for Neo on dev.
#
# The dev role trusts deploy.yml on the repository's dev branch and the prod role the same file on main, by owner and repository ID, and nothing
# else: no tag, no pull request, no other branch. What a role may change is in modules/app-deploy. A production deploy is two
# runs started by hand: the first shows the plan, the second applies that plan and no other (each repository's deploy.yml).


# bright's sign-in client is on 1NEON's user pool in the same environment; 1NEON's stacks name the pools
data "aws_cognito_user_pools" "portal" {
  for_each = local.app_envs
  name     = "1neon-${each.key}"
}

data "aws_cognito_user_pools" "admin" {
  for_each = local.app_envs
  name     = "neon1-admin-${each.key}"
}

# Admin's distributions have random IDs, and only their tags tell them apart
data "aws_resourcegroupstaggingapi_resources" "admin_distribution" {
  for_each              = local.app_envs
  resource_type_filters = ["cloudfront:distribution"]

  tag_filter {
    key    = "Project"
    values = ["neon1-admin"]
  }
  tag_filter {
    key    = "Environment"
    values = [each.key]
  }
}


locals {
  app_envs   = toset(var.app_envs)
  app_branch = { dev = "dev", prod = "main" }

  site_files         = { dev = local.dev_bucket_arn, prod = local.site_bucket_arn }
  site_distributions = { dev = local.dev_dist_arn, prod = "arn:aws:cloudfront::${local.account}:distribution/${var.site_distribution_id}" }
  admin_distributions = {
    for env in local.app_envs : env => one(data.aws_resourcegroupstaggingapi_resources.admin_distribution[env].resource_tag_mapping_list[*].resource_arn)
  }

  # Dev's deploys are counted against its spending limit and say which version went live; production's aren't
  meters_deploys = { dev = true, prod = false }

  # Only dev's admin has made-up people who may look but not change
  admin_test_parameters = { dev = ["viewer_subjects"], prod = [] }

  # Terraform lists a pool's clients to read its sign-in page's look. Only dev deploys from GitHub need it: production's is applied by hand
  admin_lists_clients = { dev = ["cognito-idp:ListUserPoolClients"], prod = [] }

  # Only production's neon1-verify has a daily budget and a log filter of its own
  verify_reads = {
    dev = []
    prod = [
      { sid = "Budget", actions = ["budgets:ViewBudget", "budgets:ListTagsForResource"], resources = ["arn:aws:budgets::${local.account}:budget/neon1-verify-daily"] },
      { sid = "LogFilters", actions = ["logs:DescribeMetricFilters"], resources = ["arn:aws:logs:us-east-1:${local.account}:log-group:/aws/lambda/neon1-verify-prod:*", "arn:aws:logs:us-east-1:${local.account}:log-group:/aws/lambda/neon1-verify-prod"] },
    ]
  }

  zone_arn = "arn:aws:route53:::hostedzone/${var.zone_id}"

  # What a plan of admin's sign-in, web front, and the records it reuses compares
  admin_reads = {
    for env in local.app_envs : env => concat([
      { sid = "SignIn", actions = concat(["cognito-idp:DescribeUserPool", "cognito-idp:DescribeUserPoolClient", "cognito-idp:DescribeManagedLoginBranding", "cognito-idp:DescribeManagedLoginBrandingByClient", "cognito-idp:GetUserPoolMfaConfig", "cognito-idp:ListTagsForResource"], local.admin_lists_clients[env]), resources = data.aws_cognito_user_pools.admin[env].arns },
      { sid = "WebFront", actions = ["cloudfront:GetDistribution", "cloudfront:ListTagsForResource"], resources = compact([local.admin_distributions[env]]) },
      { sid = "WebParts", actions = ["cloudfront:DescribeFunction", "cloudfront:GetFunction", "cloudfront:GetOriginAccessControl", "cloudfront:GetResponseHeadersPolicy", "cloudfront:ListTagsForResource"], resources = [for part in ["function/neon1-admin-${env}-gate", "origin-access-control/*", "response-headers-policy/*"] : "arn:aws:cloudfront::${local.account}:${part}"] },
      { sid = "Zone", actions = ["route53:GetHostedZone", "route53:ListResourceRecordSets", "route53:ListTagsForResource"], resources = [local.zone_arn] },
      { sid = "Certificate", actions = ["acm:DescribeCertificate", "acm:GetCertificate", "acm:ListTagsForCertificate"], resources = ["arn:aws:acm:us-east-1:${local.account}:certificate/*"] },
      { sid = "Analyzer", actions = ["access-analyzer:GetAnalyzer", "access-analyzer:ListTagsForResource"], resources = ["arn:aws:access-analyzer:us-east-1:${local.account}:analyzer/neon1-external-access"] },
      { sid = "Ceilings", actions = ["iam:GetPolicy", "iam:GetPolicyVersion", "iam:ListPolicyVersions"], resources = ["arn:aws:iam::${local.account}:policy/neon1-boundary-admin-${env}*"] },
      { sid = "AccountLists", actions = ["acm:ListCertificates", "cognito-idp:DescribeUserPoolDomain", "cognito-idp:ListUserPools"], resources = ["*"] },
    ])
  }

  # One entry per product; the environment fills in the rest
  apps = merge([for env in local.app_envs : {
    "bright-${env}" = {
      env          = env
      subject      = "neon1llc@226603321/neon1-bright@1502745543"
      state_path   = "bright/${env}"
      prefix       = "bright-${env}"
      api_name     = "bright-${env}-api"
      boundary_arn = aws_iam_policy.boundary_bright[env].arn
      parameters   = [for name in ["doc_token_secret", "signing_key", "api_domain", "origin_secret", "client_id", "livekit_url", "livekit_api_key", "livekit_api_secret"] : "/bright/${env}/${name}"]
      files        = "${local.site_files[env]}/bright"
      distribution = local.site_distributions[env]
      live_names   = []
      reads = [
        { sid = "SignInClient", actions = ["cognito-idp:DescribeUserPoolClient", "cognito-idp:GetGroup"], resources = data.aws_cognito_user_pools.portal[env].arns },
        { sid = "Pools", actions = ["cognito-idp:ListUserPools"], resources = ["*"] },
        { sid = "Budget", actions = ["budgets:ViewBudget", "budgets:ListTagsForResource"], resources = ["arn:aws:budgets::${local.account}:budget/bright"] },
        { sid = "UploadScan", actions = ["guardduty:GetMalwareProtectionPlan", "guardduty:ListTagsForResource"], resources = ["arn:aws:guardduty:us-east-1:${local.account}:malware-protection-plan/*"] },
      ]
    }

    "neon1-amplify-${env}" = {
      env          = env
      subject      = "neon1llc@226603321/neon1-amplify@1463527745"
      state_path   = "neon1-amplify/${env}"
      prefix       = "neon1-amplify-${env}"
      api_name     = "neon1-amplify-${env}"
      boundary_arn = { dev = aws_iam_policy.boundary_amplify_dev.arn, prod = aws_iam_policy.boundary_amplify_prod.arn }[env]
      parameters   = []
      files        = ""
      distribution = ""
      live_names   = ["amplify"]
      reads = [
        { sid = "Budget", actions = ["budgets:ViewBudget", "budgets:ListTagsForResource"], resources = ["arn:aws:budgets::${local.account}:budget/neon1-amplify-${env}"] },
        { sid = "TableKey", actions = ["kms:DescribeKey"], resources = ["arn:aws:kms:us-east-1:${local.account}:key/*"] },
      ]
    }

    "neon1-notify-${env}" = {
      env          = env
      subject      = "neon1llc@226603321/neon1-notify@1464512573"
      state_path   = "neon1-notify/${env}"
      prefix       = "neon1-notify-${env}"
      api_name     = ""
      boundary_arn = aws_iam_policy.boundary_notify[env].arn
      parameters   = []
      files        = ""
      distribution = ""
      live_names   = ["notify"]
      reads = [
        { sid = "Replies", actions = ["s3:GetBucket*", "s3:GetAccelerateConfiguration", "s3:GetEncryptionConfiguration", "s3:GetLifecycleConfiguration", "s3:GetReplicationConfiguration", "s3:ListBucket", "s3:ListTagsForResource"], resources = ["arn:aws:s3:::neon1-notify-inbound-${env}-${local.account}"] },
        { sid = "ReplyRecord", actions = ["route53:GetHostedZone", "route53:ListResourceRecordSets"], resources = [local.zone_arn] },
        { sid = "Mail", actions = ["ses:GetConfigurationSet", "ses:ListTagsForResource"], resources = ["arn:aws:ses:us-east-1:${local.account}:configuration-set/neon1-notify-${env}"] },
        { sid = "ReplyRules", actions = ["ses:DescribeActiveReceiptRuleSet", "ses:DescribeReceiptRule", "ses:DescribeReceiptRuleSet"], resources = ["*"] },
      ]
    }

    # No ceiling, so no IAM change: admin's roles, sign-in, front door, alarms, and event rules change only by hand
    "neon1-admin-${env}" = {
      env          = env
      subject      = "neon1llc@226603321/neon1-admin@1462047412"
      state_path   = "neon1-admin/${env}"
      prefix       = "neon1-admin-${env}"
      api_name     = "neon1-admin-${env}"
      boundary_arn = ""
      parameters   = [for name in concat(["origin_secret", "owner_subjects"], local.admin_test_parameters[env]) : "/neon1-admin/${env}/${name}"]
      files        = "arn:aws:s3:::neon1-admin-${env}-${local.account}"
      distribution = coalesce(local.admin_distributions[env], "none")
      live_names   = ["admin-api", "admin-web"]
      reads        = local.admin_reads[env]
    }

    # No ceiling, so no IAM change: a deploy ships its code, and the rest is by hand
    "neon1-verify-${env}" = {
      env          = env
      subject      = "neon1llc@226603321/neon1-verify@1512953312"
      state_path   = "neon1-verify/${env}"
      prefix       = "neon1-verify-${env}"
      api_name     = ""
      boundary_arn = ""
      parameters   = [for name in ["key", "function_arn"] : "/neon1-verify/${env}/${name}"]
      files        = ""
      distribution = ""
      live_names   = ["verify"]
      reads        = local.verify_reads[env]
    }
  }]...)

  # Dev only. Neo's production role is in chat.tf
  dev_apps = {
    "neon1-chat-dev" = {
      env          = "dev"
      subject      = "neon1llc@226603321/neon1-chat@1450393950"
      state_path   = "neon1-chat/dev"
      prefix       = "neon1-chat-dev"
      api_name     = "neon1-chat-dev"
      boundary_arn = aws_iam_policy.boundary_chat_dev.arn
      parameters   = [for name in ["api_domain", "origin_secret", "hash_salt", "turnstile_secret"] : "/neon1-chat/dev/${name}"]
      files        = ""
      distribution = ""
      live_names   = ["chat"]
      reads        = []
    }
  }
}


# One deploy role for each app and environment
module "app_deploy" {
  source   = "./modules/app-deploy"
  for_each = merge(local.apps, local.dev_apps)

  name             = each.key
  account          = local.account
  provider_arn     = aws_iam_openid_connect_provider.github.arn
  subject          = "repo:${each.value.subject}:ref:refs/heads/${local.app_branch[each.value.env]}"
  state_bucket     = var.state_bucket
  state_path       = each.value.state_path
  prefix           = each.value.prefix
  api_name         = each.value.api_name
  boundary_arn     = each.value.boundary_arn
  parameters       = each.value.parameters
  files            = each.value.files
  distribution_arn = each.value.distribution == "none" ? "" : each.value.distribution
  live_names       = local.meters_deploys[each.value.env] ? each.value.live_names : []
  live_check       = contains(["neon1-admin", "neon1-notify", "neon1-verify"], trimsuffix(each.key, "-${each.value.env}")) ? each.key : ""
  meter            = local.meters_deploys[each.value.env]
  reads            = each.value.reads
}


# Set as AWS_DEV_DEPLOY_ROLE_ARN and AWS_PROD_DEPLOY_ROLE_ARN in each repository
output "app_deploy_role_arns" {
  description = "The deploy role of each app and environment, by name."
  value       = { for name, app in module.app_deploy : name => app.role_arn }
}
