# edge-dev/dns.tf - dev.neon1.tech and standby-dev.neon1.tech (A and AAAA).


# The dev site
resource "aws_route53_record" "dev" {
  for_each = toset(["A", "AAAA"])

  zone_id = var.zone_id
  name    = local.host
  type    = each.key

  alias {
    name                   = aws_cloudfront_distribution.dev.domain_name
    zone_id                = aws_cloudfront_distribution.dev.hosted_zone_id
    evaluate_target_health = false
  }
}


# The same distribution under a second name, to look at the standby page
resource "aws_route53_record" "standby_dev" {
  for_each = toset(["A", "AAAA"])

  zone_id = var.zone_id
  name    = local.standby_host
  type    = each.key

  alias {
    name                   = aws_cloudfront_distribution.dev.domain_name
    zone_id                = aws_cloudfront_distribution.dev.hosted_zone_id
    evaluate_target_health = false
  }
}
