/*
 * Alpha.3.15 GA10x hardware write gate.
 *
 * This is the first CRN milestone allowed to write NVIDIA PCI configuration,
 * but it remains deliberately reversible. It mirrors the first step of pinned
 * llm.asm ga10x_probe.inc: set PCI command Memory Space + Bus Master (bits
 * 1/2), then read NV_PMC_BOOT_0 through BAR0. Unlike the upstream full probe,
 * CRN restores the original PCI command before returning.
 *
 * No BAR sizing, VBIOS copy, FWSEC, GSP-RM upload, GMMU programming, DMA or
 * compute-channel creation is performed here.
 *
 * Status bitmask:
 *   bit 0 = candidate accepted and config/BAR0 validated
 *   bit 1 = command enable (orig | 0x6) read back successfully
 *   bit 2 = NV_PMC_BOOT_0 read is sane (not 0 / 0xffffffff)
 *   bit 3 = original command restored successfully
 *
 * Reason codes (0 = no policy/error blocker):
 *   1 write gate disabled at build time
 *   2 no eligible GA10x candidate
 *   3 GA106M candidate requires explicit GPU_MOBILE_WRITE=1
 *   4 missing/unsupported ECAM or BAR0 address
 *   5 PCI command enable readback failed
 *   6 PMC_BOOT_0 fingerprint invalid
 *   7 PCI command restore readback failed
 */

.section .text,"ax",@progbits
.extern crn_bm_ga10x_probe
.extern g_nvidia_cfg
.extern g_nvidia_bar0
.extern crn_bm_mark_phys_uc

.global crn_bm_ga10x_hw_gate
.type crn_bm_ga10x_hw_gate, @function
crn_bm_ga10x_hw_gate:
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14

    movl $0, g_ga10x_gate_status(%rip)
    movl $0, g_ga10x_gate_reason(%rip)
    movl $0, g_ga10x_gate_orig_cmd(%rip)
    movl $0, g_ga10x_gate_enabled_cmd(%rip)
    movl $0, g_ga10x_gate_restored_cmd(%rip)
    movl $0, g_ga10x_gate_pmc_boot0(%rip)

.if CRN_GPU_WRITE == 0
    movl $1, g_ga10x_gate_reason(%rip)
    jmp .Ldone
.else
.if CRN_GPU_MOCK
    leaq g_ga10x_mock_cfg(%rip), %r12
    leaq g_ga10x_mock_bar0(%rip), %r13
    movw $0x0001, 4(%r12)
    movl $0x172000A1, 0(%r13)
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
    movl $3, g_ga10x_gate_reason(%rip)
    jmp .Ldone
.endif
.Lno_candidate:
    movl $2, g_ga10x_gate_reason(%rip)
    jmp .Ldone
.Lreal_candidate:
    movq g_nvidia_cfg(%rip), %r12
    movq g_nvidia_bar0(%rip), %r13
    testq %r12, %r12
    jz .Lbad_addr
    testq %r13, %r13
    jz .Lbad_addr

    /* The current CRN bootstrap page tables cover 0..16 GiB. BAR0 register
     * aperture accesses are therefore gated to that known mapped window. */
    movabsq $0x400000000, %rax
    cmpq %rax, %r13
    jae .Lbad_addr
    movq %r13, %rdi
    leaq 0x1000000(%r13), %rsi         /* mark first 16 MiB register aperture UC */
    cmpq %rax, %rsi
    ja .Lbad_addr
    call crn_bm_mark_phys_uc
    jmp .Laccepted
.Lbad_addr:
    movl $4, g_ga10x_gate_reason(%rip)
    jmp .Ldone
.endif
.endif

.Laccepted:
    orl $1, g_ga10x_gate_status(%rip)
    movzwl 4(%r12), %ebx
    movl %ebx, g_ga10x_gate_orig_cmd(%rip)

    movl %ebx, %r14d
    orl $0x0006, %r14d
    movw %r14w, 4(%r12)
    mfence
    movzwl 4(%r12), %eax
    movl %eax, g_ga10x_gate_enabled_cmd(%rip)
    movl %eax, %ecx
    andl $0x0006, %ecx
    cmpl $0x0006, %ecx
    jne .Lenable_fail
    orl $2, g_ga10x_gate_status(%rip)

    movl 0(%r13), %eax                 /* NV_PMC_BOOT_0 */
    movl %eax, g_ga10x_gate_pmc_boot0(%rip)
    testl %eax, %eax
    jz .Lpmc_fail
    cmpl $-1, %eax
    je .Lpmc_fail
    orl $4, g_ga10x_gate_status(%rip)
    jmp .Lrestore

.Lenable_fail:
    movl $5, g_ga10x_gate_reason(%rip)
    jmp .Lrestore
.Lpmc_fail:
    movl $6, g_ga10x_gate_reason(%rip)

.Lrestore:
    movw %bx, 4(%r12)
    mfence
    movzwl 4(%r12), %eax
    movl %eax, g_ga10x_gate_restored_cmd(%rip)
    cmpl %ebx, %eax
    jne .Lrestore_fail
    orl $8, g_ga10x_gate_status(%rip)
    jmp .Ldone
.Lrestore_fail:
    movl $7, g_ga10x_gate_reason(%rip)

.Ldone:
    movl g_ga10x_gate_status(%rip), %eax
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    ret
.size crn_bm_ga10x_hw_gate, .-crn_bm_ga10x_hw_gate

.macro GATE_GETTER name, object
.global \name
.type \name, @function
\name:
    movl \object(%rip), %eax
    ret
.size \name, .-\name
.endm
GATE_GETTER crn_bm_ga10x_hw_gate_status, g_ga10x_gate_status
GATE_GETTER crn_bm_ga10x_hw_gate_reason, g_ga10x_gate_reason
GATE_GETTER crn_bm_ga10x_hw_gate_orig_cmd, g_ga10x_gate_orig_cmd
GATE_GETTER crn_bm_ga10x_hw_gate_enabled_cmd, g_ga10x_gate_enabled_cmd
GATE_GETTER crn_bm_ga10x_hw_gate_restored_cmd, g_ga10x_gate_restored_cmd
GATE_GETTER crn_bm_ga10x_hw_gate_pmc_boot0, g_ga10x_gate_pmc_boot0

.section .bss,"aw",@nobits
.align 8
g_ga10x_gate_status:        .skip 4
g_ga10x_gate_reason:        .skip 4
g_ga10x_gate_orig_cmd:      .skip 4
g_ga10x_gate_enabled_cmd:   .skip 4
g_ga10x_gate_restored_cmd:  .skip 4
g_ga10x_gate_pmc_boot0:     .skip 4

/* Mock storage lets QEMU exercise the exact write/readback/restore code path
 * without pretending to emulate an NVIDIA GPU. */
.align 4096
g_ga10x_mock_cfg:           .skip 4096
.align 4096
g_ga10x_mock_bar0:          .skip 4096

.section .note.GNU-stack,"",@progbits
