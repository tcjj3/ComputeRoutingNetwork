/*
 * CRN minimal x86-64 UEFI -> ELF64 loader.
 *
 * Derived at the control-flow/ABI level from llm.asm:
 *   02-baremetal-os/uefi_loader.asm
 *   02-baremetal-os/uefi_handoff.inc
 * pinned at 80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5 (MIT).
 *
 * Deliberately removed from the upstream loader:
 *   model chunks, cmdline parsing, Multiboot synthesis, model RAM sizing.
 *
 * Retained substrate:
 *   LoadedImage -> SimpleFileSystem -> ELF64 PT_LOAD -> ACPI RSDP ->
 *   final GetMemoryMap/ExitBootServices retry -> jump 64-bit runtime entry.
 */

.include "crn_bootinfo_gas.inc"

.set ST_CON_OUT_HANDLE,       56
.set ST_CON_OUT,              64
.set ST_BOOTSERVICES,         96
.set ST_NUM_TABLES,           104
.set ST_CONFIG_TABLE,         112

.set BS_ALLOCATE_PAGES,       40
.set BS_GET_MEMORY_MAP,       56
.set BS_ALLOCATE_POOL,        64
.set BS_HANDLE_PROTOCOL,      152
.set BS_EXIT_BOOT_SERVICES,   232
.set BS_SET_WATCHDOG,         256
.set BS_LOCATE_PROTOCOL,      320
.set CON_OUT_OUTPUT_STRING,    8

.set LI_DEVICE_HANDLE,        24
.set SFS_OPEN_VOLUME,         8
.set FILE_OPEN,               8
.set FILE_CLOSE,              16
.set FILE_READ,               32
.set FILE_GET_POSITION,       48
.set FILE_SET_POSITION,       56

.set ALLOC_MAX_ADDRESS,       1
.set ALLOC_ADDRESS,           2
.set EFI_LOADER_DATA,         2
.set EFI_FILE_MODE_READ,      1
.set EFI_LOAD_ERROR,          0x8000000000000001
.set EFI_BUFFER_TOO_SMALL,    0x8000000000000005

.set CRN_HANDOFF_PAGES,       1           /* BootInfo only; mmap is dynamic */
.set TRAMP_BASE,             0x00008000  /* llm.asm SMP trampoline page */
.set CRN_MMAP_SLACK,          16384       /* upstream uses 16 KiB growth slack */
.set KERNEL_MAX_FILE,         (16 * 1024 * 1024)
.set KERNEL_MIN_PADDR,        0x04000000  /* dedicated CRN runtime window */
.set KERNEL_MAX_PADDR,        0x08000000  /* 64 MiB maximum linked span */

.set COM1,                    0x3F8
.set COM1_IER,                COM1 + 1
.set COM1_FCR,                COM1 + 2
.set COM1_LCR,                COM1 + 3
.set COM1_MCR,                COM1 + 4
.set COM1_LSR,                COM1 + 5

.macro EFI_CHECK message
    testq %rax, %rax
    jns .Lefi_ok\@
    movq %rax, g_last_status(%rip)
    leaq \message(%rip), %rsi
    jmp die
.Lefi_ok\@:
.endm

.section .text,"ax"
.code64
.global efi_main
.type efi_main,@function
efi_main:
    /* Microsoft x64 UEFI ABI: RCX=image handle, RDX=system table. */
    pushq %rbx
    pushq %rbp
    pushq %rsi
    pushq %rdi
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    subq $0x58, %rsp
    movq %rsp, g_saved_rsp(%rip)

    movq %rcx, g_image(%rip)
    movq %rdx, g_st(%rip)
    movq ST_CON_OUT(%rdx), %rax
    movq %rax, g_con_out(%rip)
    movq ST_BOOTSERVICES(%rdx), %rax
    movq %rax, g_bs(%rip)

    call serial_init
    leaq msg_banner(%rip), %rsi
    call serial_write_cstr
    leaq msg16_loader_start(%rip), %rdi
    call uefi_puts16

    /* Do not call SetWatchdogTimer on the real-hardware probe path.
     * Some laptop firmware implementations can block inside this service.
     * The CRN diagnostic runtime reaches SELF_READY in seconds, so leaving
     * the firmware watchdog untouched is safer than making it a boot gate. */
    leaq msg16_watchdog_skipped(%rip), %rdi
    call uefi_puts16

    /* Resolve the boot volume: LoadedImage.DeviceHandle -> SFS -> root. */
    leaq msg16_loaded_image_begin(%rip), %rdi
    call uefi_puts16
    movq g_image(%rip), %rcx
    leaq guid_loaded_image(%rip), %rdx
    leaq g_loaded_image(%rip), %r8
    movq g_bs(%rip), %rax
    call *BS_HANDLE_PROTOCOL(%rax)
    EFI_CHECK msg_err_loaded_image
    leaq msg16_loaded_image_ok(%rip), %rdi
    call uefi_puts16

    leaq msg16_sfs_begin(%rip), %rdi
    call uefi_puts16
    movq g_loaded_image(%rip), %rax
    movq LI_DEVICE_HANDLE(%rax), %rcx
    leaq guid_sfs(%rip), %rdx
    leaq g_sfs(%rip), %r8
    movq g_bs(%rip), %rax
    call *BS_HANDLE_PROTOCOL(%rax)
    EFI_CHECK msg_err_sfs
    leaq msg16_sfs_ok(%rip), %rdi
    call uefi_puts16

    leaq msg16_volume_begin(%rip), %rdi
    call uefi_puts16
    movq g_sfs(%rip), %rcx
    leaq g_root(%rip), %rdx
    call *SFS_OPEN_VOLUME(%rcx)
    EFI_CHECK msg_err_volume
    leaq msg16_volume_ok(%rip), %rdi
    call uefi_puts16

    leaq msg16_acpi_begin(%rip), %rdi
    call uefi_puts16
    /* ACPI config-table pointers are accepted only after RSDP checksum
     * validation, mirroring llm.asm/baremetal/discovery.inc. */
    leaq guid_acpi20(%rip), %rdi
    call find_config_table
    movq %rax, %rdi
    call validate_rsdp
    testq %rax, %rax
    jnz .Lhave_rsdp
    leaq guid_acpi10(%rip), %rdi
    call find_config_table
    movq %rax, %rdi
    call validate_rsdp
