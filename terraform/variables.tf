# Every variable has a default: `terraform apply` with no inputs works.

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
  description = "One instance per name. The first is the fabtests server, the second the client."
  type        = list(string)
  default     = ["a", "b"]
}

variable "project_tag" {
  description = "Name prefix and value of the 'project' tag on every resource; used to verify cleanup."
  type        = string
  default     = "efa-fabtests-rig"
}

variable "ttl_minutes" {
  description = "Hard cap: each instance terminates itself this many minutes after first boot (survives reboots)."
  type        = number
  default     = 240
}

# ---- Networking -------------------------------------------------------------

variable "subnet_id" {
  description = "Optional. Use this existing public subnet instead of creating a new VPC."
  type        = string
  default     = null
}

variable "availability_zone" {
  description = "Optional. AZ for the new VPC's subnet. Default: first standard AZ that offers instance_type."
  type        = string
  default     = null
}

variable "vpc_cidr" {
  description = "CIDR of the new VPC (ignored when subnet_id is set)."
  type        = string
  default     = "10.77.0.0/16"
}

# ---- SSH access -------------------------------------------------------------
# Default: SSH allowed only from this machine's public IP (auto-detected), to the
# instances' public IPs. Set ssh_source_sg_id instead to SSH over private IPs from
# a machine in the same VPC (requires subnet_id).

variable "ssh_cidr" {
  description = "Optional. CIDR allowed to SSH. Default: this machine's public IP /32."
  type        = string
  default     = null
}

variable "ssh_source_sg_id" {
  description = "Optional. Security group allowed to SSH (same VPC). When set, no CIDR rule is created."
  type        = string
  default     = null
}

variable "ssh_public_key_path" {
  description = "Optional. Existing public key. Default: generate a key and write ./<project_tag>.pem."
  type        = string
  default     = null
}

# ---- Software ---------------------------------------------------------------

variable "ami_ssm_parameter" {
  description = "Ubuntu 24.04 x86_64. For Graviton types use the arm64 parameter."
  type        = string
  default     = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

variable "root_volume_gib" {
  type    = number
  default = 100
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
