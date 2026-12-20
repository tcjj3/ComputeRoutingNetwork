#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
UP="$ROOT/third_party/llm.asm/upstream"
RUNTIME_DIR="$ROOT/firmware/baremetal-x86_64/runtime"
RUNTIME="$RUNTIME_DIR/build/crn-runtime.elf64"
GPUASM="$RUNTIME_DIR/ga10x_exec.S"
SUBASM="$RUNTIME_DIR/ga10x_substrate.S"
PIN=80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5

"$ROOT/scripts/check-alpha3.13.sh"

command -v nasm >/dev/null 2>&1 || { echo 'nasm not found' >&2; exit 1; }
[ -d "$UP/.git" ] || "$ROOT/scripts/fetch-llm-asm.sh" "$UP"
[ "$(git -C "$UP" rev-parse HEAD)" = "$PIN" ] || {
  echo "llm.asm checkout is not pinned at $PIN" >&2
  exit 1
}

for f in \
  "$UP/00-engine/baremetal/drivers/nvidia_ga10x/r610_rpc.asm" \
  "$UP/00-engine/baremetal/drivers/nvidia_ga10x/r610_structs.inc" \
  "$UP/00-engine/baremetal/drivers/nvidia_ga10x/gmmu_v2.asm"; do
  [ -f "$f" ] || { echo "missing pinned upstream GA10x source: $f" >&2; exit 1; }
done

# The T58-class mobile GA106 IDs are candidates, not silently promoted into
# the pinned upstream destructive-init allowlist.
for id in 252010DE 252110DE 256010DE 256110DE; do
  grep -q "0x$id" "$GPUASM" || { echo "missing GA106M candidate ID: $id" >&2; exit 1; }
done
grep -q 'movl \$4, %eax' "$GPUASM"

# Compile the exact pinned upstream helpers independently before full link.
TMP=${TMPDIR:-/tmp}/crn-ga10x-substrate-check-$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM
nasm -Wall -Werror -f elf64 -I"$UP/00-engine/baremetal/" \
  "$UP/00-engine/baremetal/drivers/nvidia_ga10x/r610_rpc.asm" -o "$TMP/r610_rpc.o"
nasm -Wall -Werror -f elf64 -I"$UP/00-engine/baremetal/" \
  "$UP/00-engine/baremetal/drivers/nvidia_ga10x/gmmu_v2.asm" -o "$TMP/gmmu_v2.o"
as --64 -o "$TMP/ga10x_substrate.o" "$SUBASM"
for sym in rpc_wire rpc_validate gmmu_init gmmu_map gmmu_walk; do
  nm "$TMP/r610_rpc.o" "$TMP/gmmu_v2.o" | grep -q " $sym$" || {
    echo "missing upstream substrate symbol: $sym" >&2; exit 1;
  }
done

# Build the real CRN ELF with the unchanged upstream R610/GMMU objects linked.
NET_IP=1 RUST_CORE=1 GPU_MOCK=0 GA10X_SUBSTRATE=1 "$ROOT/scripts/build-uefi-image.sh"

for sym in \
  crn_bm_ga10x_substrate_selftest crn_bm_ga10x_substrate_abi \
  rpc_wire rpc_validate gmmu_init gmmu_map gmmu_walk; do
  nm "$RUNTIME" | grep -q " $sym$" || { echo "GA10x substrate symbol not linked: $sym" >&2; exit 1; }
done
strings -a "$RUNTIME" | grep -q 'gpu.substrate.upstream='
readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'
if nm -u "$RUNTIME" | grep -q .; then
  echo 'bare-metal ELF has unresolved symbols after upstream GA10x substrate integration:' >&2
  nm -u "$RUNTIME" >&2
  exit 1
fi

echo 'alpha.3.14 pinned llm.asm R610/GMMU substrate static/build checks: OK'
