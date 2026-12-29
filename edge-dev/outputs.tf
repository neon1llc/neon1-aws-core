# edge-dev/outputs.tf - Names the dev deploy, the github stack, and 1NEON's dev stack need.


# The dev bucket and distribution
output "bucket" {
  description = "Name of the bucket"
  value       = aws_s3_bucket.dev.id
}


output "distribution_id" {
  description = "ID of the CloudFront distribution"
  value       = aws_cloudfront_distribution.dev.id
}


# The store holding the gate key, the dev release, and branch previews
output "store_arn" {
  description = "ARN of the store holding the gate key, the dev release, and branch previews"
  value       = aws_cloudfront_key_value_store.dev.arn
}


# Where dev is served
output "url" {
  description = "Address dev is served at"
  value       = "https://${local.host}/"
}
