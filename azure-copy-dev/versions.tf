# azure-copy-dev/versions.tf - Terraform and provider versions, remote state, and the AWS and Azure providers for dev's
# copy of 1NEON data and logs to Azure.

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.0"
    }
  }

  backend "s3" {
    bucket       = "neon1-tfstate"
    key          = "azure-copy/dev/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}


# AWS credentials come from AWS_PROFILE; Environment=dev is what the dev budget counts
provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.expected_account_id]

  default_tags {
    tags = {
      Environment = "dev"
      Project     = "neon1-azure-copy"
      ManagedBy   = "terraform"
    }
  }
}


# Azure credentials come from `az login`
provider "azurerm" {
  subscription_id     = var.subscription_id
  storage_use_azuread = true
  # Only the providers this stack uses; the README registers them
  resource_provider_registrations = "none"

  features {}
}
