# site/variables.tf - The domain, its zone, and the origin bucket.


# The apex domain and its hosted zone
variable "domain" {
  description = "Apex domain served by the site."
  type        = string
  default     = "neon1.tech"
}


variable "zone_id" {
  description = "Existing Route 53 hosted zone for the domain (read-only here)."
  type        = string
  default     = "Z009089523ACQHD83TGQI"
}


# The private origin bucket for the site
variable "bucket_name" {
  description = "Private S3 origin bucket."
  type        = string
  default     = "neon1-public-website"
}


# The one account these stacks belong to. Given by the Makefile (from .expected-account locally, or
# the role ARN in CI) rather than written here, and checked by the provider before any change
variable "expected_account_id" {
  description = "The 12-digit AWS account ID this stack must run in."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.expected_account_id))
    error_message = "expected_account_id must be a 12-digit AWS account ID."
  }
}


# Serve bright at /bright. Off until neon1-bright infra/envs/prod is applied and has published
# /bright/prod/api_domain and /bright/prod/origin_secret, since the plan reads both
variable "bright" {
  description = "Route /bright and /bright/api/* to bright's production stack."
  type        = bool
  default     = true
}

variable "bright_rooms_host" {
  description = "bright's LiveKit project host (for example name.livekit.cloud), which its pages may connect to. Empty while rooms are off."
  type        = string
  default     = ""

  validation {
    condition     = var.bright_rooms_host == "" || can(regex("^[a-z0-9-]+\\.livekit\\.cloud$", var.bright_rooms_host))
    error_message = "bright_rooms_host must be one LiveKit project host, such as name.livekit.cloud, or empty."
  }
}
