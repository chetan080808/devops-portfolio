terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Bucket comes from the bootstrap stack; its name is in backend.hcl (gitignored):
  #   terraform init -backend-config=backend.hcl
  backend "s3" {
    key          = "main/terraform.tfstate"
    region       = "ap-south-1"
    encrypt      = true
    use_lockfile = true # S3-native lock file, no DynamoDB table
  }
}

locals {
  # Every portfolio resource carries Project: the account's IAM policies only let Terraform
  # create, change or delete resources with this tag (infra/account-access/).
  common_tags = {
    Project   = var.project
    ManagedBy = "terraform"
    Stack     = "main"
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
