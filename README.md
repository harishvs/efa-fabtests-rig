# efa-fabtests-rig

A throwaway two-node AWS EFA test rig. One `terraform apply` with no inputs gives you
two EFA-enabled instances with the EFA software and libfabric fabtests installed;
one script then records what the `efa` provider offers and runs fabtests between
the two nodes.

Made while validating the libfabric path for
[Curvine's RDMA design discussion](https://github.com/CurvineIO/curvine/discussions/2299),
but nothing in it is Curvine-specific.

> **This creates paid AWS resources.** With the defaults (2 × `c5n.9xlarge`) that is
> roughly $3.89/hour at us-east-1 on-demand list price. Each instance terminates
> itself after `ttl_minutes` (default 240) even if you forget, but run
> `terraform destroy` when you are done.

## Quick start

Needs Terraform >= 1.5, AWS credentials in your shell, and `ssh`/`scp`.

```bash
terraform -chdir=terraform init
terraform -chdir=terraform apply      # no inputs needed
./run-all.sh                          # waits for setup (~3-5 min), then runs everything
terraform -chdir=terraform destroy
```

Results land in `results/<UTC timestamp>/`:

| File | What it is |
| --- | --- |
| `server-capabilities.txt`, `client-capabilities.txt` | instance type, kernel, EFA installer packages, `fi_info` / `ibv_devinfo` / `modinfo efa` |
| `server-emulation.txt`, `client-emulation.txt` | whether RMA read/write/atomics are emulated in software or done by the hardware |
| `fabtests/*.txt` | one file per test: exact command, client output, server output, exit codes |

To SSH in yourself: `terraform -chdir=terraform output nodes`.

## What it creates

- **A small VPC** with one public subnet, an internet gateway and a route table
  (no NAT gateway, so nothing extra to pay for). The AZ is picked automatically:
  the first standard AZ in the region that offers your instance type.
- **One cluster placement group**, so the two instances sit close together.
- **One security group**: all traffic between the two instances (EFA requires
  this), SSH only from your machine's public IP (auto-detected, /32), nothing else
  inbound.
- **An SSH key**, generated for you and written to `terraform/efa-fabtests-rig.pem`
  (mode 0600, gitignored). The private key is also in the local Terraform state.
- **A launch template** with an EFA network interface, and two instances from it.
- **At first boot** (`terraform/user_data.sh.tftpl`):
  - a hard time limit that survives reboots (shutdown = terminate);
  - the official AWS EFA installer, GPG signature and key fingerprint checked;
  - fabtests built from the matching libfabric release, sha256 checked
    (the EFA installer ships `fi_info` and `fi_pingpong` but not fabtests).

Every resource is tagged `project=efa-fabtests-rig`.

## Options

Everything has a default. Override with `-var name=value` or a
`terraform/terraform.tfvars` (see `terraform/terraform.tfvars.example`).

| Variable | Default | Notes |
| --- | --- | --- |
| `region` | `us-east-1` | |
| `instance_type` | `c5n.9xlarge` | Any EFA-capable type. For Graviton, also set `ami_ssm_parameter` to the arm64 Ubuntu parameter |
| `availability_zone` | auto | First standard AZ offering `instance_type` |
| `ttl_minutes` | `240` | Hard auto-terminate |
| `subnet_id` | none | Use an existing public subnet instead of creating a VPC |
| `ssh_cidr` | your public IP /32 | Set if auto-detection gives the wrong address (e.g. behind a proxy) |
| `ssh_source_sg_id` | none | SSH over private IPs from a machine in the same VPC (use with `subnet_id`) |
| `ssh_public_key_path` | generate one | Use your own key instead |
| `node_names` | `["a", "b"]` | First is the fabtests server, second the client |

Check vCPU quota first if your account is new: 2 × `c5n.9xlarge` needs 72
"Running On-Demand Standard" vCPUs.

## Layout

```
terraform/   all Terraform: main.tf, network.tf, variables.tf, outputs.tf, user_data.sh.tftpl
scripts/     node-capabilities.sh (runs on a node), fabtests.sh (server/client runner)
tools/       efa_emul_query.c: asks the efa provider if RMA is emulated
run-all.sh   reads terraform outputs and runs everything above
```

## Things worth knowing

- **EFA endpoint addresses are not IP addresses.** fabtests needs `-E` (exchange
  addresses over a TCP socket first); without it the client fails in `fi_getinfo`
  with `-61 (No data available)`.
- **`fi_info` lists more than one EFA fabric.** `efa` is libfabric's protocol layer
  on top of the device; `efa-direct` maps closely to the hardware. They advertise
  different capabilities on the same instance.
- **Advertised RMA may be emulated.** `fi_info` can list `FI_RMA` even when the
  hardware does not do RDMA read/write. `tools/efa_emul_query.c` asks the provider
  directly via `fi_getopt(FI_OPT_EFA_EMULATED_READ / _WRITE / _ATOMICS)`.
- **EFA uses SRD, not RC:** reliable, but delivery may be out of order.
- **Throughput from `fabtests -v` runs is not a performance number**: `-v` checks
  every byte and is there to prove data integrity.

## Cleanup check

```bash
terraform -chdir=terraform destroy
aws ec2 describe-instances --filters Name=tag:project,Values=efa-fabtests-rig \
  Name=instance-state-name,Values=pending,running,stopping,stopped \
  --query "Reservations[].Instances[].InstanceId"
```

(`aws resourcegroupstaggingapi get-resources` can keep listing deleted resources
for a while; query the services directly instead.)

## License

Apache-2.0
