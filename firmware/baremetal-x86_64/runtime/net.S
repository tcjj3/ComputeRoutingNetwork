/*
 * CRN alpha.3.7 bare-metal network smoke substrate.
 *
 * The virtio-net legacy queue layout and polling rules are adapted from
 * alesha-pro/llm.asm shared/net/drivers/virtio_net.asm at
 * 094b7ad6df33294cef7c4dde42788f6a184f21ab (MIT).
 *
 * The QEMU test transport deliberately follows shared/net/README.md's
 * raw-Ethernet UDP socket-netdev technique. This milestone proves NIC DMA,
 * transmit/receive rings and a CRN HELLO/WELCOME join handshake. IPv4/DHCP
 * remain a later adapter layer; no duplicate TCP/IP stack is introduced here.
 */

.set VNET_DEVFEAT,    0x00
.set VNET_GUESTFEAT,  0x04
.set VNET_QPFN,       0x08
.set VNET_QSIZE,      0x0C
.set VNET_QSEL,       0x0E
.set VNET_QNOTIFY,    0x10
.set VNET_STATUS,     0x12
.set VNET_CONFIG,     0x14

.set VNET_BUFSZ,      2048
.set VNET_RXK,        16
.set VNET_TXK,        8
.set VNET_QMEM,       32768

.set CRN_ETHERTYPE_LE, 0xB588          /* bytes on wire: 88 B5 */
.set CRN_L2_MAGIC,     0x314E5243      /* "CRN1" */
.set CRN_L2_VERSION,   1
.set CRN_L2_HELLO,     1
.set CRN_L2_WELCOME,   2
.set CRN_L2_PAYLOAD,   40
.set CRN_L2_FRAME,     54              /* 14 Ethernet + 40 CRN payload */
.set CRN_CAP_CPU,      1
.set CRN_CAP_SELF,     2
.set CRN_CAP_SMP,      4

.extern g_vnet_cfg
.extern g_smp_online
.extern serial_write_cstr
.extern serial_write_hex64
.extern pit_delay_us

.section .text.boot,"ax"
.code64

.global network_join_bringup
.type network_join_bringup, @function
network_join_bringup:
    cld
    pushq %rbp
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    subq $8, %rsp

    call vnet_init
    testl %eax, %eax
    jnz .Lnet_unavailable

    leaq msg_nic_ready(%rip), %rsi
    call serial_write_cstr
    leaq msg_nic_mac(%rip), %rsi
    call serial_write_cstr
    /* Render the six MAC bytes as one stable little-endian numeric value. */
    movl g_vnet_mac(%rip), %edi
    movzwl g_vnet_mac+4(%rip), %eax
    shlq $32, %rax
    orq %rax, %rdi
    call serial_write_hex64
    leaq msg_crlf_net(%rip), %rsi
    call serial_write_cstr

    /* QEMU normally reports link immediately, but give it a bounded 1 s. */
    movl $100, %ebx
.Llink_wait:
    call vnet_link
    testl %eax, %eax
    jnz .Llink_up
    movq $10000, %rdi
    call pit_delay_us
    decl %ebx
    jnz .Llink_wait
    leaq msg_link_down(%rip), %rsi
    call serial_write_cstr
    jmp .Lnet_fail
.Llink_up:
    leaq msg_link_up(%rip), %rsi
    call serial_write_cstr

    call build_crn_hello
    leaq g_crn_tx_frame(%rip), %rdi
    movl $CRN_L2_FRAME, %esi
    call vnet_send
    testl %eax, %eax
    jnz .Lsend_fail

    leaq msg_join_hello(%rip), %rsi
    call serial_write_cstr
    movq g_crn_nonce(%rip), %rdi
    call serial_write_hex64
    leaq msg_crlf_net(%rip), %rsi
    call serial_write_cstr

    /* Wait up to 2 s for a matching WELCOME. */
    movl $200, %ebx