.Lhave_rsdp:
    movq %rax, g_rsdp(%rip)
    leaq msg16_acpi_ok(%rip), %rdi
    call uefi_puts16

    leaq msg16_handoff_alloc_begin(%rip), %rdi
    call uefi_puts16
    /* BootInfo itself stays below 1 GiB so the runtime can consume it after
     * switching to the compact private bootstrap page tables. */
    movq $0x3fffffff, g_handoff(%rip)
    movl $ALLOC_MAX_ADDRESS, %ecx
    movl $EFI_LOADER_DATA, %edx
    movl $CRN_HANDOFF_PAGES, %r8d
    leaq g_handoff(%rip), %r9
    movq g_bs(%rip), %rax
    call *BS_ALLOCATE_PAGES(%rax)
    EFI_CHECK msg_err_handoff
    leaq msg16_handoff_alloc_ok(%rip), %rdi
    call uefi_puts16

    movq g_handoff(%rip), %rdi
    movl $(CRN_HANDOFF_PAGES * 4096 / 8), %ecx
    xorl %eax, %eax
    rep stosq

    leaq msg16_tramp_begin(%rip), %rdi
    call uefi_puts16
    /* Reserve the conventional llm.asm SMP trampoline page when firmware
     * permits it. Upstream treats failure as non-fatal because low memory may
     * be BootServices-owned and become writable after ExitBootServices. */
    movq $TRAMP_BASE, g_tmp_addr(%rip)
    movl $ALLOC_ADDRESS, %ecx
    movl $EFI_LOADER_DATA, %edx
    movl $1, %r8d
    leaq g_tmp_addr(%rip), %r9
    movq g_bs(%rip), %rax
    call *BS_ALLOCATE_PAGES(%rax)
    testq %rax, %rax
    jns .Ltramp_reserved
    leaq msg_warn_tramp(%rip), %rsi
    call serial_write_cstr
.Ltramp_reserved:
    leaq msg16_tramp_done(%rip), %rdi
    call uefi_puts16

    movq g_handoff(%rip), %rdi
    movabsq $CRN_BOOTINFO_MAGIC, %rax
    movq %rax, CRN_BI_MAGIC(%rdi)
    movl $CRN_BOOTINFO_VERSION, CRN_BI_VERSION(%rdi)
    movl $CRN_BI_SIZEOF, CRN_BI_STRUCT_SIZE(%rdi)
    movq $CRN_BOOT_FLAG_UEFI, %rax
    movq g_rsdp(%rip), %rdx
    testq %rdx, %rdx
    jz .Lno_rsdp_flag
    orq $CRN_BOOT_FLAG_ACPI_RSDP, %rax
    movq %rdx, CRN_BI_RSDP(%rdi)
.Lno_rsdp_flag:
    movq %rax, CRN_BI_FLAGS(%rdi)

    /* GOP is optional; a valid framebuffer is captured into BootInfo. */
    leaq msg16_gop_begin(%rip), %rdi
    call uefi_puts16
    call capture_gop
    leaq msg16_gop_done(%rip), %rdi
    call uefi_puts16

    leaq msg16_kernel_begin(%rip), %rdi
    call uefi_puts16
    call load_kernel

    leaq msg_loaded(%rip), %rsi
    call serial_write_cstr
    leaq msg16_runtime_loaded(%rip), %rdi
    call uefi_puts16
    leaq msg_exit(%rip), %rsi
    call serial_write_cstr
    leaq msg16_handoff(%rip), %rdi
    call uefi_puts16

    /* Dynamic memory-map buffer: if GetMemoryMap reports BUFFER_TOO_SMALL,
     * grow below 1 GiB and retry. A successful GetMemoryMap is followed by
     * ExitBootServices with no intervening firmware call. */
    movl $8, %r12d
.Lebs_retry:
    call get_final_mmap
    movabsq $EFI_BUFFER_TOO_SMALL, %rcx
    cmpq %rcx, %rax
    je .Lgrow_mmap
    testq %rax, %rax
    js .Lmmap_fatal

    movq g_image(%rip), %rcx
    movq g_mmap_key(%rip), %rdx
    movq g_bs(%rip), %rax
    call *BS_EXIT_BOOT_SERVICES(%rax)
    testq %rax, %rax
    jz .Lebs_ok
    decl %r12d
    jnz .Lebs_retry
    movq %rax, g_last_status(%rip)
    leaq msg_err_ebs(%rip), %rsi
    jmp die_no_firmware

.Lgrow_mmap:
    call grow_mmap_buffer
    testq %rax, %rax
    js .Lmmap_fatal
    jmp .Lebs_retry

