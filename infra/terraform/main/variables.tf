variable "aws_region" {
  type    = string
  default = "ap-south-1"
}

variable "account_id" {
  description = "The only AWS account this stack may run in (set in terraform.tfvars, not committed)."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "account_id must be the 12-digit AWS account ID."
  }
  # Retired accounts (SHA-256 of the ID, kept out of the public repo): this configuration must
  # never plan against the old account's state (it would replace the running node).
  # Same list in scripts/tf-preflight.mjs and scripts/tf-guard.mjs.
  validation {
    condition     = !contains(["65eb4f94756270308cefb56278086f6e679281310db6e3c188ce8ca7da4396f3"], sha256(var.account_id))
    error_message = "account_id is a retired account: work on the new account in a separate clone."
  }
}

variable "project" {
  description = "Name prefix and Project tag."
  type        = string
  default     = "devops-portfolio"
}

variable "availability_zone" {
  type    = string
  default = "ap-south-1a"
}

variable "vpc_cidr" {
  type    = string
  default = "10.42.0.0/16"
}

variable "public_subnet_cidr" {
  type    = string
  default = "10.42.1.0/24"
}

variable "instance_type" {
  description = "Graviton (arm64), 2 vCPU / 2 GiB, same size as the t3.small it replaces (Phase 9 runs on demand only). Rollback: t3.small."
  type        = string
  default     = "t4g.small"
}

variable "root_volume_gb" {
  type    = number
  default = 20
}

variable "pod_cidr" {
  description = "k3s pod network. Must not overlap the VPC: k3s defaults to 10.42.0.0/16."
  type        = string
  default     = "10.52.0.0/16"
}

variable "k3s_version" {
  description = "Pinned k3s release (stable channel on 2026-10-12)."
  type        = string
  default     = "v1.36.5+k3s1"
}

variable "github_owner" {
  description = "GitHub account that owns the repository (lowercase)."
  type        = string
  default     = "chetan080808"
}

variable "github_owner_id" {
  description = "Immutable numeric ID of the GitHub account (api.github.com/users/<owner>)."
  type        = number
  default     = 203205241
}

variable "github_repo" {
  type    = string
  default = "devops-portfolio"
}

variable "github_repo_id" {
  description = "Immutable numeric ID of the repository (api.github.com/repos/<owner>/<repo>)."
  type        = number
  default     = 1408806533
}

variable "permissions_boundary_name" {
  description = "Name of the account owner's boundary policy that every role here must carry."
  type        = string
  default     = "portfolio-workload-boundary"
}

variable "create_github_oidc_provider" {
  description = "false if the account already has GitHub's OIDC provider (it is then only read)."
  type        = bool
  default     = true
}

variable "github_environment" {
  description = "GitHub environment whose jobs may assume the deploy role (its branch rule: main only)."
  type        = string
  default     = "production"
}
