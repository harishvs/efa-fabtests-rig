# Throwaway AWS EFA test rig: two EFA-enabled instances in one cluster placement
# group, EFA software + fabtests installed at boot, hard auto-terminate. No GPUs.
# Every resource is tagged project=<var.project_tag> so cleanup can be verified.

terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    http = {
      source  = "hashicorp/http"
      version = "~> 3.4"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      project = var.project_tag
      purpose = "throwaway-efa-rig"
    }
  }
}

data "aws_ssm_parameter" "ubuntu_ami" {
  name = var.ami_ssm_parameter
}

# ---- SSH source -------------------------------------------------------------

data "http" "my_ip" {
  count = var.ssh_source_sg_id == null && var.ssh_cidr == null ? 1 : 0
  url   = "https://checkip.amazonaws.com"
}

locals {
  ssh_via_private = var.ssh_source_sg_id != null
  ssh_cidr        = local.ssh_via_private ? null : coalesce(var.ssh_cidr, "${try(chomp(data.http.my_ip[0].response_body), "")}/32")
}

# ---- SSH key ------------------------------------------------------------------

resource "tls_private_key" "rig" {
  count     = var.ssh_public_key_path == null ? 1 : 0
  algorithm = "ED25519"
}

resource "local_sensitive_file" "private_key" {
  count           = var.ssh_public_key_path == null ? 1 : 0
  filename        = "${path.module}/${var.project_tag}.pem"
  content         = tls_private_key.rig[0].private_key_openssh
  file_permission = "0600"
}

locals {
  public_key   = var.ssh_public_key_path == null ? tls_private_key.rig[0].public_key_openssh : file(pathexpand(var.ssh_public_key_path))
  ssh_key_path = var.ssh_public_key_path == null ? abspath(local_sensitive_file.private_key[0].filename) : trimsuffix(pathexpand(var.ssh_public_key_path), ".pub")
}

resource "aws_key_pair" "rig" {
  key_name   = var.project_tag
  public_key = local.public_key
}

# ---- Placement group and security group -----------------------------------------

resource "aws_placement_group" "rig" {
  name     = var.project_tag
  strategy = "cluster"
}

resource "aws_security_group" "rig" {
  name        = var.project_tag
  description = "EFA rig: all traffic within group, SSH from one source only"
  vpc_id      = local.vpc_id
}

# EFA requirement: all traffic to and from the group itself.
resource "aws_vpc_security_group_ingress_rule" "self" {
  security_group_id            = aws_security_group.rig.id
  referenced_security_group_id = aws_security_group.rig.id
  ip_protocol                  = "-1"
  description                  = "EFA: all traffic from self"
}

resource "aws_vpc_security_group_egress_rule" "self" {
  security_group_id            = aws_security_group.rig.id
  referenced_security_group_id = aws_security_group.rig.id
  ip_protocol                  = "-1"
  description                  = "EFA: all traffic to self"
}

# Outbound internet for apt, the EFA installer and the fabtests tarball.
resource "aws_vpc_security_group_egress_rule" "internet" {
  security_group_id = aws_security_group.rig.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "Package downloads"
}

resource "aws_vpc_security_group_ingress_rule" "ssh_from_sg" {
  count                        = local.ssh_via_private ? 1 : 0
  security_group_id            = aws_security_group.rig.id
  referenced_security_group_id = var.ssh_source_sg_id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
  description                  = "SSH from source SG only"
}

resource "aws_vpc_security_group_ingress_rule" "ssh_from_cidr" {
  count             = local.ssh_via_private ? 0 : 1
  security_group_id = aws_security_group.rig.id
  cidr_ipv4         = local.ssh_cidr
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  description       = "SSH from one CIDR only"

  lifecycle {
    precondition {
      condition     = can(cidrhost(local.ssh_cidr, 0))
      error_message = "Could not detect this machine's public IP. Set ssh_cidr (e.g. \"203.0.113.7/32\")."
    }
  }
}

# ---- Instances ------------------------------------------------------------------

resource "aws_launch_template" "rig" {
  name                                 = var.project_tag
  image_id                             = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type                        = var.instance_type
  key_name                             = aws_key_pair.rig.key_name
  instance_initiated_shutdown_behavior = "terminate"

  user_data = base64encode(templatefile("${path.module}/user_data.sh.tftpl", {
    ttl_minutes      = var.ttl_minutes
    fabtests_version = var.fabtests_version
    fabtests_sha256  = var.fabtests_sha256
  }))

  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }

  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      volume_size           = var.root_volume_gib
      volume_type           = "gp3"
      delete_on_termination = true
      encrypted             = true
    }
  }

  network_interfaces {
    device_index                = 0
    interface_type              = "efa"
    subnet_id                   = local.subnet_id
    security_groups             = [aws_security_group.rig.id]
    associate_public_ip_address = true
    delete_on_termination       = true
  }

  tag_specifications {
    resource_type = "volume"
    tags          = { project = var.project_tag }
  }
  tag_specifications {
    resource_type = "network-interface"
    tags          = { project = var.project_tag }
  }
}

resource "aws_instance" "node" {
  for_each = toset(var.node_names)

  placement_group   = aws_placement_group.rig.id
  availability_zone = local.az

  launch_template {
    id      = aws_launch_template.rig.id
    version = aws_launch_template.rig.latest_version
  }

  tags = { Name = "${var.project_tag}-${each.key}" }

  # The internet route must exist before first boot downloads anything.
  depends_on = [aws_route_table_association.rig]
}
