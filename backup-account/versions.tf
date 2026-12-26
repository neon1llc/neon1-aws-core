# backup-account/versions.tf - Terraform and provider versions, remote state, and the two AWS providers: the
# main account, and the backup account reached by assuming its role.


# Remote state lives in the neon1-tfstate bucket (versioned); S3-native locking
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
    key          = "backup-account/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}


# Credentials come from AWS_PROFILE / the environment, never hardcoded
provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.expected_account_id]

  default_tags {
    tags = {
      Project   = "neon1-backup"
      ManagedBy = "terraform"
    }
  }
}

# The backup account has no users or keys of its own: the main account's full administrator assumes into it
provider "aws" {
  alias  = "backup"
  region = "us-east-1"

  assume_role {
    role_arn = "arn:aws:iam::${aws_organizations_account.backup.id}:role/OrganizationAccountAccessRole"
  }

  default_tags {
    tags = {
      Project   = "neon1-backup"
      ManagedBy = "terraform"
    }
  }
}
