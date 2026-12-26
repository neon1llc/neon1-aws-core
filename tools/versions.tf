# tools/versions.tf - Terraform and provider versions, remote state, and the AWS provider for shared tooling.


# Its own state, so a tooling change never plans against the account, GitHub access, or an app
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
    key          = "tools/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}


# Credentials come from AWS_PROFILE / the environment; any account but the expected one is refused
provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.expected_account_id]

  default_tags {
    tags = {
      Project   = "neon1-tools"
      ManagedBy = "terraform"
    }
  }
}
