# github/site.tf - The role neon1-site deploys with: sync the bucket, switch the live release, and invalidate the
# distribution, nothing else.


resource "aws_iam_role" "site_deploy" {
  name               = "github-neon1-site-deploy"
  description        = "GitHub Actions deploys for ${local.repos.site_deploy}"
  assume_role_policy = data.aws_iam_policy_document.trust["site_deploy"].json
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

  statement {
    sid       = "Invalidate"
    actions   = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"]
    resources = ["arn:aws:cloudfront::${local.account}:distribution/${var.site_distribution_id}"]
  }

  # Find the release store by name and switch the live release (site stack's neon1-site-release).
  # The store's ID is generated, so the grant names the account's stores; the site's is the only one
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
    resources = ["arn:aws:cloudfront::${local.account}:key-value-store/*"]
  }
}


# Attach the deploy policy to the site deploy role
resource "aws_iam_role_policy" "site_deploy" {
  name   = "deploy"
  role   = aws_iam_role.site_deploy.id
  policy = data.aws_iam_policy_document.site_deploy.json
}