.Ljoin_poll:
    leaq g_crn_rx_frame(%rip), %rdi
    movl $1600, %esi
    call vnet_recv
    testl %eax, %eax
    jz .Ljoin_delay
    movl %eax, %r15d
    cmpl $CRN_L2_FRAME, %r15d
    jb .Ljoin_delay
    leaq g_crn_rx_frame(%rip), %r12

    cmpw $CRN_ETHERTYPE_LE, 12(%r12)
    jne .Ljoin_delay
    cmpl $CRN_L2_MAGIC, 14(%r12)
    jne .Ljoin_delay
    cmpb $CRN_L2_VERSION, 18(%r12)
    jne .Ljoin_delay
    cmpb $CRN_L2_WELCOME, 19(%r12)
    jne .Ljoin_delay
    cmpw $CRN_L2_PAYLOAD, 20(%r12)
    jne .Ljoin_delay
    movq 22(%r12), %rax
    cmpq g_crn_nonce(%rip), %rax
    jne .Ljoin_delay

    /* Destination must be this NIC's MAC. */
    movl g_vnet_mac(%rip), %eax
    cmpl %eax, 0(%r12)
    jne .Ljoin_delay
    movzwl g_vnet_mac+4(%rip), %eax
    cmpw %ax, 4(%r12)
    jne .Ljoin_delay

    movq 38(%r12), %rax                /* payload +24: assigned node id */
    movq %rax, g_crn_node_id(%rip)
    leaq msg_join_accepted(%rip), %rsi
    call serial_write_cstr
    movq g_crn_node_id(%rip), %rdi
    call serial_write_hex64
    leaq msg_peer_mac(%rip), %rsi
    call serial_write_cstr
    movl 6(%r12), %edi
    movzwl 10(%r12), %eax
    shlq $32, %rax
    orq %rax, %rdi
    call serial_write_hex64
    leaq msg_crlf_net(%rip), %rsi
    call serial_write_cstr
    leaq msg_network_ready(%rip), %rsi
    call serial_write_cstr
    xorl %eax, %eax
    jmp .Lnet_out

.Ljoin_delay:
    movq $10000, %rdi
    call pit_delay_us
    decl %ebx
    jnz .Ljoin_poll
    leaq msg_join_timeout(%rip), %rsi
    call serial_write_cstr
    jmp .Lnet_fail

.Lsend_fail:
    leaq msg_send_fail(%rip), %rsi
    call serial_write_cstr
    jmp .Lnet_fail
.Lnet_unavailable:
    leaq msg_nic_unavailable(%rip), %rsi
    call serial_write_cstr
.Lnet_fail:
    movl $-1, %eax
.Lnet_out:
    addq $8, %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    popq %rbp
    ret
.size network_join_bringup, .-network_join_bringup

/* Build one broadcast CRN HELLO frame. */
.type build_crn_hello, @function
build_crn_hello:
    leaq g_crn_tx_frame(%rip), %rdi
    xorq %rax, %rax
    movl $8, %ecx
    rep stosq

    leaq g_crn_tx_frame(%rip), %rdi
    movl $0xFFFFFFFF, 0(%rdi)
    movw $0xFFFF, 4(%rdi)
    movl g_vnet_mac(%rip), %eax
    movl %eax, 6(%rdi)
    movzwl g_vnet_mac+4(%rip), %eax
    movw %ax, 10(%rdi)
    movw $CRN_ETHERTYPE_LE, 12(%rdi)
    movl $CRN_L2_MAGIC, 14(%rdi)
    movb $CRN_L2_VERSION, 18(%rdi)
    movb $CRN_L2_HELLO, 19(%rdi)
    movw $CRN_L2_PAYLOAD, 20(%rdi)

    rdtsc
    shlq $32, %rdx
    orq %rdx, %rax
    movq %rax, g_crn_nonce(%rip)
    movq %rax, 22(%rdi)
    movl g_smp_online(%rip), %eax
    movl %eax, 30(%rdi)
    movl $(CRN_CAP_CPU | CRN_CAP_SELF | CRN_CAP_SMP), 34(%rdi)
    movq $0, 38(%rdi)
    movq $0, 46(%rdi)
    ret
