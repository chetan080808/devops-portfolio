# The AMI's architecture follows the instance type (t4g = Graviton/arm64, t3 = x86_64), so going
# back is just `instance_type` (rollback: t3.small + -replace; the image is multi-arch).
data "aws_ec2_instance_type" "node" {
  instance_type = var.instance_type
}

locals {
  node_arch = contains(data.aws_ec2_instance_type.node.supported_architectures, "arm64") ? "arm64" : "x86_64"
}

# Latest Amazon Linux 2023 at first apply. ignore_changes keeps a new AMI release from replacing
# the running server; move to a newer AMI deliberately (terraform apply -replace). Changing the
# architecture also needs -replace: an x86_64 disk can't boot a Graviton instance.
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-${local.node_arch}"
}

# The node's network interface as its own, tagged resource: the one EC2 creates implicitly at
# launch is untagged, and the account's policies only let Terraform launch into, attach and
# associate tagged resources. The Elastic IP is associated with this interface.
resource "aws_network_interface" "node" {
  subnet_id       = aws_subnet.public.id
  security_groups = [aws_security_group.web.id]

  tags = { Name = "${var.project}-k3s" }
}

resource "aws_instance" "node" {
  ami                  = data.aws_ssm_parameter.al2023.value
  instance_type        = var.instance_type
  iam_instance_profile = aws_iam_instance_profile.node.name
  monitoring           = false # basic 5-minute metrics are free

  primary_network_interface {
    network_interface_id = aws_network_interface.node.id
  }

  # Burstable CPU stays within the instance price: "unlimited" (the t3 default) bills extra
  # credits when the CPU runs hot for long.
  credit_specification {
    cpu_credits = "standard"
  }

  # IMDSv2 only; hop limit 1 so pods (one network hop further) can't read the instance's role
  # credentials.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.root_volume_gb
    encrypted             = true
    delete_on_termination = true
  }

  # Tags the root volume inside RunInstances itself (tag-on-create): the policies refuse to
  # create an untagged volume and to tag one afterwards. default_tags don't reach volume_tags.
  volume_tags = merge(local.common_tags, { Name = "${var.project}-k3s-root" })

  user_data = templatefile("${path.module}/user-data.sh.tftpl", {
    k3s_version = var.k3s_version
    pod_cidr    = var.pod_cidr
  })
  # user data only runs on first boot: any change to it must rebuild the node, not just
  # stop/start it with the new script unused.
  user_data_replace_on_change = true

  tags = { Name = "${var.project}-k3s" }

  lifecycle {
    ignore_changes = [ami]
  }
}

# Stable public address for DNS; survives stop/start.
resource "aws_eip" "node" {
  domain            = "vpc"
  network_interface = aws_network_interface.node.id

  tags = { Name = var.project }

  depends_on = [aws_internet_gateway.main]
}
