#!/bin/bash
# fabtests over EFA between two rig nodes.
#   scripts/fabtests.sh <server-ssh-host> <client-ssh-host> <server-private-ip> <ssh-key> [out-dir]
# The client connects to the server's PRIVATE IP (EFA traffic stays inside the
# security group). Each run's exact command and raw output (both sides) are saved.
set -u
SRV=${1:?server ssh host}; CLI=${2:?client ssh host}; SRV_IP=${3:?server private ip}; KEY=${4:?ssh key}
OUT=${5:-results}/fabtests; mkdir -p "$OUT"
SSH="ssh -i $KEY -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10"
BIN=/opt/fabtests/bin
COMMON="-p efa -f efa -E"   # -E: exchange EFA endpoint addresses over TCP first (EFA addresses are not IPs)
FAIL=0

run() { # name, binary, args...
  local name=$1 bin=$2; shift 2
  local args="$COMMON $*" f="$OUT/$name.txt"
  { echo "# $(date -u +%FT%TZ)"; echo "# server: $BIN/$bin $args"; echo "# client: $BIN/$bin $args <server-private-ip>"; } > "$f"
  $SSH ubuntu@"$SRV" "timeout 180 $BIN/$bin $args" > "$f.server" 2>&1 &
  local spid=$!
  sleep 2
  $SSH ubuntu@"$CLI" "timeout 180 $BIN/$bin $args $SRV_IP" >> "$f" 2>&1
  local crc=$?
  wait $spid; local src=$?
  { echo; echo "# client exit=$crc server exit=$src"; echo "# ---- server output ----"; cat "$f.server"; } >> "$f"
  rm -f "$f.server"
  [ "$crc" -eq 0 ] && [ "$src" -eq 0 ] && st=ok || { st=FAIL; FAIL=1; }
  printf '  %-28s %s\n' "$name" "$st"
}

run rdm_pingpong_default        fi_rdm_pingpong
for s in 114688:112KiB 131072:128KiB 229376:224KiB; do
  run "rdm_tagged_bw_${s#*:}"   fi_rdm_tagged_bw -S "${s%%:*}"
done
run rdm_tagged_bw_16MiB         fi_rdm_tagged_bw -S 16777216 -I 200
run rdm_tagged_bw_16MiB_verify  fi_rdm_tagged_bw -S 16777216 -I 50 -W 16 -v
for op in write read; do
  for s in 131072:128KiB 229376:224KiB; do
    run "rma_bw_${op}_${s#*:}"  fi_rma_bw -o $op -S "${s%%:*}"
  done
  run "rma_bw_${op}_16MiB"      fi_rma_bw -o $op -S 16777216 -I 200
done
run rma_bw_write_16MiB_verify   fi_rma_bw -o write -S 16777216 -I 50 -W 16 -v
run rma_pingpong_16MiB          fi_rma_pingpong -S 16777216 -I 100
exit $FAIL
