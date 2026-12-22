# github/admin.tf - The role that publishes the admin dashboard (neon1llc/neon1-admin) to admin.neon1.tech. Its Terraform is applied
# by hand from the admin repository; this role only ships the built app: write the prod bucket's files and clear the CDN.


# The prod bucket the admin stack creates (infra/envs/prod in neon1-admin)
locals {
  admin_bucket_arn = "arn:aws:s3:::${var.admin_prod_bucket}"
}


# Release tags and main only: a run from any other branch, pull request, or environment gets a different subject and is refused
data "aws_iam_policy_document" "admin_deploy_trust" {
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
      values   = ["repo:${var.admin_subject}:ref:refs/tags/v*", "repo:${var.admin_subject}:ref:refs/heads/main"]
    }
  }
}


resource "aws_iam_role" "admin_deploy" {
  name               = "github-neon1-admin-deploy"
  description        = "GitHub Actions publishes the dashboard for neon1llc/neon1-admin (release tags and main)"
  assume_role_policy = data.aws_iam_policy_document.admin_deploy_trust.json
}


# Sync the app's files, and clear the CDN after a deploy
data "aws_iam_policy_document" "admin_deploy" {
  statement {
    sid       = "ListApp"
    actions   = ["s3:ListBucket"]
    resources = [local.admin_bucket_arn]
  }

  statement {
    sid       = "WriteApp"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.admin_bucket_arn}/*"]
  }

  # Granted once the distribution exists (admin_prod_distribution_id)
  dynamic "statement" {
    for_each = var.admin_prod_distribution_id == "" ? [] : [var.admin_prod_distribution_id]
    content {
      sid       = "Invalidate"
      actions   = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"]
      resources = ["arn:aws:cloudfront::${local.account}:distribution/${statement.value}"]
    }
  }
}


resource "aws_iam_role_policy" "admin_deploy" {
  name   = "deploy"
  role   = aws_iam_role.admin_deploy.id
  policy = data.aws_iam_policy_document.admin_deploy.json
}


# Set as AWS_ADMIN_DEPLOY_ROLE_ARN in neon1-admin
output "admin_deploy_role_arn" {
  value = aws_iam_role.admin_deploy.arn
}
