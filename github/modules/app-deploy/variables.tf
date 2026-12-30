# github/modules/app-deploy/variables.tf - What tells one app's deploy role from another's.


variable "name" {
  description = "The stack and environment, such as bright-dev. Names the role."
  type        = string
}

variable "account" {
  description = "The AWS account ID, for ARNs."
  type        = string
}

variable "provider_arn" {
  description = "GitHub's OIDC provider in this account."
  type        = string
}

variable "subject" {
  description = "The one GitHub token subject that may take the role: a repository, by owner and repository ID, and one branch."
  type        = string

  validation {
    condition     = can(regex("^repo:neon1llc@[0-9]+/[A-Za-z0-9.-]+@[0-9]+:ref:refs/heads/(dev|main)$", var.subject))
    error_message = "subject must name one neon1llc repository by ID and its dev or main branch, with no wildcard. Tags and pull requests never deploy."
  }
}

variable "state_bucket" {
  description = "The bucket that holds Terraform state."
  type        = string
}

variable "state_path" {
  description = "The stack's folder in the state bucket."
  type        = string
}

variable "prefix" {
  description = "What the stack's resource names start with."
  type        = string
}

variable "api_name" {
  description = "The stack's HTTP API, by name. Empty when it has none."
  type        = string
  default     = ""
}

variable "boundary_arn" {
  description = "The permission ceiling the stack's function roles carry. With one, a deploy may add functions and change their permissions under it. Empty: no IAM change at all, so only the functions there are."
  type        = string
  default     = ""
}

variable "parameters" {
  description = "The exact parameters the stack's plan reads."
  type        = list(string)
}

variable "live_names" {
  description = "Names the dev deploy scripts record the live commit under (/neon1/dev-live/<name>)."
  type        = list(string)
  default     = []
}

variable "live_check" {
  description = "A function no public address reaches, which the deploy calls to see that it answers. Empty when the app has an address to ask."
  type        = string
  default     = ""
}

variable "meter" {
  description = "Asks dev's spending meter for room before a deploy."
  type        = bool
  default     = false
}

variable "files" {
  description = "Where the web app's files go: a bucket ARN with its path. Empty when the stack has no web app."
  type        = string
  default     = ""
}

variable "distribution_arn" {
  description = "The CloudFront distribution to clear after an upload. Empty when the stack has no web app."
  type        = string
  default     = ""
}

variable "reads" {
  description = "More statements a plan of this stack needs to compare what is there: reads only."
  type = list(object({
    sid       = string
    actions   = list(string)
    resources = list(string)
  }))
  default = []

  validation {
    condition = alltrue(flatten([for s in var.reads : [
      for a in s.actions : can(regex("^[a-z0-9-]+:(Describe|Get|List|View)[A-Za-z]*[*]?$", a)) && !contains(["s3:GetObject", "s3:Get*", "s3:List*", "ssm:GetParameter", "dynamodb:GetItem"], a)
    ]]))
    error_message = "reads takes only Describe, Get, List, and View actions, and none that open stored objects, parameters, or records."
  }
}