.Lmmap_fatal:
    movq %rax, g_last_status(%rip)
    leaq msg_err_mmap(%rip), %rsi
    jmp die

.Lebs_ok:
    cli
    movq g_handoff(%rip), %rdi
    movq g_kentry(%rip), %rax
    jmp *%rax
.size efi_main,.-efi_main

/* ------------------------------------------------------------------------- */
/* ELF64 runtime loader — same two-pass PT_LOAD strategy as llm.asm upstream.
 * CRN deliberately links the separate runtime into 64..128 MiB rather than
 * upstream's 1 MiB monolithic-kernel address.  Real laptop firmware commonly
 * fragments low memory around 1 MiB; a tiny runtime growth must not turn into
 * an AllocateAddress collision. */
/* ------------------------------------------------------------------------- */
.type load_kernel,@function
load_kernel:
    pushq %rbx
    pushq %rsi
    pushq %rdi
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    subq $0x20, %rsp

    leaq msg16_kernel_open_begin(%rip), %rdi
    call uefi_puts16
    leaq path_kernel(%rip), %rdi
    call open_file
    testq %rax, %rax
    jnz .Lk_open
    leaq msg_err_kernel_open(%rip), %rsi
    jmp die
.Lk_open:
    movq %rax, %r12
    leaq msg16_kernel_open_ok(%rip), %rdi
    call uefi_puts16
    leaq msg16_kernel_size_begin(%rip), %rdi
    call uefi_puts16
    movq %r12, %rdi
    call file_size
    movq %rax, %r13
    leaq msg16_kernel_size_ok(%rip), %rdi
    call uefi_puts16
    cmpq $64, %r13
    jb .Lk_bad
    cmpq $KERNEL_MAX_FILE, %r13
    ja .Lk_bad

    leaq msg16_kernel_pool_begin(%rip), %rdi
    call uefi_puts16
    movl $EFI_LOADER_DATA, %ecx
    movq %r13, %rdx
    leaq g_kbuf(%rip), %r8
    movq g_bs(%rip), %rax
    call *BS_ALLOCATE_POOL(%rax)
    EFI_CHECK msg_err_oom
    leaq msg16_kernel_pool_ok(%rip), %rdi
    call uefi_puts16

    leaq msg16_kernel_read_begin(%rip), %rdi
    call uefi_puts16
    movq %r12, %rdi
    movq g_kbuf(%rip), %rsi
    movq %r13, %rdx
    call file_read_exact
    testq %rax, %rax
    js .Lk_read_bad
    leaq msg16_kernel_read_ok(%rip), %rdi
    call uefi_puts16

    movq %r12, %rcx
    call *FILE_CLOSE(%r12)

    movq g_kbuf(%rip), %rsi
    cmpl $0x464c457f, (%rsi)
    jne .Lk_bad
    cmpb $2, 4(%rsi)                  /* ELFCLASS64 */
    jne .Lk_bad
    cmpb $1, 5(%rsi)                  /* little endian */
    jne .Lk_bad
    cmpw $2, 16(%rsi)                 /* ET_EXEC */
    jne .Lk_bad
    cmpw $0x3e, 18(%rsi)              /* EM_X86_64 */
    jne .Lk_bad

    movzwq 54(%rsi), %rax             /* e_phentsize */
    cmpq $56, %rax
    jb .Lk_bad
    movq %rax, g_phentsize(%rip)
    movzwq 56(%rsi), %rax             /* e_phnum */
    testq %rax, %rax
    jz .Lk_bad
    movq %rax, g_phnum(%rip)
    imulq g_phentsize(%rip), %rax
    addq 32(%rsi), %rax               /* phoff + n*entsize */
    jc .Lk_bad
    cmpq %r13, %rax
    ja .Lk_bad

    movq $-1, %r14                    /* min physical address */
    xorl %r15d, %r15d                 /* max paddr + memsz */
    movq 32(%rsi), %rbx
    addq %rsi, %rbx
    movq g_phnum(%rip), %rdi
.Lp1:
    cmpl $1, (%rbx)                   /* PT_LOAD */
    jne .Lp1_next
    movq 40(%rbx), %rax               /* memsz */
    testq %rax, %rax
    jz .Lp1_next
    movq 32(%rbx), %rcx               /* filesz */
    cmpq %rax, %rcx
    ja .Lk_bad
    movq 8(%rbx), %rdx                /* offset */
    addq %rcx, %rdx
    jc .Lk_bad
    cmpq %r13, %rdx
    ja .Lk_bad
    movq 24(%rbx), %rdx               /* paddr */
    cmpq %r14, %rdx
    jae .Lp1_min_done
    movq %rdx, %r14
.Lp1_min_done:
    addq %rax, %rdx
    jc .Lk_bad
    cmpq %r15, %rdx
    jbe .Lp1_next
    movq %rdx, %r15
