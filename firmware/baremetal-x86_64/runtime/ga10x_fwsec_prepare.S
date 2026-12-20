/*
 * Alpha.3.19 GA10x / GA106M FWSEC-FRTS launch-image preparation.
 *
 * This stage follows the pinned llm.asm GA10x M1 ordering but deliberately
 * stops before Falcon reset/DMA/execute.  It uses the upstream-verified
 * wpr_layout(), gsp_fw_heap_size(), and fwsec_frts() helpers, stages the real
 * VBIOS FWSEC image in ordinary RAM, patches the selected RSA-3K signature,
 * and reports the exact WPR2/FRTS launch layout that a later execution stage
 * will use.
 *
 * The only hardware write remains the already-validated reversible PCI
 * command Memory Space + Bus Master gate needed to sample VGA workspace.
 *
 * Status bitmask (0xFF = prepare passed):
 *   bit 0 alpha.3.18 signature plan healthy
 *   bit 1 reversible PCI command enable readback succeeded
 *   bit 2 VGA workspace register sampled/decoded
 *   bit 3 upstream WPR2/FRTS layout computed
 *   bit 4 bounded FWSEC stored image staged in ordinary RAM
 *   bit 5 upstream fwsec_frts() patched the mutable DMEM copy
 *   bit 6 selected RSA-3K signature patched and verified in staged image
 *   bit 7 original PCI command restored successfully
 *
 * Reason codes:
 *   0 no blocker
 *   1 prepare disabled at build time
 *   2 alpha.3.18 plan not healthy
 *   3 missing/unsupported ECAM or BAR0
 *   4 PCI command enable readback failed
 *   5 invalid VRAM/WPR layout
 *   6 FWSEC descriptor/image bounds invalid
 *   7 upstream fwsec_frts() rejected the real/mocked DMEM mapper
 *   8 selected signature bounds/copy verification failed
 *   9 original PCI command restore readback failed
 */

.section .text,"ax",@progbits
.extern crn_bm_ga10x_fwsec_plan_status
.extern crn_bm_ga10x_fwsec_plan_reason
.extern crn_bm_ga10x_fwsec_plan_sig_off
.extern crn_bm_ga10x_fwsec_discovery_vbios_buf
.extern crn_bm_ga10x_fwsec_discovery_desc_off
.extern crn_bm_ga10x_fwsec_discovery_image_off
.extern crn_bm_ga10x_fwsec_discovery_desc_size
.extern crn_bm_ga10x_fw_preflight_vbios_off
.extern crn_bm_ga10x_fw_preflight_vram_mib
.extern g_nvidia_cfg
.extern g_nvidia_bar0
.extern crn_bm_mark_phys_uc
.extern wpr_layout
.extern gsp_fw_heap_size
.extern fwsec_frts

.equ NV_PDISP_VGA_WORKSPACE_BASE, 0x625F04
.equ VBIOS_COPY_BYTES,            0x100000
.equ FWSEC_STAGE_BYTES,           0x40000
.equ RSA3K_SIG_BYTES,             384
/* Pinned R610 GA10x inputs used by the upstream verified M1 path.  The actual
 * GSP.DAT ingest milestone will replace these build-time pins with values
 * extracted from the exact firmware payload before Falcon execution. */
.equ GSPRM_BOOT_SIZE,             24576
.equ GSP_FWIMAGE_BYTES,           84226048

.global crn_bm_ga10x_fwsec_prepare
.type crn_bm_ga10x_fwsec_prepare, @function
crn_bm_ga10x_fwsec_prepare:
    pushq %rbx
    pushq %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15

    movl $0, g_fwprep_status(%rip)
    movl $0, g_fwprep_reason(%rip)
    movl $0, g_fwprep_orig_cmd(%rip)
    movl $0, g_fwprep_enabled_cmd(%rip)
    movl $0, g_fwprep_restored_cmd(%rip)
    movl $0, g_fwprep_vga_raw(%rip)
    movq $0, g_fwprep_vga_workspace(%rip)
    movq $0, g_fwprep_usable_fb(%rip)
    movq $0, g_fwprep_heap_bytes(%rip)
    movq $0, g_fwprep_frts_off(%rip)
    movq $0, g_fwprep_wpr_start(%rip)
    movq $0, g_fwprep_wpr_end(%rip)
    movl $0, g_fwprep_fwsec_bytes(%rip)
    movl $0xffffffff, g_fwprep_sig_off(%rip)

