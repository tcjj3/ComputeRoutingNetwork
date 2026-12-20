/*
 * Alpha.3.16 GA10x / GA106M firmware preflight.
 *
 * This milestone deliberately does NOT upload FWSEC/GSP firmware and does not
 * create DMA or compute channels. It reuses the already-validated reversible
 * PCI command boundary (Memory Space + Bus Master), records a bounded set of
 * BAR0 firmware/security state, scans the 1 MiB VBIOS PROM window for a valid
 * 55AA + PCIR image header, then restores the original PCI command.
 *
 * Status bitmask (0xFF = all hard preflight checks passed):
 *   bit 0 candidate/config/BAR0 accepted
 *   bit 1 command enable readback succeeded
 *   bit 2 NV_PMC_BOOT_0 fingerprint is sane
 *   bit 3 NV_PMC_BOOT_42 reports Ampere architecture 0x17
 *   bit 4 VRAM_MIB is sane/nonzero
 *   bit 5 GSP_HWCFG2 is readable (not PRI-error/0xffffffff)
 *   bit 6 VBIOS 55AA + PCIR image found in first 1 MiB PROM window
 *   bit 7 original PCI command restored successfully
 *
 * Reason codes (0 = no hard blocker):
 *   1 preflight disabled at build time
 *   2 no eligible GA10x candidate
 *   3 GA106M candidate requires explicit GPU_MOBILE_WRITE=1
 *   4 missing/unsupported ECAM or BAR0 address
 *   5 PCI command enable readback failed
 *   6 NV_PMC_BOOT_0 invalid
 *   7 architecture field is not Ampere/GA10x (0x17)
 *   8 VRAM_MIB invalid
 *   9 GSP_HWCFG2 unreadable / PRI error
 *  10 VBIOS 55AA + PCIR image not found
 *  11 original PCI command restore readback failed
 *
 * Privilege mask is descriptive rather than fatal:
 *   bit 0 FSP_BOOT_STATUS returned BADFxxxx
 *   bit 1 WPR2_HI_PFB returned BADFxxxx
 *   bit 2 WPR2_HI_HUBMMU returned BADFxxxx
 *   bit 3 FSP_QUEUE_HEAD0 returned BADFxxxx
 */

.section .text,"ax",@progbits
.extern crn_bm_ga10x_probe
.extern g_nvidia_cfg
.extern g_nvidia_bar0
.extern crn_bm_mark_phys_uc

.equ NV_PMC_BOOT_0,               0x000000
.equ NV_PMC_BOOT_42,              0x000A00
.equ NV_USABLE_FB_SIZE_IN_MB,     0x1183A4
.equ NV_FSP_BOOT_STATUS,          0xAD00BC
.equ NV_PFB_PRI_MMU_WPR2_ADDR_HI, 0x1FA828
.equ NV_HUBMMU_WPR2_ADDR_HI,      0x88A828
.equ NV_GSP_HWCFG2,               0x1100F4
.equ NV_FSP_QUEUE_HEAD0,          0x8F2C00
.equ NV_PROM_DATA,                0x300000
.equ NV_PROM_SCAN_BYTES,          0x100000

.global crn_bm_ga10x_fw_preflight
.type crn_bm_ga10x_fw_preflight, @function
crn_bm_ga10x_fw_preflight:
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15

    movl $0, g_fwpre_status(%rip)
    movl $0, g_fwpre_reason(%rip)
    movl $0, g_fwpre_orig_cmd(%rip)
    movl $0, g_fwpre_enabled_cmd(%rip)
    movl $0, g_fwpre_restored_cmd(%rip)
    movl $0, g_fwpre_boot0(%rip)
    movl $0, g_fwpre_boot42(%rip)
    movl $0, g_fwpre_vram_mib(%rip)
    movl $0, g_fwpre_fsp_boot(%rip)
    movl $0, g_fwpre_wpr2_pfb(%rip)
    movl $0, g_fwpre_wpr2_hub(%rip)
    movl $0, g_fwpre_gsp_hwcfg2(%rip)
    movl $0, g_fwpre_fsp_qhead(%rip)
    movl $0, g_fwpre_priv_mask(%rip)
    movl $0xffffffff, g_fwpre_vbios_off(%rip)
    movl $0xffffffff, g_fwpre_pcir_off(%rip)

