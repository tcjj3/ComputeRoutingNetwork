/*
 * Alpha.3.18 GA10x / GA106M FWSEC launch-plan discovery.
 *
 * This stage deliberately does NOT reset or execute Falcon.  It derives the
 * exact GSP fuse-version selector and the corresponding RSA-3K signature
 * offset using the same algorithm as pinned llm.asm ga10x_m1.inc.  The result
 * is a read-only launch plan for the next milestone.
 *
 * Status bitmask (0xFF = plan passed):
 *   bit 0 alpha.3.17 descriptor discovery healthy
 *   bit 1 reversible PCI command enable readback succeeded
 *   bit 2 ucode id/fuse register offset accepted
 *   bit 3 fuse register read completed
 *   bit 4 fuse version derived
 *   bit 5 selected fuse version is present in descriptor signature mask
 *   bit 6 selected signature index/offset is within descriptor bounds
 *   bit 7 original PCI command restored successfully
 *
 * Reason codes:
 *   0 no blocker
 *   1 plan disabled at build time
 *   2 alpha.3.17 descriptor discovery not healthy
 *   3 missing/unsupported ECAM or BAR0
 *   4 PCI command enable readback failed
 *   5 invalid ucode id / fuse register offset
 *   6 fuse version is outside supported selector range
 *   7 descriptor has no signature for selected fuse version
 *   8 selected signature index/offset is inconsistent with descriptor
 *   9 original PCI command restore readback failed
 */

.section .text,"ax",@progbits
.extern crn_bm_ga10x_fwsec_discovery_status
.extern crn_bm_ga10x_fwsec_discovery_reason
.extern crn_bm_ga10x_fwsec_discovery_desc_size
.extern crn_bm_ga10x_fwsec_discovery_ucode_id
.extern crn_bm_ga10x_fwsec_discovery_sig_mask
.extern crn_bm_ga10x_fwsec_discovery_sig_count
.extern g_nvidia_cfg
.extern g_nvidia_bar0
.extern crn_bm_mark_phys_uc

.equ NV_FUSE_OPT_FPF_GSP_UCODE1, 0x8241C0
.equ RSA3K_SIG_BYTES,             384
.equ FWSEC_DESC_FIXED_BYTES,      44

.global crn_bm_ga10x_fwsec_plan
.type crn_bm_ga10x_fwsec_plan, @function
crn_bm_ga10x_fwsec_plan:
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15

    movl $0, g_fwplan_status(%rip)
    movl $0, g_fwplan_reason(%rip)
    movl $0, g_fwplan_orig_cmd(%rip)
    movl $0, g_fwplan_enabled_cmd(%rip)
    movl $0, g_fwplan_restored_cmd(%rip)
    movl $0, g_fwplan_ucode_id(%rip)
    movl $0, g_fwplan_fuse_reg(%rip)
    movl $0, g_fwplan_fuse_raw(%rip)
    movl $0, g_fwplan_fuse_ver(%rip)
    movl $0, g_fwplan_sig_mask(%rip)
    movl $0, g_fwplan_sig_count(%rip)
    movl $0xffffffff, g_fwplan_sig_index(%rip)
    movl $0xffffffff, g_fwplan_sig_off(%rip)

.if CRN_GA10X_FWSEC_PLAN == 0
    movl $1, g_fwplan_reason(%rip)
    jmp .Ldone
.else
    call crn_bm_ga10x_fwsec_discovery_status
    cmpl $0xFF, %eax
    jne .Ldisc_bad
    call crn_bm_ga10x_fwsec_discovery_reason
    testl %eax, %eax
    jne .Ldisc_bad
    orl $0x01, g_fwplan_status(%rip)