.Lp1_next:
    addq g_phentsize(%rip), %rbx
    decq %rdi
    jnz .Lp1

    testq %r15, %r15
    jz .Lk_bad
    andq $-4096, %r14
    addq $4095, %r15
    andq $-4096, %r15
    cmpq $KERNEL_MIN_PADDR, %r14
    jb .Lk_bad
    cmpq $KERNEL_MAX_PADDR, %r15
    ja .Lk_bad

    leaq msg16_kernel_map_begin(%rip), %rdi
    call uefi_puts16
    movq %r14, g_tmp_addr(%rip)
    movl $ALLOC_ADDRESS, %ecx
    movl $EFI_LOADER_DATA, %edx
    movq %r15, %r8
    subq %r14, %r8
    shrq $12, %r8
    leaq g_tmp_addr(%rip), %r9
    movq g_bs(%rip), %rax
    call *BS_ALLOCATE_PAGES(%rax)
    EFI_CHECK msg_err_kernel_range
    leaq msg16_kernel_map_ok(%rip), %rdi
    call uefi_puts16

    /* Zero full PT_LOAD physical span so .bss is deterministic. */
    movq %r14, %rdi
    movq %r15, %rcx
    subq %r14, %rcx
    shrq $3, %rcx
    xorl %eax, %eax
    rep stosq

    /* Copy all file-backed PT_LOAD bytes. */
    movq g_kbuf(%rip), %rsi
    movq 32(%rsi), %rbx
    addq %rsi, %rbx
    movq g_phnum(%rip), %r12
.Lp2:
    cmpl $1, (%rbx)
    jne .Lp2_next
    movq 32(%rbx), %rcx
    testq %rcx, %rcx
    jz .Lp2_next
    movq 24(%rbx), %rdi
    pushq %rsi
    addq 8(%rbx), %rsi
    rep movsb
    popq %rsi
.Lp2_next:
    addq g_phentsize(%rip), %rbx
    decq %r12
    jnz .Lp2

    /* Find CRNUEFI1 discovery header in the loaded image's first 8 KiB. */
    movq %r14, %rbx
    leaq 8168(%r14), %rdx
    cmpq %r15, %rdx
    jb .Lscan_limit_ok
    leaq -24(%r15), %rdx
.Lscan_limit_ok:
    movabsq $CRN_UEFI_KHDR_MAGIC, %rax
.Lhscan:
    cmpq %rdx, %rbx
    ja .Lk_no_hdr
    cmpq %rax, (%rbx)
    je .Lhfound
    addq $4, %rbx
    jmp .Lhscan
.Lhfound:
    cmpl $CRN_UEFI_KHDR_VERSION, 16(%rbx)
    jne .Lk_no_hdr
    movq 8(%rbx), %rax
    cmpq %r14, %rax
    jb .Lk_no_hdr
    cmpq %r15, %rax
    jae .Lk_no_hdr
    movq %rax, g_kentry(%rip)

    addq $0x20, %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rdi
    popq %rsi
    popq %rbx
    ret

.Lk_read_bad:
    leaq msg_err_kernel_read(%rip), %rsi
    jmp die
.Lk_bad:
    leaq msg_err_kernel_bad(%rip), %rsi
    jmp die
.Lk_no_hdr:
    leaq msg_err_kernel_hdr(%rip), %rsi
    jmp die
.size load_kernel,.-load_kernel

/* ------------------------------------------------------------------------- */
/* Dynamic final UEFI memory map.                                             */
/* ------------------------------------------------------------------------- */
.type get_final_mmap,@function
get_final_mmap:
    subq $0x38, %rsp
    movq g_map_capacity(%rip), %rax
    movq %rax, g_mmap_size(%rip)
    leaq g_mmap_size(%rip), %rcx
    movq g_map_ptr(%rip), %rdx
    leaq g_mmap_key(%rip), %r8
    leaq g_desc_size(%rip), %r9
    leaq g_desc_ver(%rip), %rax
    movq %rax, 0x20(%rsp)
    movq g_bs(%rip), %rax
    call *BS_GET_MEMORY_MAP(%rax)
    testq %rax, %rax
    js .Lmmap_ret
    cmpq $40, g_desc_size(%rip)
    jb .Lmmap_bad

    movq g_handoff(%rip), %rdi
    movq g_map_ptr(%rip), %rdx
    movq %rdx, CRN_BI_UEFI_MMAP_PTR(%rdi)
    movq g_mmap_size(%rip), %rdx
    movq %rdx, CRN_BI_UEFI_MMAP_SIZE(%rdi)
    movq g_desc_size(%rip), %rdx
    movq %rdx, CRN_BI_UEFI_DESC_SIZE(%rdi)
    movl g_desc_ver(%rip), %edx
    movl %edx, CRN_BI_UEFI_DESC_VERSION(%rdi)
    xorl %eax, %eax
    jmp .Lmmap_ret
.Lmmap_bad:
    movabsq $EFI_LOAD_ERROR, %rax
.Lmmap_ret:
    addq $0x38, %rsp
    ret
.size get_final_mmap,.-get_final_mmap

/* g_mmap_size contains the required size from EFI_BUFFER_TOO_SMALL. */
.type grow_mmap_buffer,@function
grow_mmap_buffer:
    /* Direct UEFI call from an internal helper: align stack and provide the
     * Microsoft x64 32-byte home space explicitly. */
    pushq %rbp
    movq %rsp, %rbp
    subq $0x20, %rsp
    movq g_mmap_size(%rip), %rax
    addq $(CRN_MMAP_SLACK + 4095), %rax
    jc .Lgrow_fail
    andq $-4096, %rax
    movq %rax, g_map_capacity(%rip)
    movq %rax, %r8
    shrq $12, %r8
    movq $0x3fffffff, g_map_ptr(%rip)
    movl $ALLOC_MAX_ADDRESS, %ecx
    movl $EFI_LOADER_DATA, %edx
    leaq g_map_ptr(%rip), %r9
    movq g_bs(%rip), %rax
    call *BS_ALLOCATE_PAGES(%rax)
    jmp .Lgrow_return
.Lgrow_fail:
    movabsq $EFI_LOAD_ERROR, %rax
