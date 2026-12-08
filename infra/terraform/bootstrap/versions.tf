terraform {
  required_version = ">= 1.10" # S3 native state locking (use_lockfile)

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

locals {
  # Every portfolio resource carries Project: the account's IAM policies only let Terraform
  # create, change or delete resources with this tag (infra/account-access/).
  common_tags = {
    Project   = var.project
    ManagedBy = "terraform"
    Stack     = "bootstrap"
  }
}

provider "aws" {
  region = var.aws_region
  # The account is shared: refuse to plan or apply with credentials of any other account.
  allowed_account_ids = [var.account_id]

  default_tags {
    tags = local.common_tags
  }
}
