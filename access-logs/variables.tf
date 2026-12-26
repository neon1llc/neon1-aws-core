# access-logs/variables.tf - Which distributions are logged, and for how long the logs stay.


variable "expected_account_id" {
  description = "The 12-digit AWS account ID this stack must run in."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.expected_account_id))
    error_message = "expected_account_id must be a 12-digit AWS account ID."
  }
}


# neon1.tech, the catch-all for every other name, and dev, whose logs Amplify dev reads
variable "distributions" {
  description = "CloudFront distribution IDs to log, by name."
  type        = map(string)
  default = {
    site     = "EKL1R4AOR1VRG"
    catchall = "E2PAG85XOKN55T"
    site-dev = "E3UUHHM5P1UB1A"
  }
}


variable "retention_days" {
  description = "How long a log file is kept."
  type        = number
  default     = 90
}