.size build_crn_hello, .-build_crn_hello

/* ------------------------------------------------------------------------- */
/* Minimal virtio-net legacy driver, adapted from llm.asm shared/net.         */
/* QEMU fixture forces PCI 1af4:1000 with the legacy I/O-port interface.      */
/* ------------------------------------------------------------------------- */
.type vnet_init, @function
vnet_init:
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15

    movb $0, g_vnet_ready(%rip)
    movq g_vnet_cfg(%rip), %r15
    testq %r15, %r15
    jz .Lvinit_fail
    cmpl $0x10001AF4, 0(%r15)
    jne .Lvinit_fail

    /* Enable I/O space + bus mastering. */
    movzwl 4(%r15), %eax
    orl $0x0005, %eax
    movw %ax, 4(%r15)

    movl 0x10(%r15), %eax              /* BAR0 must be legacy I/O */
    testb $1, %al
    jz .Lvinit_fail
    andl $0xFFFC, %eax
    testl %eax, %eax
    jz .Lvinit_fail
    movw %ax, g_vnet_io(%rip)

    movw g_vnet_io(%rip), %dx
    addw $VNET_STATUS, %dx
    xorl %eax, %eax
    outb %al, %dx                      /* reset */
    movb $1, %al                       /* ACKNOWLEDGE */
    outb %al, %dx
    movb $3, %al                       /* + DRIVER */
    outb %al, %dx

    movw g_vnet_io(%rip), %dx
    addw $VNET_DEVFEAT, %dx
    inl %dx, %eax
    andl $((1 << 5) | (1 << 16)), %eax /* MAC + STATUS only */
    testl $(1 << 5), %eax
    jz .Lvinit_fail
    movl %eax, g_vnet_features(%rip)
    movw g_vnet_io(%rip), %dx
    addw $VNET_GUESTFEAT, %dx
    outl %eax, %dx

    xorl %ebx, %ebx                    /* queue 0=rx, 1=tx */
.Lvq_loop:
    movw g_vnet_io(%rip), %dx
    addw $VNET_QSEL, %dx
    movw %bx, %ax
    outw %ax, %dx
    movw g_vnet_io(%rip), %dx
    addw $VNET_QSIZE, %dx
    inw %dx, %ax
    movzwl %ax, %esi
    testl %esi, %esi
    jz .Lvinit_fail
    cmpl $1024, %esi
    ja .Lvinit_fail
    leal -1(%rsi), %eax
    testl %esi, %eax
    jnz .Lvinit_fail
    movl $VNET_RXK, %eax
    movl $VNET_TXK, %ecx
    testl %ebx, %ebx
    cmovnz %ecx, %eax
    cmpl %eax, %esi
    jb .Lvinit_fail

    movl %ebx, %edi
    call vnet_qlayout
    leaq g_vnet_q_desc(%rip), %rax
    movq (%rax,%rbx,8), %rax
    shrq $12, %rax
    movw g_vnet_io(%rip), %dx
    addw $VNET_QPFN, %dx
    outl %eax, %dx

    incl %ebx
    cmpl $2, %ebx
    jb .Lvq_loop

    leaq g_vnet_mac(%rip), %r12
    xorl %ebx, %ebx
.Lvmac_loop:
    movw g_vnet_io(%rip), %dx
    addw $(VNET_CONFIG), %dx
    addw %bx, %dx
    inb %dx, %al
    movb %al, (%r12,%rbx)
    incl %ebx
    cmpl $6, %ebx
    jb .Lvmac_loop

    movl $10, g_vnet_hdr(%rip)
    call vnet_post_rx

    movw g_vnet_io(%rip), %dx
    addw $VNET_STATUS, %dx
    movb $7, %al                       /* ACK|DRIVER|DRIVER_OK */
    outb %al, %dx
    xorl %edi, %edi
    call vnet_notify
    movb $1, g_vnet_ready(%rip)
    xorl %eax, %eax
    jmp .Lvinit_ret

