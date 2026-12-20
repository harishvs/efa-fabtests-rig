# Networking: create a small public VPC by default, or use an existing subnet.

locals {
  create_vpc = var.subnet_id == null
}

# Standard AZs (no Local/Wavelength zones) that offer the instance type.
data "aws_availability_zones" "standard" {
  state = "available"
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

data "aws_ec2_instance_type_offerings" "type" {
  location_type = "availability-zone"
  filter {
    name   = "instance-type"
    values = [var.instance_type]
  }
}

locals {
  offered_azs = sort(setintersection(
    data.aws_availability_zones.standard.names,
    data.aws_ec2_instance_type_offerings.type.locations,
  ))
}

resource "aws_vpc" "rig" {
  count                = local.create_vpc ? 1 : 0
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = var.project_tag }

  lifecycle {
    precondition {
      condition     = var.availability_zone != null || length(local.offered_azs) > 0
      error_message = "No standard AZ in ${var.region} offers ${var.instance_type}. Pick another region or instance_type."
    }
  }
}

resource "aws_internet_gateway" "rig" {
  count  = local.create_vpc ? 1 : 0
  vpc_id = aws_vpc.rig[0].id
  tags   = { Name = var.project_tag }
}

resource "aws_subnet" "rig" {
  count                   = local.create_vpc ? 1 : 0
  vpc_id                  = aws_vpc.rig[0].id
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, 1)
  availability_zone       = coalesce(var.availability_zone, try(local.offered_azs[0], null))
  map_public_ip_on_launch = true
  tags                    = { Name = var.project_tag }
}

resource "aws_route_table" "rig" {
  count  = local.create_vpc ? 1 : 0
  vpc_id = aws_vpc.rig[0].id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.rig[0].id
  }
  tags = { Name = var.project_tag }
}

resource "aws_route_table_association" "rig" {
  count          = local.create_vpc ? 1 : 0
  subnet_id      = aws_subnet.rig[0].id
  route_table_id = aws_route_table.rig[0].id
}

data "aws_subnet" "existing" {
  count = local.create_vpc ? 0 : 1
  id    = var.subnet_id
}

locals {
  subnet_id = local.create_vpc ? aws_subnet.rig[0].id : data.aws_subnet.existing[0].id
  vpc_id    = local.create_vpc ? aws_vpc.rig[0].id : data.aws_subnet.existing[0].vpc_id
  az        = local.create_vpc ? aws_subnet.rig[0].availability_zone : data.aws_subnet.existing[0].availability_zone
}
