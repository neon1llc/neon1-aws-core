# github/main.tf - GitHub Actions access to AWS through OIDC: no stored keys, and each role
# trusts only one repository's main branch, or its version tags where only a tag may change production.


# The account ID for ARNs, and the repository each role trusts
data "aws_caller_identity" "current" {}


locals {
  account   = data.aws_caller_identity.current.account_id
  oidc_host = "token.actions.githubusercontent.com"

  repos = {
    site_deploy      = "${var.github_org}/${var.site_repo}"
    terraform        = var.infra_subject
    portal_deploy    = var.portal_subject
    portal_terraform = var.portal_subject
    chat_terraform   = var.chat_subject
  }


  site_bucket_arn = "arn:aws:s3:::${var.site_bucket}"
  state_arn       = "arn:aws:s3:::${var.state_bucket}"
}


# One provider per account. AWS checks GitHub's certificate itself, so no thumbprint
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://${local.oidc_host}"
  client_id_list = ["sts.amazonaws.com"]
}


# Pushes to main only. Pull requests, other branches and environments get a
# different subject claim and can't assume any of these roles
data "aws_iam_policy_document" "trust" {
  for_each = { for name, repo in local.repos : name => repo if name != "terraform" }

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:sub"
      values   = ["repo:${each.value}:ref:refs/heads/main"]
    }
  }
}


# This repository's applies: version tags only, so a push to main can't change production
data "aws_iam_policy_document" "trust_release" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "${local.oidc_host}:sub"
      values   = ["repo:${local.repos.terraform}:ref:refs/tags/v*"]
    }
  }
}
