#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
UP="$ROOT/third_party/llm.asm/upstream"
EXPECT=80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5

"$ROOT/scripts/check-alpha3.7.sh"

command -v nasm >/dev/null 2>&1 || {
  echo "nasm not found (Debian: sudo apt install nasm)" >&2
  exit 1
}
if [ ! -f "$UP/shared/net/netstack.asm" ] || [ ! -f "$UP/shared/net/dhcp.asm" ]; then
  echo "fetching pinned llm.asm substrate for unchanged ARP/IPv4/UDP/DHCP objects..."
  "$ROOT/scripts/fetch-llm-asm.sh" "$UP"
fi
[ "$(git -C "$UP" rev-parse HEAD)" = "$EXPECT" ] || {
  echo "wrong llm.asm revision in $UP" >&2
  exit 1
}

NET_IP=1 "$ROOT/scripts/build-uefi-image.sh"
RUNTIME="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64"
BOOT="$ROOT/firmware/baremetal-x86_64/runtime/boot.S"
NET="$ROOT/firmware/baremetal-x86_64/runtime/net.S"
IP="$ROOT/firmware/baremetal-x86_64/runtime/ip_join.S"

nm "$RUNTIME" | grep -q ' network_ip_join_bringup$'
nm "$RUNTIME" | grep -q ' net_udp_send$'
nm "$RUNTIME" | grep -q ' net_udp_recv$'
nm "$RUNTIME" | grep -q ' dhcp_acquire$'
nm "$RUNTIME" | grep -q ' nic_send$'
nm "$RUNTIME" | grep -q ' nic_recv$'
nm "$RUNTIME" | grep -q ' nic_mac$'
strings -a "$RUNTIME" | grep -q 'ip.dhcp=bound ip='
strings -a "$RUNTIME" | grep -q 'crn.udp.hello=sent nonce='
strings -a "$RUNTIME" | grep -q 'crn.udp.accepted node='
strings -a "$RUNTIME" | grep -q 'IP_NETWORK_READY'
readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'

# Ensure CRN is adapting the upstream ABI rather than growing a second IP stack.
grep -q '^nic_send:' "$NET"
grep -q '^nic_recv:' "$NET"
grep -q '^\.set nic_mac, g_vnet_mac' "$NET"
grep -q '^\.extern dhcp_acquire' "$IP"
grep -q '^\.extern net_udp_send' "$IP"
grep -q '^\.extern net_udp_recv' "$IP"

python3 - "$BOOT" <<'PY'
from pathlib import Path
import sys
s=Path(sys.argv[1]).read_text()
l2=s.find('call network_join_bringup')
ip=s.find('call network_ip_join_bringup')
done=s.find('jmp .Lhandoff_done', l2)
if min(l2, ip, done) < 0 or not (l2 < ip < done):
    raise SystemExit('routed join is not reachable after successful L2 bootstrap')
if '.if CRN_NET_IP' not in s[l2:done]:
    raise SystemExit('routed join is not compile-time isolated')
print('IPv4/UDP join control-flow check: OK')
PY

"$ROOT/tools/crn_ipv4_peer.py" --self-test >/dev/null

echo "alpha.3.8 routed IPv4/UDP/DHCP static/build checks: OK"
