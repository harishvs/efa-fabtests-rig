output "nodes" {
  value = {
    for k, n in aws_instance.node : k => {
      id         = n.id
      private_ip = n.private_ip
      public_ip  = n.public_ip
      ssh        = "ssh -i ${trimsuffix(pathexpand(var.ssh_public_key_path), ".pub")} ubuntu@${n.private_ip}"
    }
  }
}

output "placement_group" {
  value = aws_placement_group.rig.name
}