.Lvinit_fail:
    movb $0, g_vnet_ready(%rip)
    movl $-1, %eax
.Lvinit_ret:
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    ret
.size vnet_init, .-vnet_init

/* EDI=queue, ESI=device queue size. */
.type vnet_qlayout, @function
vnet_qlayout:
    pushq %rbx
    pushq %r12
    movl %edi, %ebx
    leaq g_vnet_q_n(%rip), %r11
    movl %esi, (%r11,%rbx,4)

    movl %ebx, %eax
    imull $VNET_QMEM, %eax
    leaq g_vnet_q0_mem(%rip), %rdx
    addq %rax, %rdx
    movq %rdx, %r12
    movq %rdx, %rdi
    movl $(VNET_QMEM / 4), %ecx
    xorl %eax, %eax
    rep stosl

    leaq g_vnet_q_desc(%rip), %r11
    movq %r12, (%r11,%rbx,8)

    movl %esi, %eax
    shll $4, %eax
    leaq (%r12,%rax), %rcx
    leaq g_vnet_q_avail(%rip), %r11
    movq %rcx, (%r11,%rbx,8)
    movw $1, (%rcx)                    /* VRING_AVAIL_F_NO_INTERRUPT */

    movl %esi, %eax
    imull $18, %eax                    /* 16N + 2N */
    addl $6, %eax
    addl $4095, %eax
    andl $-4096, %eax
    leaq (%r12,%rax), %rcx
    leaq g_vnet_q_used(%rip), %r11
    movq %rcx, (%r11,%rbx,8)

    leaq g_vnet_q_aidx(%rip), %r11
    movl $0, (%r11,%rbx,4)
    leaq g_vnet_q_lused(%rip), %r11
    movl $0, (%r11,%rbx,4)
    popq %r12
    popq %rbx
    ret
.size vnet_qlayout, .-vnet_qlayout

/* EDI=queue. */
.type vnet_notify, @function
vnet_notify:
    movw g_vnet_io(%rip), %dx
    addw $VNET_QNOTIFY, %dx
    movw %di, %ax
    outw %ax, %dx
    ret
.size vnet_notify, .-vnet_notify

.type vnet_post_rx, @function
vnet_post_rx:
    movq g_vnet_q_desc(%rip), %rdx
    movq g_vnet_q_avail(%rip), %rcx
    leaq g_vnet_rx_buf(%rip), %rsi
    xorl %eax, %eax
.Lpost_rx_loop:
    movl %eax, %r8d
    shll $4, %r8d
    movq %rsi, (%rdx,%r8)
    movl $VNET_BUFSZ, 8(%rdx,%r8)
    movw $2, 12(%rdx,%r8)              /* VRING_DESC_F_WRITE */
    movw $0, 14(%rdx,%r8)
    movw %ax, 4(%rcx,%rax,2)
    addq $VNET_BUFSZ, %rsi
    incl %eax
    cmpl $VNET_RXK, %eax
    jb .Lpost_rx_loop
    mfence
    movw %ax, 2(%rcx)
    movl %eax, g_vnet_q_aidx(%rip)
    ret
.size vnet_post_rx, .-vnet_post_rx

.type vnet_link, @function
vnet_link:
    cmpb $0, g_vnet_ready(%rip)
    je .Lvlink_no
    testl $(1 << 16), g_vnet_features(%rip)
    jz .Lvlink_yes
    movw g_vnet_io(%rip), %dx
    addw $(VNET_CONFIG + 6), %dx
    inw %dx, %ax
    testb $1, %al
    jz .Lvlink_no
.Lvlink_yes:
    movl $1, %eax
    ret
.Lvlink_no:
    xorl %eax, %eax
    ret
.size vnet_link, .-vnet_link

