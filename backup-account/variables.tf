# backup-account/variables.tf - The main account, who may enter the backup account, and its budget.


# Checked by the provider; the Makefile passes it from EXPECTED_ACCOUNT
variable "expected_account_id" {
  description = "The main account, which also manages the organization (12 digits)."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.expected_account_id))
    error_message = "expected_account_id must be a 12-digit AWS account ID."
  }
}

# An alias of the business inbox. AWS never lets it be used for another account
variable "email" {
  description = "Root email of the backup account."
  type        = string
  default     = "neon1llc+backup@gmail.com"
}

variable "admin_user" {
  description = "The one IAM user in the main account that may assume into the backup account."
  type        = string
  default     = "break-glass-admin"
}

# Checked against the name Google sends, exactly as written there
variable "emergency_email" {
  description = "The one Google Workspace account that may enter the backup account without the main account."
  type        = string
  default     = "pradeep@neon1.tech"
}

# Taken when the Google app was made, December 29, 2026. Its certificate ends November 8, 2031: renew it before then
variable "google_metadata_sha256" {
  description = "SHA-256 of the reviewed Google SAML metadata in Parameter Store."
  type        = string
  default     = "3f6ceeecece38eb3ef26331506c2ae8699d93d6a3d888a2137031dbe28a4ad61"
}

variable "monthly_budget_usd" {
  description = "Backup account spend per month that sends an email."
  type        = number
  default     = 3
}

variable "alert_emails" {
  description = "Budget recipients."
  type        = list(string)
  default     = ["neon1llc@gmail.com", "pradeep@neon1.tech"]
}

variable "organization_id" {
  description = "neon1's AWS organization, taken over to enable service control policies."
  type        = string
  default     = "o-1hlb4h1xrq"
}
