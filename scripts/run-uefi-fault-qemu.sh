#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
export FAULT_TEST=1
exec "$ROOT/scripts/run-uefi-qemu.sh"
