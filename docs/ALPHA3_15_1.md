# v0.1-alpha.3.15.1 — real-hardware GOP diagnostic mirror

This milestone adds no new NVIDIA write primitive. It makes alpha.3.15
diagnosable on laptops that do not expose a convenient physical COM1 path.

The runtime consumes the existing BootInfo GOP record after ExitBootServices.
If the framebuffer is outside the normal 0..16 GiB bootstrap identity map, CRN
creates at most two dedicated 1-GiB page-directory windows covering only the
framebuffer. RGB/BGR 32-bpp modes are accepted; unsupported modes leave serial
behavior unchanged.

The fixed summary page contains:

- NVIDIA device:vendor ID
- packed segment/bus/device/function identifier
- BAR0 base
- GA10x probe state
- pinned-upstream R610/GMMU substrate self-test bitmask
- reversible write-gate status and reason
- original/enabled/restored PCI command values
- `NV_PMC_BOOT_0` fingerprint
- final `SELF READY` marker

The summary is intentionally redrawn once after the write gate and is not used
as a general graphical console. Later serial/network logging therefore cannot
scroll the hardware result off the laptop panel.

## Real-hardware order

1. Run the pinned upstream read-only `nvprobe.EFI`.
2. Run `crn-ga10x-readonly-real.img` and confirm the GOP summary.
3. Only then run `crn-ga10x-writegate-real.img`.
4. Require `HW STATUS = ...000F`, `REASON = ...0000`, and the original command
   to equal the restored command before progressing to FWSEC/GSP-RM work.

## Existing-ESP workflow

The loader is identical between read-only and write-gate variants and always
opens `\CRN\RUNTIME.ELF` from the ESP containing the loader. The real-hardware
build scripts therefore also export `crn-ga10x-loader.efi` plus a named runtime
ELF. A firmware boot entry can point at the loader once; switching test mode
only replaces `\CRN\RUNTIME.ELF`.
