/*
 * Alpha.3.17 GA10x / GA106M FWSEC descriptor discovery.
 *
 * Reuses the exact pinned llm.asm vbios_fwsec() parser.  This milestone does
 * NOT reset/execute Falcon, upload FWSEC/GSP firmware, issue DMA, or create
 * GPU channels.  The only hardware write remains the already-validated,
 * reversible PCI command Memory Space + Bus Master gate.
 *
 * Status bitmask (0xFF = discovery passed):
 *   bit 0 alpha.3.16 firmware preflight was already healthy
 *   bit 1 PCI command enable readback succeeded
 *   bit 2 bounded VBIOS image copied/built in ordinary RAM
 *   bit 3 pinned upstream vbios_fwsec() accepted the image
 *   bit 4 parser outputs are within the copied image
 *   bit 5 descriptor v3 metadata is sane
 *   bit 6 signature-selection metadata is sane
 *   bit 7 original PCI command restored successfully
 *
 * Reason codes (0 = no blocker):
 *   1 discovery disabled at build time
 *   2 firmware preflight not healthy
 *   3 missing/unsupported ECAM or BAR0 address
 *   4 PCI command enable readback failed
 *   5 pinned upstream vbios_fwsec() rejected the VBIOS
 *   6 parser output offsets are out of bounds
 *   7 descriptor v3 metadata is inconsistent
 *   8 signature metadata is unusable
 *   9 original PCI command restore readback failed
 */

.section .text,"ax",@progbits
.extern crn_bm_ga10x_fw_preflight_status
.extern crn_bm_ga10x_fw_preflight_reason
.extern crn_bm_ga10x_fw_preflight_vbios_off
.extern g_nvidia_cfg
.extern g_nvidia_bar0
.extern crn_bm_mark_phys_uc
.extern vbios_fwsec

.equ NV_PROM_DATA,       0x300000
.equ VBIOS_COPY_BYTES,   0x100000

.global crn_bm_ga10x_fwsec_discovery
.type crn_bm_ga10x_fwsec_discovery, @function
crn_bm_ga10x_fwsec_discovery:
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15

    movl $0, g_fwdisc_status(%rip)
    movl $0, g_fwdisc_reason(%rip)
    movl $0, g_fwdisc_orig_cmd(%rip)
    movl $0, g_fwdisc_enabled_cmd(%rip)
    movl $0, g_fwdisc_restored_cmd(%rip)
    movq $-1, g_fwdisc_bit_off(%rip)
    movq $-1, g_fwdisc_desc_off(%rip)
    movq $-1, g_fwdisc_image_off(%rip)
    movq $-1, g_fwdisc_dmem_off(%rip)
    movq $-1, g_fwdisc_if_off(%rip)
    movl $0, g_fwdisc_desc_size(%rip)
    movl $0, g_fwdisc_ucode_id(%rip)
    movl $0, g_fwdisc_engine_mask(%rip)
    movl $0, g_fwdisc_sig_mask(%rip)
    movl $0, g_fwdisc_sig_count(%rip)

.if CRN_GA10X_FWSEC_DISCOVERY == 0
    movl $1, g_fwdisc_reason(%rip)
    jmp .Ldone
.else
    call crn_bm_ga10x_fw_preflight_status
    cmpl $0xFF, %eax
    jne .Lpreflight_bad
    call crn_bm_ga10x_fw_preflight_reason
    testl %eax, %eax
    jne .Lpreflight_bad
    orl $0x01, g_fwdisc_status(%rip)

.if CRN_GPU_MOCK
    leaq g_fwdisc_mock_cfg(%rip), %r12
    movw $0x0001, 4(%r12)
    call .Lbuild_mock_vbios
    leaq g_fwdisc_vbios_buf(%rip), %r15
    movl $0, %r14d
    movl $0x2000, %r13d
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

    call crn_bm_ga10x_fw_preflight_vbios_off
    movl %eax, %r14d
    cmpl $VBIOS_COPY_BYTES, %r14d
    jae .Laddr_bad
    movl $VBIOS_COPY_BYTES, %r13d
.endif

