# efa-fabtests-rig

A throwaway two-node AWS EFA test rig, built with Terraform, for checking what
libfabric's `efa` provider offers and running fabtests between two instances.
Made while validating the libfabric path for
[Curvine's RDMA design discussion](https://github.com/CurvineIO/curvine/discussions/2299).

**This creates paid AWS resources.** With the defaults (2 × `c5n.9xlarge`) that is
roughly $3.89/hour at us-east-1 on-demand list price. Each instance terminates itself
after `ttl_minutes` (default 240) even if you forget, but run `terraform destroy`
when you are done.

## What it creates

- One cluster placement group, so both instances sit close together on the network.
- One security group: all traffic between the two instances (EFA needs this), SSH
  only from the security group you name, nothing open to the internet.
- A key pair from your local public key.
- A launch template with an EFA network interface, and two instances from it.
- At first boot (`user_data.sh.tftpl`):
  - a hard time limit that survives reboots (shutdown = terminate);
  - the official AWS EFA installer, GPG signature checked;
  - fabtests built from the matching libfabric release, sha256 checked
    (the EFA installer ships `fi_info` and `fi_pingpong` but not fabtests).

Every resource is tagged `project=<project_tag>` so you can confirm cleanup.

## Requirements

- Terraform >= 1.5, AWS credentials, and a machine **in the same VPC** to SSH from.
- A public subnet (auto-assign public IP) in an AZ that offers your instance type:
  ```bash
  aws ec2 describe-instance-type-offerings --location-type availability-zone \
    --filters Name=instance-type,Values=c5n.9xlarge --query "InstanceTypeOfferings[].Location"
  ```
- Enough on-demand vCPU quota (2 × 36 for `c5n.9xlarge`).

## Usage

```bash
ssh-keygen -t ed25519 -N "" -f ~/.ssh/efa-fabtests-rig
cp terraform.tfvars.example terraform.tfvars   # fill in subnet_id and ssh_source_sg_id
terraform init && terraform plan -out rig.plan && terraform apply rig.plan
terraform output nodes

# wait for setup (a few minutes); /var/lib/rig-setup-done appears when finished
ssh -i ~/.ssh/efa-fabtests-rig ubuntu@<private-ip> 'cloud-init status --wait; ls /var/lib/rig-setup-done'

# capability capture on a node
ssh -i ~/.ssh/efa-fabtests-rig ubuntu@<private-ip> 'bash -s' < part1.sh > node-a-part1.txt

# is RMA emulated or hardware on this instance type?
scp -i ~/.ssh/efa-fabtests-rig tools/efa_emul_query.c ubuntu@<private-ip>:/tmp/
ssh -i ~/.ssh/efa-fabtests-rig ubuntu@<private-ip> \
  'gcc -o /tmp/q /tmp/efa_emul_query.c -I/opt/amazon/efa/include -L/opt/amazon/efa/lib \
   -Wl,-rpath,/opt/amazon/efa/lib -lfabric && /tmp/q'

# fabtests between the two nodes (server first, client second)
./part2.sh <node-a-private-ip> <node-b-private-ip>

terraform destroy
aws resourcegroupstaggingapi get-resources --tag-filters Key=project,Values=efa-fabtests-rig
```

## Things worth knowing

- **EFA endpoint addresses are not IP addresses.** fabtests needs `-E` (exchange
  addresses over a TCP socket first); without it the client fails in `fi_getinfo`
  with `-61 (No data available)`.
- **`fi_info` lists more than one EFA fabric.** `efa` is libfabric's protocol layer
  on top of the device; `efa-direct` maps closely to the hardware. They advertise
  different capabilities on the same instance.
- **Advertised RMA may be emulated.** `fi_info` can list `FI_RMA` even when the
  hardware does not do RDMA read/write; `tools/efa_emul_query.c` asks the provider
  directly via `fi_getopt(FI_OPT_EFA_EMULATED_READ / _WRITE / _ATOMICS)`.
- **EFA uses SRD, not RC:** reliable, but delivery may be out of order.
- For Graviton instance types, switch `ami_ssm_parameter` to the arm64 Ubuntu
  parameter. The EFA installer ships aarch64 packages.

## License

Apache-2.0
