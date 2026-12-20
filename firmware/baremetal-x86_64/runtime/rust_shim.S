/* Minimal C memory ABI for Rust code linked into the freestanding CRN ELF. */
.section .text,"ax"
.code64

.global memcpy
.type memcpy,@function
memcpy:
    movq %rdi, %rax
    movq %rdx, %rcx
    rep movsb
    ret
.size memcpy,.-memcpy

.global memset
.type memset,@function
memset:
    movq %rdi, %r8
    movl %esi, %eax
    movq %rdx, %rcx
    rep stosb
    movq %r8, %rax
    ret
.size memset,.-memset

.global memmove
.type memmove,@function
memmove:
    movq %rdi, %rax
    cmpq %rsi, %rdi
    jbe .Lmove_forward
    leaq (%rsi,%rdx), %r8
    cmpq %r8, %rdi
    jae .Lmove_forward
    testq %rdx, %rdx
    jz .Lmove_done
    leaq -1(%rsi,%rdx), %rsi
    leaq -1(%rdi,%rdx), %rdi
    movq %rdx, %rcx
    std
    rep movsb
    cld
    ret
.Lmove_forward:
    movq %rdx, %rcx
    cld
    rep movsb
.Lmove_done:
    ret
.size memmove,.-memmove

.global memcmp
.type memcmp,@function
memcmp:
    testq %rdx, %rdx
    jz .Lcmp_equal
.Lcmp_loop:
    movzbl (%rdi), %eax
    movzbl (%rsi), %ecx
    cmpl %ecx, %eax
    jne .Lcmp_diff
    incq %rdi
    incq %rsi
    decq %rdx
    jnz .Lcmp_loop
.Lcmp_equal:
    xorl %eax, %eax
    ret
.Lcmp_diff:
    subl %ecx, %eax
    ret
.size memcmp,.-memcmp


/* Fatal endpoint for Rust panic / allocation failure in the freestanding ELF. */
.global crn_bm_fatal_halt
.type crn_bm_fatal_halt,@function
crn_bm_fatal_halt:
    cli
.Lcrn_bm_halt_forever:
    hlt
    jmp .Lcrn_bm_halt_forever
.size crn_bm_fatal_halt,.-crn_bm_fatal_halt
