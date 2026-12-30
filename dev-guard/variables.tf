# dev-guard/variables.tf - Dev's spend alerts and the account this stack may touch.


variable "expected_account_id" {
  description = "The neon1 AWS account; the provider refuses any other."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.expected_account_id))
    error_message = "Use the 12-digit account ID."
  }
}

variable "day_alerts_usd" {
  description = "Estimated dollars in one UTC day that each send a phone alert."
  type        = list(number)
  default     = [0.25, 0.5, 1]
}

# The usual month is $5. December 2026 and January 2027 match their planned limits in edge-dev
variable "month_alert_usd" {
  description = "Estimated dollars in a month that send a daily phone alert, by month, with a default."
  type        = map(number)
  default     = { default = 5, "2026-12" = 60, "2027-01" = 30 }
}

# Replays and deploys are parts of dev's $5 month; evals and free AI are parts of the $25 Bedrock month
variable "budgets" {
  description = "Dollars a month for each kind of spending, by month, with a default. `pool` is counted in the credit ledger; `urgent` lets a job marked urgent past the limit."
  type = map(object({
    name   = string
    stops  = string
    limit  = map(number)
    dev    = optional(bool, false)
    pool   = optional(bool, false)
    urgent = optional(bool, false)
  }))
  default = {
    replays = { name = "Test replays", stops = "Replays and bulk seeding on dev", limit = { default = 1.5 }, dev = true }
    evals   = { name = "AI evals", stops = "Evaluation runs", limit = { default = 3, "2026-12" = 5.54 } }
    free-ai = { name = "Free AI use", stops = "AI on the free allowance; paid credit keeps working", limit = { default = 15 }, pool = true }
    deploys = { name = "Dev deploys", stops = "Dev deploys not marked urgent", limit = { default = 2.5, "2026-12" = 10, "2027-01" = 15 }, dev = true, urgent = true }
  }
}

variable "additions_ceiling_usd" {
  description = "Most the owner's additions can come to in a month, across every budget."
  type        = number
  default     = 10
}
