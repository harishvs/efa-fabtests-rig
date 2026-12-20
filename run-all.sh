#!/bin/bash
# Run everything against a rig created by `terraform -chdir=terraform apply`:
#   1. wait for first-boot setup on each node
#   2. capability capture (fi_info, ibv_devinfo, versions) on each node
#   3. emulated-vs-hardware RMA query on each node
#   4. fabtests between the first (server) and second (client) node
# Raw output goes to results/<UTC timestamp>/.
set -euo pipefail
cd "$(dirname "$0")"
tf() { terraform -chdir=terraform output -raw "$1"; }

KEY=$(tf ssh_key_path)
SRV=$(tf server_ssh_host); CLI=$(tf client_ssh_host); SRV_IP=$(tf server_private_ip)
OUT=results/$(date -u +%Y%m%dT%H%M%SZ); mkdir -p "$OUT"
SSH="ssh -i $KEY -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10"
echo "results -> $OUT"

for host in "$SRV" "$CLI"; do
  printf 'waiting for setup on %s ' "$host"
  for i in $(seq 1 90); do
    st=$($SSH ubuntu@"$host" 'if [ -f /var/lib/rig-setup-done ]; then echo done; else cloud-init status 2>/dev/null | tail -1; fi' 2>/dev/null || echo "no-ssh")
    case "$st" in
      done) echo " ready"; break ;;
      *error*) echo " FAILED"; $SSH ubuntu@"$host" 'sudo tail -40 /var/log/rig-setup.log' || true; exit 1 ;;
    esac
    printf '.'; sleep 20
    [ "$i" -eq 90 ] && { echo " timed out after 30 min"; exit 1; }
  done
done

for pair in "server:$SRV" "client:$CLI"; do
  name=${pair%%:*}; host=${pair#*:}
  echo "capabilities on $name"
  $SSH ubuntu@"$host" 'bash -s' < scripts/node-capabilities.sh > "$OUT/$name-capabilities.txt" 2>&1
  echo "emulation query on $name"
  scp -q -i "$KEY" -o BatchMode=yes tools/efa_emul_query.c ubuntu@"$host":/tmp/
  $SSH ubuntu@"$host" 'gcc -O1 -o /tmp/efa_emul_query /tmp/efa_emul_query.c -I/opt/amazon/efa/include \
      -L/opt/amazon/efa/lib -Wl,-rpath,/opt/amazon/efa/lib -lfabric && /tmp/efa_emul_query' \
      > "$OUT/$name-emulation.txt" 2>&1
  sed 's/^/  /' "$OUT/$name-emulation.txt"
done

echo "fabtests (server -> client)"
scripts/fabtests.sh "$SRV" "$CLI" "$SRV_IP" "$KEY" "$OUT" && echo "all fabtests passed" || { echo "some fabtests FAILED (see $OUT/fabtests)"; exit 1; }
