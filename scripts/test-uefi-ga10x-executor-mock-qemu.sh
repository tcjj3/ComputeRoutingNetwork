#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
UP="$ROOT/third_party/llm.asm/upstream"

command -v nasm >/dev/null 2>&1 || { echo 'nasm not found' >&2; exit 1; }
[ -f "$UP/shared/net/netstack.asm" ] || "$ROOT/scripts/fetch-llm-asm.sh" "$UP"
NET_IP=1 RUST_CORE=1 GPU_MOCK=1 "$ROOT/scripts/build-uefi-image.sh"
"$ROOT/tools/crn_ipv4_peer.py" --self-test >/dev/null

QEMU=${QEMU:-qemu-system-x86_64}
CODE=""; VARS=""
for p in /usr/share/OVMF/OVMF_CODE.fd /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/edk2/ovmf/OVMF_CODE.fd; do [ -f "$p" ] && { CODE=$p; break; }; done
for p in /usr/share/OVMF/OVMF_VARS.fd /usr/share/OVMF/OVMF_VARS_4M.fd /usr/share/edk2/ovmf/OVMF_VARS.fd; do [ -f "$p" ] && { VARS=$p; break; }; done
[ -n "$CODE" ] || { echo 'OVMF firmware not found' >&2; exit 1; }

TMP=${TMPDIR:-/tmp}/crn-ga10x-executor-mock-smoke-$$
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

grep -q 'rust.core=linked phase=0x0000000000000000' "$SERIAL"
grep -q 'rust.phase=self-ready code=0x0000000000000001' "$SERIAL"
grep -q 'gpu.ga10x.probe=0x0000000000000003 device=0x00000000250410DE' "$SERIAL"
grep -q 'rust.exec.status=0x0000000000000000 state=0x0000000000000009 epoch=0x0000000000000001 result=0x7B099F04A36478DD reserved.slots=0x0000000000000000 active.slots=0x0000000000000000 committed.stage=0x0000000000000000 workers=0x0000000000000001 chunks=0x0000000000000001 executor=0x0000000000000002' "$SERIAL"
grep -q 'smp.online=0x0000000000000004 target=0x0000000000000004' "$SERIAL"
grep -q 'rust.phase=control-ready code=0x0000000000000002' "$SERIAL"
grep -q 'rust.phase=routable code=0x0000000000000003 node=0xC0DEC0DE00000001' "$SERIAL"
grep -q 'IP_NETWORK_READY' "$SERIAL"
grep -q 'SELF_READY' "$SERIAL"

echo 'alpha.3.13 QEMU GPU-executor mock smoke: OK (GPU preferred -> executor=2 -> reducer commit -> release)'
