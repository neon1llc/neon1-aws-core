# github/site.tf - The role neon1-site deploys with: sync the bucket, switch the live release, and invalidate the
# distribution, nothing else.


resource "aws_iam_role" "site_deploy" {
  name               = "github-neon1-site-deploy"
  description        = "GitHub Actions deploys for ${local.repos.site_deploy}"
  assume_role_policy = data.aws_iam_policy_document.trust["site_deploy"].json
}


# The live router names the one store it reads, so the deploy role's grant follows it if it is ever replaced
data "aws_cloudfront_function" "site_router" {
  name  = "neon1-site-router"
  stage = "LIVE"
}


# List and write the site bucket, switch the live release, and invalidate the distribution
data "aws_iam_policy_document" "site_deploy" {
  statement {
    sid       = "ListSite"
    actions   = ["s3:ListBucket"]
    resources = [local.site_bucket_arn]
  }

  statement {
    sid       = "WriteSite"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.site_bucket_arn}/*"]
  }

  # bright's files under bright/ are bright's own release to write (neon1-bright), never the site's
  statement {
    sid       = "LeaveBrightFiles"
    effect    = "Deny"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.site_bucket_arn}/bright/*"]
  }

  # A release carries the public stylesheets earlier releases used, so recorded visits still draw (neon1-site's deploy.py)
  statement {
    sid       = "ReadStyles"
    actions   = ["s3:GetObject"]
    resources = ["${local.site_bucket_arn}/kept-styles/b/*", "${local.site_bucket_arn}/releases/*/b/*.css"]
  }

  statement {
    sid       = "Invalidate"
    actions   = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"]
    resources = ["arn:aws:cloudfront::${local.account}:distribution/${var.site_distribution_id}"]
  }

  # Switch the live release in the site stack's neon1-site-release, and no other store: the account also
  # holds dev's, with the key that signs dev's cookies
  statement {
    sid = "SwitchRelease"
    actions = [
      "cloudfront:DescribeKeyValueStore",
      "cloudfront-keyvaluestore:DescribeKeyValueStore",
      "cloudfront-keyvaluestore:GetKey",
      "cloudfront-keyvaluestore:ListKeys",
      "cloudfront-keyvaluestore:PutKey",
      "cloudfront-keyvaluestore:UpdateKeys",
    ]
    resources = [one(data.aws_cloudfront_function.site_router.key_value_store_associations)]
  }
}


# Attach the deploy policy to the site deploy role
resource "aws_iam_role_policy" "site_deploy" {
  name   = "deploy"
  role   = aws_iam_role.site_deploy.id
  policy = data.aws_iam_policy_document.site_deploy.json
}
