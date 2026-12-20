#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
UP="$ROOT/third_party/llm.asm/upstream"

command -v nasm >/dev/null 2>&1 || {
  echo "nasm not found (Debian: sudo apt install nasm)" >&2
  exit 1
}
if [ ! -f "$UP/shared/net/netstack.asm" ] || [ ! -f "$UP/shared/net/dhcp.asm" ]; then
  "$ROOT/scripts/fetch-llm-asm.sh" "$UP"
fi
NET_IP=1 "$ROOT/scripts/build-uefi-image.sh"
"$ROOT/tools/crn_ipv4_peer.py" --self-test >/dev/null

QEMU=${QEMU:-qemu-system-x86_64}
command -v "$QEMU" >/dev/null 2>&1 || {
  echo "qemu-system-x86_64 not found (Debian: sudo apt install qemu-system-x86)" >&2
  exit 1
}
CODE=""; VARS=""
for p in /usr/share/OVMF/OVMF_CODE.fd /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/edk2/ovmf/OVMF_CODE.fd; do
  [ -f "$p" ] && { CODE=$p; break; }
done
for p in /usr/share/OVMF/OVMF_VARS.fd /usr/share/OVMF/OVMF_VARS_4M.fd /usr/share/edk2/ovmf/OVMF_VARS.fd; do
  [ -f "$p" ] && { VARS=$p; break; }
done
[ -n "$CODE" ] || { echo "OVMF firmware not found (Debian: sudo apt install ovmf)" >&2; exit 1; }

TMP=${TMPDIR:-/tmp}/crn-ip-smoke-$$
mkdir -p "$TMP"
trap 'kill ${PEER_PID:-} 2>/dev/null || true; rm -rf "$TMP"' EXIT INT TERM
SERIAL="$TMP/serial.log"
PEER="$TMP/peer.log"
IMG="$ROOT/firmware/baremetal-x86_64/build/crn-uefi.img"

"$ROOT/tools/crn_ipv4_peer.py" --timeout 12 >"$PEER" 2>&1 &
PEER_PID=$!
sleep 0.1

set +e
if [ -n "$VARS" ]; then
  cp "$VARS" "$TMP/vars.fd"
  timeout 12 "$QEMU" \
    -machine q35 -m 512M -smp 4 \
    -drive if=pflash,format=raw,readonly=on,file="$CODE" \
    -drive if=pflash,format=raw,file="$TMP/vars.fd" \
    -drive if=virtio,format=raw,file="$IMG" \
    -serial "file:$SERIAL" -display none -monitor none \
    -netdev socket,id=n0,udp=127.0.0.1:17101,localaddr=127.0.0.1:17102 \
    -device virtio-net-pci,netdev=n0,disable-modern=on \
    -device qemu-xhci -no-reboot -no-shutdown >/dev/null 2>&1
else
  timeout 12 "$QEMU" \
    -machine q35 -m 512M -smp 4 -bios "$CODE" \
    -drive if=virtio,format=raw,file="$IMG" \
    -serial "file:$SERIAL" -display none -monitor none \
    -netdev socket,id=n0,udp=127.0.0.1:17101,localaddr=127.0.0.1:17102 \
    -device virtio-net-pci,netdev=n0,disable-modern=on \
    -device qemu-xhci -no-reboot -no-shutdown >/dev/null 2>&1
fi
rc=$?
set -e
[ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || { cat "$SERIAL" >&2; cat "$PEER" >&2; exit "$rc"; }

wait "$PEER_PID" || { cat "$SERIAL"; cat "$PEER"; exit 1; }
PEER_PID=""
cat "$SERIAL"
cat "$PEER"

grep -q 'smp.online=0x0000000000000004 target=0x0000000000000004' "$SERIAL"
grep -q 'NETWORK_READY' "$SERIAL"
grep -q 'ip.dhcp=bound ip=' "$SERIAL"
grep -q 'crn.udp.hello=sent nonce=' "$SERIAL"
grep -q 'crn.udp.accepted node=0xC0DEC0DE00000001' "$SERIAL"
grep -q 'IP_NETWORK_READY' "$SERIAL"
grep -q 'SELF_READY' "$SERIAL"
grep -q '^L2_HELLO ' "$PEER"
grep -q '^DHCP_OFFER ' "$PEER"
grep -q '^DHCP_ACK ' "$PEER"
grep -q '^ARP_REPLY gateway=10.77.0.1' "$PEER"
grep -q '^UDP_HELLO dst=198.51.100.77 ' "$PEER"
grep -q '^UDP_WELCOME node=0xC0DEC0DE00000001' "$PEER"
echo 'alpha.3.8 QEMU routed IPv4/UDP/DHCP smoke: OK'