/* RDI=raw Ethernet frame, ESI=len. One outstanding TX descriptor. */
.type vnet_send, @function
vnet_send:
    pushq %rbx
    pushq %r12
    pushq %r13
    movq %rdi, %r12
    movl %esi, %r13d
    leal -1(%r13), %eax
    cmpl $1513, %eax
    ja .Lvsend_bad
    cmpb $0, g_vnet_ready(%rip)
    je .Lvsend_bad

    call vnet_tx_reclaim
    cmpb $0, g_vnet_tx_busy(%rip)
    jne .Lvsend_bad

    leaq g_vnet_tx_buf(%rip), %rdi
    movl g_vnet_hdr(%rip), %ecx
    xorl %eax, %eax
    rep stosb
    movq %r12, %rsi
    movl %r13d, %ecx
    rep movsb
    cmpl $60, %r13d
    jae .Lvsend_padded
    movl $60, %ecx
    subl %r13d, %ecx
    xorl %eax, %eax
    rep stosb
    movl $60, %r13d
.Lvsend_padded:

    movq g_vnet_q_desc+8(%rip), %rdx
    leaq g_vnet_tx_buf(%rip), %rax
    movq %rax, 0(%rdx)
    movl g_vnet_hdr(%rip), %eax
    addl %r13d, %eax
    movl %eax, 8(%rdx)
    movw $0, 12(%rdx)
    movw $0, 14(%rdx)

    movq g_vnet_q_avail+8(%rip), %rcx
    movl g_vnet_q_aidx+4(%rip), %eax
    movl g_vnet_q_n+4(%rip), %r9d
    decl %r9d
    movl %eax, %edx
    andl %r9d, %edx
    movw $0, 4(%rcx,%rdx,2)
    mfence
    incl %eax
    movl %eax, g_vnet_q_aidx+4(%rip)
    movw %ax, 2(%rcx)
    mfence
    movb $1, g_vnet_tx_busy(%rip)
    movl $1, %edi
    call vnet_notify
    xorl %eax, %eax
    jmp .Lvsend_ret
.Lvsend_bad:
    movl $-1, %eax
.Lvsend_ret:
    popq %r13
    popq %r12
    popq %rbx
    ret
.size vnet_send, .-vnet_send

.type vnet_tx_reclaim, @function
vnet_tx_reclaim:
    cmpb $0, g_vnet_tx_busy(%rip)
    je .Ltxr_ret
    movq g_vnet_q_used+8(%rip), %r9
    movzwl 2(%r9), %eax
    movl g_vnet_q_lused+4(%rip), %ecx
    andl $0xFFFF, %ecx
    cmpl %ecx, %eax
    je .Ltxr_ret
    movl %eax, g_vnet_q_lused+4(%rip)
    movb $0, g_vnet_tx_busy(%rip)
.Ltxr_ret:
    ret
.size vnet_tx_reclaim, .-vnet_tx_reclaim

/* RDI=destination buffer, ESI=max; EAX=frame length or 0. */
.type vnet_recv, @function
vnet_recv:
    pushq %rbx
    pushq %r12
    pushq %r13
    movq %rdi, %r12
    movl %esi, %r13d
    cmpb $0, g_vnet_ready(%rip)
    je .Lvrecv_none

    movq g_vnet_q_used(%rip), %r9
    movzwl 2(%r9), %eax
    movl g_vnet_q_lused(%rip), %ecx
    andl $0xFFFF, %ecx
    cmpl %ecx, %eax
    je .Lvrecv_none

    movl g_vnet_q_n(%rip), %edx
    decl %edx
    andl %ecx, %edx
    movl 4(%r9,%rdx,8), %r8d           /* descriptor id */
    movl 8(%r9,%rdx,8), %r10d          /* bytes written */
    incl %ecx
    andl $0xFFFF, %ecx
    movl %ecx, g_vnet_q_lused(%rip)

    cmpl $VNET_RXK, %r8d
    jae .Lvrepost_only
    movl g_vnet_hdr(%rip), %eax
    cmpl %eax, %r10d
    jbe .Lvrepost_only
    subl %eax, %r10d
    movl %r8d, %edx
    imull $VNET_BUFSZ, %edx
    leaq g_vnet_rx_buf(%rip), %rsi
    addq %rdx, %rsi
    addq %rax, %rsi
    cmpl %r13d, %r10d
    jbe .Lvrecv_len_ok
    movl %r13d, %r10d