.Lgrow_return:
    addq $0x20, %rsp
    popq %rbp
    ret
.size grow_mmap_buffer,.-grow_mmap_buffer

/* Validate the ACPI RSDP signature and checksums. RDI=RSDP, RAX=RSDP or 0. */
.type validate_rsdp,@function
validate_rsdp:
    testq %rdi, %rdi
    jz .Lrsdp_bad
    movabsq $0x2052545020445352, %rax      /* "RSD PTR " */
    cmpq %rax, (%rdi)
    jne .Lrsdp_bad
    movq %rdi, %rsi
    movl $20, %ecx
    call sum8
    testb %al, %al
    jnz .Lrsdp_bad
    cmpb $2, 15(%rsi)
    jb .Lrsdp_ok
    movl 20(%rsi), %ecx
    cmpl $36, %ecx
    jb .Lrsdp_bad
    cmpl $4096, %ecx
    ja .Lrsdp_bad
    movq %rsi, %rdi
    call sum8
    testb %al, %al
    jnz .Lrsdp_bad
.Lrsdp_ok:
    movq %rsi, %rax
    ret
.Lrsdp_bad:
    xorl %eax, %eax
    ret
.size validate_rsdp,.-validate_rsdp

/* RDI=buffer, ECX=len -> AL=sum modulo 256. */
.type sum8,@function
sum8:
    xorl %eax, %eax
.Lsum8_loop:
    addb (%rdi), %al
    incq %rdi
    decl %ecx
    jnz .Lsum8_loop
    ret
.size sum8,.-sum8

/* Optional GOP capture.
 *
 * Real-hardware note (T58/GA106M): this firmware blocks indefinitely inside
 * BootServices->LocateProtocol() for GOP even though the active console is
 * already backed by a working GOP device.  The only framebuffer we need is
 * the one driving ConsoleOut, so resolve GOP narrowly through
 * ConsoleOutHandle + HandleProtocol.  HandleProtocol has already been proven
 * on this firmware for LoadedImage and SimpleFileSystem.  If ConsoleOutHandle
 * does not expose GOP, continue without framebuffer diagnostics; never fall
 * back to the hanging global LocateProtocol path.
 */
.type capture_gop,@function
capture_gop:
    /* Internal helpers are entered with RSP%16==8.  Realign once here so
     * nested helper calls observe the SysV call-site rule, and reserve the
     * Microsoft x64 32-byte home space around direct UEFI calls below. */
    pushq %rbp
    movq %rsp, %rbp

    leaq msg16_gop_handle_begin(%rip), %rdi
    call uefi_puts16

    movq g_st(%rip), %rax
    movq ST_CON_OUT_HANDLE(%rax), %rcx
    testq %rcx, %rcx
    jz .Lgop_none_visible

    leaq guid_gop(%rip), %rdx
    leaq g_gop(%rip), %r8
    movq g_bs(%rip), %rax
    subq $0x20, %rsp
    call *BS_HANDLE_PROTOCOL(%rax)
    addq $0x20, %rsp
    testq %rax, %rax
    js .Lgop_none_visible

    leaq msg16_gop_handle_ok(%rip), %rdi
    call uefi_puts16
    leaq msg16_gop_mode_begin(%rip), %rdi
    call uefi_puts16

    movq g_gop(%rip), %rax
    testq %rax, %rax
    jz .Lgop_none_visible
    movq 24(%rax), %rax                  /* EFI_GRAPHICS_OUTPUT_PROTOCOL_MODE* */
    testq %rax, %rax
    jz .Lgop_none_visible
    movq 8(%rax), %rcx                   /* Mode->Info */
    testq %rcx, %rcx
    jz .Lgop_none_visible
    movq 24(%rax), %r8                   /* FrameBufferBase */
    movq 32(%rax), %r9                   /* FrameBufferSize */
    testq %r8, %r8
    jz .Lgop_none_visible
    testq %r9, %r9
    jz .Lgop_none_visible
    movl 4(%rcx), %r10d                  /* width */
    movl 8(%rcx), %r11d                  /* height */
    movl 32(%rcx), %edx                  /* pixels per scan line */
    testl %r10d, %r10d
    jz .Lgop_none_visible
    testl %r11d, %r11d
    jz .Lgop_none_visible
    cmpl %r10d, %edx
    jb .Lgop_none_visible
    movl 12(%rcx), %eax                  /* EFI_GRAPHICS_PIXEL_FORMAT */
    cmpl $0, %eax
    je .Lgop_rgb
    cmpl $1, %eax
    je .Lgop_bgr
    cmpl $2, %eax
    je .Lgop_bitmask
    jmp .Lgop_none_visible               /* PixelBltOnly / unknown */
.Lgop_rgb:
    movl $CRN_FB_FORMAT_RGB, %eax
    jmp .Lgop_store
.Lgop_bgr:
    movl $CRN_FB_FORMAT_BGR, %eax
    jmp .Lgop_store
.Lgop_bitmask:
    movl $CRN_FB_FORMAT_BITMASK, %eax