.if CRN_GPU_MOCK
    leaq g_fwplan_mock_cfg(%rip), %r12
    movw $0x0001, 4(%r12)
    xorl %r13d, %r13d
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

    movzwl 4(%r12), %ebx
    movl %ebx, g_fwplan_orig_cmd(%rip)
    movl %ebx, %eax
    orl $0x0006, %eax
    movw %ax, 4(%r12)
    mfence
    movzwl 4(%r12), %eax
    movl %eax, g_fwplan_enabled_cmd(%rip)
    movl %eax, %ecx
    andl $0x0006, %ecx
    cmpl $0x0006, %ecx
    jne .Lenable_bad
    orl $0x02, g_fwplan_status(%rip)

    call crn_bm_ga10x_fwsec_discovery_ucode_id
    movl %eax, g_fwplan_ucode_id(%rip)
    testl %eax, %eax
    jz .Lucode_bad
    cmpl $16, %eax
    ja .Lucode_bad
    decl %eax
    shll $2, %eax
    addl $NV_FUSE_OPT_FPF_GSP_UCODE1, %eax
    movl %eax, g_fwplan_fuse_reg(%rip)
    cmpl $0x00FFFFFF, %eax
    ja .Lucode_bad
    orl $0x04, g_fwplan_status(%rip)

.if CRN_GPU_MOCK
    /* Minimal alpha.3.17 mock descriptor carries signature version 0. */
    movl $0x00000000, %edx
.else
    movl g_fwplan_fuse_reg(%rip), %eax
    movl (%r13,%rax,1), %edx
.endif
    movl %edx, g_fwplan_fuse_raw(%rip)
    orl $0x08, g_fwplan_status(%rip)

    xorl %ecx, %ecx
    testl %edx, %edx
    jz .Lfuse_ready
    bsrl %edx, %ecx
    incl %ecx
.Lfuse_ready:
    cmpl $15, %ecx
    ja .Lfuse_bad
    movl %ecx, g_fwplan_fuse_ver(%rip)
    orl $0x10, g_fwplan_status(%rip)

    call crn_bm_ga10x_fwsec_discovery_sig_mask
    movl %eax, %r14d
    movl %eax, g_fwplan_sig_mask(%rip)
    call crn_bm_ga10x_fwsec_discovery_sig_count
    movl %eax, %r15d
    movl %eax, g_fwplan_sig_count(%rip)
    testl %r14d, %r14d
    jz .Lsig_missing
    testl %r15d, %r15d
    jz .Lsig_missing

    movl g_fwplan_fuse_ver(%rip), %ecx
    movl $1, %eax
    shll %cl, %eax
    testl %eax, %r14d
    jz .Lsig_missing
    orl $0x20, g_fwplan_status(%rip)

    /* Upstream selection rule: count descriptor signature-version bits below
     * the selected fuse version. Each present signature occupies 384 bytes. */
    xorl %r10d, %r10d
    xorl %edx, %edx
.Lsig_scan:
    cmpl %ecx, %edx
    jae .Lsig_index_done
    btl %edx, %r14d
    jnc .Lsig_next
    incl %r10d
.Lsig_next:
    incl %edx
    jmp .Lsig_scan
.Lsig_index_done:
    cmpl %r15d, %r10d
    jae .Lsig_bounds_bad
    movl %r10d, g_fwplan_sig_index(%rip)
    imull $RSA3K_SIG_BYTES, %r10d, %eax
    movl %eax, g_fwplan_sig_off(%rip)

    call crn_bm_ga10x_fwsec_discovery_desc_size
    movl %eax, %edx
    movl g_fwplan_sig_off(%rip), %eax
    addl $(FWSEC_DESC_FIXED_BYTES + RSA3K_SIG_BYTES), %eax
    cmpl %edx, %eax
    ja .Lsig_bounds_bad
    orl $0x40, g_fwplan_status(%rip)
    jmp .Lrestore

.Ldisc_bad:
    movl $2, g_fwplan_reason(%rip)
    jmp .Ldone
.Laddr_bad:
    movl $3, g_fwplan_reason(%rip)
    jmp .Ldone
