# signup-guard-dev/versions.tf - Terraform and provider versions, remote state, and the AWS provider for the dev sign-up guard table.

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  backend "s3" {
    bucket       = "neon1-tfstate"
    key          = "signup-guard/dev/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}


# Given by the Makefile or the CI role ARN, and checked by the provider
variable "expected_account_id" {
  description = "The 12-digit AWS account ID this stack must run in."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.expected_account_id))
    error_message = "expected_account_id must be a 12-digit AWS account ID."
  }
}


# Credentials come from AWS_PROFILE; Environment=dev is what the dev budget counts
provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.expected_account_id]

  default_tags {
    tags = {
      Project     = "neon1-signup-guard"
      Environment = "dev"
      ManagedBy   = "terraform"
    }
  }
}