.Lenable:
    movzwl 4(%r12), %ebx
    movl %ebx, g_fwdisc_orig_cmd(%rip)
    movl %ebx, %eax
    orl $0x0006, %eax
    movw %ax, 4(%r12)
    mfence
    movzwl 4(%r12), %eax
    movl %eax, g_fwdisc_enabled_cmd(%rip)
    movl %eax, %ecx
    andl $0x0006, %ecx
    cmpl $0x0006, %ecx
    jne .Lenable_bad
    orl $0x02, g_fwdisc_status(%rip)

.if CRN_GPU_MOCK == 0
    /* Mirror upstream ga10x_probe.inc exactly: copy the 1 MiB PROM window to
     * ordinary RAM before running the random-access VBIOS parser. */
    movq g_nvidia_bar0(%rip), %rax
    leaq NV_PROM_DATA(%rax), %rsi
    leaq g_fwdisc_vbios_buf(%rip), %rdi
    movl $(VBIOS_COPY_BYTES/4), %ecx
.Lrom_copy:
    movl (%rsi), %eax
    movl %eax, (%rdi)
    addq $4, %rsi
    addq $4, %rdi
    decl %ecx
    jnz .Lrom_copy
    leaq g_fwdisc_vbios_buf(%rip), %r15
.endif
    orl $0x04, g_fwdisc_status(%rip)

    /* r14d is the 55AA image offset found by alpha.3.16; r13d is buffer size. */
    movl %r13d, %eax
    subl %r14d, %eax
    jbe .Lbounds_bad
    leaq (%r15,%r14,1), %rdi
    movl %eax, %esi
    leaq g_fwdisc_upstream_out(%rip), %rdx
    call vbios_fwsec
    testl %eax, %eax
    jz .Lparse_bad
    orl $0x08, g_fwdisc_status(%rip)

    movq g_fwdisc_upstream_out+0(%rip), %rax
    movq %rax, g_fwdisc_bit_off(%rip)
    movq g_fwdisc_upstream_out+8(%rip), %rbx
    movq %rbx, g_fwdisc_desc_off(%rip)
    movq g_fwdisc_upstream_out+16(%rip), %rcx
    movq %rcx, g_fwdisc_image_off(%rip)
    movq g_fwdisc_upstream_out+24(%rip), %rdx
    movq %rdx, g_fwdisc_dmem_off(%rip)
    movq g_fwdisc_upstream_out+32(%rip), %r8
    movq %r8, g_fwdisc_if_off(%rip)

    /* The upstream outputs are relative to the selected 55AA image. */
    movl %r13d, %r9d
    subl %r14d, %r9d
    cmpq %r9, %rax
    jae .Lbounds_bad
    cmpq %r9, %rbx
    jae .Lbounds_bad
    cmpq %r9, %rcx
    jae .Lbounds_bad
    cmpq %r9, %rdx
    jae .Lbounds_bad
    leaq 44(%rbx), %rax
    cmpq %r9, %rax
    ja .Lbounds_bad
    orl $0x10, g_fwdisc_status(%rip)

    leaq (%r15,%r14,1), %r10
    leaq (%r10,%rbx,1), %r11
    movzbl 0(%r11), %eax
    testb $0x01, %al
    jz .Ldesc_bad
    testb $0x04, %al
    jnz .Ldesc_bad
    cmpb $3, 1(%r11)
    jne .Ldesc_bad
    movzwl 2(%r11), %eax
    movl %eax, g_fwdisc_desc_size(%rip)
    cmpl $44, %eax
    jb .Ldesc_bad
    orl $0x20, g_fwdisc_status(%rip)

    movzwl 36(%r11), %eax
    movl %eax, g_fwdisc_engine_mask(%rip)
    movzbl 38(%r11), %ecx
    movl %ecx, g_fwdisc_ucode_id(%rip)
    movzbl 39(%r11), %edx
    movl %edx, g_fwdisc_sig_count(%rip)
    movzwl 40(%r11), %r8d
    movl %r8d, g_fwdisc_sig_mask(%rip)
    testl %eax, %eax
    jz .Lsig_bad
    testl %edx, %edx
    jz .Lsig_bad
    testl %r8d, %r8d
    jz .Lsig_bad
    testl %ecx, %ecx
    jz .Lsig_bad
    cmpl $16, %ecx
    ja .Lsig_bad
    orl $0x40, g_fwdisc_status(%rip)
    jmp .Lrestore
