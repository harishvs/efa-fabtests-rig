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

data "aws_subnet" "rig" {
  id = var.subnet_id
}

data "aws_ssm_parameter" "ubuntu_ami" {
  name = var.ami_ssm_parameter
}

resource "aws_placement_group" "rig" {
  name     = var.project_tag
  strategy = "cluster"
}

resource "aws_security_group" "rig" {
  name        = var.project_tag
  description = "EFA rig: all traffic within group, SSH from one source SG only"
  vpc_id      = data.aws_subnet.rig.vpc_id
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

resource "aws_vpc_security_group_ingress_rule" "ssh_from_devbox" {
  security_group_id            = aws_security_group.rig.id
  referenced_security_group_id = var.ssh_source_sg_id
  ip_protocol                  = "tcp"
  from_port                    = 22
  to_port                      = 22
  description                  = "SSH from source SG only"
}

resource "aws_key_pair" "rig" {
  key_name   = var.project_tag
  public_key = file(pathexpand(var.ssh_public_key_path))
}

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
    subnet_id                   = data.aws_subnet.rig.id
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
  availability_zone = data.aws_subnet.rig.availability_zone

  launch_template {
    id      = aws_launch_template.rig.id
    version = aws_launch_template.rig.latest_version
  }

  tags = { Name = "${var.project_tag}-${each.key}" }
}
