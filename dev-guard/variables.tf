# dev-guard/variables.tf - Dev's spend limits and the account this stack may touch.


variable "expected_account_id" {
  description = "The neon1 AWS account; the provider refuses any other."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.expected_account_id))
    error_message = "Use the 12-digit account ID."
  }
}

variable "warnings_usd" {
  description = "Estimated dollars in one UTC day that each send a phone alert."
  type        = list(number)
  default     = [0.25, 0.5]
}

variable "day_stop_usd" {
  description = "Estimated dollars in one UTC day that stop dev."
  type        = number
  default     = 1
}

# The usual month is $5. December 2026 matches its planned limit in edge-dev
variable "month_stop_usd" {
  description = "Estimated dollars in a month that stop dev, by month, with a default."
  type        = map(number)
  default     = { default = 5, "2026-12" = 31 }
}