.endif

.Lpreflight_bad:
    movl $2, g_fwdisc_reason(%rip)
    jmp .Ldone
.Laddr_bad:
    movl $3, g_fwdisc_reason(%rip)
    jmp .Ldone
.Lenable_bad:
    movl $4, g_fwdisc_reason(%rip)
    jmp .Lrestore
.Lparse_bad:
    movl $5, g_fwdisc_reason(%rip)
    jmp .Lrestore
.Lbounds_bad:
    movl $6, g_fwdisc_reason(%rip)
    jmp .Lrestore
.Ldesc_bad:
    movl $7, g_fwdisc_reason(%rip)
    jmp .Lrestore
.Lsig_bad:
    movl $8, g_fwdisc_reason(%rip)

.Lrestore:
    movl g_fwdisc_orig_cmd(%rip), %ebx
    movw %bx, 4(%r12)
    mfence
    movzwl 4(%r12), %eax
    movl %eax, g_fwdisc_restored_cmd(%rip)
    cmpl %ebx, %eax
    jne .Lrestore_bad
    orl $0x80, g_fwdisc_status(%rip)
    jmp .Ldone
.Lrestore_bad:
    movl $9, g_fwdisc_reason(%rip)

.Ldone:
    movl g_fwdisc_status(%rip), %eax
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    ret

.if CRN_GPU_MOCK
/* Build the smallest complete PCI ROM accepted by the pinned upstream
 * vbios_fwsec() parser.  This tests the actual parser rather than a CRN clone. */
.Lbuild_mock_vbios:
    leaq g_fwdisc_vbios_buf(%rip), %rdi
    xorl %eax, %eax
    movl $(0x2000/8), %ecx
    rep stosq
    leaq g_fwdisc_vbios_buf(%rip), %rdi
    movw $0xAA55, 0x000(%rdi)
    movw $0x0020, 0x018(%rdi)
    movl $0x52494350, 0x020(%rdi)       /* PCIR */
    movw $24, 0x02A(%rdi)              /* PCIR structure length */
    movw $16, 0x030(%rdi)              /* 16 * 512 = 8 KiB image */
    movb $0, 0x034(%rdi)               /* code type */
    movb $0x80, 0x035(%rdi)            /* last image */

    movw $0xB8FF, 0x100(%rdi)
    movl $0x00544942, 0x102(%rdi)       /* BIT\0 */
    movw $0x0100, 0x106(%rdi)
    movb $12, 0x108(%rdi)
    movb $8, 0x109(%rdi)
    movb $1, 0x10A(%rdi)
    movb $0x54, 0x10B(%rdi)            /* header checksum -> 0 */
    movw $0x0270, 0x10C(%rdi)          /* BIT 'p' token */
    movw $4, 0x10E(%rdi)
    movl $0x200, 0x110(%rdi)

    movl $0x300, 0x200(%rdi)
    movb $1, 0x300(%rdi)
    movb $6, 0x301(%rdi)
    movb $6, 0x302(%rdi)
    movb $1, 0x303(%rdi)
    movb $5, 0x306(%rdi)
    movl $0x400, 0x308(%rdi)

    movb $1, 0x400(%rdi)               /* descriptor flags */
    movb $3, 0x401(%rdi)               /* descriptor version */
    movw $428, 0x402(%rdi)             /* header + 1 RSA-3K signature */
    movl $0x800, 0x404(%rdi)           /* stored image size (aligned) */
    movl $0, 0x408(%rdi)
    movl $0x20, 0x40C(%rdi)            /* interface offset in DMEM */
    movl $0x400, 0x414(%rdi)           /* DMEM offset */
    movl $0x400, 0x420(%rdi)           /* DMEM size */
    movw $1, 0x424(%rdi)               /* engine mask */
    movb $1, 0x426(%rdi)               /* ucode id */
    movb $1, 0x427(%rdi)               /* signature count */
    movw $1, 0x428(%rdi)               /* signature version mask */

    /* Minimal mutable FWSEC DMEM mapper accepted by upstream fwsec_frts().
     * The parser reports image=0x5ac and descriptor DMEM offset=0x400. */
    movl $0x11223344, 0x42C(%rdi)       /* signature payload sentinel */
    movl $0xAABBCCDD, 0x5A8(%rdi)
    movb $1, 0x9CC(%rdi)                /* interface version */
    movb $4, 0x9CD(%rdi)                /* interface header size */
    movb $8, 0x9CE(%rdi)                /* entry size */
    movb $2, 0x9CF(%rdi)                /* entry count */
    movl $4, 0x9D0(%rdi)                /* mapper entry type */
    movl $0x80, 0x9D4(%rdi)             /* mapper offset within DMEM */
    movw $3, 0xA30(%rdi)                /* mapper version */
    movw $64, 0xA32(%rdi)               /* mapper size */
    movl $0xC0, 0xA34(%rdi)             /* mapper data offset */
    movl $48, 0xA38(%rdi)               /* mapper data size */
    ret
