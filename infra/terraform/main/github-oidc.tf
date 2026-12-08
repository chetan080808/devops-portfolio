# GitHub Actions → AWS without stored keys. A workflow run asks GitHub for a short-lived OIDC
# token; AWS STS checks it against this provider and, if the claims match the trust policy,
# returns 1-hour credentials for the deploy role. Nothing long-lived is kept in GitHub.

# An account has at most one provider per URL. If the account owner already has GitHub's, it is
# only read (create_github_oidc_provider = false), never changed: our trust policy below decides
# who may assume our role, whatever else trusts that provider.
resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc_provider ? 1 : 0

  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  # No thumbprint: AWS validates GitHub's OIDC endpoint against its own trusted CA store.
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc_provider ? 0 : 1
  url   = "https://token.actions.githubusercontent.com"
}

locals {
  github_oidc_provider_arn = (var.create_github_oidc_provider
    ? aws_iam_openid_connect_provider.github[0].arn
  : data.aws_iam_openid_connect_provider.github[0].arn)
}

data "aws_iam_policy_document" "github_deploy_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.github_oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Only jobs that run in this repository's GitHub environment (`environment: production` in
    # the workflow). The environment's deployment-branch rule allows main only, so the branch is
    # enforced by GitHub before a token is even issued.
    # GitHub issues this repository's `sub` with the immutable account and repository IDs
    # (owner@id/repo@id), seen in CloudTrail on 2026-10-13. Matching the IDs means a deleted and
    # re-created account or repository with the same name could never assume this role.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${var.github_owner}@${var.github_owner_id}/${var.github_repo}@${var.github_repo_id}:environment:${var.github_environment}",
      ]
    }
  }
}

resource "aws_iam_role" "github_deploy" {
  name                 = "${var.project}-github-deploy"
  description          = "GitHub Actions (environment: production) deploys the site to the k3s node via SSM"
  assume_role_policy   = data.aws_iam_policy_document.github_deploy_trust.json
  max_session_duration = 3600
  permissions_boundary = local.permissions_boundary
}

# Exactly what scripts/deploy-ssm.sh calls, nothing else: find the node, send it the deploy
# document (ssm-deploy.tf: fixed script, one commit-SHA parameter), read the result. Not
# AWS-RunShellScript (any command as root), no SSM sessions, no Terraform state, no IAM, no
# other instance or document.
data "aws_iam_policy_document" "github_deploy" {
  statement {
    sid     = "SendTheDeployDocumentToTheNode"
    actions = ["ssm:SendCommand"]
    resources = [
      aws_instance.node.arn,
      aws_ssm_document.deploy.arn,
    ]
  }

  statement {
    sid       = "ReadCommandResults"
    actions   = ["ssm:GetCommandInvocation", "ssm:ListCommandInvocations"]
    resources = ["*"] # these actions don't support resource-level permissions
    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.aws_region]
    }
  }

  statement {
    sid       = "FindTheNodeByTag"
    actions   = ["ec2:DescribeInstances"]
    resources = ["*"] # Describe* doesn't support resource-level permissions
    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.aws_region]
    }
  }
}

resource "aws_iam_role_policy" "github_deploy" {
  name   = "deploy-via-ssm"
  role   = aws_iam_role.github_deploy.id
  policy = data.aws_iam_policy_document.github_deploy.json
}