.if CRN_GA10X_FWSEC_PREP == 0
    movl $1, g_fwprep_reason(%rip)
    jmp .Ldone
.else
    call crn_bm_ga10x_fwsec_plan_status
    cmpl $0xFF, %eax
    jne .Lplan_bad
    call crn_bm_ga10x_fwsec_plan_reason
    testl %eax, %eax
    jne .Lplan_bad
    orl $0x01, g_fwprep_status(%rip)

.if CRN_GPU_MOCK
    leaq g_fwprep_mock_cfg(%rip), %r12
    movw $0x0001, 4(%r12)
    xorl %r13d, %r13d
    jmp .Lenable
.else
    movq g_nvidia_cfg(%rip), %r12
    movq g_nvidia_bar0(%rip), %r13
    testq %r12, %r12
    jz .Laddr_bad
    testq %r13, %r13
    jz .Laddr_bad
    movabsq $0x400000000, %rax
    cmpq %rax, %r13
    jae .Laddr_bad
    movq %r13, %rdi
    leaq 0x1000000(%r13), %rsi
    cmpq %rax, %rsi
    ja .Laddr_bad
    call crn_bm_mark_phys_uc
.endif

.Lenable:
    movzwl 4(%r12), %ebx
    movl %ebx, g_fwprep_orig_cmd(%rip)
    movl %ebx, %eax
    orl $0x0006, %eax
    movw %ax, 4(%r12)
    mfence
    movzwl 4(%r12), %eax
    movl %eax, g_fwprep_enabled_cmd(%rip)
    movl %eax, %ecx
    andl $0x0006, %ecx
    cmpl $0x0006, %ecx
    jne .Lenable_bad
    orl $0x02, g_fwprep_status(%rip)

.if CRN_GPU_MOCK
    xorl %eax, %eax
.else
    movl NV_PDISP_VGA_WORKSPACE_BASE(%r13), %eax
.endif
    movl %eax, g_fwprep_vga_raw(%rip)
    xorl %edx, %edx
    testl $0x8, %eax
    jz .Lvga_ready
    andl $0xffffff00, %eax
    movq %rax, %rdx
    shlq $8, %rdx
