#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

"$ROOT/scripts/check-alpha3.11.sh"

LIB="$ROOT/target/baremetal/release/libcrn_baremetal_bridge.a"
RUNTIME="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64"
BRIDGE="$ROOT/crates/crn-baremetal-bridge/src/lib.rs"
EXECUTOR="$ROOT/crates/crn-executor/src/lib.rs"
BOOT="$ROOT/firmware/baremetal-x86_64/runtime/boot.S"

# The platform-neutral executor crate must remain no_std and expose the stable
# StageExecutor contract that the bare-metal CPU adapter implements.
grep -q '^#!\[no_std\]' "$EXECUTOR"
grep -q 'pub trait StageExecutor' "$EXECUTOR"
grep -q 'pub enum ExecutorKind' "$EXECUTOR"
grep -q 'pub enum StageWork' "$EXECUTOR"
grep -q 'impl StageExecutor for BareMetalCpuExecutor' "$BRIDGE"
grep -q 'StageWork::SyntheticRange' "$BRIDGE"
grep -q 'executor.execute(request)' "$BRIDGE"

for sym in \
  crn_bm_execution_smoke_executor \
  crn_bm_cpu_work_range; do
  nm -g "$LIB" | grep -q " $sym$" || { echo "missing stage-executor Rust symbol: $sym" >&2; exit 1; }
  nm "$RUNTIME" | grep -q " $sym$" || { echo "stage-executor Rust symbol not linked into ELF: $sym" >&2; exit 1; }
done

grep -q 'msg_rust_exec_executor' "$BOOT"
strings -a "$RUNTIME" | grep -q ' executor='
readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'
if nm -u "$RUNTIME" | grep -q .; then
  echo 'bare-metal ELF has unresolved symbols after StageExecutor integration:' >&2
  nm -u "$RUNTIME" >&2
  exit 1
fi

echo 'alpha.3.12 StageExecutor interface static/build checks: OK'
