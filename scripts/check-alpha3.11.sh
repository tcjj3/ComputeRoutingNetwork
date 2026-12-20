#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

"$ROOT/scripts/check-alpha3.10.sh"

LIB="$ROOT/target/baremetal/release/libcrn_baremetal_bridge.a"
RUNTIME="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64"
BOOT="$ROOT/firmware/baremetal-x86_64/runtime/boot.S"
BRIDGE="$ROOT/crates/crn-baremetal-bridge/src/lib.rs"

for sym in \
  crn_bm_cpu_work_range \
  crn_bm_execution_smoke_workers_used \
  crn_bm_execution_smoke_chunks; do
  nm -g "$LIB" | grep -q " $sym$" || { echo "missing worker-pool Rust symbol: $sym" >&2; exit 1; }
  nm "$RUNTIME" | grep -q " $sym$" || { echo "worker-pool Rust symbol not linked into ELF: $sym" >&2; exit 1; }
done

for sym in crn_bm_cpu_pool_work crn_bm_cpu_pool_workers_used crn_bm_cpu_pool_chunks; do
  nm "$RUNTIME" | grep -q " $sym$" || { echo "worker-pool assembly symbol not linked into ELF: $sym" >&2; exit 1; }
done

grep -q 'Lap_worker_wait' "$BOOT"
grep -q 'g_cpu_pool_slots' "$BOOT"
grep -q 'lock xaddq .*g_cpu_pool_next' "$BOOT"
grep -q 'call crn_bm_cpu_work_range' "$BOOT"
grep -q 'CPU_POOL_CHUNK,        64' "$BOOT"
grep -q '0x7B09_9F04_A364_78DD' "$BRIDGE"
grep -q 'crn_bm_cpu_pool_work(' "$BRIDGE"
grep -q 'workers_used' "$BRIDGE"
grep -q 'chunks' "$BRIDGE"

strings -a "$RUNTIME" | grep -q ' workers='
strings -a "$RUNTIME" | grep -q ' chunks='
readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'
if nm -u "$RUNTIME" | grep -q .; then
  echo 'bare-metal ELF has unresolved symbols after worker-pool integration:' >&2
  nm -u "$RUNTIME" >&2
  exit 1
fi

echo 'alpha.3.11 bare-metal CPU worker-pool static/build checks: OK'