.Lvga_ready:
    movq %rdx, g_fwprep_vga_workspace(%rip)
    orl $0x04, g_fwprep_status(%rip)

    call crn_bm_ga10x_fw_preflight_vram_mib
    testl %eax, %eax
    jz .Llayout_bad
    cmpl $0x100000, %eax
    ja .Llayout_bad
    movq %rax, %rdi
    shlq $20, %rdi
    movq %rdi, g_fwprep_usable_fb(%rip)

    leaq g_fwprep_wpr_in(%rip), %rsi
    movq %rdi, 0(%rsi)
    movq g_fwprep_vga_workspace(%rip), %rax
    movq %rax, 8(%rsi)
    movq $0, 16(%rsi)                  /* GA10x: no GA100 MMU_LOCK placement */
    movq $0, 24(%rsi)                  /* end_margin */
    movq $GSPRM_BOOT_SIZE, 32(%rsi)
    movq $GSP_FWIMAGE_BYTES, 40(%rsi)
    call gsp_fw_heap_size
    movq %rax, 48(%rsi)
    movq %rax, g_fwprep_heap_bytes(%rip)
    movq $0x100000, 56(%rsi)           /* upstream non-WPR heap */
    leaq g_fwprep_wpr_out(%rip), %rdi
    call wpr_layout
    testl %eax, %eax
    jz .Llayout_bad
    movq g_fwprep_wpr_out+16(%rip), %rax
    movq %rax, g_fwprep_frts_off(%rip)
    movq g_fwprep_wpr_out+48(%rip), %rax
    movq %rax, g_fwprep_wpr_start(%rip)
    movq g_fwprep_wpr_out+8(%rip), %rax
    movq %rax, g_fwprep_wpr_end(%rip)
    orl $0x08, g_fwprep_status(%rip)

    /* Locate the real/mocked descriptor and stored image in the alpha.3.17
     * ordinary-RAM VBIOS mirror. No PROM access is needed here. */
    call crn_bm_ga10x_fwsec_discovery_vbios_buf
    movq %rax, %r15
    testq %r15, %r15
    jz .Lbounds_bad
    call crn_bm_ga10x_fw_preflight_vbios_off
    movl %eax, %r14d
    cmpl $VBIOS_COPY_BYTES, %r14d
    jae .Lbounds_bad
    call crn_bm_ga10x_fwsec_discovery_desc_off
    movq %rax, %rbp
    call crn_bm_ga10x_fwsec_discovery_image_off
    movq %rax, %r11

    movl $VBIOS_COPY_BYTES, %eax
    subl %r14d, %eax
    movq %rax, %r10                     /* bytes from selected ROM image */
    cmpq %r10, %rbp
    jae .Lbounds_bad
    cmpq %r10, %r11
    jae .Lbounds_bad
    leaq (%r15,%r14,1), %r9             /* selected 55AA image base */
    leaq (%r9,%rbp,1), %r8              /* descriptor */
    leaq (%r9,%r11,1), %rsi             /* stored image source */

    call crn_bm_ga10x_fwsec_discovery_desc_size
    movl %eax, %ecx
    cmpl $44, %ecx
    jb .Lbounds_bad
    movq %rbp, %rax
    addq %rcx, %rax
    cmpq %r10, %rax
    ja .Lbounds_bad

    movl 4(%r8), %eax                    /* stored image size */
    testl %eax, %eax
    jz .Lbounds_bad
    cmpl $FWSEC_STAGE_BYTES, %eax
    ja .Lbounds_bad
    movl %eax, g_fwprep_fwsec_bytes(%rip)
    movl %eax, %edx
    movq %r11, %rax
    addq %rdx, %rax
    cmpq %r10, %rax
    ja .Lbounds_bad

    /* Preserve descriptor pointer and image source across rep operations. */
    movq %r8, %rbx
    movq %rsi, %r14
    leaq g_fwprep_stage(%rip), %rdi
    xorl %eax, %eax
    movl $(FWSEC_STAGE_BYTES/8), %ecx
    rep stosq
    leaq g_fwprep_stage(%rip), %rdi
    movq %r14, %rsi
    movl g_fwprep_fwsec_bytes(%rip), %ecx
    rep movsb
    orl $0x10, g_fwprep_status(%rip)

    /* Patch the exact FRTS offset using pinned upstream fwsec_frts(). */
    movl 20(%rbx), %eax                 /* DMEM offset in stored image */
    movl 32(%rbx), %esi                 /* DMEM size */
    testl %esi, %esi
    jz .Lbounds_bad
    movq %rax, %rdx
    addq %rsi, %rdx
    movl g_fwprep_fwsec_bytes(%rip), %r11d
    cmpq %r11, %rdx
    ja .Lbounds_bad
    leaq g_fwprep_stage(%rip), %rdi
    addq %rax, %rdi
    movl 12(%rbx), %edx                 /* interface offset within DMEM */
    movq g_fwprep_frts_off(%rip), %rcx
    call fwsec_frts
    testl %eax, %eax
    jz .Lfrts_bad
    orl $0x20, g_fwprep_status(%rip)

    /* Patch the selected RSA-3K signature exactly as upstream M1 does. */
    call crn_bm_ga10x_fwsec_plan_sig_off
    movl %eax, g_fwprep_sig_off(%rip)
    movl %eax, %r13d
    call crn_bm_ga10x_fwsec_discovery_desc_size
    movl %eax, %edx
    movl %r13d, %eax
    addl $(44 + RSA3K_SIG_BYTES), %eax
    cmpl %edx, %eax
    ja .Lsig_bad

    movl 20(%rbx), %eax                 /* DMEM offset */
    movl 8(%rbx), %edx                  /* signature destination within DMEM */
    movq %rax, %rcx
    addq %rdx, %rcx
    addq $RSA3K_SIG_BYTES, %rcx
    movl g_fwprep_fwsec_bytes(%rip), %r11d
    cmpq %r11, %rcx
    ja .Lsig_bad
    leaq g_fwprep_stage(%rip), %rdi
    addq %rax, %rdi
    addq %rdx, %rdi
    leaq 44(%rbx,%r13,1), %rsi
    movq %rdi, %r9                      /* preserve destination for verify */
    movq %rsi, %r10                     /* preserve source */
    movl $(RSA3K_SIG_BYTES/8), %ecx
    rep movsq

    movq %r9, %rdi
    movq %r10, %rsi
    movl $(RSA3K_SIG_BYTES/8), %ecx
    repe cmpsq
    jne .Lsig_bad
    orl $0x40, g_fwprep_status(%rip)
    jmp .Lrestore

.Lplan_bad:
    movl $2, g_fwprep_reason(%rip)
    jmp .Ldone
.Laddr_bad:
    movl $3, g_fwprep_reason(%rip)
    jmp .Ldone
