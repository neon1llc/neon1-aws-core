# account/drift/reader/main.tf - What the daily check (../index.mjs) reads a product's production stack with. It holds no resources and is
# never applied: a refresh-only plan of it reads back everything the state it is given lists.

terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75"
    }
  }
}

variable "expected_account_id" {
  description = "The only AWS account this may read"
  type        = string
}

provider "aws" {
  region              = "us-east-1"
  allowed_account_ids = [var.expected_account_id]
}

# Admin keeps one rule in us-east-2, under this name
# tflint-ignore: terraform_unused_declarations # admin's state names it
provider "aws" {
  alias               = "us_east_2"
  region              = "us-east-2"
  allowed_account_ids = [var.expected_account_id]
}
