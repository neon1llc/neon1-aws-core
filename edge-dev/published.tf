# edge-dev/published.tf - Values other stacks read, without remote state.


# --- Values other stacks read (no remote-state coupling) ---


# The github stack scopes the dev deploy role to these; 1NEON's dev stack scopes its app bucket
# to the distribution
resource "aws_ssm_parameter" "dev" {
  for_each = {
    bucket           = aws_s3_bucket.dev.id
    store_arn        = aws_cloudfront_key_value_store.dev.arn
    distribution_id  = aws_cloudfront_distribution.dev.id
    distribution_arn = aws_cloudfront_distribution.dev.arn
  }
  name  = "/neon1-site/dev/${each.key}"
  type  = "String"
  value = each.value
}
