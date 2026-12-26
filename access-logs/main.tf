# access-logs/main.tf - CloudFront access logs for security, in a private bucket that expires them.
#
# One record per request. Query strings, cookies, and referring addresses are left out, so codes,
# sessions, and whatever a referring page's address carries never reach the logs.


locals {
  bucket = "neon1-access-logs-${var.expected_account_id}"
}


# Private, encrypted, and HTTPS only; files expire on their own
resource "aws_s3_bucket" "logs" {
  bucket = local.bucket
}


resource "aws_s3_bucket_public_access_block" "logs" {
  bucket                  = aws_s3_bucket.logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}


resource "aws_s3_bucket_server_side_encryption_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}


resource "aws_s3_bucket_lifecycle_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    id     = "expire"
    status = "Enabled"
    filter {}

    expiration {
      days = var.retention_days
    }
  }
}


resource "aws_s3_bucket_policy" "logs" {
  bucket = aws_s3_bucket.logs.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "LogDelivery"
        Effect    = "Allow"
        Principal = { Service = "delivery.logs.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.logs.arn}/*"
        Condition = {
          StringEquals = { "aws:SourceAccount" = var.expected_account_id, "s3:x-amz-acl" = "bucket-owner-full-control" }
          ArnLike      = { "aws:SourceArn" = "arn:aws:logs:us-east-1:${var.expected_account_id}:delivery-source:*" }
        }
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.logs.arn, "${aws_s3_bucket.logs.arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
    ]
  })
}


# Standard logging (v2): a source per distribution, one destination, and a delivery joining each
resource "aws_cloudwatch_log_delivery_source" "cloudfront" {
  for_each     = var.distributions
  name         = "neon1-${each.key}-access"
  log_type     = "ACCESS_LOGS"
  resource_arn = "arn:aws:cloudfront::${var.expected_account_id}:distribution/${each.value}"
}


resource "aws_cloudwatch_log_delivery_destination" "logs" {
  name          = "neon1-access-logs"
  output_format = "json"

  delivery_destination_configuration {
    destination_resource_arn = aws_s3_bucket.logs.arn
  }
}


resource "aws_cloudwatch_log_delivery" "cloudfront" {
  for_each                 = var.distributions
  delivery_source_name     = aws_cloudwatch_log_delivery_source.cloudfront[each.key].name
  delivery_destination_arn = aws_cloudwatch_log_delivery_destination.logs.arn

  record_fields = [
    "date", "time", "c-ip", "c-port", "c-country", "asn", "x-host-header", "cs-method", "cs-uri-stem",
    "cs-protocol", "sc-status", "sc-bytes", "time-taken", "cs(User-Agent)",
    "ssl-protocol", "x-edge-location", "x-edge-result-type",
  ]

  s3_delivery_configuration {
    suffix_path = "${each.key}/{yyyy}/{MM}/{dd}"
  }

  depends_on = [aws_s3_bucket_policy.logs]
}