.Lenable_bad:
    movl $4, g_fwplan_reason(%rip)
    jmp .Lrestore
.Lucode_bad:
    movl $5, g_fwplan_reason(%rip)
    jmp .Lrestore
.Lfuse_bad:
    movl $6, g_fwplan_reason(%rip)
    jmp .Lrestore
.Lsig_missing:
    movl $7, g_fwplan_reason(%rip)
    jmp .Lrestore
.Lsig_bounds_bad:
    movl $8, g_fwplan_reason(%rip)

.Lrestore:
    movl g_fwplan_orig_cmd(%rip), %ebx
    movw %bx, 4(%r12)
    mfence
    movzwl 4(%r12), %eax
    movl %eax, g_fwplan_restored_cmd(%rip)
    cmpl %ebx, %eax
    jne .Lrestore_bad
    orl $0x80, g_fwplan_status(%rip)
    jmp .Ldone
.Lrestore_bad:
    movl $9, g_fwplan_reason(%rip)

.Ldone:
    movl g_fwplan_status(%rip), %eax
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    ret
.endif
.size crn_bm_ga10x_fwsec_plan, .-crn_bm_ga10x_fwsec_plan

.macro FWPLAN_GETTER name, object
.global \name
.type \name, @function
\name:
    movl \object(%rip), %eax
    ret
.size \name, .-\name
.endm
FWPLAN_GETTER crn_bm_ga10x_fwsec_plan_status,       g_fwplan_status
FWPLAN_GETTER crn_bm_ga10x_fwsec_plan_reason,       g_fwplan_reason
FWPLAN_GETTER crn_bm_ga10x_fwsec_plan_orig_cmd,     g_fwplan_orig_cmd
FWPLAN_GETTER crn_bm_ga10x_fwsec_plan_enabled_cmd,  g_fwplan_enabled_cmd
FWPLAN_GETTER crn_bm_ga10x_fwsec_plan_restored_cmd, g_fwplan_restored_cmd
FWPLAN_GETTER crn_bm_ga10x_fwsec_plan_ucode_id,     g_fwplan_ucode_id
FWPLAN_GETTER crn_bm_ga10x_fwsec_plan_fuse_reg,     g_fwplan_fuse_reg
FWPLAN_GETTER crn_bm_ga10x_fwsec_plan_fuse_raw,     g_fwplan_fuse_raw
FWPLAN_GETTER crn_bm_ga10x_fwsec_plan_fuse_ver,     g_fwplan_fuse_ver
FWPLAN_GETTER crn_bm_ga10x_fwsec_plan_sig_mask,     g_fwplan_sig_mask
FWPLAN_GETTER crn_bm_ga10x_fwsec_plan_sig_count,    g_fwplan_sig_count
FWPLAN_GETTER crn_bm_ga10x_fwsec_plan_sig_index,    g_fwplan_sig_index
FWPLAN_GETTER crn_bm_ga10x_fwsec_plan_sig_off,      g_fwplan_sig_off

.section .bss,"aw",@nobits
.align 8
g_fwplan_status:        .skip 4
g_fwplan_reason:        .skip 4
g_fwplan_orig_cmd:      .skip 4
g_fwplan_enabled_cmd:   .skip 4
g_fwplan_restored_cmd:  .skip 4
g_fwplan_ucode_id:      .skip 4
g_fwplan_fuse_reg:      .skip 4
g_fwplan_fuse_raw:      .skip 4
g_fwplan_fuse_ver:      .skip 4
g_fwplan_sig_mask:      .skip 4
g_fwplan_sig_count:     .skip 4
g_fwplan_sig_index:     .skip 4
g_fwplan_sig_off:       .skip 4
.if CRN_GPU_MOCK
.align 4096
g_fwplan_mock_cfg:      .skip 4096
.endif

.section .note.GNU-stack,"",@progbits
