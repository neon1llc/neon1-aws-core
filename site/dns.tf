# site/dns.tf - Address records that point at the distribution.


# --- DNS: apex, www, and mta-sts alias straight to the CDN (A + AAAA) ---
resource "aws_route53_record" "alias" {
  for_each = {
    for pair in setproduct([var.domain, local.www, local.mta_sts, local.standby], ["A", "AAAA"]) : "${pair[0]}-${pair[1]}" => pair
  }

  zone_id = var.zone_id
  name    = each.value[0]
  type    = each.value[1]

  # Take over the hand-made records in place (UPSERT) rather than failing on conflict
  allow_overwrite = true

  alias {
    name                   = aws_cloudfront_distribution.site.domain_name
    zone_id                = aws_cloudfront_distribution.site.hosted_zone_id
    evaluate_target_health = false
  }
}