.if CRN_GA10X_PREFLIGHT == 0
    movl $1, g_fwpre_reason(%rip)
    jmp .Ldone
.else
.if CRN_GPU_MOCK
    leaq g_fwpre_mock_cfg(%rip), %r12
    leaq g_fwpre_mock_bar0(%rip), %r13
    movw $0x0001, 4(%r12)
    movl $0x172000A1, NV_PMC_BOOT_0(%r13)
    movl $0x176A1000, NV_PMC_BOOT_42(%r13)
    movl $0x00001800, NV_USABLE_FB_SIZE_IN_MB(%r13)
    movl $0xBADF1100, NV_FSP_BOOT_STATUS(%r13)
    movl $0xBADF1100, NV_PFB_PRI_MMU_WPR2_ADDR_HI(%r13)
    movl $0xBADF1100, NV_HUBMMU_WPR2_ADDR_HI(%r13)
    movl $0x000047F7, NV_GSP_HWCFG2(%r13)
    movl $0xBADF1100, NV_FSP_QUEUE_HEAD0(%r13)
    movw $0xAA55, NV_PROM_DATA(%r13)
    movw $0x0020, NV_PROM_DATA+24(%r13)
    movl $0x52494350, NV_PROM_DATA+0x20(%r13) /* "PCIR" */
    jmp .Laccepted
.else
    call crn_bm_ga10x_probe
    cmpl $2, %eax
    je .Lreal_candidate
    cmpl $4, %eax
    jne .Lno_candidate
.if CRN_GPU_MOBILE_WRITE
    jmp .Lreal_candidate
.else
    movl $3, g_fwpre_reason(%rip)
    jmp .Ldone
.endif
.Lno_candidate:
    movl $2, g_fwpre_reason(%rip)
    jmp .Ldone
.Lreal_candidate:
    movq g_nvidia_cfg(%rip), %r12
    movq g_nvidia_bar0(%rip), %r13
    testq %r12, %r12
    jz .Lbad_addr
    testq %r13, %r13
    jz .Lbad_addr

    /* Current bootstrap identity map covers 0..16 GiB. The entire 16 MiB
     * GA10x BAR0 register aperture must fit before any direct MMIO read. */
    movabsq $0x400000000, %rax
    cmpq %rax, %r13
    jae .Lbad_addr
    movq %r13, %rdi
    leaq 0x1000000(%r13), %rsi
    cmpq %rax, %rsi
    ja .Lbad_addr
    call crn_bm_mark_phys_uc
    jmp .Laccepted
.Lbad_addr:
    movl $4, g_fwpre_reason(%rip)
    jmp .Ldone
.endif
.endif

.Laccepted:
    orl $0x01, g_fwpre_status(%rip)
    movzwl 4(%r12), %ebx
    movl %ebx, g_fwpre_orig_cmd(%rip)
    movl %ebx, %r14d
    orl $0x0006, %r14d
    movw %r14w, 4(%r12)
    mfence
    movzwl 4(%r12), %eax
    movl %eax, g_fwpre_enabled_cmd(%rip)
    movl %eax, %ecx
    andl $0x0006, %ecx
    cmpl $0x0006, %ecx
    jne .Lenable_fail
    orl $0x02, g_fwpre_status(%rip)

    /* Core silicon identity. */
    movl NV_PMC_BOOT_0(%r13), %eax
    movl %eax, g_fwpre_boot0(%rip)
    testl %eax, %eax
    jz .Lboot0_bad
    cmpl $-1, %eax
    je .Lboot0_bad
    orl $0x04, g_fwpre_status(%rip)
    jmp .Lboot42
.Lboot0_bad:
    call .Lreason6

.Lboot42:
    movl NV_PMC_BOOT_42(%r13), %eax
    movl %eax, g_fwpre_boot42(%rip)
    movl %eax, %ecx
    shrl $24, %ecx
    andl $0x3f, %ecx
    cmpl $0x17, %ecx
    jne .Larch_bad
    orl $0x08, g_fwpre_status(%rip)
    jmp .Lvram
.Larch_bad:
    call .Lreason7