.Lgop_store:
    movq g_handoff(%rip), %rdi
    movq %r8, CRN_BI_FRAMEBUFFER + CRN_FB_BASE(%rdi)
    movq %r9, CRN_BI_FRAMEBUFFER + CRN_FB_SIZE(%rdi)
    movl %r10d, CRN_BI_FRAMEBUFFER + CRN_FB_WIDTH(%rdi)
    movl %r11d, CRN_BI_FRAMEBUFFER + CRN_FB_HEIGHT(%rdi)
    movl %edx, CRN_BI_FRAMEBUFFER + CRN_FB_PIXELS_PER_SCANLINE(%rdi)
    movl %eax, CRN_BI_FRAMEBUFFER + CRN_FB_FORMAT(%rdi)
    orq $CRN_BOOT_FLAG_FRAMEBUFFER, CRN_BI_FLAGS(%rdi)
    leaq msg16_gop_mode_ok(%rip), %rdi
    call uefi_puts16
    jmp .Lgop_return

.Lgop_none_visible:
    leaq msg16_gop_unavailable(%rip), %rdi
    call uefi_puts16
.Lgop_return:
    popq %rbp
    ret
.size capture_gop,.-capture_gop

/* ------------------------------------------------------------------------- */
/* UEFI protocol helpers adapted from the pinned upstream loader.             */
/* ------------------------------------------------------------------------- */
.type find_config_table,@function
find_config_table:
    movq g_st(%rip), %rdx
    movq ST_NUM_TABLES(%rdx), %r8
    movq ST_CONFIG_TABLE(%rdx), %r9
    movq (%rdi), %r10
    movq 8(%rdi), %r11
.Lct_loop:
    testq %r8, %r8
    jz .Lct_none
    cmpq (%r9), %r10
    jne .Lct_next
    cmpq 8(%r9), %r11
    jne .Lct_next
    movq 16(%r9), %rax
    ret
.Lct_next:
    addq $24, %r9
    decq %r8
    jmp .Lct_loop
.Lct_none:
    xorl %eax, %eax
    ret
.size find_config_table,.-find_config_table

/* RDI=UCS-2 path -> RAX=file protocol pointer or 0. */
.type open_file,@function
open_file:
    subq $0x38, %rsp
    movq %rdi, %r8
    movq g_root(%rip), %rcx
    leaq g_tmp_handle(%rip), %rdx
    movl $EFI_FILE_MODE_READ, %r9d
    movq $0, 0x20(%rsp)
    call *FILE_OPEN(%rcx)
    testq %rax, %rax
    js .Lopen_fail
    movq g_tmp_handle(%rip), %rax
    jmp .Lopen_ret
.Lopen_fail:
    xorl %eax, %eax
.Lopen_ret:
    addq $0x38, %rsp
    ret
.size open_file,.-open_file

/* RDI=file -> RAX=size, resets position to 0. */
.type file_size,@function
file_size:
    pushq %rbx
    subq $0x20, %rsp
    movq %rdi, %rbx
    movq %rbx, %rcx
    movq $-1, %rdx
    call *FILE_SET_POSITION(%rbx)
    movq %rbx, %rcx
    leaq g_tmp_u64(%rip), %rdx
    call *FILE_GET_POSITION(%rbx)
    movq %rbx, %rcx
    xorl %edx, %edx
    call *FILE_SET_POSITION(%rbx)
    movq g_tmp_u64(%rip), %rax
    addq $0x20, %rsp
    popq %rbx
    ret
.size file_size,.-file_size

/* RDI=file, RSI=buffer, RDX=exact size -> RAX=EFI status. */
.type file_read_exact,@function
file_read_exact:
    pushq %rbx
    pushq %r12
    subq $0x28, %rsp
    movq %rdi, %rbx
    movq %rdx, %r12
    movq %r12, g_tmp_u64(%rip)
    movq %rbx, %rcx
    leaq g_tmp_u64(%rip), %rdx
    movq %rsi, %r8
    call *FILE_READ(%rbx)
    testq %rax, %rax
    js .Lread_ret
    cmpq %r12, g_tmp_u64(%rip)
    je .Lread_ok
    movabsq $EFI_LOAD_ERROR, %rax
    jmp .Lread_ret
.Lread_ok:
    xorl %eax, %eax
.Lread_ret:
    addq $0x28, %rsp
    popq %r12
    popq %rbx
    ret
.size file_read_exact,.-file_read_exact

/* ------------------------------------------------------------------------- */
/* Direct COM1 diagnostics; adapted from llm.asm/02-baremetal-os/drivers.asm. */
/* ------------------------------------------------------------------------- */
.type serial_init,@function
serial_init:
    movl $0, g_serial_usable(%rip)
    movw $COM1_IER, %dx
    xorb %al, %al
    outb %al, %dx
    movw $COM1_LCR, %dx
    movb $0x80, %al
    outb %al, %dx
    movw $COM1, %dx
    movb $1, %al
    outb %al, %dx
    movw $COM1_IER, %dx
    xorb %al, %al
    outb %al, %dx
    movw $COM1_LCR, %dx
    movb $3, %al
    outb %al, %dx
    movw $COM1_FCR, %dx
    movb $0xC7, %al
    outb %al, %dx
    movw $COM1_MCR, %dx
    movb $3, %al
    outb %al, %dx

    /* Real laptops often have no legacy COM1. Never let an absent UART
     * become a boot dependency: probe THRE with a bounded loop and disable
     * serial silently when the port reads as absent/stuck. */
    pushq %rcx
    movl $4096, %ecx
    movw $COM1_LSR, %dx
.Lserial_probe:
    inb %dx, %al
    cmpb $0xff, %al
    je .Lserial_probe_done
    testb $0x20, %al
    jnz .Lserial_probe_ok
    decl %ecx
    jnz .Lserial_probe
    jmp .Lserial_probe_done
.Lserial_probe_ok:
    movl $1, g_serial_usable(%rip)
