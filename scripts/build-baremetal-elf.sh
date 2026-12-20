#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RUNTIME="$ROOT/firmware/baremetal-x86_64/runtime"

for tool in as ld objcopy readelf python3; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "missing required tool: $tool" >&2
        exit 1
    fi
done

NET_IP=${NET_IP:-0}
RUST_CORE=${RUST_CORE:-0}
GPU_MOCK=${GPU_MOCK:-0}
GA10X_SUBSTRATE=${GA10X_SUBSTRATE:-0}
GPU_WRITE=${GPU_WRITE:-0}
GPU_MOBILE_WRITE=${GPU_MOBILE_WRITE:-0}
GA10X_PREFLIGHT=${GA10X_PREFLIGHT:-0}
GA10X_FWSEC_DISCOVERY=${GA10X_FWSEC_DISCOVERY:-0}
GA10X_FWSEC_PLAN=${GA10X_FWSEC_PLAN:-0}
GA10X_FWSEC_PREP=${GA10X_FWSEC_PREP:-0}
if [ "$GA10X_FWSEC_DISCOVERY" = "1" ]; then
    [ "$GA10X_PREFLIGHT" = "1" ] || { echo 'GA10X_FWSEC_DISCOVERY=1 requires GA10X_PREFLIGHT=1' >&2; exit 2; }
fi
if [ "$GA10X_FWSEC_PLAN" = "1" ]; then
    [ "$GA10X_FWSEC_DISCOVERY" = "1" ] || { echo 'GA10X_FWSEC_PLAN=1 requires GA10X_FWSEC_DISCOVERY=1' >&2; exit 2; }
fi
if [ "$GA10X_FWSEC_PREP" = "1" ]; then
    [ "$GA10X_FWSEC_PLAN" = "1" ] || { echo 'GA10X_FWSEC_PREP=1 requires GA10X_FWSEC_PLAN=1' >&2; exit 2; }
fi
if [ "$GA10X_PREFLIGHT" = "1" ]; then
    [ "$RUST_CORE" = "1" ] || { echo 'GA10X_PREFLIGHT=1 requires RUST_CORE=1' >&2; exit 2; }
    [ "$GA10X_SUBSTRATE" = "1" ] || { echo 'GA10X_PREFLIGHT=1 requires GA10X_SUBSTRATE=1' >&2; exit 2; }
    [ "$GPU_WRITE" = "1" ] || { echo 'GA10X_PREFLIGHT=1 requires GPU_WRITE=1 (reversible command gate)' >&2; exit 2; }
fi
if [ "$RUST_CORE" = "1" ]; then
    command -v cargo >/dev/null 2>&1 || { echo "missing required tool for RUST_CORE=1: cargo" >&2; exit 1; }
    command -v rustc >/dev/null 2>&1 || { echo "missing required tool for RUST_CORE=1: rustc" >&2; exit 1; }
fi

if [ "$NET_IP" = "1" ] || [ "$GA10X_SUBSTRATE" = "1" ]; then
    if ! command -v nasm >/dev/null 2>&1; then
        echo "missing required tool for pinned llm.asm NASM substrate (Debian: sudo apt install nasm)" >&2
        exit 1
    fi
    UPSTREAM="$ROOT/third_party/llm.asm/upstream"
fi
if [ "$NET_IP" = "1" ]; then
    if [ ! -f "$UPSTREAM/shared/net/netstack.asm" ] || [ ! -f "$UPSTREAM/shared/net/dhcp.asm" ]; then
        echo "missing pinned llm.asm network substrate; run: ./scripts/fetch-llm-asm.sh" >&2
        exit 1
    fi
fi
if [ "$GA10X_SUBSTRATE" = "1" ]; then
    for f in \
      "$UPSTREAM/00-engine/baremetal/drivers/nvidia_ga10x/r610_rpc.asm" \
      "$UPSTREAM/00-engine/baremetal/drivers/nvidia_ga10x/r610_structs.inc" \
      "$UPSTREAM/00-engine/baremetal/drivers/nvidia_ga10x/gmmu_v2.asm"; do
        [ -f "$f" ] || { echo "missing pinned llm.asm GA10x substrate: $f; run: ./scripts/fetch-llm-asm.sh" >&2; exit 1; }
    done
fi
if [ "$GA10X_FWSEC_DISCOVERY" = "1" ]; then
    f="$UPSTREAM/00-engine/baremetal/drivers/nvidia_ga10x/vbios_fwsec.asm"
    [ -f "$f" ] || { echo "missing pinned llm.asm FWSEC parser: $f; run: ./scripts/fetch-llm-asm.sh" >&2; exit 1; }
fi

make -C "$RUNTIME" clean all FAULT_TEST="${FAULT_TEST:-0}" NET_IP="$NET_IP" RUST_CORE="$RUST_CORE" GPU_MOCK="$GPU_MOCK" GA10X_SUBSTRATE="$GA10X_SUBSTRATE" GPU_WRITE="$GPU_WRITE" GPU_MOBILE_WRITE="$GPU_MOBILE_WRITE" GA10X_PREFLIGHT="$GA10X_PREFLIGHT" GA10X_FWSEC_DISCOVERY="$GA10X_FWSEC_DISCOVERY" GA10X_FWSEC_PLAN="$GA10X_FWSEC_PLAN" GA10X_FWSEC_PREP="$GA10X_FWSEC_PREP" ROOT="$ROOT"
ELF64="$RUNTIME/build/crn-runtime.elf64"
ELF32="$RUNTIME/build/crn-runtime.elf"

# Canonical ELF64: this is what the llm.asm-derived custom UEFI loader will load.
readelf -h "$ELF64" | grep -q 'Class:.*ELF64'
readelf -h "$ELF64" | grep -q 'Machine:.*Advanced Micro Devices X86-64'
readelf -h "$ELF64" | grep -q 'Type:.*EXEC'
LOADS=$(readelf -l "$ELF64" | grep -c ' LOAD ' || true)
[ "$LOADS" -eq 2 ] || {
    echo "expected exactly 2 PT_LOAD segments in ELF64, got $LOADS" >&2
    exit 1
}

# Multiboot/QEMU compatibility wrapper, matching upstream practice.
readelf -h "$ELF32" | grep -q 'Class:.*ELF32'
readelf -h "$ELF32" | grep -q 'Machine:.*Intel 80386'
readelf -h "$ELF32" | grep -q 'Type:.*EXEC'

python3 - "$ELF64" "$ELF32" <<'PY'
import pathlib, struct, sys
for raw in sys.argv[1:]:
    p = pathlib.Path(raw)
    data = p.read_bytes()[:8192]
    magic = struct.pack('<I', 0x1BADB002)
    pos = data.find(magic)
    if pos < 0:
        raise SystemExit(f'Multiboot magic not found in first 8192 bytes: {p}')
    print(f'{p.name}: Multiboot header @ file+0x{pos:x}')
print('ELF smoke checks: OK')
PY

printf 'canonical: %s\n' "$ELF64"
printf 'qemu/grub: %s\n' "$ELF32"
