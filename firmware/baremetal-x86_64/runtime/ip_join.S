/*
 * CRN alpha.3.8 routed IPv4/UDP join adapter.
 *
 * Guest ARP/IPv4/UDP/DHCP is NOT reimplemented here. The actual stack is
 * linked unchanged from the pinned MIT-licensed llm.asm revision:
 *   shared/net/netstack.asm
 *   shared/net/dhcp.asm
 *
 * This file only adapts CRN's already-proven virtio-net raw-frame HAL to that
 * stack and carries the existing CRN1 HELLO/WELCOME payload over UDP.
 */

.set CRN_IP_MAGIC,       0x314E5243      /* "CRN1" */
.set CRN_IP_VERSION,     1
.set CRN_IP_HELLO,       1
.set CRN_IP_WELCOME,     2
.set CRN_IP_PAYLOAD,     40
.set CRN_IP_LOCAL_PORT,  46001
.set CRN_IP_PEER_PORT,   46000
/* Packet-order dword for wire bytes 198.51.100.77. */
.set CRN_IP_PEER_ADDR,   0x4D6433C6
.set CRN_IP_PORTS,       (CRN_IP_PEER_PORT | (CRN_IP_LOCAL_PORT << 16))
.set CRN_CAP_CPU,        1
.set CRN_CAP_SELF,       2
.set CRN_CAP_SMP,        4

.extern dhcp_acquire
.extern dhcp_ip
.extern dhcp_gw
.extern dhcp_mask
.extern net_udp_bind
.extern net_udp_send
.extern net_udp_recv
.extern net_rx_src_ip
.extern net_rx_src_port
.extern g_smp_online
.extern serial_write_cstr
.extern serial_write_hex64
.extern pit_delay_us

.section .text.boot,"ax"
.code64

.global network_ip_join_bringup
.global g_crn_ip_node_id
.type network_ip_join_bringup, @function
network_ip_join_bringup:
    cld
    pushq %rbp
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    subq $8, %rsp

    /* Upstream accepts 0 as "unknown TSC rate" and falls back to 2 GHz for
     * bounded polling deadlines; precise calibration can be wired later. */
    xorl %edi, %edi
    call dhcp_acquire
    testl %eax, %eax
    jnz .Lip_dhcp_fail

    leaq msg_dhcp_bound(%rip), %rsi
    call serial_write_cstr
    movl dhcp_ip(%rip), %edi
    call serial_write_hex64
    leaq msg_ip_gw(%rip), %rsi
    call serial_write_cstr
    movl dhcp_gw(%rip), %edi
    call serial_write_hex64
    leaq msg_ip_mask(%rip), %rsi
    call serial_write_cstr
    movl dhcp_mask(%rip), %edi
    call serial_write_hex64
    leaq msg_ip_crlf(%rip), %rsi
    call serial_write_cstr

    movl $CRN_IP_LOCAL_PORT, %edi
    call net_udp_bind

    call build_crn_ip_hello
    movl $CRN_IP_PEER_ADDR, %edi
    movl $CRN_IP_PORTS, %esi
    leaq g_crn_ip_tx(%rip), %rdx
    movl $CRN_IP_PAYLOAD, %ecx
    call net_udp_send
    testl %eax, %eax
    jnz .Lip_send_fail

    leaq msg_ip_hello(%rip), %rsi
    call serial_write_cstr
    movq g_crn_ip_nonce(%rip), %rdi
    call serial_write_hex64
    leaq msg_ip_dst(%rip), %rsi
    call serial_write_cstr
    movl $CRN_IP_PEER_ADDR, %edi
    call serial_write_hex64
    leaq msg_ip_crlf(%rip), %rsi
    call serial_write_cstr

    /* net_udp_recv polls the upstream stack; keep the CRN wait bounded. */
    movl $300, %ebx