.Lserial_probe_done:
    popq %rcx
    ret
.size serial_init,.-serial_init

.type serial_putc,@function
serial_putc:
    cmpl $0, g_serial_usable(%rip)
    je .Lserial_drop
    movb %al, %r8b
    pushq %rcx
    movl $4096, %ecx
    movw $COM1_LSR, %dx
.Lserial_wait:
    inb %dx, %al
    testb $0x20, %al
    jnz .Lserial_send
    decl %ecx
    jnz .Lserial_wait
    movl $0, g_serial_usable(%rip)
    popq %rcx
    ret
.Lserial_send:
    movw $COM1, %dx
    movb %r8b, %al
    outb %al, %dx
    popq %rcx
.Lserial_drop:
    ret
.size serial_putc,.-serial_putc

/* RDI = UTF-16 string; best-effort firmware breadcrumb before EBS. */
.type uefi_puts16,@function
uefi_puts16:
    movq g_con_out(%rip), %rcx
    testq %rcx, %rcx
    jz .Luefi_puts_done
    movq %rdi, %rdx
    movq CON_OUT_OUTPUT_STRING(%rcx), %rax
    testq %rax, %rax
    jz .Luefi_puts_done
    subq $0x28, %rsp
    call *%rax
    addq $0x28, %rsp
.Luefi_puts_done:
    ret
.size uefi_puts16,.-uefi_puts16

/* RSI=NUL-terminated ASCII. */
.type serial_write_cstr,@function
serial_write_cstr:
.Lsw_loop:
    lodsb
    testb %al, %al
    jz .Lsw_done
    call serial_putc
    jmp .Lsw_loop
.Lsw_done:
    ret
.size serial_write_cstr,.-serial_write_cstr

die:
    movq %rsi, %rbx
    leaq msg16_loader_fatal(%rip), %rdi
    call uefi_puts16
    leaq msg_fatal(%rip), %rsi
    call serial_write_cstr
    movq %rbx, %rsi
    call serial_write_cstr
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
.Ldie_halt:
    cli
    hlt
    jmp .Ldie_halt

die_no_firmware:
    /* Never call UEFI ConOut after a successful ExitBootServices boundary. */
    movq %rsi, %rbx
    leaq msg_fatal(%rip), %rsi
    call serial_write_cstr
    movq %rbx, %rsi
    call serial_write_cstr
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
    jmp .Ldie_halt

.section .rodata,"a"
.align 8
guid_loaded_image:
    .long 0x5B1B31A1
    .short 0x9562, 0x11D2
    .byte 0x8E,0x3F,0x00,0xA0,0xC9,0x69,0x72,0x3B
guid_sfs:
    .long 0x964E5B22
    .short 0x6459, 0x11D2
    .byte 0x8E,0x39,0x00,0xA0,0xC9,0x69,0x72,0x3B
guid_acpi20:
    .long 0x8868E871
    .short 0xE4F1, 0x11D3
    .byte 0xBC,0x22,0x00,0x80,0xC7,0x3C,0x88,0x81
guid_acpi10:
    .long 0xEB9D2D30
    .short 0x2D88, 0x11D3
    .byte 0x9A,0x16,0x00,0x90,0x27,0x3F,0xC1,0x4D
guid_gop:
    .long 0x9042A9DE
    .short 0x23DC, 0x4A38
    .byte 0x96,0xFB,0x7A,0xDE,0xD0,0x80,0x51,0x6A

/* UCS-2: "\\CRN\\RUNTIME.ELF" */
path_kernel:
    .short 92,'C','R','N',92,'R','U','N','T','I','M','E','.','E','L','F',0

