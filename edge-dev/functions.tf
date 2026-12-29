# edge-dev/functions.tf - The release store, the gate every behavior runs, and the maintenance page's functions.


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


# The live maintenance page's two functions (site/maintenance.tf); the page reads dev's store
resource "aws_cloudfront_function" "maintenance" {
  for_each = { page = "maintenance", files = "maintenance-files" }

  name    = "neon1-${each.value}-dev"
  runtime = "cloudfront-js-2.0"
  comment = "dev.neon1.tech/maintenance/<product>/: the maintenance page's ${each.key}"
  publish = true
  # Without whole-line comments and empty lines, as in site/maintenance.tf
  code = replace(file("${path.module}/../site/functions/${each.value}.js"), "/(?m)^[ \\t]*(//.*)?\\n/", "")

  key_value_store_associations = each.key == "page" ? [aws_cloudfront_key_value_store.dev.arn] : []
}
