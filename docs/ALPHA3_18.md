# v0.1-alpha.3.18 — GA106M FWSEC launch plan

Alpha.3.18 consumes the real VBIOS descriptor discovered in alpha.3.17 and
implements the exact fuse-version / RSA-3K signature-selection rule used by the
pinned llm.asm `ga10x_m1.inc` path.

This milestone is intentionally execution-free: it does not reset Falcon,
issue Falcon DMA, patch DMEM, upload firmware, or start GSP.  It produces a
validated launch plan for the following execution milestone.

For a descriptor with ucode id `N`, the fuse register is:

`NV_FUSE_OPT_FPF_GSP_UCODE1 + (N - 1) * 4`

The fuse version is zero for a zero fuse value; otherwise it is
`bsr(fuse_raw) + 1`, matching upstream.  The selected signature index is the
number of set signature-version bits below that fuse version, and the selected
RSA-3K signature byte offset is `index * 384`.

Real-hardware pass requires status `0xFF`, reason `0`, a selected signature
within descriptor bounds, and restoration of the original PCI command.
