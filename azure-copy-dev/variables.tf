# azure-copy-dev/variables.tf - What goes in

variable "expected_account_id" {
  description = "The 12-digit AWS account ID this stack must run in."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.expected_account_id))
    error_message = "expected_account_id must be a 12-digit AWS account ID."
  }
}

variable "subscription_id" {
  description = "The Azure subscription."
  type        = string
}

variable "alert_email" {
  description = "Who the Azure budget emails."
  type        = string
}

variable "age_recipient" {
  description = "Public age key the copies are sealed to. The private key is never in AWS."
  type        = string

  validation {
    condition     = startswith(var.age_recipient, "age1")
    error_message = "age_recipient must be an age public key."
  }
}

variable "location" {
  type    = string
  default = "eastus"
}

variable "log_groups" {
  description = "Log groups copied weekly. Never sign-in, lock, gate, Bedrock, CloudTrail, or bright logs."
  type        = list(string)

  validation {
    condition     = alltrue([for name in var.log_groups : !can(regex("(?i)signin|sign-in|lock|gate-|keys|bedrock|cloudtrail|bright", name))])
    error_message = "That log group stays in AWS."
  }
}

variable "ping_data" {
  description = "Healthchecks ping address for data copies: every 6 days, 1 day grace."
  type        = string
  sensitive   = true

  validation {
    condition     = startswith(var.ping_data, "https://")
    error_message = "ping_data must be the Healthchecks ping address."
  }
}

variable "ping_logs" {
  description = "Healthchecks ping address for log copies: every 6 days, 1 day grace."
  type        = string
  sensitive   = true

  validation {
    condition     = startswith(var.ping_logs, "https://")
    error_message = "ping_logs must be the Healthchecks ping address."
  }
}
