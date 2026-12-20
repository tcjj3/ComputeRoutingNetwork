#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
UP="$ROOT/third_party/llm.asm/upstream"

command -v nasm >/dev/null 2>&1 || { echo 'nasm not found' >&2; exit 1; }
[ -f "$UP/00-engine/baremetal/drivers/nvidia_ga10x/r610_rpc.asm" ] || "$ROOT/scripts/fetch-llm-asm.sh" "$UP"
NET_IP=1 RUST_CORE=1 GPU_MOCK=0 GA10X_SUBSTRATE=1 "$ROOT/scripts/build-uefi-image.sh"
"$ROOT/tools/crn_ipv4_peer.py" --self-test >/dev/null

QEMU=${QEMU:-qemu-system-x86_64}
CODE=""; VARS=""
for p in /usr/share/OVMF/OVMF_CODE.fd /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/edk2/ovmf/OVMF_CODE.fd; do [ -f "$p" ] && { CODE=$p; break; }; done
for p in /usr/share/OVMF/OVMF_VARS.fd /usr/share/OVMF/OVMF_VARS_4M.fd /usr/share/edk2/ovmf/OVMF_VARS.fd; do [ -f "$p" ] && { VARS=$p; break; }; done
[ -n "$CODE" ] || { echo 'OVMF firmware not found' >&2; exit 1; }

TMP=${TMPDIR:-/tmp}/crn-ga10x-substrate-smoke-$$
mkdir -p "$TMP"
trap 'kill ${PEER_PID:-} 2>/dev/null || true; rm -rf "$TMP"' EXIT INT TERM
SERIAL="$TMP/serial.log"; PEER="$TMP/peer.log"; IMG="$ROOT/firmware/baremetal-x86_64/build/crn-uefi.img"
"$ROOT/tools/crn_ipv4_peer.py" --timeout 12 >"$PEER" 2>&1 & PEER_PID=$!
sleep 0.1
set +e
if [ -n "$VARS" ]; then
  cp "$VARS" "$TMP/vars.fd"
  timeout 12 "$QEMU" -machine q35 -m 512M -smp 4 \
    -drive if=pflash,format=raw,readonly=on,file="$CODE" \
    -drive if=pflash,format=raw,file="$TMP/vars.fd" \
    -drive if=virtio,format=raw,file="$IMG" \
    -serial "file:$SERIAL" -display none -monitor none \
    -netdev socket,id=n0,udp=127.0.0.1:17101,localaddr=127.0.0.1:17102 \
    -device virtio-net-pci,netdev=n0,disable-modern=on -device qemu-xhci \
    -no-reboot -no-shutdown >/dev/null 2>&1
else
  timeout 12 "$QEMU" -machine q35 -m 512M -smp 4 -bios "$CODE" \
    -drive if=virtio,format=raw,file="$IMG" \
    -serial "file:$SERIAL" -display none -monitor none \
    -netdev socket,id=n0,udp=127.0.0.1:17101,localaddr=127.0.0.1:17102 \
    -device virtio-net-pci,netdev=n0,disable-modern=on -device qemu-xhci \
    -no-reboot -no-shutdown >/dev/null 2>&1
fi
rc=$?; set -e
[ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || { cat "$SERIAL" >&2; cat "$PEER" >&2; exit "$rc"; }
wait "$PEER_PID" || { cat "$SERIAL"; cat "$PEER"; exit 1; }; PEER_PID=""
cat "$SERIAL"; cat "$PEER"

grep -q 'gpu.ga10x.probe=0x0000000000000000 device=0x0000000000000000 bdf=0x0000000000000000 bar0=0x0000000000000000 cmd=0x0000000000000000' "$SERIAL"
grep -q 'gpu.substrate.upstream=0x0000000000000003 abi=0x0000000000010001' "$SERIAL"
grep -q 'executor=0x0000000000000001' "$SERIAL"
grep -q 'smp.online=0x0000000000000004 target=0x0000000000000004' "$SERIAL"
grep -q 'IP_NETWORK_READY' "$SERIAL"
grep -q 'SELF_READY' "$SERIAL"

echo 'alpha.3.14 QEMU pinned-upstream GA10x substrate smoke: OK (R610 RPC + GMMU v2 executed inside CRN ELF)'
