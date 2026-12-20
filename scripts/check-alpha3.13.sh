#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

"$ROOT/scripts/check-alpha3.12.sh"

EXECUTOR="$ROOT/crates/crn-executor/src/lib.rs"
BRIDGE="$ROOT/crates/crn-baremetal-bridge/src/lib.rs"
GPUASM="$ROOT/firmware/baremetal-x86_64/runtime/ga10x_exec.S"
BOOT="$ROOT/firmware/baremetal-x86_64/runtime/boot.S"
LIB="$ROOT/target/baremetal/release/libcrn_baremetal_bridge.a"
RUNTIME="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64"

# Platform-neutral selection semantics.
grep -q 'Unavailable' "$EXECUTOR"
grep -q 'pub fn execute_preferred' "$EXECUTOR"
grep -q 'impl StageExecutor for BareMetalGa10xExecutor' "$BRIDGE"
grep -q 'execute_preferred(&mut gpu_executor, &mut cpu_executor, request)' "$BRIDGE"

# The real-hardware probe is intentionally read-only in this milestone and
# classifies against the pinned llm.asm GA10x table. 2503/2504 are the pinned
# GA106 RTX 3060 desktop rows; unknown NVIDIA devices remain non-executable.
grep -q '0x250310DE' "$GPUASM"
grep -q '0x250410DE' "$GPUASM"
if grep -Eq '\b(out[bwl]?|wrmsr)\b' "$GPUASM"; then
  echo 'GA10x alpha.3.13 probe contains a write-capable hardware instruction' >&2
  exit 1
fi

# Both probe modes must assemble.
TMP=${TMPDIR:-/tmp}/crn-ga10x-check-$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM
as --64 --defsym CRN_GPU_MOCK=0 -o "$TMP/ga10x-real.o" "$GPUASM"
as --64 --defsym CRN_GPU_MOCK=1 -o "$TMP/ga10x-mock.o" "$GPUASM"

for sym in crn_bm_ga10x_probe_state crn_bm_ga10x_device_id; do
  nm -g "$LIB" | grep -q " $sym$" || { echo "missing Rust GA10x symbol: $sym" >&2; exit 1; }
  nm "$RUNTIME" | grep -q " $sym$" || { echo "GA10x Rust symbol not linked into ELF: $sym" >&2; exit 1; }
done
for sym in crn_bm_ga10x_probe crn_bm_ga10x_device_id_raw; do
  nm "$RUNTIME" | grep -q " $sym$" || { echo "GA10x substrate symbol not linked into ELF: $sym" >&2; exit 1; }
done

grep -q 'g_nvidia_id' "$BOOT"
grep -q 'msg_ga10x_probe' "$BOOT"
strings -a "$RUNTIME" | grep -q 'gpu.ga10x.probe='
readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'
if nm -u "$RUNTIME" | grep -q .; then
  echo 'bare-metal ELF has unresolved symbols after GA10x executor probe integration:' >&2
  nm -u "$RUNTIME" >&2
  exit 1
fi

echo 'alpha.3.13 GA10x executor-probe static/build checks: OK'
