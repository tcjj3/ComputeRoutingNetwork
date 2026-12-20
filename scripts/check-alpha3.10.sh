#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

"$ROOT/scripts/check-alpha3.9.sh"

LIB="$ROOT/target/baremetal/release/libcrn_baremetal_bridge.a"
# The Makefile now rebuilds this archive through Cargo whenever RUST_CORE=1,
# but keep an explicit symbol gate here so a stale archive can never masquerade
# as a successful alpha.3.10 build.
RUNTIME="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64"
BOOT="$ROOT/firmware/baremetal-x86_64/runtime/boot.S"
BRIDGE="$ROOT/crates/crn-baremetal-bridge/src/lib.rs"

for sym in \
  crn_bm_execution_smoke \
  crn_bm_execution_smoke_state \
  crn_bm_execution_smoke_epoch \
  crn_bm_execution_smoke_result \
  crn_bm_execution_smoke_reserved_slots \
  crn_bm_execution_smoke_active_slots \
  crn_bm_execution_smoke_committed_stage; do
  nm -g "$LIB" | grep -q " $sym$" || { echo "missing execution bridge symbol: $sym" >&2; exit 1; }
  nm "$RUNTIME" | grep -q " $sym$" || { echo "execution symbol not linked into ELF: $sym" >&2; exit 1; }
done

# The milestone must exercise the real logical authority, not a print-only shim.
grep -q 'apply_event' "$BRIDGE"
grep -q 'ResourceManager::new' "$BRIDGE"
grep -q 'ExecutionEvent::ReservationGranted' "$BRIDGE"
grep -q 'ExecutionEvent::StageCompleted' "$BRIDGE"
grep -q 'ExecutionEvent::CommitSucceeded' "$BRIDGE"
grep -q 'Action::ReleaseReservation' "$BRIDGE"
grep -q '#\[global_allocator\]' "$BRIDGE"
grep -q '#\[alloc_error_handler\]' "$BRIDGE"
grep -q 'feature(alloc_error_handler)' "$BRIDGE"
grep -q 'crn_bm_fatal_halt' "$BRIDGE"
grep -q 'RUSTC_BOOTSTRAP=1' "$ROOT/firmware/baremetal-x86_64/runtime/Makefile"
grep -q 'RUSTC_BOOTSTRAP=1' "$ROOT/scripts/check-alpha3.9.sh"
grep -q -- '--features baremetal-oom-handler' "$ROOT/scripts/check-alpha3.9.sh"
grep -q -- '--features baremetal-oom-handler' "$ROOT/firmware/baremetal-x86_64/runtime/Makefile"
grep -q 'crn_bm_fatal_halt' "$ROOT/firmware/baremetal-x86_64/runtime/rust_shim.S"

grep -q 'call crn_bm_execution_smoke' "$BOOT"
strings -a "$RUNTIME" | grep -q 'rust.exec.status='
strings -a "$RUNTIME" | grep -q ' committed.stage='

# Keep the existing freestanding guarantees after introducing alloc-backed paths.
readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'
if readelf -d "$RUNTIME" 2>/dev/null | grep -q 'NEEDED'; then
  echo 'bare-metal ELF unexpectedly has dynamic NEEDED entries' >&2
  exit 1
fi
if nm -u "$RUNTIME" | grep -q .; then
  echo 'bare-metal ELF has unresolved symbols:' >&2
  nm -u "$RUNTIME" >&2
  exit 1
fi

echo 'alpha.3.10 reducer/reservation bare-metal execution static/build checks: OK'
