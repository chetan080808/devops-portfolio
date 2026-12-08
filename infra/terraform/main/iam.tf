# The instance's only AWS permission: register with Systems Manager so we can open shells
# (Session Manager) and run commands without SSH keys or open ports.

locals {
  # Every role this stack creates carries the account owner's boundary policy
  # (infra/account-access/portfolio-workload-boundary.json); the account's policies refuse to
  # create a role without it. It caps the role at the SSM agent + the portfolio deploy document.
  permissions_boundary = "arn:aws:iam::${var.account_id}:policy/${var.permissions_boundary_name}"
}

data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "node" {
  name                 = "${var.project}-node"
  assume_role_policy   = data.aws_iam_policy_document.ec2_assume.json
  permissions_boundary = local.permissions_boundary
}

# The SSM agent's calls only, inline. Not AmazonSSMManagedInstanceCore: it also allows
# ssm:GetParameter(s) on every parameter in the account, which here includes the account
# owner's. Left out from it as well: patching and Distributor (GetManifest,
# GetDeployablePatchSnapshotForInstance, PutConfigurePackageResult), not used on this node.
data "aws_iam_policy_document" "node_ssm_agent" {
  statement {
    sid = "SsmAgent"
    actions = [
      "ssm:UpdateInstanceInformation",
      "ssm:ListAssociations",
      "ssm:ListInstanceAssociations",
      "ssm:DescribeAssociation",
      "ssm:UpdateAssociationStatus",
      "ssm:UpdateInstanceAssociationStatus",
      "ssm:GetDocument",
      "ssm:DescribeDocument",
      "ssm:PutInventory",
      "ssm:PutComplianceItems",
      "ssmmessages:CreateControlChannel",
      "ssmmessages:CreateDataChannel",
      "ssmmessages:OpenControlChannel",
      "ssmmessages:OpenDataChannel",
      "ec2messages:AcknowledgeMessage",
      "ec2messages:DeleteMessage",
      "ec2messages:FailMessage",
      "ec2messages:GetEndpoint",
      "ec2messages:GetMessages",
      "ec2messages:SendReply",
    ]
    resources = ["*"] # the agent's calls don't support resource-level permissions
  }
}

resource "aws_iam_role_policy" "node_ssm_agent" {
  name   = "ssm-agent"
  role   = aws_iam_role.node.id
  policy = data.aws_iam_policy_document.node_ssm_agent.json
}

resource "aws_iam_instance_profile" "node" {
  name = "${var.project}-node"
  role = aws_iam_role.node.name
}