.Lenable_bad:
    movl $4, g_fwprep_reason(%rip)
    jmp .Lrestore
.Llayout_bad:
    movl $5, g_fwprep_reason(%rip)
    jmp .Lrestore
.Lbounds_bad:
    movl $6, g_fwprep_reason(%rip)
    jmp .Lrestore
.Lfrts_bad:
    movl $7, g_fwprep_reason(%rip)
    jmp .Lrestore
.Lsig_bad:
    movl $8, g_fwprep_reason(%rip)

.Lrestore:
    movl g_fwprep_orig_cmd(%rip), %ebx
    movw %bx, 4(%r12)
    mfence
    movzwl 4(%r12), %eax
    movl %eax, g_fwprep_restored_cmd(%rip)
    cmpl %ebx, %eax
    jne .Lrestore_bad
    orl $0x80, g_fwprep_status(%rip)
    jmp .Ldone
.Lrestore_bad:
    movl $9, g_fwprep_reason(%rip)

.Ldone:
    movl g_fwprep_status(%rip), %eax
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbp
    popq %rbx
    ret
.endif
.size crn_bm_ga10x_fwsec_prepare, .-crn_bm_ga10x_fwsec_prepare

.macro FWPREP_GETTER32 name, object
.global \name
.type \name, @function
\name:
    movl \object(%rip), %eax
    ret
.size \name, .-\name
.endm
.macro FWPREP_GETTER64 name, object
.global \name
.type \name, @function
\name:
    movq \object(%rip), %rax
    ret
.size \name, .-\name
.endm
FWPREP_GETTER32 crn_bm_ga10x_fwsec_prepare_status,        g_fwprep_status
FWPREP_GETTER32 crn_bm_ga10x_fwsec_prepare_reason,        g_fwprep_reason
FWPREP_GETTER32 crn_bm_ga10x_fwsec_prepare_orig_cmd,      g_fwprep_orig_cmd
FWPREP_GETTER32 crn_bm_ga10x_fwsec_prepare_enabled_cmd,   g_fwprep_enabled_cmd
FWPREP_GETTER32 crn_bm_ga10x_fwsec_prepare_restored_cmd,  g_fwprep_restored_cmd
FWPREP_GETTER32 crn_bm_ga10x_fwsec_prepare_vga_raw,       g_fwprep_vga_raw
FWPREP_GETTER64 crn_bm_ga10x_fwsec_prepare_vga_workspace, g_fwprep_vga_workspace
FWPREP_GETTER64 crn_bm_ga10x_fwsec_prepare_usable_fb,     g_fwprep_usable_fb
FWPREP_GETTER64 crn_bm_ga10x_fwsec_prepare_heap_bytes,    g_fwprep_heap_bytes
FWPREP_GETTER64 crn_bm_ga10x_fwsec_prepare_frts_off,      g_fwprep_frts_off
FWPREP_GETTER64 crn_bm_ga10x_fwsec_prepare_wpr_start,     g_fwprep_wpr_start
FWPREP_GETTER64 crn_bm_ga10x_fwsec_prepare_wpr_end,       g_fwprep_wpr_end
FWPREP_GETTER32 crn_bm_ga10x_fwsec_prepare_fwsec_bytes,   g_fwprep_fwsec_bytes
FWPREP_GETTER32 crn_bm_ga10x_fwsec_prepare_sig_off,       g_fwprep_sig_off

.section .bss,"aw",@nobits
.align 8
g_fwprep_status:        .skip 4
g_fwprep_reason:        .skip 4
g_fwprep_orig_cmd:      .skip 4
g_fwprep_enabled_cmd:   .skip 4
g_fwprep_restored_cmd:  .skip 4
g_fwprep_vga_raw:       .skip 4
.align 8
g_fwprep_vga_workspace: .skip 8
g_fwprep_usable_fb:     .skip 8
g_fwprep_heap_bytes:    .skip 8
g_fwprep_frts_off:      .skip 8
g_fwprep_wpr_start:     .skip 8
g_fwprep_wpr_end:       .skip 8
g_fwprep_fwsec_bytes:   .skip 4
g_fwprep_sig_off:       .skip 4
.align 8
g_fwprep_wpr_in:        .skip 64
g_fwprep_wpr_out:       .skip 64
.align 4096
g_fwprep_stage:         .skip FWSEC_STAGE_BYTES
.if CRN_GPU_MOCK
.align 4096
g_fwprep_mock_cfg:      .skip 4096
.endif

.section .note.GNU-stack,"",@progbits
