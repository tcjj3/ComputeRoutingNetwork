#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
make -C "$ROOT/firmware/baremetal-x86_64/uefi-loader" all
file "$ROOT/firmware/baremetal-x86_64/uefi-loader/build/BOOTX64.EFI"
