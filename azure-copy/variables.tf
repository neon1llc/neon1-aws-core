# azure-copy/variables.tf - What a calling stack passes in

variable "expected_account_id" {
  description = "The 12-digit AWS account ID this stack must run in."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.expected_account_id))
    error_message = "expected_account_id must be a 12-digit AWS account ID."
  }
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

variable "env" {
  type = string
}

variable "issuer" {
  description = "The AWS account's outbound token issuer."
  type        = string
}

variable "locked" {
  description = "Lock the 35-day retention on data and logs. Cannot be undone."
  type        = bool
}

variable "log_days" {
  type = number
}

variable "data_schedule" {
  type = string
}

variable "memory" {
  type    = number
  default = 3008
}

variable "log_window_days" {
  description = "How far back each log copy reads."
  type        = number
}

variable "ping_data" {
  description = "Healthchecks ping address for data copies. Kept in the untracked tfvars."
  type        = string
  sensitive   = true
}

variable "ping_logs" {
  description = "Healthchecks ping address for log copies."
  type        = string
  sensitive   = true
}

variable "budget_start" {
  description = "First day of a month, no earlier than the month of the first apply."
  type        = string
}