.Lip_poll:
    leaq g_crn_ip_rx(%rip), %rdi
    movl $1600, %esi
    call net_udp_recv
    cmpl $CRN_IP_PAYLOAD, %eax
    jne .Lip_delay
    leaq g_crn_ip_rx(%rip), %r12
    cmpl $CRN_IP_MAGIC, 0(%r12)
    jne .Lip_delay
    cmpb $CRN_IP_VERSION, 4(%r12)
    jne .Lip_delay
    cmpb $CRN_IP_WELCOME, 5(%r12)
    jne .Lip_delay
    cmpw $CRN_IP_PAYLOAD, 6(%r12)
    jne .Lip_delay
    movq 8(%r12), %rax
    cmpq g_crn_ip_nonce(%rip), %rax
    jne .Lip_delay
    cmpl $CRN_IP_PEER_ADDR, net_rx_src_ip(%rip)
    jne .Lip_delay
    cmpl $CRN_IP_PEER_PORT, net_rx_src_port(%rip)
    jne .Lip_delay

    movq 24(%r12), %rax
    movq %rax, g_crn_ip_node_id(%rip)
    leaq msg_ip_accepted(%rip), %rsi
    call serial_write_cstr
    movq g_crn_ip_node_id(%rip), %rdi
    call serial_write_hex64
    leaq msg_ip_src(%rip), %rsi
    call serial_write_cstr
    movl net_rx_src_ip(%rip), %edi
    call serial_write_hex64
    leaq msg_ip_crlf(%rip), %rsi
    call serial_write_cstr
    leaq msg_ip_ready(%rip), %rsi
    call serial_write_cstr
    xorl %eax, %eax
    jmp .Lip_out

.Lip_delay:
    movq $10000, %rdi
    call pit_delay_us
    decl %ebx
    jnz .Lip_poll
    leaq msg_ip_timeout(%rip), %rsi
    call serial_write_cstr
    jmp .Lip_fail

.Lip_dhcp_fail:
    leaq msg_dhcp_fail(%rip), %rsi
    call serial_write_cstr
    jmp .Lip_fail
.Lip_send_fail:
    leaq msg_ip_send_fail(%rip), %rsi
    call serial_write_cstr
.Lip_fail:
    movl $-1, %eax
.Lip_out:
    addq $8, %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    popq %rbp
    ret
.size network_ip_join_bringup, .-network_ip_join_bringup

.type build_crn_ip_hello, @function
build_crn_ip_hello:
    leaq g_crn_ip_tx(%rip), %rdi
    xorq %rax, %rax
    movl $5, %ecx
    rep stosq
    leaq g_crn_ip_tx(%rip), %rdi
    movl $CRN_IP_MAGIC, 0(%rdi)
    movb $CRN_IP_VERSION, 4(%rdi)
    movb $CRN_IP_HELLO, 5(%rdi)
    movw $CRN_IP_PAYLOAD, 6(%rdi)
    rdtsc
    shlq $32, %rdx
    orq %rdx, %rax
    movq %rax, g_crn_ip_nonce(%rip)
    movq %rax, 8(%rdi)
    movl g_smp_online(%rip), %eax
    movl %eax, 16(%rdi)
    movl $(CRN_CAP_CPU | CRN_CAP_SELF | CRN_CAP_SMP), 20(%rdi)
    movq $0, 24(%rdi)
    movq $0, 32(%rdi)
    ret
.size build_crn_ip_hello, .-build_crn_ip_hello

.section .rodata,"a"
msg_dhcp_bound:    .asciz "ip.dhcp=bound ip="
msg_ip_gw:         .asciz " gw="
msg_ip_mask:       .asciz " mask="
msg_dhcp_fail:     .asciz "ip.dhcp=failed\r\n"
msg_ip_hello:      .asciz "crn.udp.hello=sent nonce="
msg_ip_dst:        .asciz " dst="
msg_ip_accepted:   .asciz "crn.udp.accepted node="
msg_ip_src:        .asciz " src="
msg_ip_send_fail:  .asciz "crn.udp=send-failed\r\n"
msg_ip_timeout:    .asciz "crn.udp=timeout\r\n"
msg_ip_ready:      .asciz "IP_NETWORK_READY\r\n"
msg_ip_crlf:       .asciz "\r\n"

.section .bss,"aw",@nobits
.align 16
g_crn_ip_tx:       .skip CRN_IP_PAYLOAD
g_crn_ip_rx:       .skip 1600
g_crn_ip_nonce:    .skip 8
g_crn_ip_node_id:  .skip 8
