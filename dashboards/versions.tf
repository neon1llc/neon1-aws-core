# dashboards/versions.tf - Terraform and provider versions, remote state, and the AWS provider for the CloudWatch
# dashboards. Its own state: a bad dashboard apply can't touch anything that serves or protects.


terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    # Reads each distribution's alias, which no AWS data source lists
    external = {
      source  = "hashicorp/external"
      version = "~> 2.3"
    }
  }

  # Remote state in the neon1-tfstate bucket, beside the other stacks; S3-native locking
  backend "s3" {
    bucket       = "neon1-tfstate"
    key          = "dashboards/terraform.tfstate"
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
      Project     = "neon1-dashboards"
      Environment = "account"
      ManagedBy   = "terraform"
    }
  }
}