.endif
.size crn_bm_ga10x_fwsec_discovery, .-crn_bm_ga10x_fwsec_discovery

.macro FWDISC_GETTER name, object, width
.global \name
.type \name, @function
\name:
.if \width == 8
    movq \object(%rip), %rax
.else
    movl \object(%rip), %eax
.endif
    ret
.size \name, .-\name
.endm
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_status,       g_fwdisc_status, 4
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_reason,       g_fwdisc_reason, 4
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_orig_cmd,     g_fwdisc_orig_cmd, 4
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_enabled_cmd,  g_fwdisc_enabled_cmd, 4
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_restored_cmd, g_fwdisc_restored_cmd, 4
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_bit_off,      g_fwdisc_bit_off, 8
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_desc_off,     g_fwdisc_desc_off, 8
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_image_off,    g_fwdisc_image_off, 8
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_dmem_off,     g_fwdisc_dmem_off, 8
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_if_off,       g_fwdisc_if_off, 8
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_desc_size,    g_fwdisc_desc_size, 4
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_ucode_id,     g_fwdisc_ucode_id, 4
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_engine_mask,  g_fwdisc_engine_mask, 4
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_sig_mask,     g_fwdisc_sig_mask, 4
FWDISC_GETTER crn_bm_ga10x_fwsec_discovery_sig_count,    g_fwdisc_sig_count, 4

.global crn_bm_ga10x_fwsec_discovery_vbios_buf
.type crn_bm_ga10x_fwsec_discovery_vbios_buf, @function
crn_bm_ga10x_fwsec_discovery_vbios_buf:
    leaq g_fwdisc_vbios_buf(%rip), %rax
    ret
.size crn_bm_ga10x_fwsec_discovery_vbios_buf, .-crn_bm_ga10x_fwsec_discovery_vbios_buf

.section .bss,"aw",@nobits
.align 8
g_fwdisc_status:        .skip 4
g_fwdisc_reason:        .skip 4
g_fwdisc_orig_cmd:      .skip 4
g_fwdisc_enabled_cmd:   .skip 4
g_fwdisc_restored_cmd:  .skip 4
.align 8
g_fwdisc_bit_off:       .skip 8
g_fwdisc_desc_off:      .skip 8
g_fwdisc_image_off:     .skip 8
g_fwdisc_dmem_off:      .skip 8
g_fwdisc_if_off:        .skip 8
g_fwdisc_desc_size:     .skip 4
g_fwdisc_ucode_id:      .skip 4
g_fwdisc_engine_mask:   .skip 4
g_fwdisc_sig_mask:      .skip 4
g_fwdisc_sig_count:     .skip 4
.align 8
g_fwdisc_upstream_out:  .skip 40
.align 4096
g_fwdisc_vbios_buf:     .skip VBIOS_COPY_BYTES
.if CRN_GPU_MOCK
.align 4096
g_fwdisc_mock_cfg:      .skip 4096
.endif

.section .note.GNU-stack,"",@progbits