.Lvram:
    movl NV_USABLE_FB_SIZE_IN_MB(%r13), %eax
    movl %eax, g_fwpre_vram_mib(%rip)
    testl %eax, %eax
    jz .Lvram_bad
    cmpl $0x00100000, %eax             /* sanity cap: < 1 TiB in MiB units */
    jae .Lvram_bad
    orl $0x10, g_fwpre_status(%rip)
    jmp .Lgsp
.Lvram_bad:
    call .Lreason8

.Lgsp:
    movl NV_GSP_HWCFG2(%r13), %eax
    movl %eax, g_fwpre_gsp_hwcfg2(%rip)
    movl %eax, %ecx
    andl $0xfff00000, %ecx
    cmpl $0xbad00000, %ecx
    je .Lgsp_bad
    testl %eax, %eax
    jz .Lgsp_bad
    cmpl $-1, %eax
    je .Lgsp_bad
    orl $0x20, g_fwpre_status(%rip)
    jmp .Lpriv
.Lgsp_bad:
    call .Lreason9

.Lpriv:
    movl NV_FSP_BOOT_STATUS(%r13), %eax
    movl %eax, g_fwpre_fsp_boot(%rip)
    movl %eax, %ecx
    andl $0xfff00000, %ecx
    cmpl $0xbad00000, %ecx
    jne 1f
    orl $0x01, g_fwpre_priv_mask(%rip)
1:
    movl NV_PFB_PRI_MMU_WPR2_ADDR_HI(%r13), %eax
    movl %eax, g_fwpre_wpr2_pfb(%rip)
    movl %eax, %ecx
    andl $0xfff00000, %ecx
    cmpl $0xbad00000, %ecx
    jne 2f
    orl $0x02, g_fwpre_priv_mask(%rip)
2:
    movl NV_HUBMMU_WPR2_ADDR_HI(%r13), %eax
    movl %eax, g_fwpre_wpr2_hub(%rip)
    movl %eax, %ecx
    andl $0xfff00000, %ecx
    cmpl $0xbad00000, %ecx
    jne 3f
    orl $0x04, g_fwpre_priv_mask(%rip)
3:
    movl NV_FSP_QUEUE_HEAD0(%r13), %eax
    movl %eax, g_fwpre_fsp_qhead(%rip)
    movl %eax, %ecx
    andl $0xfff00000, %ecx
    cmpl $0xbad00000, %ecx
    jne .Lrom
    orl $0x08, g_fwpre_priv_mask(%rip)

.Lrom:
    /* Bounded read-only scan derived from pinned llm.asm ga10x_probe.inc:
     * look at 512-byte image starts for 55AA, then validate the PCIR pointer. */
    leaq NV_PROM_DATA(%r13), %r15
    xorl %ebx, %ebx
.Lrom_scan:
    cmpl $(NV_PROM_SCAN_BYTES-64), %ebx
    jae .Lrom_fail
    cmpw $0xAA55, (%r15,%rbx,1)
    jne .Lrom_next
    movzwl 24(%r15,%rbx,1), %ecx
    movl %ebx, %eax
    addl %ecx, %eax
    addl $4, %eax
    cmpl $NV_PROM_SCAN_BYTES, %eax
    ja .Lrom_next
    movl %ebx, %edx
    addl %ecx, %edx
    cmpl $0x52494350, (%r15,%rdx,1)     /* "PCIR" little-endian */
    jne .Lrom_next
    movl %ebx, g_fwpre_vbios_off(%rip)
    movl %edx, g_fwpre_pcir_off(%rip)
    orl $0x40, g_fwpre_status(%rip)
    jmp .Lrestore
.Lrom_next:
    addl $512, %ebx
    jmp .Lrom_scan
.Lrom_fail:
    call .Lreason10
    jmp .Lrestore

.Lenable_fail:
    movl $5, g_fwpre_reason(%rip)
    jmp .Lrestore

/* Set first hard blocker only; restoration failure is allowed to override it. */
.Lreason6:
    cmpl $0, g_fwpre_reason(%rip)
    jne 1f
    movl $6, g_fwpre_reason(%rip)
1:  ret
.Lreason7:
    cmpl $0, g_fwpre_reason(%rip)
    jne 1f
    movl $7, g_fwpre_reason(%rip)
1:  ret
.Lreason8:
    cmpl $0, g_fwpre_reason(%rip)
    jne 1f
    movl $8, g_fwpre_reason(%rip)
