#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

"$ROOT/scripts/check-alpha3.6.sh"
RUNTIME="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64"
BOOT="$ROOT/firmware/baremetal-x86_64/runtime/boot.S"
NET="$ROOT/firmware/baremetal-x86_64/runtime/net.S"

nm "$RUNTIME" | grep -q ' network_join_bringup$'
nm "$RUNTIME" | grep -q ' vnet_init$'
nm "$RUNTIME" | grep -q ' vnet_send$'
nm "$RUNTIME" | grep -q ' vnet_recv$'
nm "$RUNTIME" | grep -q ' g_vnet_cfg$'
nm "$RUNTIME" | grep -q ' g_vnet_mac$'
strings -a "$RUNTIME" | grep -q 'nic.virtio=ready'
strings -a "$RUNTIME" | grep -q 'crn.join.hello=sent nonce='
strings -a "$RUNTIME" | grep -q 'crn.join.accepted node='
strings -a "$RUNTIME" | grep -q 'NETWORK_READY'
readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'

# The discovery pass must record the actual virtio-net ECAM function and the
# runtime must call networking after SMP; this guards path reachability rather
# than merely checking for dead linked symbols.
grep -q 'cmpl \$0x10001AF4, %r10d' "$BOOT"
grep -q 'movq %r11, g_vnet_cfg' "$BOOT"
python3 - "$BOOT" <<'PY'
from pathlib import Path
import sys
s=Path(sys.argv[1]).read_text()
a=s.find('call smp_bringup')
b=s.find('call network_join_bringup')
c=s.find('jmp .Lhandoff_done', a)
if min(a,b,c) < 0 or not (a < b < c):
    raise SystemExit('network join is not on the post-SMP main path')
print('NIC/JOIN control-flow check: OK')
PY

grep -q 'CRN_ETHERTYPE_LE.*0xB588' "$NET"
grep -q '0x10001AF4' "$NET"
grep -q 'VNET_QPFN' "$NET"
grep -q 'VNET_QNOTIFY' "$NET"
grep -q 'g_crn_nonce' "$NET"
"$ROOT/tools/crn_l2_peer.py" --self-test >/dev/null

echo "alpha.3.7 NIC/CRN-JOIN static/build checks: OK"
