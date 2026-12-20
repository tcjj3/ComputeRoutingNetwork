#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
BOOT="$ROOT/firmware/baremetal-x86_64/runtime/boot.S"
RUNTIME="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64"

"$ROOT/scripts/check-alpha3.15.sh"

# Real laptops may not expose a legacy 0x3F8 UART. Both the UEFI loader and
# runtime must bound COM1 polling so a missing UART cannot freeze boot before
# GOP diagnostics.
LOADER="$ROOT/firmware/baremetal-x86_64/uefi-loader/loader.S"
for token in 'g_serial_usable' 'movl $4096, %ecx' 'CRN loader start' 'CRN LOADER FATAL'; do
  grep -Fq "$token" "$LOADER" || { echo "missing loader real-hardware diagnostic guard: $token" >&2; exit 1; }
done
for token in 'g_serial_usable' 'movl $4096, %ecx'; do
  grep -Fq "$token" "$BOOT" || { echo "missing runtime bounded COM1 guard: $token" >&2; exit 1; }
done

for token in \
  'fb_diag_init' 'fb_diag_show_ga10x' 'fb_diag_mark_self_ready' \
  'gop.diag.mirror=' 'CRN GA10X REAL HARDWARE' 'WRITE GATE PASS' \
  'fb_pdpt_table' 'fb_pd_tables'; do
  grep -q "$token" "$BOOT" || { echo "missing GOP diagnostic token: $token" >&2; exit 1; }
done

TMP=${TMPDIR:-/tmp}/crn-gopdiag-check-$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM
as --64 --defsym CRN_FAULT_TEST=0 --defsym CRN_NET_IP=0 --defsym CRN_RUST_CORE=1 --defsym CRN_GA10X_SUBSTRATE=1 \
  -o "$TMP/boot-substrate.o" "$BOOT"
nm "$TMP/boot-substrate.o" | grep -q ' fb_diag_show_ga10x$'

# The generic/legacy build matrix still uses CRN_GA10X_SUBSTRATE=0. The GOP
# summary must remain linkable in that configuration and report substrate=0
# rather than referencing an object that is deliberately not linked.
as --64 --defsym CRN_FAULT_TEST=0 --defsym CRN_NET_IP=0 --defsym CRN_RUST_CORE=1 --defsym CRN_GA10X_SUBSTRATE=0 \
  -o "$TMP/boot-nosubstrate.o" "$BOOT"
if nm -u "$TMP/boot-nosubstrate.o" | grep -q 'crn_bm_ga10x_substrate_selftest'; then
  echo 'GOP diagnostics reference GA10x substrate while CRN_GA10X_SUBSTRATE=0' >&2
  exit 1
fi

# Rebuild the normal alpha.3.15 mock image; framebuffer diagnostics must not
# change the serial oracle or introduce dynamic/unresolved ELF dependencies.
NET_IP=1 RUST_CORE=1 GPU_MOCK=1 GA10X_SUBSTRATE=1 GPU_WRITE=1 GPU_MOBILE_WRITE=0 \
  "$ROOT/scripts/build-uefi-image.sh"
strings -a "$RUNTIME" | grep -q 'gop.diag.mirror='
strings -a "$RUNTIME" | grep -q 'CRN GA10X REAL HARDWARE'
readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'
if nm -u "$RUNTIME" | grep -q .; then
  echo 'bare-metal ELF has unresolved symbols after GOP diagnostics:' >&2
  nm -u "$RUNTIME" >&2
  exit 1
fi

echo 'alpha.3.15.1 real-hardware GOP diagnostic static/build checks: OK'
