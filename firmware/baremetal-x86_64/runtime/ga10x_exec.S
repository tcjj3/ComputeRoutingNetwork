/*
 * Alpha.3.13 GA10x executor substrate probe.
 *
 * This file deliberately performs NO PCI config writes, BAR sizing, bus-master
 * enablement, MMIO, firmware upload or channel creation. It only classifies the
 * NVIDIA display function already discovered by boot.S against the pinned
 * llm.asm GA10x PCI table (80a76a9e...).
 *
 * Probe states:
 *   0 - no NVIDIA display function recorded
 *   1 - NVIDIA display function present, not in pinned supported GA10x table
 *   2 - exact pinned-upstream GA10x desktop/workstation candidate
 *   3 - explicit GPU_MOCK=1 test backend
 *   4 - GA106M laptop candidate (2520/2521/2560/2561); architecture is SM86
 *       but this exact PCI ID is not present in the pinned upstream table, so
 *       destructive GPU init remains gated until explicitly qualified.
 */

.section .text,"ax",@progbits
.global crn_bm_ga10x_probe
.type crn_bm_ga10x_probe, @function
crn_bm_ga10x_probe:
.if CRN_GPU_MOCK
    movl $3, %eax
    ret
.endif
    movl g_nvidia_id(%rip), %eax
    testl %eax, %eax
    jz .Labsent

    /* Full dword is device:vendor, matching llm.asm pci_ids.inc. */
    cmpl $0x220410DE, %eax
    je .Lknown
    cmpl $0x220310DE, %eax
    je .Lknown
    cmpl $0x220810DE, %eax
    je .Lknown
    cmpl $0x220A10DE, %eax
    je .Lknown
    cmpl $0x220610DE, %eax
    je .Lknown
    cmpl $0x221610DE, %eax
    je .Lknown
    cmpl $0x223010DE, %eax
    je .Lknown
    cmpl $0x223110DE, %eax
    je .Lknown
    cmpl $0x223210DE, %eax
    je .Lknown
    cmpl $0x223510DE, %eax
    je .Lknown
    cmpl $0x248210DE, %eax
    je .Lknown
    cmpl $0x248410DE, %eax
    je .Lknown
    cmpl $0x248810DE, %eax
    je .Lknown
    cmpl $0x248610DE, %eax
    je .Lknown
    cmpl $0x248910DE, %eax
    je .Lknown
    cmpl $0x24B010DE, %eax
    je .Lknown
    cmpl $0x250310DE, %eax
    je .Lknown
    cmpl $0x250410DE, %eax
    je .Lknown

    /* GA106M RTX 3060 Laptop / Mobile IDs. NVIDIA's open kernel module table
     * identifies these as GA106M, but pinned llm.asm does not list them in its
     * destructive-init allowlist. Classify separately instead of pretending
     * they are already validated by upstream. */
    cmpl $0x252010DE, %eax
    je .Lmobile
    cmpl $0x252110DE, %eax
    je .Lmobile
    cmpl $0x256010DE, %eax
    je .Lmobile
    cmpl $0x256110DE, %eax
    je .Lmobile

    movl $1, %eax
    ret
.Lknown:
    movl $2, %eax
    ret
.Lmobile:
    movl $4, %eax
    ret
.Labsent:
    xorl %eax, %eax
    ret
.size crn_bm_ga10x_probe, .-crn_bm_ga10x_probe

.global crn_bm_ga10x_device_id_raw
.type crn_bm_ga10x_device_id_raw, @function
crn_bm_ga10x_device_id_raw:
.if CRN_GPU_MOCK
    movl $0x250410DE, %eax
    ret
.endif
    movl g_nvidia_id(%rip), %eax
    ret
.size crn_bm_ga10x_device_id_raw, .-crn_bm_ga10x_device_id_raw

.section .note.GNU-stack,"",@progbits
