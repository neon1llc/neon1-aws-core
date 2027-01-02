# dashboards/variables.tf - The account this stack may touch, and which dashboards to make.


variable "expected_account_id" {
  description = "The neon1 AWS account; the provider refuses any other."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.expected_account_id))
    error_message = "Use the 12-digit account ID."
  }
}


variable "dashboards" {
  description = "Which dashboards to create."
  type        = set(string)
  default     = ["production", "development", "cost-security"]
}
