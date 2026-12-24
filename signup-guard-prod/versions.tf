# signup-guard-prod/versions.tf - Terraform and provider versions, remote state, and the AWS provider for the production sign-up guard table.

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
    key          = "signup-guard/prod/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}


variable "expected_account_id" {
  description = "Account the provider may act in, passed by make plan."
  type        = string
}


# Credentials come from AWS_PROFILE
provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.expected_account_id]

  default_tags {
    tags = {
      Project     = "neon1-signup-guard"
      Environment = "prod"
      ManagedBy   = "terraform"
    }
  }
}
