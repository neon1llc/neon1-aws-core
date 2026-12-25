# edge-dev/functions.tf - Page routing at the edge and the live-release store.


# --- Edge: the release store and the gate ---


# The dev release, branch previews ("branch:<name>"), and the cookie key ("session"). The deploy sets
# the releases; the session key is set by hand (neon1-site's make dev-signout) and never passes
# through Terraform state. Terraform owns the store, never its keys
resource "aws_cloudfront_key_value_store" "dev" {
  name    = "neon1-site-dev"
  comment = "dev.neon1.tech release, branch previews, and gate key"
}

# One function for every behavior: the gate, then the live site's or the portal's routing.
# Built from the live routers by site/functions/build-dev.mjs (make dev-router)
resource "aws_cloudfront_function" "dev_router" {
  name    = "neon1-dev-router"
  runtime = "cloudfront-js-2.0"
  comment = "dev.neon1.tech: signed-cookie gate, then the site and portal routers"
  publish = true
  code    = file("${path.module}/../site/functions/dev-router.js")

  key_value_store_associations = [aws_cloudfront_key_value_store.dev.arn]
}
