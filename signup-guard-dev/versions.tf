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


# Credentials come from AWS_PROFILE; Environment=dev is what the dev budget counts
provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = ["353036311148"]

  default_tags {
    tags = {
      Project     = "neon1-signup-guard"
      Environment = "dev"
      ManagedBy   = "terraform"
    }
  }
}
