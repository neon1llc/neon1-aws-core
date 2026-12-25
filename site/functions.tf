# site/functions.tf - Page routing at the edge and the live-release store.


# --- Edge functions: page routing without distribution-wide error pages ---
# The old 403/404 -> /index.html rule applied to every path, which would have turned
# portal API errors into the marketing page. Routing now happens per behavior
resource "aws_cloudfront_function" "site_router" {
  name    = "neon1-site-router"
  runtime = "cloudfront-js-2.0"
  comment = "neon1.tech: www to the apex; unknown paths get a 404 page; pages from the live release"
  publish = true
  code    = file("${path.module}/functions/site-router.js")

  key_value_store_associations = [aws_cloudfront_key_value_store.site_release.arn]
}

# Which release folder the site serves. neon1-site's deploy uploads a release whole under
# releases/<id>/ and then sets "release" here, so every visitor moves to it at once; "history"
# lists recent releases for rollback. Terraform owns the store, never its keys
resource "aws_cloudfront_key_value_store" "site_release" {
  name    = "neon1-site-release"
  comment = "neon1.tech live release folder, set by neon1-site's deploy"
}

# /1NEON redirects to /1NEON/; app routes get the portal's shell
resource "aws_cloudfront_function" "portal_router" {
  name    = "neon1-1neon-router"
  runtime = "cloudfront-js-2.0"
  comment = "1NEON: www to the apex, /1NEON -> /1NEON/, app routes render the shell"
  publish = true
  code    = file("${path.module}/functions/portal-router.js")

  # Reads the standby switch from the site's release store
  key_value_store_associations = [aws_cloudfront_key_value_store.site_release.arn]
}

# The two APIs answer 503 while the standby switch is on; no other routing
resource "aws_cloudfront_function" "amplify_path" {
  name    = "neon1-amplify-path"
  runtime = "cloudfront-js-2.0"
  comment = "Visit counting: the collector's two public routes only; 503 while standby is on"
  publish = true
  code    = file("${path.module}/functions/amplify-path.js")

  key_value_store_associations = [aws_cloudfront_key_value_store.site_release.arn]
}

resource "aws_cloudfront_function" "standby_guard" {
  name    = "neon1-standby-guard"
  runtime = "cloudfront-js-2.0"
  comment = "The APIs: 503 while standby is on"
  publish = true
  code    = file("${path.module}/functions/standby-guard.js")

  key_value_store_associations = [aws_cloudfront_key_value_store.site_release.arn]
}
