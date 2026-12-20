locals {
  ssh_host = { for k, n in aws_instance.node : k => (local.ssh_via_private ? n.private_ip : n.public_ip) }
}

output "nodes" {
  value = {
    for k, n in aws_instance.node : k => {
      id         = n.id
      private_ip = n.private_ip
      public_ip  = n.public_ip
      ssh        = "ssh -i ${local.ssh_key_path} ubuntu@${local.ssh_host[k]}"
    }
  }
}

output "availability_zone" {
  value = local.az
}

output "placement_group" {
  value = aws_placement_group.rig.name
}

# Used by run-all.sh.
output "ssh_key_path" {
  value = local.ssh_key_path
}

output "server_ssh_host" {
  value = local.ssh_host[var.node_names[0]]
}

output "client_ssh_host" {
  value = local.ssh_host[var.node_names[1]]
}

output "server_private_ip" {
  value = aws_instance.node[var.node_names[0]].private_ip
}

output "project_tag" {
  value = var.project_tag
}
