# account/state-bucket.tf - Terraform's state bucket refuses plain HTTP and keeps earlier versions, and the billing tag
# that splits Neo's Bedrock spend from the rest is active. The policy and the tag were set by hand on 2026-11-28 and
# 2026-11-30, and these resources write the same values. Import blocks would be cleaner but break the mocked tests in tests/guards.tftest.hcl.

# State is read and written over HTTPS only
resource "aws_s3_bucket_policy" "tfstate" {
  bucket = "neon1-tfstate"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = ["arn:aws:s3:::neon1-tfstate", "arn:aws:s3:::neon1-tfstate/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

# Every state write keeps the one before it. The daily backup needs this too (backups.tf)
resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = "neon1-tfstate"
  versioning_configuration { status = "Enabled" }

  lifecycle { prevent_destroy = true }
}

# Cost Explorer and the neon1-chat-prod budget read Neo's spend by the role's Project tag
resource "aws_ce_cost_allocation_tag" "project" {
  tag_key = "iamPrincipal/Project"
  status  = "Active"
}
