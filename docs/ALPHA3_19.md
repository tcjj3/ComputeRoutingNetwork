# v0.1-alpha.3.19 — GA106M FWSEC-FRTS launch-image preparation

Alpha.3.19 follows the pinned llm.asm GA10x M1 ordering one boundary further,
without executing the Falcon. It requires the alpha.3.18 launch plan to pass.

The runtime samples the VGA workspace state through the already-proven
reversible PCI command gate, computes the R610 WPR2 layout with the exact
upstream `gsp_fw_heap_size()` and `wpr_layout()` helpers, copies the VBIOS
FWSEC stored image into a bounded 256 KiB ordinary-RAM staging buffer, patches
the FRTS mapper with upstream `fwsec_frts()`, then installs and verifies the
RSA-3K signature selected by the real GPU fuse.

The pinned R610 M1 inputs used for layout planning are a 24,576-byte GSP-RM
bootloader and an 84,226,048-byte `.fwimage`. A later firmware-ingest milestone
will derive these from the exact GSP payload before any Falcon execution.

No Falcon reset, Falcon DMA, firmware execution, GSP-RM upload, GMMU channel
creation or compute submission occurs in this milestone.

Pass requires status `0xFF`, reason `0`, a valid WPR/FRTS layout, successful
`fwsec_frts()` patch, exact signature-copy verification and restoration of the
original PCI command.
