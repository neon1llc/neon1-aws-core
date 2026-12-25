# site/main.tf - The neon1.tech static site: private S3 origin -> CloudFront (OAC) -> Route 53 aliases.
# The hosted zone is owned outside this stack; zone-wide and mail records are in dns/.

# The www host and the AWS managed policy IDs the behaviors use
locals {
  www = "www.${var.domain}"

  # Mail servers fetch the MTA-STS policy from this host (RFC 8461); the routers serve it nothing else
  mta_sts = "mta-sts.${var.domain}"
  # Where every address goes while the standby switch is on, and the one place its screens live
  standby = "standby.${var.domain}"

  # Response headers both the site and the portal send. HSTS is a host-wide policy, so the
  # two must agree; every *.neon1.tech host already serves HTTPS (auth is Cognito's CloudFront).
  # The domain is submitted to browsers' preload lists, so HTTPS is required before the first visit
  hsts_max_age     = 63072000
  permissions_rule = "camera=(), microphone=(), geolocation=(), payment=(), usb=()"

  # AWS managed policies (stable IDs)
  caching_optimized_policy = "658327ea-f89d-4fab-a63d-7e88639e58f6"
  caching_disabled_policy  = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad"

}

# One validation record per domain known from configuration. The wildcard's record is the apex's,
# so the apex alone is enough; keys never depend on values ACM generates, so a plan always knows
# what it will create, and the generated name, type, and value live only in the attributes
locals {
  cert_validation_domains = toset([var.domain])
}
