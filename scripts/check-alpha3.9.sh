#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

"$ROOT/scripts/check-alpha3.8.sh"

cargo test --workspace
rm -rf "$ROOT/target/baremetal"
RUSTC_BOOTSTRAP=1 RUSTFLAGS="${RUSTFLAGS:-} -C no-redzone=yes" cargo build -p crn-baremetal-bridge --release --features baremetal-oom-handler --target-dir "$ROOT/target/baremetal"
LIB="$ROOT/target/baremetal/release/libcrn_baremetal_bridge.a"
[ -f "$LIB" ] || { echo "missing bare-metal Rust staticlib: $LIB" >&2; exit 1; }

for sym in \
  crn_bm_runtime_init \
  crn_bm_runtime_mark_self_ready \
  crn_bm_runtime_mark_control_ready \
  crn_bm_runtime_bind_node_id \
  crn_bm_runtime_mark_routable \
  crn_bm_runtime_node_lo; do
  nm -g "$LIB" | grep -q " $sym$" || { echo "missing Rust bridge symbol: $sym" >&2; exit 1; }
done

NET_IP=1 RUST_CORE=1 "$ROOT/scripts/build-uefi-image.sh"
RUNTIME="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64"
BOOT="$ROOT/firmware/baremetal-x86_64/runtime/boot.S"

readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'
for sym in crn_bm_runtime_init crn_bm_runtime_mark_self_ready crn_bm_runtime_mark_control_ready crn_bm_runtime_mark_routable; do
  nm "$RUNTIME" | grep -q " $sym$" || { echo "Rust symbol not linked into ELF: $sym" >&2; exit 1; }
done
strings -a "$RUNTIME" | grep -q 'rust.core=linked phase='
strings -a "$RUNTIME" | grep -q 'rust.phase=self-ready code='
strings -a "$RUNTIME" | grep -q 'rust.phase=control-ready code='
strings -a "$RUNTIME" | grep -q 'rust.phase=routable code='

grep -q 'call crn_bm_runtime_init' "$BOOT"
grep -q 'call crn_bm_runtime_mark_self_ready' "$BOOT"
grep -q 'call crn_bm_runtime_mark_control_ready' "$BOOT"
grep -q 'call crn_bm_runtime_mark_routable' "$BOOT"

# A native freestanding image must not accidentally gain Linux/glibc linkage.
if readelf -d "$RUNTIME" 2>/dev/null | grep -q 'NEEDED'; then
  echo 'bare-metal ELF unexpectedly has dynamic NEEDED entries' >&2
  exit 1
fi

if nm -u "$RUNTIME" | grep -q .; then
  echo 'bare-metal ELF has unresolved symbols:' >&2
  nm -u "$RUNTIME" >&2
  exit 1
fi

echo 'alpha.3.9 Rust runtime-core ELF integration static/build checks: OK'
