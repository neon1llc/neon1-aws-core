# tally/variables.tf - The account this stack may touch.


variable "expected_account_id" {
  description = "The neon1 AWS account; the provider refuses any other."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.expected_account_id))
    error_message = "Use the 12-digit account ID."
  }
}
