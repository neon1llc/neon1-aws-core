# azure-copy/requirements.tf - What the module needs from the stack that calls it. No versions.tf: this is not a stack

terraform {
  required_providers {
    aws     = { source = "hashicorp/aws" }
    azurerm = { source = "hashicorp/azurerm" }
    random  = { source = "hashicorp/random" }
    archive = { source = "hashicorp/archive" }
  }
}
