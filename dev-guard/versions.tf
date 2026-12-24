# dev-guard/versions.tf - Terraform and provider versions, remote state, and the AWS provider for
# the dev spend guard. Its own state, apart from the resources it can stop.


# Remote state in the neon1-tfstate bucket, beside the other stacks; S3-native locking
terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    # Zips the guard function
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }

  backend "s3" {
    bucket       = "neon1-tfstate"
    key          = "dev-guard/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}


# Credentials come from AWS_PROFILE or the environment
provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.expected_account_id]

  default_tags {
    tags = {
      Project     = "neon1-dev-guard"
      Environment = "account"
      ManagedBy   = "terraform"
    }
  }
}
