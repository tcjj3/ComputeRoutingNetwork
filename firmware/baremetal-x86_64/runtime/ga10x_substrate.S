/*
 * Alpha.3.14 pinned llm.asm GA10x substrate integration smoke.
 *
 * This adapter does not touch NVIDIA MMIO. It executes the exact upstream
 * hardware-independent R610 RPC encoder/validator and GMMU v2 page-table
 * builder inside the CRN freestanding ELF. That gives the next real-hardware
 * milestone a proven ABI boundary before BAR/GSP-RM/channel writes begin.
 *
 * Linked unchanged from pinned llm.asm:
 *   00-engine/baremetal/drivers/nvidia_ga10x/r610_rpc.asm
 *   00-engine/baremetal/drivers/nvidia_ga10x/gmmu_v2.asm
 *
 * Return bitmask from crn_bm_ga10x_substrate_selftest:
 *   bit 0 (1): GMMU init/map/walk round trip passed
 *   bit 1 (2): R610 RPC wire/validate round trip passed
 */

.section .text,"ax",@progbits
.extern gmmu_init
.extern gmmu_map
.extern gmmu_walk
.extern rpc_wire
.extern rpc_validate

.global crn_bm_ga10x_substrate_selftest
.type crn_bm_ga10x_substrate_selftest, @function
crn_bm_ga10x_substrate_selftest:
    pushq %rbx
    pushq %r12
    xorl %ebx, %ebx

    /* Six-qword upstream GMMU arena descriptor:
     * cpu tables, DMA/physical table base, capacity, allocated,
     * table aperture (2 = coherent system), pointer policy (0 = raw). */
    leaq ga10x_gmmu_ctx(%rip), %rdi
    leaq ga10x_gmmu_tables(%rip), %rax
    movq %rax, 0(%rdi)
    movq %rax, 8(%rdi)
    movq $8, 16(%rdi)
    movq $0, 24(%rdi)
    movq $2, 32(%rdi)
    movq $0, 40(%rdi)
    call gmmu_init
    testl %eax, %eax
    jz .Lrpc

    /* Map one coherent 4 KiB system page at a synthetic GPU VA. */
    leaq ga10x_gmmu_ctx(%rip), %rdi
    movq $0x0000000040000000, %rsi
    leaq ga10x_test_page(%rip), %rdx
    movl $12, %ecx
    movl $2, %r8d
    xorl %r9d, %r9d
    call gmmu_map
    testl %eax, %eax
    jz .Lrpc

    leaq ga10x_gmmu_ctx(%rip), %rdi
    movq $0x0000000040000000, %rsi
    leaq ga10x_walk_out(%rip), %rdx
    call gmmu_walk
    testl %eax, %eax
    jz .Lrpc
    leaq ga10x_test_page(%rip), %rax
    cmpq %rax, ga10x_walk_out(%rip)
    jne .Lrpc
    cmpq $2, ga10x_walk_out+8(%rip)
    jne .Lrpc
    cmpq $4096, ga10x_walk_out+16(%rip)
    jne .Lrpc
    orl $1, %ebx

.Lrpc:
    /* Build one valid R610 wire record and validate it with the exact pinned
     * upstream parser. Function 72 is SET_SYSTEM_INFO; body contents are
     * irrelevant to the transport integrity round trip. */
    leaq ga10x_rpc_wire(%rip), %rdi
    leaq ga10x_rpc_body(%rip), %rsi
    movq $16, %rdx
    movl $72, %ecx
    movl $7, %r8d
    movl $9, %r9d
    call rpc_wire
    testq %rax, %rax
    jz .Ldone
    movq %rax, %r12

    leaq ga10x_rpc_wire(%rip), %rdi
    movq %r12, %rsi
    movl $7, %edx
    movl $72, %ecx
    movl $9, %r8d
    call rpc_validate
    testl %eax, %eax
    jz .Ldone
    orl $2, %ebx

.Ldone:
    movl %ebx, %eax
    popq %r12
    popq %rbx
    ret
.size crn_bm_ga10x_substrate_selftest, .-crn_bm_ga10x_substrate_selftest

.global crn_bm_ga10x_substrate_abi
.type crn_bm_ga10x_substrate_abi, @function
crn_bm_ga10x_substrate_abi:
    movl $0x00010001, %eax
    ret
.size crn_bm_ga10x_substrate_abi, .-crn_bm_ga10x_substrate_abi

.section .rodata,"a",@progbits
.align 8
ga10x_rpc_body:
    .quad 0x314E524347505347
    .quad 0x0000000000000001

.section .bss,"aw",@nobits
.align 4096
ga10x_gmmu_tables:
    .skip (8 * 4096)
.align 4096
ga10x_test_page:
    .skip 4096
.align 64
ga10x_gmmu_ctx:
    .skip 48
.align 32
ga10x_walk_out:
    .skip 24
.align 64
ga10x_rpc_wire:
    .skip 65536

.section .note.GNU-stack,"",@progbits
