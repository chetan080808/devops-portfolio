variable "aws_region" {
  description = "Region for the state bucket (same as the workload)."
  type        = string
  default     = "ap-south-1"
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

variable "budget_limit_usd" {
  description = "Monthly cost budget for the portfolio's tagged resources, in USD (steady state ~13.65 before tax)."
  type        = number
  default     = 20
}

variable "budget_email" {
  description = "Address that receives budget alerts (set in terraform.tfvars, not committed)."
  type        = string
}
