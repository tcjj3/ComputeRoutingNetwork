#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
UP="$ROOT/third_party/llm.asm/upstream"
OUT="$ROOT/firmware/baremetal-x86_64/build/llm-asm-ga10x-nvprobe.EFI"

command -v nasm >/dev/null 2>&1 || { echo 'nasm not found' >&2; exit 1; }
[ -d "$UP/.git" ] || "$ROOT/scripts/fetch-llm-asm.sh" "$UP"
make -C "$UP/00-engine/baremetal" build/nvprobe/BOOTX64.EFI
mkdir -p "$(dirname "$OUT")"
cp "$UP/00-engine/baremetal/build/nvprobe/BOOTX64.EFI" "$OUT"
echo "pinned upstream read-only NVIDIA probe: $OUT"
