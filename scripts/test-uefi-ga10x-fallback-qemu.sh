#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TMP=${TMPDIR:-/tmp}/crn-ga10x-fallback-smoke-$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM

# Reuse the already-proven full StageExecutor smoke, then assert that ordinary
# QEMU (no NVIDIA GPU emulation) selected CPU after the GA10x executor reported
# unavailable. Capture stdout so the existing test remains the authority.
OUT="$TMP/out.log"
"$ROOT/scripts/test-uefi-stage-executor-qemu.sh" | tee "$OUT"
grep -q 'gpu.ga10x.probe=0x0000000000000000 device=0x0000000000000000' "$OUT"
grep -q 'executor=0x0000000000000001' "$OUT"
echo 'alpha.3.13 QEMU GA10x fallback smoke: OK (GPU unavailable -> CPU executor)'
