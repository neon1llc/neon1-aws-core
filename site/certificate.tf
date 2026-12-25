# site/certificate.tf - TLS certificate and its validation records.


# --- TLS: apex + wildcard so any future subdomain (www, portal, dev...) is covered ---
resource "aws_acm_certificate" "site" {
  domain_name               = var.domain
  subject_alternative_names = ["*.${var.domain}"]
  validation_method         = "DNS"

  lifecycle { create_before_destroy = true }
}

resource "aws_route53_record" "cert_validation" {
  for_each = local.cert_validation_domains

  zone_id         = var.zone_id
  name            = one([for o in aws_acm_certificate.site.domain_validation_options : o.resource_record_name if o.domain_name == each.key])
  type            = one([for o in aws_acm_certificate.site.domain_validation_options : o.resource_record_type if o.domain_name == each.key])
  records         = [one([for o in aws_acm_certificate.site.domain_validation_options : o.resource_record_value if o.domain_name == each.key])]
  ttl             = 300
  allow_overwrite = true
}

# The record was keyed by its generated name before; moving it keeps the live record in place
moved {
  from = aws_route53_record.cert_validation["_82236c9f042662591db257322757db71.neon1.tech."]
  to   = aws_route53_record.cert_validation["neon1.tech"]
}

# Wait for ACM to issue before the distribution uses the certificate
resource "aws_acm_certificate_validation" "site" {
  certificate_arn         = aws_acm_certificate.site.arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]
}