1:  ret
.Lreason9:
    cmpl $0, g_fwpre_reason(%rip)
    jne 1f
    movl $9, g_fwpre_reason(%rip)
1:  ret
.Lreason10:
    cmpl $0, g_fwpre_reason(%rip)
    jne 1f
    movl $10, g_fwpre_reason(%rip)
1:  ret

.Lrestore:
    movl g_fwpre_orig_cmd(%rip), %ebx
    movw %bx, 4(%r12)
    mfence
    movzwl 4(%r12), %eax
    movl %eax, g_fwpre_restored_cmd(%rip)
    cmpl %ebx, %eax
    jne .Lrestore_fail
    orl $0x80, g_fwpre_status(%rip)
    jmp .Ldone
.Lrestore_fail:
    movl $11, g_fwpre_reason(%rip)

.Ldone:
    movl g_fwpre_status(%rip), %eax
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    ret
.size crn_bm_ga10x_fw_preflight, .-crn_bm_ga10x_fw_preflight

.macro FWPRE_GETTER name, object
.global \name
.type \name, @function
\name:
    movl \object(%rip), %eax
    ret
.size \name, .-\name
.endm
FWPRE_GETTER crn_bm_ga10x_fw_preflight_status, g_fwpre_status
FWPRE_GETTER crn_bm_ga10x_fw_preflight_reason, g_fwpre_reason
FWPRE_GETTER crn_bm_ga10x_fw_preflight_orig_cmd, g_fwpre_orig_cmd
FWPRE_GETTER crn_bm_ga10x_fw_preflight_enabled_cmd, g_fwpre_enabled_cmd
FWPRE_GETTER crn_bm_ga10x_fw_preflight_restored_cmd, g_fwpre_restored_cmd
FWPRE_GETTER crn_bm_ga10x_fw_preflight_boot0, g_fwpre_boot0
FWPRE_GETTER crn_bm_ga10x_fw_preflight_boot42, g_fwpre_boot42
FWPRE_GETTER crn_bm_ga10x_fw_preflight_vram_mib, g_fwpre_vram_mib
FWPRE_GETTER crn_bm_ga10x_fw_preflight_fsp_boot, g_fwpre_fsp_boot
FWPRE_GETTER crn_bm_ga10x_fw_preflight_wpr2_pfb, g_fwpre_wpr2_pfb
FWPRE_GETTER crn_bm_ga10x_fw_preflight_wpr2_hub, g_fwpre_wpr2_hub
FWPRE_GETTER crn_bm_ga10x_fw_preflight_gsp_hwcfg2, g_fwpre_gsp_hwcfg2
FWPRE_GETTER crn_bm_ga10x_fw_preflight_fsp_qhead, g_fwpre_fsp_qhead
FWPRE_GETTER crn_bm_ga10x_fw_preflight_priv_mask, g_fwpre_priv_mask
FWPRE_GETTER crn_bm_ga10x_fw_preflight_vbios_off, g_fwpre_vbios_off
FWPRE_GETTER crn_bm_ga10x_fw_preflight_pcir_off, g_fwpre_pcir_off

.section .bss,"aw",@nobits
.align 8
g_fwpre_status:        .skip 4
g_fwpre_reason:        .skip 4
g_fwpre_orig_cmd:      .skip 4
g_fwpre_enabled_cmd:   .skip 4
g_fwpre_restored_cmd:  .skip 4
g_fwpre_boot0:         .skip 4
g_fwpre_boot42:        .skip 4
g_fwpre_vram_mib:      .skip 4
g_fwpre_fsp_boot:      .skip 4
g_fwpre_wpr2_pfb:      .skip 4
g_fwpre_wpr2_hub:      .skip 4
g_fwpre_gsp_hwcfg2:    .skip 4
g_fwpre_fsp_qhead:     .skip 4
g_fwpre_priv_mask:     .skip 4
g_fwpre_vbios_off:     .skip 4
g_fwpre_pcir_off:      .skip 4

.if CRN_GPU_MOCK
.align 4096
g_fwpre_mock_cfg:      .skip 4096
.align 4096
g_fwpre_mock_bar0:     .skip 0x1000000
.endif

.section .note.GNU-stack,"",@progbits