msg_banner:          .asciz "CRN UEFI loader alive\r\n"
.align 2
msg16_loader_start:   .short 'C','R','N',' ','l','o','a','d','e','r',' ','s','t','a','r','t',13,10,0
msg16_watchdog_skipped:.short 'w','a','t','c','h','d','o','g',' ','s','k','i','p','p','e','d',13,10,0
msg16_loaded_image_begin:.short 'L','o','a','d','e','d','I','m','a','g','e',' ','b','e','g','i','n',13,10,0
msg16_loaded_image_ok:   .short 'L','o','a','d','e','d','I','m','a','g','e',' ','o','k',13,10,0
msg16_sfs_begin:         .short 'S','F','S',' ','b','e','g','i','n',13,10,0
msg16_sfs_ok:            .short 'S','F','S',' ','o','k',13,10,0
msg16_volume_begin:      .short 'O','p','e','n','V','o','l','u','m','e',' ','b','e','g','i','n',13,10,0
msg16_volume_ok:         .short 'O','p','e','n','V','o','l','u','m','e',' ','o','k',13,10,0
msg16_acpi_begin:        .short 'A','C','P','I',' ','b','e','g','i','n',13,10,0
msg16_acpi_ok:           .short 'A','C','P','I',' ','o','k',13,10,0
msg16_handoff_alloc_begin:.short 'B','o','o','t','I','n','f','o',' ','a','l','l','o','c',' ','b','e','g','i','n',13,10,0
msg16_handoff_alloc_ok:  .short 'B','o','o','t','I','n','f','o',' ','a','l','l','o','c',' ','o','k',13,10,0
msg16_tramp_begin:       .short 't','r','a','m','p','o','l','i','n','e',' ','b','e','g','i','n',13,10,0
msg16_tramp_done:        .short 't','r','a','m','p','o','l','i','n','e',' ','d','o','n','e',13,10,0
msg16_gop_begin:         .short 'G','O','P',' ','b','e','g','i','n',13,10,0
msg16_gop_handle_begin:  .short 'G','O','P',' ','H','a','n','d','l','e','P','r','o','t','o','c','o','l',' ','b','e','g','i','n',13,10,0
msg16_gop_handle_ok:     .short 'G','O','P',' ','H','a','n','d','l','e','P','r','o','t','o','c','o','l',' ','o','k',13,10,0
msg16_gop_mode_begin:    .short 'G','O','P',' ','m','o','d','e',' ','b','e','g','i','n',13,10,0
msg16_gop_mode_ok:       .short 'G','O','P',' ','m','o','d','e',' ','o','k',13,10,0
msg16_gop_unavailable:   .short 'G','O','P',' ','u','n','a','v','a','i','l','a','b','l','e',';',' ','c','o','n','t','i','n','u','i','n','g',13,10,0
msg16_gop_done:          .short 'G','O','P',' ','d','o','n','e',13,10,0
msg16_kernel_begin:      .short 'k','e','r','n','e','l',' ','b','e','g','i','n',13,10,0
msg16_kernel_open_begin: .short 'k','e','r','n','e','l',' ','o','p','e','n',' ','b','e','g','i','n',13,10,0
msg16_kernel_open_ok:    .short 'k','e','r','n','e','l',' ','o','p','e','n',' ','o','k',13,10,0
msg16_kernel_size_begin: .short 'k','e','r','n','e','l',' ','s','i','z','e',' ','b','e','g','i','n',13,10,0
msg16_kernel_size_ok:    .short 'k','e','r','n','e','l',' ','s','i','z','e',' ','o','k',13,10,0
msg16_kernel_pool_begin: .short 'k','e','r','n','e','l',' ','p','o','o','l',' ','b','e','g','i','n',13,10,0
msg16_kernel_pool_ok:    .short 'k','e','r','n','e','l',' ','p','o','o','l',' ','o','k',13,10,0
msg16_kernel_read_begin: .short 'k','e','r','n','e','l',' ','r','e','a','d',' ','b','e','g','i','n',13,10,0
msg16_kernel_read_ok:    .short 'k','e','r','n','e','l',' ','r','e','a','d',' ','o','k',13,10,0
msg16_kernel_map_begin:  .short 'k','e','r','n','e','l',' ','m','a','p',' ','b','e','g','i','n',13,10,0
msg16_kernel_map_ok:     .short 'k','e','r','n','e','l',' ','m','a','p',' ','o','k',13,10,0
msg16_runtime_loaded: .short 'C','R','N',' ','r','u','n','t','i','m','e',' ','l','o','a','d','e','d',13,10,0
msg16_handoff:        .short 'C','R','N',' ','E','x','i','t','B','o','o','t','S','e','r','v','i','c','e','s',13,10,0
msg16_loader_fatal:   .short 'C','R','N',' ','L','O','A','D','E','R',' ','F','A','T','A','L',13,10,0
.align 8
msg_loaded:          .asciz "kernel=CRN/RUNTIME.ELF loaded\r\n"
msg_exit:            .asciz "ExitBootServices -> CRN ELF\r\n"
msg_warn_tramp:      .asciz "warning: trampoline page 0x8000 not reserved by UEFI\r\n"
msg_fatal:           .asciz "[CRN UEFI loader] FATAL: "
msg_crlf:            .asciz "\r\n"
msg_err_loaded_image:.asciz "LoadedImage protocol unavailable"
msg_err_sfs:         .asciz "boot volume has no SimpleFileSystem"
msg_err_volume:      .asciz "OpenVolume failed"
msg_err_handoff:     .asciz "cannot allocate CRN BootInfo below 1 GiB"
msg_err_kernel_open: .asciz "\\CRN\\RUNTIME.ELF not found"
msg_err_kernel_read: .asciz "reading RUNTIME.ELF failed"
msg_err_kernel_bad:  .asciz "RUNTIME.ELF is not valid static x86-64 ELF64"
msg_err_kernel_range:.asciz "runtime physical link range is unavailable"
msg_err_kernel_hdr:  .asciz "RUNTIME.ELF has no CRNUEFI1 entry header"
msg_err_oom:         .asciz "AllocatePool failed"
msg_err_mmap:        .asciz "GetMemoryMap failed / dynamic map allocation failed"
msg_err_ebs:         .asciz "ExitBootServices retries exhausted"

.section .data,"aw"
.align 8
/* Force a PE base-relocation entry; all executable code itself is RIP-relative. */
g_reloc_anchor:      .quad efi_main

g_saved_rsp:         .quad 0
g_con_out:           .quad 0
g_serial_usable:     .long 0
.align 8
g_image:             .quad 0
g_st:                .quad 0
g_bs:                .quad 0
g_loaded_image:      .quad 0
g_sfs:               .quad 0
g_root:              .quad 0
g_rsdp:              .quad 0
g_gop:               .quad 0
g_handoff:           .quad 0
g_last_status:       .quad 0
g_tmp_handle:        .quad 0
g_tmp_u64:           .quad 0
g_tmp_addr:          .quad 0
g_kbuf:              .quad 0
g_phnum:             .quad 0
g_phentsize:         .quad 0
g_kentry:            .quad 0
g_mmap_size:         .quad 0
g_map_ptr:           .quad 0
g_map_capacity:      .quad 0
g_mmap_key:          .quad 0
g_desc_size:         .quad 0
g_desc_ver:          .quad 0
