# account/outputs.tf - Where the audit trail writes.


output "trail_arn" {
  description = "ARN of the account's audit trail"
  value       = aws_cloudtrail.account.arn
}

output "trail_bucket" {
  description = "Bucket the audit trail is written to"
  value       = aws_s3_bucket.trail.bucket
}
