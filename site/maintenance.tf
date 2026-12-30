# site/maintenance.tf - The maintenance page for a product that isn't up: its paths answer 503 from
# functions/maintenance.js instead of reaching anything. Paths are routed to it here only for /maintenance/ and, while
# var.bright is off, /bright. A product that is live is switched with no deploy: scripts/maintenance.sh sets "on" in its
# "maintenance:<product>" key, and its router sends its pages to /maintenance/<product>/ (site-router.js, portal-router.js,
# bright-router.js) while its API answers 503 (standby-guard.js).


locals {
  # Whole-line comments and empty lines, which CloudFront would count toward a function's 10 KB. Every router leaves them out
  comment_lines = "/(?m)^[ \\t]*(//.*)?\\n/"
}


# Reads the standby switch and each product's own window ("maintenance:<product>") from the site's release store
resource "aws_cloudfront_function" "maintenance" {
  name    = "neon1-maintenance"
  runtime = "cloudfront-js-2.0"
  comment = "A product under maintenance: its page with a 503, on every one of its paths"
  publish = true
  code    = replace(file("${path.module}/functions/maintenance.js"), local.comment_lines, "")

  key_value_store_associations = [aws_cloudfront_key_value_store.site_release.arn]
}


# The page's styles and script, in a function of their own because one holds 10 KB
resource "aws_cloudfront_function" "maintenance_files" {
  name    = "neon1-maintenance-files"
  runtime = "cloudfront-js-2.0"
  comment = "The maintenance page's stylesheet and script"
  publish = true
  code    = replace(file("${path.module}/functions/maintenance-files.js"), local.comment_lines, "")
}
