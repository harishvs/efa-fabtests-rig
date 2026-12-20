# Required: no defaults, because these are specific to your AWS account.
variable "subnet_id" {
  description = "Public subnet (auto-assign public IP) in an AZ that offers instance_type. Instances need outbound internet."
  type        = string
}

variable "ssh_source_sg_id" {
  description = "Security group of the machine you SSH from (same VPC). Only it may SSH to the rig."
  type        = string
}

# Optional.
variable "region" {
  type    = string
  default = "us-east-1"
}

variable "instance_type" {
  description = "EFA-capable x86_64 type. c5n.9xlarge is the smallest EFA-capable c5n."
  type        = string
  default     = "c5n.9xlarge"
}

variable "node_names" {
  type    = list(string)
  default = ["a", "b"]
}

variable "project_tag" {
  description = "Value of the 'project' tag on every resource; used to verify cleanup."
  type        = string
  default     = "efa-fabtests-rig"
}

variable "ssh_public_key_path" {
  type    = string
  default = "~/.ssh/efa-fabtests-rig.pub"
}

variable "ami_ssm_parameter" {
  description = "Ubuntu 24.04 x86_64. For Graviton types use the arm64 parameter."
  type        = string
  default     = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

variable "root_volume_gib" {
  type    = number
  default = 100
}

variable "ttl_minutes" {
  description = "Hard cap: each instance terminates itself this many minutes after first boot (survives reboots)."
  type        = number
  default     = 240
}

variable "fabtests_version" {
  description = "Must match the libfabric version shipped by the EFA installer (check fi_info --version)."
  type        = string
  default     = "2.7.0"
}

variable "fabtests_sha256" {
  description = "sha256 of fabtests-<version>.tar.bz2 from the ofiwg/libfabric GitHub release (GPG-verified 2026-12-19 for 2.7.0)."
  type        = string
  default     = "3dba5030e52db5f9f985217ce2e9557ffebf50934537fa56f9d08796189c271b"
}