.Lvrecv_len_ok:
    movq %r12, %rdi
    movl %r10d, %ecx
    rep movsb
    movl %r10d, %ebx
    jmp .Lvrepost

.Lvrepost_only:
    xorl %ebx, %ebx
.Lvrepost:
    movq g_vnet_q_avail(%rip), %rcx
    movl g_vnet_q_aidx(%rip), %eax
    movl g_vnet_q_n(%rip), %edx
    decl %edx
    andl %eax, %edx
    movw %r8w, 4(%rcx,%rdx,2)
    mfence
    incl %eax
    movl %eax, g_vnet_q_aidx(%rip)
    movw %ax, 2(%rcx)
    mfence
    xorl %edi, %edi
    call vnet_notify
    movl %ebx, %eax
    jmp .Lvrecv_ret

.Lvrecv_none:
    xorl %eax, %eax
.Lvrecv_ret:
    popq %r13
    popq %r12
    popq %rbx
    ret
.size vnet_recv, .-vnet_recv


/* llm.asm/shared/net ABI adapter. The upstream ARP/IPv4/UDP/DHCP objects are
 * linked unchanged in alpha.3.8 and expect nic_send/nic_recv/nic_mac. */
.global nic_send
.type nic_send, @function
nic_send:
    jmp vnet_send
.size nic_send, .-nic_send

.global nic_recv
.type nic_recv, @function
nic_recv:
    jmp vnet_recv
.size nic_recv, .-nic_recv

.global nic_mac
.set nic_mac, g_vnet_mac


.section .rodata,"a"
msg_nic_ready:       .asciz "nic.virtio=ready"
msg_nic_mac:         .asciz " mac="
msg_link_up:         .asciz "nic.link=up\r\n"
msg_link_down:       .asciz "nic.link=down\r\n"
msg_nic_unavailable: .asciz "network=unavailable:no-virtio-net-legacy\r\n"
msg_send_fail:       .asciz "crn.join=send-failed\r\n"
msg_join_hello:      .asciz "crn.join.hello=sent nonce="
msg_join_accepted:   .asciz "crn.join.accepted node="
msg_peer_mac:        .asciz " peer.mac="
msg_join_timeout:    .asciz "crn.join=timeout\r\n"
msg_network_ready:   .asciz "NETWORK_READY\r\n"
msg_crlf_net:        .asciz "\r\n"

.section .bss,"aw",@nobits
.align 4096
g_vnet_q0_mem:       .skip VNET_QMEM
g_vnet_q1_mem:       .skip VNET_QMEM
.align 16
g_vnet_rx_buf:       .skip (VNET_RXK * VNET_BUFSZ)
g_vnet_tx_buf:       .skip VNET_BUFSZ
.align 16
g_vnet_q_desc:       .skip 16
g_vnet_q_avail:      .skip 16
g_vnet_q_used:       .skip 16
g_vnet_q_n:          .skip 8
g_vnet_q_aidx:       .skip 8
g_vnet_q_lused:      .skip 8
g_vnet_features:     .skip 4
g_vnet_hdr:          .skip 4
g_vnet_io:           .skip 2
g_vnet_ready:        .skip 1
g_vnet_tx_busy:      .skip 1
.align 8
.global g_vnet_mac
g_vnet_mac:          .skip 8
g_crn_nonce:         .skip 8
g_crn_node_id:       .skip 8
.align 16
g_crn_tx_frame:      .skip 64
g_crn_rx_frame:      .skip 1600
