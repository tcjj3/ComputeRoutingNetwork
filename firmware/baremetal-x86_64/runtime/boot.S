/*
 * CRN bare-metal x86_64 runtime bootstrap.
 *
 * Boot structure is deliberately derived from llm.asm's
 * 02-baremetal-os/boot.asm and linker.ld at pinned upstream revision
 * 80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5 (MIT).
 *
 * Alpha.3.11 extends the proven boot substrate with a lock-free CPU worker pool.
 * The pool shape is derived from llm.asm/02-baremetal-os/smp.asm at the pinned
 * upstream revision: generation counter, cache-line completion slots, dynamic
 * chunk claim, and BSP participation.
 *
 * Earlier hardening purpose:
 *   - preserve the Multiboot and native UEFI paths from alpha.3.3
 *   - own stack/GDT/CR3 after handoff
 *   - install a 32-vector exception IDT before risky runtime work
 *   - report vector/RIP/error/CR2 to COM1 and halt instead of triple-faulting
 *   - print validated UEFI BootInfo diagnostics (mmap/ACPI/GOP)
 */

.include "../uefi/crn_bootinfo_gas.inc"

.ifndef CRN_FAULT_TEST
.set CRN_FAULT_TEST, 0
.endif

.ifndef CRN_NET_IP
.set CRN_NET_IP, 0
.endif

.ifndef CRN_GA10X_SUBSTRATE
.set CRN_GA10X_SUBSTRATE, 0
.endif

.set MB_MAGIC,      0x1BADB002
.set MB_FLAGS,      0x00000003
.set MB_CHECKSUM,   0xE4524FFB

.set COM1,          0x3F8
.set COM1_IER,      COM1 + 1
.set COM1_FCR,      COM1 + 2
.set COM1_LCR,      COM1 + 3
.set COM1_MCR,      COM1 + 4
.set COM1_LSR,      COM1 + 5

/* SMP substrate: deliberately mirrors llm.asm/02-baremetal-os/smp.asm. */
.set CRN_MAX_CPUS,          64
.set AP_STACK_SIZE,         32768
.set TRAMP_BASE,            0x00008000
.set TRAMP_VECTOR,          0x08
.set TRAMP_PML4,            0x00008F80
.set TRAMP_ENTRY64,         0x00008F88
.set APIC_DEFAULT_BASE,     0xFEE00000
.set APIC_REG_ID,           0x020
.set APIC_REG_SVR,          0x0F0
.set APIC_REG_ESR,          0x280
.set APIC_REG_ICR_LO,       0x300
.set APIC_REG_ICR_HI,       0x310

.set PIT_PORT_B,            0x61
.set PIT_CMD,               0x43
.set PIT_CH2_DATA,          0x42
.set PIT_FREQ_HZ,           1193182

/* Alpha.3.11 CRN CPU worker pool. */
.set CPU_POOL_CHUNK,        64


.ifndef CRN_RUST_CORE
.set CRN_RUST_CORE, 0
.endif

.ifndef CRN_GA10X_PREFLIGHT
.set CRN_GA10X_PREFLIGHT, 0
.endif

.if CRN_RUST_CORE
.extern crn_bm_runtime_init
.extern crn_bm_runtime_mark_self_ready
.extern crn_bm_runtime_mark_control_ready
.extern crn_bm_runtime_bind_node_id
.extern crn_bm_runtime_mark_routable
.extern crn_bm_runtime_phase
.extern crn_bm_runtime_node_lo
.extern crn_bm_execution_smoke
.extern crn_bm_execution_smoke_state
.extern crn_bm_execution_smoke_epoch
.extern crn_bm_execution_smoke_result
.extern crn_bm_execution_smoke_reserved_slots
.extern crn_bm_execution_smoke_active_slots
.extern crn_bm_execution_smoke_committed_stage
.extern crn_bm_execution_smoke_workers_used
.extern crn_bm_execution_smoke_chunks
.extern crn_bm_execution_smoke_executor
.extern crn_bm_ga10x_probe_state
.extern crn_bm_ga10x_device_id
.extern crn_bm_cpu_work_range
.endif

.if CRN_GA10X_SUBSTRATE
.extern crn_bm_ga10x_substrate_selftest
.extern crn_bm_ga10x_substrate_abi
.extern crn_bm_ga10x_hw_gate
.extern crn_bm_ga10x_hw_gate_status
.extern crn_bm_ga10x_hw_gate_reason
.extern crn_bm_ga10x_hw_gate_orig_cmd
.extern crn_bm_ga10x_hw_gate_enabled_cmd
.extern crn_bm_ga10x_hw_gate_restored_cmd
.extern crn_bm_ga10x_hw_gate_pmc_boot0
.extern crn_bm_ga10x_fw_preflight
.extern crn_bm_ga10x_fw_preflight_status
.extern crn_bm_ga10x_fw_preflight_reason
.extern crn_bm_ga10x_fw_preflight_orig_cmd
.extern crn_bm_ga10x_fw_preflight_enabled_cmd
.extern crn_bm_ga10x_fw_preflight_restored_cmd
.extern crn_bm_ga10x_fw_preflight_boot0
.extern crn_bm_ga10x_fw_preflight_boot42
.extern crn_bm_ga10x_fw_preflight_vram_mib
.extern crn_bm_ga10x_fw_preflight_fsp_boot
.extern crn_bm_ga10x_fw_preflight_wpr2_pfb
.extern crn_bm_ga10x_fw_preflight_wpr2_hub
.extern crn_bm_ga10x_fw_preflight_gsp_hwcfg2
.extern crn_bm_ga10x_fw_preflight_fsp_qhead
.extern crn_bm_ga10x_fw_preflight_priv_mask
.extern crn_bm_ga10x_fw_preflight_vbios_off
.extern crn_bm_ga10x_fw_preflight_pcir_off
.endif

.if CRN_GA10X_FWSEC_DISCOVERY
.extern crn_bm_ga10x_fwsec_discovery
.extern crn_bm_ga10x_fwsec_discovery_status
.extern crn_bm_ga10x_fwsec_discovery_reason
.extern crn_bm_ga10x_fwsec_discovery_restored_cmd
.extern crn_bm_ga10x_fwsec_discovery_bit_off
.extern crn_bm_ga10x_fwsec_discovery_desc_off
.extern crn_bm_ga10x_fwsec_discovery_image_off
.extern crn_bm_ga10x_fwsec_discovery_dmem_off
.extern crn_bm_ga10x_fwsec_discovery_if_off
.extern crn_bm_ga10x_fwsec_discovery_desc_size
.extern crn_bm_ga10x_fwsec_discovery_ucode_id
.extern crn_bm_ga10x_fwsec_discovery_engine_mask
.extern crn_bm_ga10x_fwsec_discovery_sig_mask
.extern crn_bm_ga10x_fwsec_discovery_sig_count
.endif

.if CRN_GA10X_FWSEC_PLAN
.extern crn_bm_ga10x_fwsec_plan
.extern crn_bm_ga10x_fwsec_plan_status
.extern crn_bm_ga10x_fwsec_plan_reason
.extern crn_bm_ga10x_fwsec_plan_orig_cmd
.extern crn_bm_ga10x_fwsec_plan_enabled_cmd
.extern crn_bm_ga10x_fwsec_plan_restored_cmd
.extern crn_bm_ga10x_fwsec_plan_ucode_id
.extern crn_bm_ga10x_fwsec_plan_fuse_reg
.extern crn_bm_ga10x_fwsec_plan_fuse_raw
.extern crn_bm_ga10x_fwsec_plan_fuse_ver
.extern crn_bm_ga10x_fwsec_plan_sig_mask
.extern crn_bm_ga10x_fwsec_plan_sig_count
.extern crn_bm_ga10x_fwsec_plan_sig_index
.extern crn_bm_ga10x_fwsec_plan_sig_off
.extern crn_bm_ga10x_fwsec_prepare
.extern crn_bm_ga10x_fwsec_prepare_status
.extern crn_bm_ga10x_fwsec_prepare_reason
.extern crn_bm_ga10x_fwsec_prepare_orig_cmd
.extern crn_bm_ga10x_fwsec_prepare_enabled_cmd
.extern crn_bm_ga10x_fwsec_prepare_restored_cmd
.extern crn_bm_ga10x_fwsec_prepare_vga_raw
.extern crn_bm_ga10x_fwsec_prepare_vga_workspace
.extern crn_bm_ga10x_fwsec_prepare_usable_fb
.extern crn_bm_ga10x_fwsec_prepare_heap_bytes
.extern crn_bm_ga10x_fwsec_prepare_frts_off
.extern crn_bm_ga10x_fwsec_prepare_wpr_start
.extern crn_bm_ga10x_fwsec_prepare_wpr_end
.extern crn_bm_ga10x_fwsec_prepare_fwsec_bytes
.extern crn_bm_ga10x_fwsec_prepare_sig_off
.endif


.if CRN_NET_IP
.extern g_crn_ip_node_id
.endif
.section .multiboot,"a"
.align 8
.long MB_MAGIC
.long MB_FLAGS
.long MB_CHECKSUM

/* CRN-specific discovery header. The UEFI loader scans the first 8 KiB. */
.align 8
.global crn_kernel_header
crn_kernel_header:
.quad CRN_UEFI_KHDR_MAGIC
.quad crn_entry64
.long CRN_UEFI_KHDR_VERSION
.long 0

.section .text.boot,"ax"
.code32
.global _start
.type _start, @function
_start:
    cli
    cld

    movl %eax, mb_magic_seen
    movl %ebx, mb_info_ptr

    /* 0..16 GiB identity map using 2 MiB pages, matching the pinned
     * llm.asm bootstrap substrate. The top 32 MiB below 4 GiB is UC for
     * LAPIC/IOAPIC-style MMIO; MCFG ECAM is marked UC later after ACPI
     * discovery. */
    movl $pml4_table, %edi
    xorl %eax, %eax
    movl $((18 * 4096) / 4), %ecx
    rep stosl

    movl $pdpt_table, %eax
    orl  $0x03, %eax
    movl %eax, pml4_table
    movl $0, pml4_table + 4

    movl $pd_tables, %eax
    orl  $0x03, %eax
    movl $pdpt_table, %edi
    movl $16, %ecx
.Lmb_pdpt:
    movl %eax, (%edi)
    movl $0, 4(%edi)
    addl $4096, %eax
    addl $8, %edi
    decl %ecx
    jnz .Lmb_pdpt

    movl $pd_tables, %edi
    xorl %ebx, %ebx
    xorl %edx, %edx
    xorl %ecx, %ecx
.Lmb_pd:
    movl %ebx, %eax
    cmpl $2032, %ecx
    jb .Lmb_ram_flags
    cmpl $2048, %ecx
    jb .Lmb_mmio_flags
.Lmb_ram_flags:
    orl  $0x83, %eax
    jmp .Lmb_store_pde
.Lmb_mmio_flags:
    orl  $0x9B, %eax
.Lmb_store_pde:
    movl %eax, (%edi)
    movl %edx, 4(%edi)
    addl $8, %edi
    addl $0x00200000, %ebx
    adcl $0, %edx
    incl %ecx
    cmpl $8192, %ecx
    jb .Lmb_pd

    movl $pml4_table, %eax
    movl %eax, %cr3

    movl %cr4, %eax
    orl  $(1 << 5), %eax
    movl %eax, %cr4

    movl $0xC0000080, %ecx
    rdmsr
    orl  $(1 << 8), %eax
    wrmsr

    movl %cr0, %eax
    orl  $0x80000001, %eax
    movl %eax, %cr0

    lgdt gdt64_ptr
    ljmp $0x08, $long_mode_start
.size _start, .-_start

.code64
long_mode_start:
    movq $bootstrap_stack_top, %rsp
    xorq %rbp, %rbp

    movw $0x10, %ax
    movw %ax, %ds
    movw %ax, %es
    movw %ax, %ss

    xorq %rdi, %rdi
    call crn_entry64

2:
    cli
    hlt
    jmp 2b

/* UEFI contract: RDI = CRN BootInfo pointer. Multiboot passes RDI = 0. */
.global crn_entry64
.type crn_entry64, @function
crn_entry64:
    cli
    cld
    movq %rdi, %r12

    /* Never retain a firmware/bootloader-owned stack. */
    movq $bootstrap_stack_top, %rsp
    xorq %rbp, %rbp

    /* Load our GDT before the IDT. Reload CS explicitly so exception gates
     * and current execution use the same descriptor table. */
    lgdt gdt64_ptr(%rip)
    pushq $0x08
    leaq .Lcs_reloaded(%rip), %rax
    pushq %rax
    lretq
.Lcs_reloaded:
    movw $0x10, %ax
    movw %ax, %ds
    movw %ax, %es
    movw %ax, %ss

    call serial_init
    call idt_setup_and_load
.if CRN_RUST_CORE
    /* Rust's x86_64 codegen may use SSE2 even for ordinary moves. UEFI/QEMU
     * usually leave it enabled, but a freestanding runtime must own the CPU
     * contract instead of depending on firmware state. */
    movq %cr0, %rax
    andq $~((1 << 2) | (1 << 3)), %rax /* CR0.EM = 0, TS = 0 */
    orq  $(1 << 1), %rax               /* CR0.MP = 1 */
    movq %rax, %cr0
    movq %cr4, %rax
    orq  $((1 << 9) | (1 << 10)), %rax /* OSFXSR | OSXMMEXCPT */
    movq %rax, %cr4
    fninit

    call crn_bm_runtime_init
    movl %eax, %edi
    leaq msg_rust_core_linked(%rip), %rsi
    call serial_write_cstr
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
.endif

    /* Page-table faults from this point are diagnosable instead of silent.
     * Multiboot already entered through the same 16 GiB CRN tables, so do
     * not tear down an active CR3 underneath ourselves. UEFI still owns its
     * firmware CR3 here and switches to freshly built CRN tables. */
    testq %r12, %r12
    jz .Lpaging_already_crn
    movq %r12, %rdi
    call setup_identity_paging64
.Lpaging_already_crn:

    leaq msg_alive(%rip), %rsi
    call serial_write_cstr
    leaq msg_elf(%rip), %rsi
    call serial_write_cstr
    leaq msg_idt_ready(%rip), %rsi
    call serial_write_cstr

    testq %r12, %r12
    jz .Lmultiboot_handoff

    movabsq $CRN_BOOTINFO_MAGIC, %rax
    cmpq %rax, CRN_BI_MAGIC(%r12)
    jne .Lbad_bootinfo
    cmpl $CRN_BOOTINFO_VERSION, CRN_BI_VERSION(%r12)
    jne .Lbad_bootinfo
    cmpl $CRN_BI_SIZEOF, CRN_BI_STRUCT_SIZE(%r12)
    jb .Lbad_bootinfo

    leaq msg_handoff_uefi(%rip), %rsi
    call serial_write_cstr
    leaq msg_ebs_exited(%rip), %rsi
    call serial_write_cstr

    /* Raw UEFI memory-map diagnostics. */
    leaq msg_mmap_bytes(%rip), %rsi
    call serial_write_cstr
    movq CRN_BI_UEFI_MMAP_SIZE(%r12), %rdi
    call serial_write_hex64
    leaq msg_desc_size(%rip), %rsi
    call serial_write_cstr
    movq CRN_BI_UEFI_DESC_SIZE(%r12), %rdi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr

    movq CRN_BI_FLAGS(%r12), %rax
    testq $CRN_BOOT_FLAG_ACPI_RSDP, %rax
    jz .Lno_acpi
    leaq msg_acpi_ok(%rip), %rsi
    call serial_write_cstr
    movq CRN_BI_RSDP(%r12), %rdi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
    jmp .Lafter_acpi
.Lno_acpi:
    leaq msg_acpi_none(%rip), %rsi
    call serial_write_cstr
.Lafter_acpi:

    movq CRN_BI_FLAGS(%r12), %rax
    testq $CRN_BOOT_FLAG_FRAMEBUFFER, %rax
    jz .Lno_fb
    leaq msg_fb_base(%rip), %rsi
    call serial_write_cstr
    movq CRN_BI_FRAMEBUFFER + CRN_FB_BASE(%r12), %rdi
    call serial_write_hex64
    leaq msg_fb_size(%rip), %rsi
    call serial_write_cstr
    movq CRN_BI_FRAMEBUFFER + CRN_FB_SIZE(%r12), %rdi
    call serial_write_hex64
    leaq msg_fb_width(%rip), %rsi
    call serial_write_cstr
    movl CRN_BI_FRAMEBUFFER + CRN_FB_WIDTH(%r12), %edi
    call serial_write_hex64
    leaq msg_fb_height(%rip), %rsi
    call serial_write_cstr
    movl CRN_BI_FRAMEBUFFER + CRN_FB_HEIGHT(%r12), %edi
    call serial_write_hex64
    leaq msg_fb_stride(%rip), %rsi
    call serial_write_cstr
    movl CRN_BI_FRAMEBUFFER + CRN_FB_PIXELS_PER_SCANLINE(%r12), %edi
    call serial_write_hex64
    leaq msg_fb_format(%rip), %rsi
    call serial_write_cstr
    movl CRN_BI_FRAMEBUFFER + CRN_FB_FORMAT(%r12), %edi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
    jmp .Lafter_fb
.Lno_fb:
    leaq msg_fb_none(%rip), %rsi
    call serial_write_cstr
.Lafter_fb:
    /* Alpha.3.15.1: initialize an OS-free GOP diagnostic surface after the
     * private CR3 is active. QEMU keeps serial as the primary oracle; real
     * hardware can read the same critical GA10x summary from the panel. */
    movq %r12, %rdi
    call fb_diag_init
    movl %eax, %edi
    leaq msg_fb_diag_mirror(%rip), %rsi
    call serial_write_cstr
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr

    /* ACPI -> MCFG -> ECAM read-only discovery. Failure is non-terminal: a
     * node may still provide CPU/local SELF capacity without PCIe discovery.
     * This lives after the GOP/no-GOP join so framebuffer availability can
     * never suppress hardware discovery. */
    movq %r12, %rdi
    call discover_acpi_pcie

    /* Alpha.3.6: ACPI MADT + Local APIC INIT-SIPI-SIPI bring-up. APs only
     * announce online and halt; CRN work dispatch is intentionally deferred. */
    movq %r12, %rdi
    call smp_bringup
.if CRN_RUST_CORE
    call crn_bm_runtime_mark_self_ready
    movl %eax, %edi
    leaq msg_rust_self_ready(%rip), %rsi
    call serial_write_cstr
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr

    /* Alpha.3.13: expose the second StageExecutor candidate without touching
     * GPU registers yet. State 2 is a real pinned GA10x PCI-ID match; state 3
     * exists only in the explicit GPU_MOCK QEMU regression. */
    leaq msg_ga10x_probe(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_probe_state
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_ga10x_device(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_device_id
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_ga10x_bdf(%rip), %rsi
    call serial_write_cstr
    movq g_nvidia_bdf(%rip), %rdi
    call serial_write_hex64
    leaq msg_ga10x_bar0(%rip), %rsi
    call serial_write_cstr
    movq g_nvidia_bar0(%rip), %rdi
    call serial_write_hex64
    leaq msg_ga10x_cmd(%rip), %rsi
    call serial_write_cstr
    movl g_nvidia_command(%rip), %edi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr

.if CRN_GA10X_SUBSTRATE
    /* Execute the exact pinned upstream R610 RPC and GMMU v2 helpers inside
     * this CRN ELF. This is deliberately hardware-independent: BAR/GSP writes
     * remain the next milestone. A healthy result is bitmask 0x3. */
    leaq msg_ga10x_substrate(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_substrate_selftest
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_ga10x_substrate_abi(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_substrate_abi
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
.endif

    /* Alpha.3.15: first reversible NVIDIA write boundary. The gate mirrors
     * upstream ga10x_probe's PCI command enable step, fingerprints BAR0
     * NV_PMC_BOOT_0, then restores the original command before returning. */
    call crn_bm_ga10x_hw_gate
    leaq msg_ga10x_hwgate(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_hw_gate_status
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_ga10x_hwgate_reason(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_hw_gate_reason
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_ga10x_hwgate_orig(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_hw_gate_orig_cmd
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_ga10x_hwgate_enabled(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_hw_gate_enabled_cmd
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_ga10x_hwgate_restored(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_hw_gate_restored_cmd
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_ga10x_hwgate_pmc(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_hw_gate_pmc_boot0
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr

.if CRN_GA10X_PREFLIGHT
    /* Alpha.3.16: firmware-state preflight. This repeats only the already
     * validated reversible PCI command enable/restore boundary, performs
     * read-only BAR0/VBIOS inspection, and never uploads FWSEC/GSP firmware. */
    call crn_bm_ga10x_fw_preflight
    leaq msg_fwpre_status(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fw_preflight_status
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwpre_reason(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fw_preflight_reason
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwpre_boot0(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fw_preflight_boot0
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwpre_boot42(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fw_preflight_boot42
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwpre_vram(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fw_preflight_vram_mib
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwpre_priv(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fw_preflight_priv_mask
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwpre_vbios(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fw_preflight_vbios_off
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwpre_pcir(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fw_preflight_pcir_off
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwpre_restored(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fw_preflight_restored_cmd
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
.endif

.if CRN_GA10X_FWSEC_DISCOVERY
    /* Alpha.3.17: reuse the pinned upstream vbios_fwsec() parser against the
     * actual GA10x VBIOS.  No Falcon reset/execute or firmware DMA occurs. */
    call crn_bm_ga10x_fwsec_discovery
    leaq msg_fwdisc_status(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_discovery_status
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwdisc_reason(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_discovery_reason
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwdisc_bit(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_discovery_bit_off
    movq %rax, %rdi
    call serial_write_hex64
    leaq msg_fwdisc_desc(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_discovery_desc_off
    movq %rax, %rdi
    call serial_write_hex64
    leaq msg_fwdisc_img(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_discovery_image_off
    movq %rax, %rdi
    call serial_write_hex64
    leaq msg_fwdisc_dmem(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_discovery_dmem_off
    movq %rax, %rdi
    call serial_write_hex64
    leaq msg_fwdisc_if(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_discovery_if_off
    movq %rax, %rdi
    call serial_write_hex64
    leaq msg_fwdisc_descsize(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_discovery_desc_size
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwdisc_ucode(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_discovery_ucode_id
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwdisc_eng(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_discovery_engine_mask
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwdisc_sigmask(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_discovery_sig_mask
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwdisc_sigcount(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_discovery_sig_count
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwdisc_restore(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_discovery_restored_cmd
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
.endif

.if CRN_GA10X_FWSEC_PLAN
    /* Alpha.3.18: derive the exact GSP fuse-version/signature choice used by
     * pinned upstream ga10x_m1.inc.  Read-only plan only: no Falcon reset. */
    call crn_bm_ga10x_fwsec_plan
    leaq msg_fwplan_status(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_plan_status
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwplan_reason(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_plan_reason
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwplan_ucode(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_plan_ucode_id
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwplan_freg(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_plan_fuse_reg
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwplan_fraw(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_plan_fuse_raw
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwplan_fver(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_plan_fuse_ver
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwplan_sidx(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_plan_sig_index
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwplan_soff(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_plan_sig_off
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwplan_restore(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_plan_restored_cmd
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
.endif

.if CRN_GA10X_FWSEC_PREP
    /* Alpha.3.19: prepare the exact upstream FWSEC-FRTS launch image and WPR2
     * layout in ordinary RAM.  No Falcon reset/DMA/execute occurs here. */
    call crn_bm_ga10x_fwsec_prepare
    leaq msg_fwprep2_status(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_prepare_status
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwprep2_reason(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_prepare_reason
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwprep2_vga(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_prepare_vga_raw
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwprep2_vgaws(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_prepare_vga_workspace
    movq %rax, %rdi
    call serial_write_hex64
    leaq msg_fwprep2_fb(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_prepare_usable_fb
    movq %rax, %rdi
    call serial_write_hex64
    leaq msg_fwprep2_heap(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_prepare_heap_bytes
    movq %rax, %rdi
    call serial_write_hex64
    leaq msg_fwprep2_frts(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_prepare_frts_off
    movq %rax, %rdi
    call serial_write_hex64
    leaq msg_fwprep2_wprs(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_prepare_wpr_start
    movq %rax, %rdi
    call serial_write_hex64
    leaq msg_fwprep2_wpre(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_prepare_wpr_end
    movq %rax, %rdi
    call serial_write_hex64
    leaq msg_fwprep2_bytes(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_prepare_fwsec_bytes
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwprep2_sig(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_prepare_sig_off
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_fwprep2_restore(%rip), %rsi
    call serial_write_cstr
    call crn_bm_ga10x_fwsec_prepare_restored_cmd
    movl %eax, %edi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
.endif

    /* Keep the real-hardware result visible even after later network/runtime
     * diagnostics continue on COM1. The summary is intentionally independent
     * of firmware services and survives ExitBootServices. */
    call fb_diag_show_ga10x
.if CRN_GA10X_FWSEC_PREP
    call fb_diag_show_fwprep
.endif

    /* Alpha.3.10: drive a real one-stage Execution through reducer authority,
     * node-local reservation, bare-metal CPU work and commit before networking.
     * Failure is diagnostic for this milestone but does not suppress later
     * networking/SELF boot diagnostics. */
    call crn_bm_execution_smoke
    movl %eax, %edi
    leaq msg_rust_exec_status(%rip), %rsi
    call serial_write_cstr
    call serial_write_hex64

    leaq msg_rust_exec_state(%rip), %rsi
    call serial_write_cstr
    call crn_bm_execution_smoke_state
    movl %eax, %edi
    call serial_write_hex64

    leaq msg_rust_exec_epoch(%rip), %rsi
    call serial_write_cstr
    call crn_bm_execution_smoke_epoch
    movq %rax, %rdi
    call serial_write_hex64

    leaq msg_rust_exec_result(%rip), %rsi
    call serial_write_cstr
    call crn_bm_execution_smoke_result
    movq %rax, %rdi
    call serial_write_hex64

    leaq msg_rust_exec_reserved(%rip), %rsi
    call serial_write_cstr
    call crn_bm_execution_smoke_reserved_slots
    movl %eax, %edi
    call serial_write_hex64

    leaq msg_rust_exec_active(%rip), %rsi
    call serial_write_cstr
    call crn_bm_execution_smoke_active_slots
    movl %eax, %edi
    call serial_write_hex64

    leaq msg_rust_exec_committed(%rip), %rsi
    call serial_write_cstr
    call crn_bm_execution_smoke_committed_stage
    movl %eax, %edi
    call serial_write_hex64

    leaq msg_rust_exec_workers(%rip), %rsi
    call serial_write_cstr
    call crn_bm_execution_smoke_workers_used
    movl %eax, %edi
    call serial_write_hex64

    leaq msg_rust_exec_chunks(%rip), %rsi
    call serial_write_cstr
    call crn_bm_execution_smoke_chunks
    movl %eax, %edi
    call serial_write_hex64

    leaq msg_rust_exec_executor(%rip), %rsi
    call serial_write_cstr
    call crn_bm_execution_smoke_executor
    movl %eax, %edi
    call serial_write_hex64

    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
.endif

    /* Alpha.3.7: prove NIC DMA and a same-L2 CRN HELLO/WELCOME first.
     * Alpha.3.8 optionally continues with the pinned llm.asm ARP/IPv4/UDP/DHCP
     * stack. The routed test is attempted only after the quick L2 bootstrap
     * succeeds, so a disconnected node still reaches SELF_READY promptly. */
    call network_join_bringup
    testl %eax, %eax
    jnz .Lhandoff_done
.if CRN_RUST_CORE
    call crn_bm_runtime_mark_control_ready
    movl %eax, %edi
    leaq msg_rust_control_ready(%rip), %rsi
    call serial_write_cstr
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
.endif
.if CRN_NET_IP
    call network_ip_join_bringup
    testl %eax, %eax
    jnz .Lhandoff_done
.if CRN_RUST_CORE
    movq g_crn_ip_node_id(%rip), %rdi
    call crn_bm_runtime_bind_node_id
    call crn_bm_runtime_mark_routable
    movl %eax, %edi
    leaq msg_rust_routable(%rip), %rsi
    call serial_write_cstr
    call serial_write_hex64
    leaq msg_rust_node(%rip), %rsi
    call serial_write_cstr
    call crn_bm_runtime_node_lo
    movq %rax, %rdi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
.endif
.endif
    jmp .Lhandoff_done

.Lmultiboot_handoff:
    leaq msg_multiboot(%rip), %rsi
    call serial_write_cstr

.Lhandoff_done:
    leaq msg_private_paging(%rip), %rsi
    call serial_write_cstr

.if CRN_FAULT_TEST
    leaq msg_fault_test(%rip), %rsi
    call serial_write_cstr
    ud2
.endif

    call fb_diag_mark_self_ready
    leaq msg_self_ready(%rip), %rsi
    call serial_write_cstr
.Lhalt:
    cli
    hlt
    jmp .Lhalt

.Lbad_bootinfo:
    leaq msg_bad_bootinfo(%rip), %rsi
    call serial_write_cstr
    jmp .Lhalt
.size crn_entry64, .-crn_entry64

/* ------------------------------------------------------------------------- */
/* Private paging: 0..16 GiB identity map adapted from llm.asm/boot.asm.       */
/* ------------------------------------------------------------------------- */
.type setup_identity_paging64, @function
setup_identity_paging64:
    movq %rdi, %r10                      /* BootInfo* while building CR3 */
    leaq pml4_table(%rip), %rdi
    xorq %rax, %rax
    movl $9216, %ecx                   /* 18 pages / 8-byte qwords */
    rep stosq

    leaq pdpt_table(%rip), %rax
    orq  $0x03, %rax
    movq %rax, pml4_table(%rip)

    leaq pd_tables(%rip), %rax
    orq  $0x03, %rax
    leaq pdpt_table(%rip), %rdi
    movl $16, %ecx
.Lpdpt64:
    movq %rax, (%rdi)
    addq $4096, %rax
    addq $8, %rdi
    decl %ecx
    jnz .Lpdpt64

    leaq pd_tables(%rip), %rdi
    xorq %rbx, %rbx
    xorl %ecx, %ecx
.Lfill_pd64:
    movq %rbx, %rax
    cmpl $2032, %ecx
    jb .Lpd64_ram
    cmpl $2048, %ecx
    jb .Lpd64_mmio
.Lpd64_ram:
    orq  $0x83, %rax                   /* P | RW | PS */
    jmp .Lpd64_store
.Lpd64_mmio:
    orq  $0x9B, %rax                   /* P | RW | PWT | PCD | PS */
.Lpd64_store:
    movq %rax, (%rdi)
    addq $8, %rdi
    addq $0x00200000, %rbx
    incl %ecx
    cmpl $8192, %ecx
    jb .Lfill_pd64

    /* If GOP lives above the normal 0..16 GiB bootstrap map, map only the
     * framebuffer's 1-2 GiB windows using two spare page directories. This
     * keeps the real-hardware diagnostic path useful without blanket-mapping
     * arbitrary high MMIO. R10 still holds BootInfo*. */
    movl $0, g_fb_phys_mapped(%rip)
    testq %r10, %r10
    jz .Lfb_map_done
    movq CRN_BI_FLAGS(%r10), %rax
    testq $CRN_BOOT_FLAG_FRAMEBUFFER, %rax
    jz .Lfb_map_done
    movq CRN_BI_FRAMEBUFFER + CRN_FB_BASE(%r10), %r8
    movq CRN_BI_FRAMEBUFFER + CRN_FB_SIZE(%r10), %r9
    testq %r8, %r8
    jz .Lfb_map_done
    testq %r9, %r9
    jz .Lfb_map_done
    leaq -1(%r8,%r9), %rax
    cmpq %r8, %rax
    jb .Lfb_map_done
    movq %rax, %r11                       /* inclusive framebuffer end */
    movq %r11, g_fb_map_end(%rip)

    movabsq $0x400000000, %rax            /* 16 GiB */
    cmpq %rax, %r11
    jb .Lfb_map_already

    /* A GOP framebuffer is tiny relative to a GiB. Supporting at most two
     * adjacent 1-GiB windows covers boundary crossings while keeping tables
     * bounded and auditable. */
    movq %r8, %rax
    shrq $30, %rax                        /* start global GiB index */
    movq g_fb_map_end(%rip), %rdx
    shrq $30, %rdx                        /* end global GiB index */
    movq %rdx, %rcx
    subq %rax, %rcx
    cmpq $1, %rcx
    ja .Lfb_map_done

    movq %rax, %rcx
    shrq $9, %rcx                         /* start PML4 index */
    movq %rdx, %rsi
    shrq $9, %rsi                         /* end PML4 index */
    cmpq %rsi, %rcx
    jne .Lfb_map_done
    cmpq $511, %rcx
    ja .Lfb_map_done

    /* Clear dedicated high-framebuffer tables. */
    pushq %r8
    pushq %r9
    pushq %r10
    pushq %r11
    leaq fb_pdpt_table(%rip), %rdi
    xorq %rax, %rax
    movl $((3 * 4096) / 8), %ecx
    rep stosq
    popq %r11
    popq %r10
    popq %r9
    popq %r8

    movq %r8, %rax
    shrq $30, %rax                        /* start global GiB index */
    movq g_fb_map_end(%rip), %rdx
    shrq $30, %rdx                        /* end global GiB index */
    movq %rax, %rcx
    shrq $9, %rcx                         /* PML4 index */
    testq %rcx, %rcx
    jz .Lfb_use_root_pdpt
    leaq fb_pdpt_table(%rip), %rsi
    movq %rsi, %rdi
    orq $0x03, %rdi
    movq %rdi, pml4_table(,%rcx,8)
    jmp .Lfb_have_pdpt
.Lfb_use_root_pdpt:
    leaq pdpt_table(%rip), %rsi
.Lfb_have_pdpt:
    xorq %r10, %r10                      /* spare PD number: 0 or 1 */
.Lfb_seg_loop:
    movq %rax, %rcx
    andq $0x1ff, %rcx                    /* local PDPT index */
    /* 0..15 GiB is already covered by the normal tables. */
    cmpq $16, %rax
    jb .Lfb_seg_next

    leaq fb_pd_tables(%rip), %rdi
    movq %r10, %rbx
    shlq $12, %rbx
    addq %rbx, %rdi
    movq %rdi, %rbx
    orq $0x03, %rbx
    movq %rbx, (%rsi,%rcx,8)

    /* PDE range inside this 1-GiB segment. */
    xorq %rcx, %rcx                      /* first PDE */
    movq %r8, %rbx
    shrq $30, %rbx
    cmpq %rax, %rbx
    jne .Lfb_first_ready
    movq %r8, %rcx
    shrq $21, %rcx
    andq $0x1ff, %rcx
.Lfb_first_ready:
    movq $511, %rbx                      /* last PDE */
    movq g_fb_map_end(%rip), %r9
    shrq $30, %r9
    cmpq %rax, %r9
    jne .Lfb_last_ready
    movq g_fb_map_end(%rip), %rbx
    shrq $21, %rbx
    andq $0x1ff, %rbx
.Lfb_last_ready:
    movq %rax, %r9
    shlq $30, %r9                        /* segment physical base */
.Lfb_pde_loop:
    movq %rcx, %r11
    shlq $21, %r11
    addq %r9, %r11
    orq $0x9B, %r11                      /* UC 2-MiB identity mapping */
    movq %r11, (%rdi,%rcx,8)
    incq %rcx
    cmpq %rbx, %rcx
    jbe .Lfb_pde_loop
    incq %r10
.Lfb_seg_next:
    cmpq %rdx, %rax
    jae .Lfb_map_success
    incq %rax
    jmp .Lfb_seg_loop

.Lfb_map_already:
.Lfb_map_success:
    movl $1, g_fb_phys_mapped(%rip)
.Lfb_map_done:
    leaq pml4_table(%rip), %rax
    movq %rax, %cr3
    ret
.size setup_identity_paging64, .-setup_identity_paging64

/* ------------------------------------------------------------------------- */
/* 32-vector exception IDT, adapted from llm.asm/02-baremetal-os/boot.asm.    */
/* ------------------------------------------------------------------------- */
.type idt_setup_and_load, @function
idt_setup_and_load:
    leaq idt64(%rip), %rdi
    leaq isr_stub_table(%rip), %rsi
    xorl %ecx, %ecx
.Lidt_fill:
    cmpl $32, %ecx
    jae .Lidt_load
    movq (%rsi,%rcx,8), %rax
    movw %ax, 0(%rdi)
    movw $0x08, 2(%rdi)
    movb $0, 4(%rdi)
    movb $0x8E, 5(%rdi)
    shrq $16, %rax
    movw %ax, 6(%rdi)
    shrq $16, %rax
    movl %eax, 8(%rdi)
    movl $0, 12(%rdi)
    addq $16, %rdi
    incl %ecx
    jmp .Lidt_fill
.Lidt_load:
    lidt idt64_ptr(%rip)
    ret
.size idt_setup_and_load, .-idt_setup_and_load

/* Entry stack normalized to:
 *   [rsp+0]  vector
 *   [rsp+8]  error code (synthetic zero where CPU supplies none)
 *   [rsp+16] RIP
 *   [rsp+24] CS
 *   [rsp+32] RFLAGS
 */
.type isr_common, @function
isr_common:
    cli
    movq 0(%rsp), %r12
    movq 8(%rsp), %r13
    movq 16(%rsp), %r14
    movq %cr2, %r15

    andq $-16, %rsp
    leaq msg_exc_vector(%rip), %rsi
    call serial_write_cstr
    movq %r12, %rdi
    call serial_write_hex64
    leaq msg_exc_rip(%rip), %rsi
    call serial_write_cstr
    movq %r14, %rdi
    call serial_write_hex64
    leaq msg_exc_error(%rip), %rsi
    call serial_write_cstr
    movq %r13, %rdi
    call serial_write_hex64
    leaq msg_exc_cr2(%rip), %rsi
    call serial_write_cstr
    movq %r15, %rdi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
.Lisr_halt:
    hlt
    jmp .Lisr_halt
.size isr_common, .-isr_common

.macro ISR_NOERR n
.global isr_stub_\n
isr_stub_\n:
    pushq $0
    pushq $\n
    jmp isr_common
.endm

.macro ISR_ERR n
.global isr_stub_\n
isr_stub_\n:
    pushq $\n
    jmp isr_common
.endm

ISR_NOERR 0
ISR_NOERR 1
ISR_NOERR 2
ISR_NOERR 3
ISR_NOERR 4
ISR_NOERR 5
ISR_NOERR 6
ISR_NOERR 7
ISR_ERR   8
ISR_NOERR 9
ISR_ERR   10
ISR_ERR   11
ISR_ERR   12
ISR_ERR   13
ISR_ERR   14
ISR_NOERR 15
ISR_NOERR 16
ISR_ERR   17
ISR_NOERR 18
ISR_NOERR 19
ISR_NOERR 20
ISR_ERR   21
ISR_NOERR 22
ISR_NOERR 23
ISR_NOERR 24
ISR_NOERR 25
ISR_NOERR 26
ISR_NOERR 27
ISR_NOERR 28
ISR_ERR   29
ISR_ERR   30
ISR_NOERR 31

/* ------------------------------------------------------------------------- */
/* ACPI -> XSDT/RSDT -> MCFG -> ECAM discovery.                              */
/*                                                                             */
/* This is intentionally read-only. It is derived from the discovery shape in */
/* llm.asm/00-engine/baremetal/discovery.inc at the pinned upstream revision. */
/* No BAR sizing writes, command-register changes or DMA are permitted here.  */
/* ------------------------------------------------------------------------- */
.type validate_sdt, @function
validate_sdt:
    testq %rdi, %rdi
    jz .Lsdt_bad
    movabsq $0x400000000, %rax          /* bootstrap map limit: 16 GiB */
    cmpq %rax, %rdi
    jae .Lsdt_bad
    movl 4(%rdi), %ecx
    cmpl $36, %ecx
    jb .Lsdt_bad
    cmpl $0x100000, %ecx                /* 1 MiB sanity bound */
    ja .Lsdt_bad
    movq %rdi, %rdx
    addq %rcx, %rdx
    jc .Lsdt_bad
    movabsq $0x400000000, %rax
    cmpq %rax, %rdx
    ja .Lsdt_bad
    movq %rdi, %rsi
    xorl %eax, %eax
.Lsdt_sum:
    addb (%rsi), %al
    incq %rsi
    decl %ecx
    jnz .Lsdt_sum
    testb %al, %al
    setz %al
    movzbl %al, %eax
    ret
.Lsdt_bad:
    xorl %eax, %eax
    ret
.size validate_sdt, .-validate_sdt

/* RDI=start, RSI=end-exclusive. Mark intersecting 2 MiB leaves UC and flush. */
.global crn_bm_mark_phys_uc
.type crn_bm_mark_phys_uc, @function
crn_bm_mark_phys_uc:
mark_ecam_uc:
    cmpq %rdi, %rsi
    jbe .Luc_done
    andq $-2097152, %rdi
    addq $2097151, %rsi
    jc .Luc_done
    andq $-2097152, %rsi
    movabsq $0x400000000, %rax
    cmpq %rax, %rsi
    jbe .Luc_loop
    movq %rax, %rsi
.Luc_loop:
    cmpq %rsi, %rdi
    jae .Luc_flush
    movq %rdi, %rax
    shrq $21, %rax
    cmpq $8192, %rax
    jae .Luc_flush
    leaq pd_tables(%rip), %rdx
    movq (%rdx,%rax,8), %rcx
    andq $-2097152, %rcx
    orq $0x9B, %rcx                    /* P | RW | PWT | PCD | PS */
    movq %rcx, (%rdx,%rax,8)
    addq $2097152, %rdi
    jmp .Luc_loop
.Luc_flush:
    leaq pml4_table(%rip), %rax
    movq %rax, %cr3
.Luc_done:
    ret
.size crn_bm_mark_phys_uc, .-crn_bm_mark_phys_uc

/* RDI = one 16-byte MCFG allocation entry. */
.type enumerate_mcfg_allocation, @function
enumerate_mcfg_allocation:
    pushq %rbp
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    subq $8, %rsp

    movq 0(%rdi), %r12                  /* ECAM segment base */
    movzwl 8(%rdi), %r13d               /* segment */
    movzbl 10(%rdi), %r14d              /* start bus */
    movzbl 11(%rdi), %r15d              /* end bus */
    cmpl %r15d, %r14d
    ja .Lalloc_done

    /* Upstream llm.asm uses base + absolute_bus<<20 for MCFG ECAM. */
    movq %r14, %rax
    shlq $20, %rax
    addq %r12, %rax
    jc .Lalloc_unmapped
    movq %rax, %rdi                     /* range start */
    movq %r15, %rax
    incq %rax
    shlq $20, %rax
    addq %r12, %rax
    jc .Lalloc_unmapped
    movq %rax, %rsi                     /* range end */
    movabsq $0x400000000, %rcx
    cmpq %rcx, %rsi
    ja .Lalloc_unmapped
    call mark_ecam_uc

    leaq msg_ecam_base(%rip), %rsi
    call serial_write_cstr
    movq %r12, %rdi
    call serial_write_hex64
    leaq msg_ecam_segment(%rip), %rsi
    call serial_write_cstr
    movq %r13, %rdi
    call serial_write_hex64
    leaq msg_ecam_bus_start(%rip), %rsi
    call serial_write_cstr
    movq %r14, %rdi
    call serial_write_hex64
    leaq msg_ecam_bus_end(%rip), %rsi
    call serial_write_cstr
    movq %r15, %rdi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr

.Lbus_loop:
    xorl %ebx, %ebx                    /* device */
.Ldev_loop:
    xorl %ebp, %ebp                    /* function */
.Lfn_loop:
    movq %r14, %r11
    shlq $20, %r11
    addq %r12, %r11
    movq %rbx, %rax
    shlq $15, %rax
    addq %rax, %r11
    movq %rbp, %rax
    shlq $12, %rax
    addq %rax, %r11

    cmpw $0xFFFF, (%r11)
    je .Lfn_absent

    movl g_pci_count(%rip), %eax
    cmpl $512, %eax
    jae .Lpci_truncate
    incl %eax
    movl %eax, g_pci_count(%rip)

    movl (%r11), %r10d                 /* device:vendor */
    movl 8(%r11), %r9d
    shrl $8, %r9d                      /* class:subclass:progIF */

    /* Alpha.3.7 QEMU NIC: remember the first transitional virtio-net
     * function (1af4:1000). The actual driver owns all writes later. */
    cmpl $0x10001AF4, %r10d
    jne .Lnot_vnet_legacy
    cmpq $0, g_vnet_cfg(%rip)
    jne .Lnot_vnet_legacy
    movq %r11, g_vnet_cfg(%rip)
.Lnot_vnet_legacy:

    movl %r10d, %eax
    andl $0xFFFF, %eax
    cmpl $0x10DE, %eax
    jne .Lnot_nvidia
    incl g_pci_nvidia(%rip)
    /* Remember the first NVIDIA display function for the GA10x executor
     * probe. Discovery remains strictly read-only in alpha.3.13. */
    movl %r9d, %ecx
    shrl $16, %ecx
    cmpl $0x03, %ecx
    jne .Lnot_nvidia
    cmpq $0, g_nvidia_cfg(%rip)
    jne .Lnot_nvidia
    movq %r11, g_nvidia_cfg(%rip)
    movl %r10d, g_nvidia_id(%rip)

    /* Preserve enough read-only PCI facts for the next destructive-init
     * milestone. No config/MMIO writes happen here. */
    movzwl 4(%r11), %eax
    movl %eax, g_nvidia_command(%rip)
    movq %r13, %rax
    shlq $16, %rax
    movq %r14, %rcx
    shlq $8, %rcx
    orq %rcx, %rax
    movq %rbx, %rcx
    shlq $3, %rcx
    orq %rcx, %rax
    orq %rbp, %rax
    movq %rax, g_nvidia_bdf(%rip)

    movl 0x10(%r11), %eax
    testl $1, %eax
    jnz .Lnvidia_bar0_done            /* I/O BAR: not usable as GPU MMIO */
    movl %eax, %ecx
    andl $0xFFFFFFF0, %eax
    movq %rax, %rdx
    andl $0x6, %ecx
    cmpl $0x4, %ecx                    /* 64-bit memory BAR */
    jne .Lnvidia_bar0_store
    movl 0x14(%r11), %eax
    shlq $32, %rax
    orq %rax, %rdx
.Lnvidia_bar0_store:
    movq %rdx, g_nvidia_bar0(%rip)
.Lnvidia_bar0_done:
.Lnot_nvidia:
    movl %r9d, %eax
    shrl $16, %eax
    cmpl $0x02, %eax
    jne .Lnot_net
    incl g_pci_net(%rip)
.Lnot_net:
    cmpl $0x03, %eax
    jne .Lnot_display
    incl g_pci_display(%rip)
.Lnot_display:
    cmpl $0x000C0330, %r9d
    jne .Lnot_xhci
    incl g_pci_xhci(%rip)
.Lnot_xhci:

    movl g_pci_printed(%rip), %eax
    cmpl $64, %eax
    jae .Lafter_print
    incl %eax
    movl %eax, g_pci_printed(%rip)

    leaq msg_pci_fn(%rip), %rsi
    call serial_write_cstr
    movq %r13, %rdi
    shlq $16, %rdi
    movq %r14, %rax
    shlq $8, %rax
    orq %rax, %rdi
    movq %rbx, %rax
    shlq $3, %rax
    orq %rax, %rdi
    orq %rbp, %rdi
    call serial_write_hex64
    leaq msg_pci_id(%rip), %rsi
    call serial_write_cstr
    movl %r10d, %edi
    call serial_write_hex64
    leaq msg_pci_class(%rip), %rsi
    call serial_write_cstr
    movl %r9d, %edi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
.Lafter_print:

    testq %rbp, %rbp
    jnz .Lfn_next
    movzbl 14(%r11), %eax              /* multifunction bit */
    testb $0x80, %al
    jz .Ldev_next
.Lfn_next:
    incq %rbp
    cmpq $8, %rbp
    jb .Lfn_loop
    jmp .Ldev_next

.Lfn_absent:
    testq %rbp, %rbp
    jz .Ldev_next
    incq %rbp
    cmpq $8, %rbp
    jb .Lfn_loop
.Ldev_next:
    incq %rbx
    cmpq $32, %rbx
    jb .Ldev_loop
    incq %r14
    cmpq %r15, %r14
    jbe .Lbus_loop
    jmp .Lalloc_done

.Lpci_truncate:
    movl $1, g_pci_truncated(%rip)
    jmp .Lalloc_done

.Lalloc_unmapped:
    leaq msg_ecam_unmapped(%rip), %rsi
    call serial_write_cstr
.Lalloc_done:
    addq $8, %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    popq %rbp
    ret
.size enumerate_mcfg_allocation, .-enumerate_mcfg_allocation

/* RDI = CRN BootInfo*. Soft-fails when ACPI/MCFG is unavailable. */
.type discover_acpi_pcie, @function
discover_acpi_pcie:
    pushq %rbp
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    subq $8, %rsp

    movl $0, g_pci_count(%rip)
    movl $0, g_pci_nvidia(%rip)
    movq $0, g_nvidia_cfg(%rip)
    movl $0, g_nvidia_id(%rip)
    movq $0, g_nvidia_bdf(%rip)
    movq $0, g_nvidia_bar0(%rip)
    movl $0, g_nvidia_command(%rip)
    movl $0, g_pci_net(%rip)
    movl $0, g_pci_display(%rip)
    movl $0, g_pci_xhci(%rip)
    movl $0, g_pci_printed(%rip)
    movl $0, g_pci_truncated(%rip)
    movq $0, g_root_sdt(%rip)
    movq $0, g_mcfg(%rip)
    movq $0, g_vnet_cfg(%rip)

    movq CRN_BI_RSDP(%rdi), %rbx
    testq %rbx, %rbx
    jz .Lpcie_no_acpi
    movabsq $0x2052545020445352, %rax   /* "RSD PTR " */
    cmpq %rax, (%rbx)
    jne .Lpcie_no_acpi

    /* Prefer XSDT. */
    cmpb $2, 15(%rbx)
    jb .Ltry_rsdt
    movq 24(%rbx), %rdi
    call validate_sdt
    testl %eax, %eax
    jz .Ltry_rsdt
    cmpl $0x54445358, (%rdi)            /* "XSDT" */
    jne .Ltry_rsdt
    movq %rdi, g_root_sdt(%rip)
    movl $8, g_root_entry_size(%rip)
    jmp .Lroot_ready

.Ltry_rsdt:
    movl 16(%rbx), %edi
    testq %rdi, %rdi
    jz .Lpcie_no_root
    call validate_sdt
    testl %eax, %eax
    jz .Lpcie_no_root
    cmpl $0x54445352, (%rdi)            /* "RSDT" */
    jne .Lpcie_no_root
    movq %rdi, g_root_sdt(%rip)
    movl $4, g_root_entry_size(%rip)

.Lroot_ready:
    leaq msg_acpi_root(%rip), %rsi
    call serial_write_cstr
    movq g_root_sdt(%rip), %rdi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr

    movq g_root_sdt(%rip), %r12
    movl 4(%r12), %r13d
    subl $36, %r13d
    jb .Lpcie_no_root
    leaq 36(%r12), %r14
    movl g_root_entry_size(%rip), %r15d
.Lroot_scan:
    cmpl %r15d, %r13d
    jb .Lpcie_no_mcfg
    cmpl $8, %r15d
    jne .Lroot_read32
    movq (%r14), %rdi
    jmp .Lroot_have_ptr
.Lroot_read32:
    movl (%r14), %edi
.Lroot_have_ptr:
    testq %rdi, %rdi
    jz .Lroot_next
    call validate_sdt
    testl %eax, %eax
    jz .Lroot_next
    cmpl $0x4746434D, (%rdi)            /* "MCFG" */
    jne .Lroot_next
    movq %rdi, g_mcfg(%rip)
    jmp .Lmcfg_ready
.Lroot_next:
    addq %r15, %r14
    subl %r15d, %r13d
    jmp .Lroot_scan

.Lmcfg_ready:
    leaq msg_mcfg(%rip), %rsi
    call serial_write_cstr
    movq g_mcfg(%rip), %rdi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr

    movq g_mcfg(%rip), %r12
    movl 4(%r12), %r13d
    cmpl $60, %r13d
    jb .Lpcie_bad_mcfg
    subl $44, %r13d
    movl %r13d, %eax
    andl $15, %eax
    jnz .Lpcie_bad_mcfg
    shrl $4, %r13d
    cmpl $32, %r13d
    jbe .Lmcfg_count_ok
    movl $32, %r13d
.Lmcfg_count_ok:
    leaq 44(%r12), %r14
.Lmcfg_alloc_loop:
    testl %r13d, %r13d
    jz .Lpcie_summary
    movq %r14, %rdi
    call enumerate_mcfg_allocation
    addq $16, %r14
    decl %r13d
    jmp .Lmcfg_alloc_loop

.Lpcie_summary:
    leaq msg_pci_total(%rip), %rsi
    call serial_write_cstr
    movl g_pci_count(%rip), %edi
    call serial_write_hex64
    leaq msg_pci_nvidia(%rip), %rsi
    call serial_write_cstr
    movl g_pci_nvidia(%rip), %edi
    call serial_write_hex64
    leaq msg_pci_net(%rip), %rsi
    call serial_write_cstr
    movl g_pci_net(%rip), %edi
    call serial_write_hex64
    leaq msg_pci_display(%rip), %rsi
    call serial_write_cstr
    movl g_pci_display(%rip), %edi
    call serial_write_hex64
    leaq msg_pci_xhci(%rip), %rsi
    call serial_write_cstr
    movl g_pci_xhci(%rip), %edi
    call serial_write_hex64
    leaq msg_pci_truncated(%rip), %rsi
    call serial_write_cstr
    movl g_pci_truncated(%rip), %edi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr
    jmp .Lpcie_done

.Lpcie_no_acpi:
    leaq msg_pcie_no_acpi(%rip), %rsi
    call serial_write_cstr
    jmp .Lpcie_done
.Lpcie_no_root:
    leaq msg_pcie_no_root(%rip), %rsi
    call serial_write_cstr
    jmp .Lpcie_done
.Lpcie_no_mcfg:
    leaq msg_pcie_no_mcfg(%rip), %rsi
    call serial_write_cstr
    jmp .Lpcie_done
.Lpcie_bad_mcfg:
    leaq msg_pcie_bad_mcfg(%rip), %rsi
    call serial_write_cstr
.Lpcie_done:
    addq $8, %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    popq %rbp
    ret
.size discover_acpi_pcie, .-discover_acpi_pcie


.extern network_join_bringup
.if CRN_NET_IP
.extern network_ip_join_bringup
.endif

/* ------------------------------------------------------------------------- */
/* SMP bring-up: MADT -> Local APIC -> INIT-SIPI-SIPI -> AP long mode.        */
/* Derived from llm.asm/02-baremetal-os/smp.asm at the pinned MIT revision.   */
/* Alpha.3.6 does not dispatch CRN work to APs yet; they announce online and  */
/* park in HLT so CPU bring-up can be tested independently from scheduling.    */
/* ------------------------------------------------------------------------- */

/* RDI = RSDP pointer. Returns RAX=MADT or 0. */
.type find_madt, @function
find_madt:
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    movq %rdi, %rbx
    testq %rbx, %rbx
    jz .Lmadt_none

    cmpb $2, 15(%rbx)
    jb .Lmadt_rsdt
    movq 24(%rbx), %r12
    movq %r12, %rdi
    call validate_sdt
    testl %eax, %eax
    jz .Lmadt_rsdt
    cmpl $0x54445358, (%r12)           /* XSDT */
    jne .Lmadt_rsdt
    movl 4(%r12), %r13d
    subl $36, %r13d
    jb .Lmadt_none
    leaq 36(%r12), %r14
.Lmadt_xsdt_loop:
    cmpl $8, %r13d
    jb .Lmadt_none
    movq (%r14), %rdi
    testq %rdi, %rdi
    jz .Lmadt_xsdt_next
    call validate_sdt
    testl %eax, %eax
    jz .Lmadt_xsdt_next
    cmpl $0x43495041, (%rdi)           /* APIC */
    je .Lmadt_found
.Lmadt_xsdt_next:
    addq $8, %r14
    subl $8, %r13d
    jmp .Lmadt_xsdt_loop

.Lmadt_rsdt:
    movl 16(%rbx), %r12d
    testq %r12, %r12
    jz .Lmadt_none
    movq %r12, %rdi
    call validate_sdt
    testl %eax, %eax
    jz .Lmadt_none
    cmpl $0x54445352, (%r12)           /* RSDT */
    jne .Lmadt_none
    movl 4(%r12), %r13d
    subl $36, %r13d
    jb .Lmadt_none
    leaq 36(%r12), %r14
.Lmadt_rsdt_loop:
    cmpl $4, %r13d
    jb .Lmadt_none
    movl (%r14), %edi
    testq %rdi, %rdi
    jz .Lmadt_rsdt_next
    call validate_sdt
    testl %eax, %eax
    jz .Lmadt_rsdt_next
    cmpl $0x43495041, (%rdi)
    je .Lmadt_found
.Lmadt_rsdt_next:
    addq $4, %r14
    subl $4, %r13d
    jmp .Lmadt_rsdt_loop

.Lmadt_found:
    movq %rdi, %rax
    jmp .Lmadt_ret
.Lmadt_none:
    xorq %rax, %rax
.Lmadt_ret:
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    ret
.size find_madt, .-find_madt

/* Parse MADT into APIC-ID byte array. RDI=MADT, ESI=BSP APIC ID. */
.type parse_madt_cpus, @function
parse_madt_cpus:
    movl $0, g_smp_detected(%rip)
    movl $0, g_smp_ap_count(%rip)

    movl 4(%rdi), %eax
    cmpl $44, %eax
    jb .Lparse_madt_done
    leaq (%rdi,%rax), %r8
    leaq 44(%rdi), %r9
.Lmadt_entry_loop:
    leaq 2(%r9), %rax
    cmpq %r8, %rax
    ja .Lparse_madt_done
    movzbl 0(%r9), %ecx
    movzbl 1(%r9), %edx
    cmpl $2, %edx
    jb .Lparse_madt_done
    leaq (%r9,%rdx), %rax
    cmpq %r8, %rax
    ja .Lparse_madt_done

    cmpl $0, %ecx
    je .Lmadt_lapic
    cmpl $9, %ecx
    je .Lmadt_x2apic
    jmp .Lmadt_next

.Lmadt_lapic:
    cmpl $8, %edx
    jb .Lmadt_next
    movl 4(%r9), %eax
    testl $3, %eax
    jz .Lmadt_next
    movzbl 3(%r9), %eax
    jmp .Lmadt_record

.Lmadt_x2apic:
    cmpl $16, %edx
    jb .Lmadt_next
    movl 8(%r9), %ecx
    testl $3, %ecx
    jz .Lmadt_next
    movl 4(%r9), %eax
    cmpl $255, %eax
    ja .Lmadt_next

.Lmadt_record:
    incl g_smp_detected(%rip)
    cmpl %esi, %eax
    je .Lmadt_next
    movl g_smp_ap_count(%rip), %ecx
    cmpl $(CRN_MAX_CPUS - 1), %ecx
    jae .Lmadt_next
    leaq g_smp_apic_ids(%rip), %r10
    movb %al, (%r10,%rcx)
    incl %ecx
    movl %ecx, g_smp_ap_count(%rip)

.Lmadt_next:
    addq %rdx, %r9
    jmp .Lmadt_entry_loop

.Lparse_madt_done:
    ret
.size parse_madt_cpus, .-parse_madt_cpus

/* PIT channel-2 delay borrowed from llm.asm drivers.asm. */
.type pit_wait_ticks, @function
pit_wait_ticks:
    movl %edi, %ecx
    movw $PIT_PORT_B, %dx
    inb %dx, %al
    andb $0xFC, %al
    outb %al, %dx
    orb $0x01, %al
    outb %al, %dx

    movw $PIT_CMD, %dx
    movb $0xB0, %al
    outb %al, %dx
    movw $PIT_CH2_DATA, %dx
    movb %cl, %al
    outb %al, %dx
    movb %ch, %al
    outb %al, %dx
.Lpit_wait:
    movw $PIT_PORT_B, %dx
    inb %dx, %al
    testb $0x20, %al
    jz .Lpit_wait
    ret
.size pit_wait_ticks, .-pit_wait_ticks

.global pit_delay_us
.type pit_delay_us, @function
pit_delay_us:
    pushq %rbx
    movq %rdi, %rax
    movq $PIT_FREQ_HZ, %rcx
    mulq %rcx
    movq $1000000, %rcx
    divq %rcx
    testq %rax, %rax
    jnz .Lpit_have_ticks
    movq $1, %rax
.Lpit_have_ticks:
    movq %rax, %rbx
.Lpit_chunk:
    testq %rbx, %rbx
    jz .Lpit_done
    movq %rbx, %rdi
    cmpq $50000, %rdi
    jbe .Lpit_run
    movq $50000, %rdi
.Lpit_run:
    subq %rdi, %rbx
    call pit_wait_ticks
    jmp .Lpit_chunk
.Lpit_done:
    popq %rbx
    ret
.size pit_delay_us, .-pit_delay_us

/* R13 = xAPIC MMIO base. */
.type apic_wait_icr, @function
apic_wait_icr:
    movl $1000000, %ecx
.Licr_wait:
    movl APIC_REG_ICR_LO(%r13), %eax
    testl $0x1000, %eax
    jz .Licr_idle
    pause
    decl %ecx
    jnz .Licr_wait
.Licr_idle:
    ret
.size apic_wait_icr, .-apic_wait_icr

/* DIL=destination APIC id; ESI=ICR low. R13=xAPIC base. */
.type apic_send_ipi, @function
apic_send_ipi:
    movl $0, APIC_REG_ESR(%r13)
    movzbl %dil, %eax
    shll $24, %eax
    movl %eax, APIC_REG_ICR_HI(%r13)
    movl %esi, APIC_REG_ICR_LO(%r13)
    jmp apic_wait_icr
.size apic_send_ipi, .-apic_send_ipi

.type install_ap_trampoline, @function
install_ap_trampoline:
    leaq ap_trampoline_start(%rip), %rsi
    movq $TRAMP_BASE, %rdi
    leaq ap_trampoline_end(%rip), %rcx
    subq %rsi, %rcx
    rep movsb

    leaq pml4_table(%rip), %rax
    movl %eax, TRAMP_PML4
    leaq ap_entry64(%rip), %rax
    movq %rax, TRAMP_ENTRY64
    mfence
    ret
.size install_ap_trampoline, .-install_ap_trampoline

/* RDI = BootInfo*. Returns EAX=online CPUs including BSP. */
.type smp_bringup, @function
smp_bringup:
    pushq %rbp
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    subq $8, %rsp

    movl $1, g_smp_online(%rip)
    movl $1, g_smp_detected(%rip)
    movl $0, g_smp_ap_count(%rip)
    movl $1, g_smp_next_slot(%rip)
    movq $0, g_smp_apic_base(%rip)
.if CRN_RUST_CORE
    movl $0, g_cpu_pool_gen(%rip)
    movl $0, g_cpu_pool_stop(%rip)
    movq $0, g_cpu_pool_next(%rip)
    movq $0, g_cpu_pool_total(%rip)
    movl $0, g_cpu_pool_last_workers(%rip)
    movl $0, g_cpu_pool_last_chunks(%rip)
.endif

    movl $0x1B, %ecx
    rdmsr
    movl %eax, %ebx
    shlq $32, %rdx
    orq %rdx, %rax
    testl $(1 << 10), %ebx
    jnz .Lsmp_x2apic
    andq $-4096, %rax
    testq %rax, %rax
    jnz .Lsmp_have_apic
    movq $APIC_DEFAULT_BASE, %rax
.Lsmp_have_apic:
    movq %rax, g_smp_apic_base(%rip)
    movq %rax, %r13
    movl APIC_REG_SVR(%r13), %eax
    orl $0x1FF, %eax
    movl %eax, APIC_REG_SVR(%r13)
    movl APIC_REG_ID(%r13), %eax
    shrl $24, %eax
    movl %eax, g_smp_bsp_apic(%rip)

    movq CRN_BI_RSDP(%rdi), %rdi
    call find_madt
    testq %rax, %rax
    jz .Lsmp_no_madt
    movq %rax, g_smp_madt(%rip)
    movq %rax, %rdi
    movl g_smp_bsp_apic(%rip), %esi
    call parse_madt_cpus

    leaq msg_smp_madt(%rip), %rsi
    call serial_write_cstr
    movq g_smp_madt(%rip), %rdi
    call serial_write_hex64
    leaq msg_smp_lapic(%rip), %rsi
    call serial_write_cstr
    movq g_smp_apic_base(%rip), %rdi
    call serial_write_hex64
    leaq msg_smp_bsp(%rip), %rsi
    call serial_write_cstr
    movl g_smp_bsp_apic(%rip), %edi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr

    leaq msg_smp_detected(%rip), %rsi
    call serial_write_cstr
    movl g_smp_detected(%rip), %edi
    call serial_write_hex64
    leaq msg_smp_aps(%rip), %rsi
    call serial_write_cstr
    movl g_smp_ap_count(%rip), %edi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr

    movl g_smp_ap_count(%rip), %r15d
    movl %r15d, %eax
    incl %eax
    movl %eax, g_smp_target_aps(%rip)
    testl %r15d, %r15d
    jz .Lsmp_summary

    call install_ap_trampoline

    xorl %ebx, %ebx
.Lsmp_init_loop:
    cmpl %r15d, %ebx
    jae .Lsmp_init_delay
    leaq g_smp_apic_ids(%rip), %rax
    movzbl (%rax,%rbx), %edi
    movl $0x00004500, %esi
    call apic_send_ipi
    incl %ebx
    jmp .Lsmp_init_loop

.Lsmp_init_delay:
    movq $10000, %rdi
    call pit_delay_us

    xorl %ebx, %ebx
.Lsmp_sipi1_loop:
    cmpl %r15d, %ebx
    jae .Lsmp_sipi1_delay
    leaq g_smp_apic_ids(%rip), %rax
    movzbl (%rax,%rbx), %edi
    movl $(0x00004600 | TRAMP_VECTOR), %esi
    call apic_send_ipi
    incl %ebx
    jmp .Lsmp_sipi1_loop

.Lsmp_sipi1_delay:
    movq $200, %rdi
    call pit_delay_us

    xorl %ebx, %ebx
.Lsmp_sipi2_loop:
    cmpl %r15d, %ebx
    jae .Lsmp_wait
    leaq g_smp_apic_ids(%rip), %rax
    movzbl (%rax,%rbx), %edi
    movl $(0x00004600 | TRAMP_VECTOR), %esi
    call apic_send_ipi
    incl %ebx
    jmp .Lsmp_sipi2_loop

.Lsmp_wait:
    movl $150, %ebp
.Lsmp_wait_loop:
    movl g_smp_online(%rip), %eax
    cmpl g_smp_target_aps(%rip), %eax
    jae .Lsmp_summary
    movq $1000, %rdi
    call pit_delay_us
    decl %ebp
    jnz .Lsmp_wait_loop
    jmp .Lsmp_summary

.Lsmp_no_madt:
    leaq msg_smp_no_madt(%rip), %rsi
    call serial_write_cstr
    jmp .Lsmp_done

.Lsmp_x2apic:
    leaq msg_smp_x2apic(%rip), %rsi
    call serial_write_cstr
    jmp .Lsmp_done

.Lsmp_summary:
    leaq msg_smp_online(%rip), %rsi
    call serial_write_cstr
    movl g_smp_online(%rip), %edi
    call serial_write_hex64
    leaq msg_smp_target(%rip), %rsi
    call serial_write_cstr
    movl g_smp_target_aps(%rip), %edi
    call serial_write_hex64
    leaq msg_crlf(%rip), %rsi
    call serial_write_cstr

.Lsmp_done:
    movl g_smp_online(%rip), %eax
    addq $8, %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbx
    popq %rbp
    ret
.size smp_bringup, .-smp_bringup

/* AP long-mode endpoint. Each AP gets a private stack then announces online. */
.type ap_entry64, @function
ap_entry64:
    movl $1, %eax
    lock xaddl %eax, g_smp_next_slot(%rip)
    movl %eax, %r12d
    cmpl $CRN_MAX_CPUS, %r12d
    jae .Lap_park

    movq %r12, %rax
    shlq $15, %rax
    leaq ap_stacks(%rip), %rsp
    addq %rax, %rsp
    addq $AP_STACK_SIZE, %rsp
    andq $-16, %rsp
    xorq %rbp, %rbp

    lgdt gdt64_ptr(%rip)
    movw $0x10, %ax
    movw %ax, %ds
    movw %ax, %es
    movw %ax, %ss
    movw %ax, %fs
    movw %ax, %gs
    lidt idt64_ptr(%rip)
.if CRN_RUST_CORE
    /* APs may execute optimized Rust worker code; establish the same SSE2 CPU
     * ABI owned by the BSP instead of inheriting trampoline/firmware state. */
    movq %cr0, %rax
    andq $~((1 << 2) | (1 << 3)), %rax
    orq $(1 << 1), %rax
    movq %rax, %cr0
    movq %cr4, %rax
    orq $((1 << 9) | (1 << 10)), %rax
    movq %rax, %cr4
    fninit
.endif

    movq g_smp_apic_base(%rip), %rax
    testq %rax, %rax
    jz .Lap_park
    movl APIC_REG_ID(%rax), %ecx
    shrl $24, %ecx
    leaq g_smp_ap_seen(%rip), %rdx
    movb $1, (%rdx,%rcx)
    lock incl g_smp_online(%rip)

.if CRN_RUST_CORE
    /* Pinned llm.asm spin-barrier shape, generalized for CRN synthetic CPU
     * work. r12 is this AP's stable worker tid. */
    xorl %r13d, %r13d              /* my generation */
.Lap_worker_wait:
    movl g_cpu_pool_gen(%rip), %eax
    cmpl %r13d, %eax
    jne .Lap_worker_job
    pause
    jmp .Lap_worker_wait

.Lap_worker_job:
    cmpl $0, g_cpu_pool_stop(%rip)
    jne .Lap_park
    movl %eax, %r13d
    xorq %r15, %r15                /* partial sum */
    xorl %ebx, %ebx                /* chunk count */

    /* Mandatory first chunk per worker makes AP participation observable and
     * deterministic in the smoke test. Remaining chunks use llm.asm-style
     * lock-xadd dynamic claiming. */
    movq %r12, %r14
    imulq $CPU_POOL_CHUNK, %r14
    movq g_cpu_pool_total(%rip), %rcx
    cmpq %rcx, %r14
    jae .Lap_dynamic
    leaq CPU_POOL_CHUNK(%r14), %rsi
    cmpq %rcx, %rsi
    cmovaq %rcx, %rsi
    movq %r14, %rdi
    call crn_bm_cpu_work_range
    addq %rax, %r15
    incl %ebx

.Lap_dynamic:
    movq $CPU_POOL_CHUNK, %r14
    lock xaddq %r14, g_cpu_pool_next(%rip)
    movq g_cpu_pool_total(%rip), %rcx
    cmpq %rcx, %r14
    jae .Lap_worker_done
    leaq CPU_POOL_CHUNK(%r14), %rsi
    cmpq %rcx, %rsi
    cmovaq %rcx, %rsi
    movq %r14, %rdi
    call crn_bm_cpu_work_range
    addq %rax, %r15
    incl %ebx
    jmp .Lap_dynamic

.Lap_worker_done:
    movq %r12, %rax
    shlq $6, %rax
    leaq g_cpu_pool_slots(%rip), %rdx
    addq %rax, %rdx
    movq %r15, 0(%rdx)
    movl %ebx, 8(%rdx)
    mfence
    movl %r13d, 16(%rdx)
    jmp .Lap_worker_wait
.endif

.Lap_park:
    cli
.Lap_hlt:
    hlt
    jmp .Lap_hlt
.size ap_entry64, .-ap_entry64

.if CRN_RUST_CORE
/* ------------------------------------------------------------------------- */
/* Alpha.3.11 CPU pool: BSP participates, APs use generation/cache-line      */
/* completion slots and dynamic lock-xadd chunks, derived from llm.asm SMP.  */
/* ------------------------------------------------------------------------- */
.global crn_bm_cpu_pool_work
.type crn_bm_cpu_pool_work, @function
crn_bm_cpu_pool_work:
    pushq %rbx
    pushq %rbp
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    subq $8, %rsp                   /* nested System-V calls stay aligned */

    movq %rdi, %rbp                 /* total work items */
    movl g_smp_online(%rip), %ebx
    testl %ebx, %ebx
    jnz .Lpool_have_threads
    movl $1, %ebx
.Lpool_have_threads:
    cmpl $CRN_MAX_CPUS, %ebx
    jbe .Lpool_threads_capped
    movl $CRN_MAX_CPUS, %ebx
.Lpool_threads_capped:

    movq %rbp, g_cpu_pool_total(%rip)
    movq $0, g_cpu_pool_next(%rip)
    movl $0, g_cpu_pool_last_workers(%rip)
    movl $0, g_cpu_pool_last_chunks(%rip)

    leaq g_cpu_pool_slots(%rip), %rdi
    xorl %eax, %eax
    movl $((CRN_MAX_CPUS * 64) / 8), %ecx
    rep stosq

    cmpl $1, %ebx
    jbe .Lpool_serial

    /* Reserve one mandatory chunk for each online CPU before opening the
     * dynamic queue. */
    movl %ebx, %eax
    imulq $CPU_POOL_CHUNK, %rax
    movq %rax, g_cpu_pool_next(%rip)

    movl $1, %eax
    lock xaddl %eax, g_cpu_pool_gen(%rip)
    incl %eax
    movl %eax, %r12d                /* new generation */

    /* BSP mandatory chunk: tid 0 => [0, CHUNK). */
    xorq %r13, %r13                 /* BSP partial */
    xorl %r15d, %r15d               /* BSP chunk count */
    testq %rbp, %rbp
    jz .Lpool_bsp_dynamic
    xorl %edi, %edi
    movq $CPU_POOL_CHUNK, %rsi
    cmpq %rbp, %rsi
    cmovaq %rbp, %rsi
    call crn_bm_cpu_work_range
    addq %rax, %r13
    incl %r15d

.Lpool_bsp_dynamic:
    movq $CPU_POOL_CHUNK, %r14
    lock xaddq %r14, g_cpu_pool_next(%rip)
    cmpq %rbp, %r14
    jae .Lpool_bsp_done
    leaq CPU_POOL_CHUNK(%r14), %rsi
    cmpq %rbp, %rsi
    cmovaq %rbp, %rsi
    movq %r14, %rdi
    call crn_bm_cpu_work_range
    addq %rax, %r13
    incl %r15d
    jmp .Lpool_bsp_dynamic

.Lpool_bsp_done:
    leaq g_cpu_pool_slots(%rip), %rax
    movq %r13, 0(%rax)
    movl %r15d, 8(%rax)
    movl %r12d, 16(%rax)

    /* Wait for AP tids 1..n-1 to publish this generation. */
    movl $1, %ecx
.Lpool_wait_tid:
    cmpl %ebx, %ecx
    jae .Lpool_reduce
    movq %rcx, %rdx
    shlq $6, %rdx
    leaq g_cpu_pool_slots(%rip), %rax
    addq %rdx, %rax
.Lpool_wait_one:
    cmpl %r12d, 16(%rax)
    je .Lpool_next_tid
    pause
    jmp .Lpool_wait_one
.Lpool_next_tid:
    incl %ecx
    jmp .Lpool_wait_tid

.Lpool_reduce:
    xorq %r13, %r13                 /* final result */
    xorl %r14d, %r14d               /* workers used */
    xorl %r15d, %r15d               /* chunks total */
    xorl %ecx, %ecx
.Lpool_reduce_loop:
    cmpl %ebx, %ecx
    jae .Lpool_reduce_done
    movq %rcx, %rdx
    shlq $6, %rdx
    leaq g_cpu_pool_slots(%rip), %rax
    addq %rdx, %rax
    addq 0(%rax), %r13
    movl 8(%rax), %edx
    addl %edx, %r15d
    testl %edx, %edx
    jz .Lpool_reduce_next
    incl %r14d
.Lpool_reduce_next:
    incl %ecx
    jmp .Lpool_reduce_loop
.Lpool_reduce_done:
    movl %r14d, g_cpu_pool_last_workers(%rip)
    movl %r15d, g_cpu_pool_last_chunks(%rip)
    movq %r13, %rax
    jmp .Lpool_out

.Lpool_serial:
    xorq %rdi, %rdi
    movq %rbp, %rsi
    call crn_bm_cpu_work_range
    movl $1, g_cpu_pool_last_workers(%rip)
    movq %rbp, %rdx
    addq $(CPU_POOL_CHUNK - 1), %rdx
    shrq $6, %rdx
    movl %edx, g_cpu_pool_last_chunks(%rip)

.Lpool_out:
    addq $8, %rsp
    popq %r15
    popq %r14
    popq %r13
    popq %r12
    popq %rbp
    popq %rbx
    ret
.size crn_bm_cpu_pool_work, .-crn_bm_cpu_pool_work

.global crn_bm_cpu_pool_workers_used
.type crn_bm_cpu_pool_workers_used, @function
crn_bm_cpu_pool_workers_used:
    movl g_cpu_pool_last_workers(%rip), %eax
    ret
.size crn_bm_cpu_pool_workers_used, .-crn_bm_cpu_pool_workers_used

.global crn_bm_cpu_pool_chunks
.type crn_bm_cpu_pool_chunks, @function
crn_bm_cpu_pool_chunks:
    movl g_cpu_pool_last_chunks(%rip), %eax
    ret
.size crn_bm_cpu_pool_chunks, .-crn_bm_cpu_pool_chunks
.endif

/* Position-independent AP trampoline copied to physical 0x8000. */
.section .rodata.aptramp,"a"
.align 16
ap_trampoline_start:
.code16
    cli
    cld
    xorw %ax, %ax
    movw %ax, %ds
    movw %ax, %es
    movw %ax, %ss

    data32 lgdt (TRAMP_BASE + (tramp_gdtr - ap_trampoline_start))
    movl %cr0, %eax
    orl $1, %eax
    movl %eax, %cr0
    ljmpl $0x18, $(TRAMP_BASE + (ap_pm32 - ap_trampoline_start))

.align 4
.code32
ap_pm32:
    movw $0x20, %ax
    movw %ax, %ds
    movw %ax, %es
    movw %ax, %ss

    movl TRAMP_PML4, %eax
    movl %eax, %cr3
    movl %cr4, %eax
    orl $(1 << 5), %eax
    movl %eax, %cr4
    movl $0xC0000080, %ecx
    rdmsr
    orl $(1 << 8), %eax
    wrmsr
    movl %cr0, %eax
    orl $0x80000000, %eax
    movl %eax, %cr0
    ljmp $0x08, $(TRAMP_BASE + (ap_lm64 - ap_trampoline_start))

.align 8
.code64
ap_lm64:
    movw $0x10, %ax
    movw %ax, %ds
    movw %ax, %es
    movw %ax, %ss
    movw %ax, %fs
    movw %ax, %gs
    movq TRAMP_ENTRY64, %rax
    jmp *%rax

.align 8
tramp_gdt:
    .quad 0x0000000000000000
    .quad 0x00AF9A000000FFFF
    .quad 0x00CF92000000FFFF
    .quad 0x00CF9A000000FFFF
    .quad 0x00CF92000000FFFF
tramp_gdt_end:
tramp_gdtr:
    .word tramp_gdt_end - tramp_gdt - 1
    .long TRAMP_BASE + (tramp_gdt - ap_trampoline_start)
ap_trampoline_end:
.code64
.section .text.boot,"ax"

/* ------------------------------------------------------------------------- */
/* COM1 routines adapted from llm.asm/02-baremetal-os/drivers.asm.            */
/* ------------------------------------------------------------------------- */
.type serial_init, @function
serial_init:
    movl $0, g_serial_usable(%rip)
    movw $COM1_IER, %dx
    xorb %al, %al
    outb %al, %dx
    movw $COM1_LCR, %dx
    movb $0x80, %al
    outb %al, %dx
    movw $COM1, %dx
    movb $0x01, %al
    outb %al, %dx
    movw $COM1_IER, %dx
    xorb %al, %al
    outb %al, %dx
    movw $COM1_LCR, %dx
    movb $0x03, %al
    outb %al, %dx
    movw $COM1_FCR, %dx
    movb $0xC7, %al
    outb %al, %dx
    movw $COM1_MCR, %dx
    movb $0x03, %al
    outb %al, %dx

    /* COM1 is optional on real laptop hardware. Probe with a bounded loop
     * so missing/stuck legacy UART cannot freeze boot before GOP diagnostics. */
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
.size serial_init, .-serial_init

.type serial_putc, @function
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
.size serial_putc, .-serial_putc

/* RSI = NUL-terminated ASCII. */
.global serial_write_cstr
.type serial_write_cstr, @function
serial_write_cstr:
.Lserial_str:
    lodsb
    testb %al, %al
    jz .Lserial_str_done
    call serial_putc
    jmp .Lserial_str
.Lserial_str_done:
    ret
.size serial_write_cstr, .-serial_write_cstr

/* RDI = value. */
.global serial_write_hex64
.type serial_write_hex64, @function
serial_write_hex64:
    pushq %rbx
    movq %rdi, %rbx
    movb $'0', %al
    call serial_putc
    movb $'x', %al
    call serial_putc
    movl $60, %ecx
.Lhex_loop:
    movq %rbx, %rax
    shrq %cl, %rax
    andl $0x0f, %eax
    leaq hex_digits(%rip), %rdx
    movb (%rdx,%rax,1), %al
    call serial_putc
    subl $4, %ecx
    jns .Lhex_loop
    popq %rbx
    ret
.size serial_write_hex64, .-serial_write_hex64


/* ------------------------------------------------------------------------- */
/* Alpha.3.15.1: minimal GOP text diagnostics after ExitBootServices.         */
/* 5x7 uppercase font, 2x scale, 32-bpp RGB/BGR. No firmware calls remain.    */
/* ------------------------------------------------------------------------- */
.type fb_diag_init, @function
fb_diag_init:
    subq $8, %rsp
    movl $0, g_fb_console_enabled(%rip)
    testq %rdi, %rdi
    jz .Lfbdi_no
    cmpl $0, g_fb_phys_mapped(%rip)
    je .Lfbdi_no
    movq CRN_BI_FLAGS(%rdi), %rax
    testq $CRN_BOOT_FLAG_FRAMEBUFFER, %rax
    jz .Lfbdi_no
    movl CRN_BI_FRAMEBUFFER + CRN_FB_FORMAT(%rdi), %eax
    cmpl $CRN_FB_FORMAT_RGB, %eax
    je .Lfbdi_format_ok
    cmpl $CRN_FB_FORMAT_BGR, %eax
    jne .Lfbdi_no
.Lfbdi_format_ok:
    movq CRN_BI_FRAMEBUFFER + CRN_FB_BASE(%rdi), %rax
    testq %rax, %rax
    jz .Lfbdi_no
    movq %rax, g_fb_console_base(%rip)
    movq CRN_BI_FRAMEBUFFER + CRN_FB_SIZE(%rdi), %rax
    movq %rax, g_fb_console_size(%rip)
    movl CRN_BI_FRAMEBUFFER + CRN_FB_WIDTH(%rdi), %eax
    cmpl $640, %eax
    jb .Lfbdi_no
    movl %eax, g_fb_console_width(%rip)
    movl CRN_BI_FRAMEBUFFER + CRN_FB_HEIGHT(%rdi), %eax
    cmpl $400, %eax
    jb .Lfbdi_no
    movl %eax, g_fb_console_height(%rip)
    movl CRN_BI_FRAMEBUFFER + CRN_FB_PIXELS_PER_SCANLINE(%rdi), %eax
    cmpl g_fb_console_width(%rip), %eax
    jb .Lfbdi_no
    movl %eax, g_fb_console_stride(%rip)
    movl $0x00FFFFFF, g_fb_console_fg(%rip)
    movl $24, g_fb_cursor_x(%rip)
    movl $24, g_fb_cursor_y(%rip)
    /* Framebuffer below 16 GiB uses the shared bootstrap PDs; mark only its
     * actual range UC before drawing. High framebuffer windows were created
     * UC by setup_identity_paging64. */
    movq g_fb_console_base(%rip), %rdi
    movabsq $0x400000000, %rax
    cmpq %rax, %rdi
    jae .Lfbdi_ready
    movq g_fb_console_size(%rip), %rsi
    addq %rdi, %rsi
    jc .Lfbdi_no
    call crn_bm_mark_phys_uc
.Lfbdi_ready:
    movl $1, g_fb_console_enabled(%rip)
    movl $1, %eax
    addq $8, %rsp
    ret
.Lfbdi_no:
    xorl %eax, %eax
    addq $8, %rsp
    ret
.size fb_diag_init, .-fb_diag_init

.type fb_diag_clear, @function
fb_diag_clear:
    cmpl $0, g_fb_console_enabled(%rip)
    je .Lfbclear_done
    movq g_fb_console_base(%rip), %rdi
    movl g_fb_console_stride(%rip), %eax
    movl g_fb_console_height(%rip), %ecx
    imulq %rax, %rcx
    movq g_fb_console_size(%rip), %rdx
    shrq $2, %rdx
    cmpq %rdx, %rcx
    jbe .Lfbclear_count_ok
    movq %rdx, %rcx
.Lfbclear_count_ok:
    xorl %eax, %eax
    rep stosl
    movl $24, g_fb_cursor_x(%rip)
    movl $24, g_fb_cursor_y(%rip)
.Lfbclear_done:
    ret
.size fb_diag_clear, .-fb_diag_clear

/* DIL = ASCII. Only the fixed uppercase diagnostic alphabet is rendered. */
.type fb_diag_draw_char, @function
fb_diag_draw_char:
    pushq %rbx
    movzbl %dil, %eax
    cmpl $32, %eax
    jb .Lfbchar_done
    cmpl $90, %eax
    ja .Lfbchar_done
    movl g_fb_cursor_x(%rip), %r10d
    movl g_fb_cursor_y(%rip), %r11d
    movl g_fb_console_width(%rip), %edx
    leal 12(%r10), %ecx
    cmpl %edx, %ecx
    jae .Lfbchar_done
    movl g_fb_console_height(%rip), %edx
    leal 14(%r11), %ecx
    cmpl %edx, %ecx
    jae .Lfbchar_done
    subl $32, %eax
    imull $7, %eax, %eax
    leaq fb_font5x7(%rip), %rsi
    addq %rax, %rsi
    movq g_fb_console_base(%rip), %r8
    movl g_fb_console_stride(%rip), %r9d
    movl g_fb_console_fg(%rip), %ebx
    xorl %ecx, %ecx
.Lfbchar_row:
    cmpl $7, %ecx
    jae .Lfbchar_advance
    xorl %edi, %edi
.Lfbchar_col:
    cmpl $5, %edi
    jae .Lfbchar_next_row
    movzbl (%rsi,%rcx,1), %edx
    movl $4, %eax
    subl %edi, %eax
    btl %eax, %edx
    jnc .Lfbchar_next_col
    movl %ecx, %eax
    leal (%r11,%rax,2), %eax
    imulq %r9, %rax
    movl %edi, %edx
    leal (%r10,%rdx,2), %edx
    addq %rdx, %rax
    shlq $2, %rax
    addq %r8, %rax
    movl %ebx, 0(%rax)
    movl %ebx, 4(%rax)
    movq %r9, %rdx
    shlq $2, %rdx
    movl %ebx, 0(%rax,%rdx,1)
    movl %ebx, 4(%rax,%rdx,1)
.Lfbchar_next_col:
    incl %edi
    jmp .Lfbchar_col
.Lfbchar_next_row:
    incl %ecx
    jmp .Lfbchar_row
.Lfbchar_advance:
    addl $12, g_fb_cursor_x(%rip)
.Lfbchar_done:
    popq %rbx
    ret
.size fb_diag_draw_char, .-fb_diag_draw_char

/* RSI = uppercase NUL-terminated string. */
.type fb_diag_write_cstr, @function
fb_diag_write_cstr:
.Lfbstr_loop:
    movzbl (%rsi), %edi
    testb %dil, %dil
    jz .Lfbstr_done
    incq %rsi
    pushq %rsi
    call fb_diag_draw_char
    popq %rsi
    jmp .Lfbstr_loop
.Lfbstr_done:
    ret
.size fb_diag_write_cstr, .-fb_diag_write_cstr

.type fb_diag_newline, @function
fb_diag_newline:
    movl $24, g_fb_cursor_x(%rip)
    addl $18, g_fb_cursor_y(%rip)
    ret
.size fb_diag_newline, .-fb_diag_newline

/* RDI=value, emits 16 uppercase hex digits without 0x. */
.type fb_diag_write_hex64, @function
fb_diag_write_hex64:
    movq %rdi, %r8
    leaq g_fb_hexbuf(%rip), %r9
    movl $60, %ecx
    xorl %edx, %edx
.Lfbhex_fill:
    movq %r8, %rax
    shrq %cl, %rax
    andl $0x0F, %eax
    leaq hex_digits(%rip), %r10
    movb (%r10,%rax,1), %al
    movb %al, (%r9,%rdx,1)
    incl %edx
    subl $4, %ecx
    jns .Lfbhex_fill
    movb $0, 16(%r9)
    movq %r9, %rsi
    jmp fb_diag_write_cstr
.size fb_diag_write_hex64, .-fb_diag_write_hex64

/* RSI=label, RDI=value. */
.type fb_diag_line_hex, @function
fb_diag_line_hex:
    pushq %rdi
    call fb_diag_write_cstr
    movq (%rsp), %rdi
    call fb_diag_write_hex64
    addq $8, %rsp
    jmp fb_diag_newline
.size fb_diag_line_hex, .-fb_diag_line_hex

.if CRN_RUST_CORE
.global fb_diag_show_ga10x
.type fb_diag_show_ga10x, @function
fb_diag_show_ga10x:
    subq $8, %rsp
    cmpl $0, g_fb_console_enabled(%rip)
    je .Lfbsummary_done
    call fb_diag_clear
    leaq fb_msg_title(%rip), %rsi
    call fb_diag_write_cstr
    call fb_diag_newline
    leaq fb_msg_mode(%rip), %rsi
    call fb_diag_write_cstr
    call fb_diag_newline
    call fb_diag_newline

    leaq fb_msg_device(%rip), %rsi
    movl g_nvidia_id(%rip), %edi
    call fb_diag_line_hex
    leaq fb_msg_bdf(%rip), %rsi
    movq g_nvidia_bdf(%rip), %rdi
    call fb_diag_line_hex
    leaq fb_msg_bar0(%rip), %rsi
    movq g_nvidia_bar0(%rip), %rdi
    call fb_diag_line_hex
    leaq fb_msg_probe(%rip), %rsi
    call crn_bm_ga10x_probe_state
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_substrate(%rip), %rsi
.if CRN_GA10X_SUBSTRATE
    call crn_bm_ga10x_substrate_selftest
    movl %eax, %edi
.else
    xorl %edi, %edi
.endif
    call fb_diag_line_hex

    call fb_diag_newline
    leaq fb_msg_status(%rip), %rsi

    call crn_bm_ga10x_hw_gate_status
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_reason(%rip), %rsi
    call crn_bm_ga10x_hw_gate_reason
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_orig(%rip), %rsi
    call crn_bm_ga10x_hw_gate_orig_cmd
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_enabled(%rip), %rsi
    call crn_bm_ga10x_hw_gate_enabled_cmd
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_pmc(%rip), %rsi
    call crn_bm_ga10x_hw_gate_pmc_boot0
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_restored(%rip), %rsi
    call crn_bm_ga10x_hw_gate_restored_cmd
    movl %eax, %edi
    call fb_diag_line_hex

.if CRN_GA10X_PREFLIGHT
    call fb_diag_newline
    leaq fb_msg_fwpre_status(%rip), %rsi
    call crn_bm_ga10x_fw_preflight_status
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwpre_reason(%rip), %rsi
    call crn_bm_ga10x_fw_preflight_reason
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwpre_boot42(%rip), %rsi
    call crn_bm_ga10x_fw_preflight_boot42
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwpre_vram(%rip), %rsi
    call crn_bm_ga10x_fw_preflight_vram_mib
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwpre_fsp(%rip), %rsi
    call crn_bm_ga10x_fw_preflight_fsp_boot
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwpre_wprp(%rip), %rsi
    call crn_bm_ga10x_fw_preflight_wpr2_pfb
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwpre_wprh(%rip), %rsi
    call crn_bm_ga10x_fw_preflight_wpr2_hub
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwpre_gsp(%rip), %rsi
    call crn_bm_ga10x_fw_preflight_gsp_hwcfg2
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwpre_priv(%rip), %rsi
    call crn_bm_ga10x_fw_preflight_priv_mask
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwpre_vbios(%rip), %rsi
    call crn_bm_ga10x_fw_preflight_vbios_off
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwpre_pcir(%rip), %rsi
    call crn_bm_ga10x_fw_preflight_pcir_off
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwpre_restore(%rip), %rsi
    call crn_bm_ga10x_fw_preflight_restored_cmd
    movl %eax, %edi
    call fb_diag_line_hex

    call crn_bm_ga10x_fw_preflight_status
    cmpl $0xFF, %eax
    jne .Lfb_fwpre_blocked
    call crn_bm_ga10x_fw_preflight_reason
    testl %eax, %eax
    jne .Lfb_fwpre_blocked
    leaq fb_msg_fwpre_pass(%rip), %rsi
    call fb_diag_write_cstr
    call fb_diag_newline
    jmp .Lfb_fwpre_done
.Lfb_fwpre_blocked:
    leaq fb_msg_fwpre_blocked(%rip), %rsi
    call fb_diag_write_cstr
    call fb_diag_newline
.Lfb_fwpre_done:
.endif

.if CRN_GA10X_FWSEC_DISCOVERY
    call fb_diag_newline
    leaq fb_msg_fwdisc_status(%rip), %rsi
    call crn_bm_ga10x_fwsec_discovery_status
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwdisc_reason(%rip), %rsi
    call crn_bm_ga10x_fwsec_discovery_reason
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwdisc_bit(%rip), %rsi
    call crn_bm_ga10x_fwsec_discovery_bit_off
    movq %rax, %rdi
    call fb_diag_line_hex
    leaq fb_msg_fwdisc_desc(%rip), %rsi
    call crn_bm_ga10x_fwsec_discovery_desc_off
    movq %rax, %rdi
    call fb_diag_line_hex
    leaq fb_msg_fwdisc_img(%rip), %rsi
    call crn_bm_ga10x_fwsec_discovery_image_off
    movq %rax, %rdi
    call fb_diag_line_hex
    leaq fb_msg_fwdisc_dmem(%rip), %rsi
    call crn_bm_ga10x_fwsec_discovery_dmem_off
    movq %rax, %rdi
    call fb_diag_line_hex
    leaq fb_msg_fwdisc_if(%rip), %rsi
    call crn_bm_ga10x_fwsec_discovery_if_off
    movq %rax, %rdi
    call fb_diag_line_hex
    leaq fb_msg_fwdisc_descsize(%rip), %rsi
    call crn_bm_ga10x_fwsec_discovery_desc_size
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwdisc_ucode(%rip), %rsi
    call crn_bm_ga10x_fwsec_discovery_ucode_id
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwdisc_eng(%rip), %rsi
    call crn_bm_ga10x_fwsec_discovery_engine_mask
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwdisc_sig(%rip), %rsi
    call crn_bm_ga10x_fwsec_discovery_sig_mask
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwdisc_sigcount(%rip), %rsi
    call crn_bm_ga10x_fwsec_discovery_sig_count
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwdisc_restore(%rip), %rsi
    call crn_bm_ga10x_fwsec_discovery_restored_cmd
    movl %eax, %edi
    call fb_diag_line_hex

    call crn_bm_ga10x_fwsec_discovery_status
    cmpl $0xFF, %eax
    jne .Lfb_fwdisc_blocked
    call crn_bm_ga10x_fwsec_discovery_reason
    testl %eax, %eax
    jne .Lfb_fwdisc_blocked
    leaq fb_msg_fwdisc_pass(%rip), %rsi
    call fb_diag_write_cstr
    call fb_diag_newline
    jmp .Lfb_fwdisc_done
.Lfb_fwdisc_blocked:
    leaq fb_msg_fwdisc_blocked(%rip), %rsi
    call fb_diag_write_cstr
    call fb_diag_newline
.Lfb_fwdisc_done:
.endif

.if CRN_GA10X_FWSEC_PLAN
    call fb_diag_newline
    leaq fb_msg_fwplan_status(%rip), %rsi
    call crn_bm_ga10x_fwsec_plan_status
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwplan_reason(%rip), %rsi
    call crn_bm_ga10x_fwsec_plan_reason
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwplan_ucode(%rip), %rsi
    call crn_bm_ga10x_fwsec_plan_ucode_id
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwplan_freg(%rip), %rsi
    call crn_bm_ga10x_fwsec_plan_fuse_reg
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwplan_fraw(%rip), %rsi
    call crn_bm_ga10x_fwsec_plan_fuse_raw
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwplan_fver(%rip), %rsi
    call crn_bm_ga10x_fwsec_plan_fuse_ver
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwplan_sidx(%rip), %rsi
    call crn_bm_ga10x_fwsec_plan_sig_index
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwplan_soff(%rip), %rsi
    call crn_bm_ga10x_fwsec_plan_sig_off
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwplan_restore(%rip), %rsi
    call crn_bm_ga10x_fwsec_plan_restored_cmd
    movl %eax, %edi
    call fb_diag_line_hex

    call crn_bm_ga10x_fwsec_plan_status
    cmpl $0xFF, %eax
    jne .Lfb_fwplan_blocked
    call crn_bm_ga10x_fwsec_plan_reason
    testl %eax, %eax
    jne .Lfb_fwplan_blocked
    leaq fb_msg_fwplan_pass(%rip), %rsi
    call fb_diag_write_cstr
    call fb_diag_newline
    jmp .Lfb_fwplan_done
.Lfb_fwplan_blocked:
    leaq fb_msg_fwplan_blocked(%rip), %rsi
    call fb_diag_write_cstr
    call fb_diag_newline
.Lfb_fwplan_done:
.endif

    call crn_bm_ga10x_hw_gate_status
    cmpl $0x0F, %eax
    jne .Lfbsummary_not_pass
    call crn_bm_ga10x_hw_gate_reason
    testl %eax, %eax
    jne .Lfbsummary_not_pass
    call fb_diag_newline
    leaq fb_msg_pass(%rip), %rsi
    call fb_diag_write_cstr
    call fb_diag_newline
    jmp .Lfbsummary_done
.Lfbsummary_not_pass:
    call fb_diag_newline
    leaq fb_msg_blocked(%rip), %rsi
    call fb_diag_write_cstr
    call fb_diag_newline
.Lfbsummary_done:
    addq $8, %rsp
    ret
.size fb_diag_show_ga10x, .-fb_diag_show_ga10x
.endif

.if CRN_GA10X_FWSEC_PREP
.type fb_diag_show_fwprep, @function
fb_diag_show_fwprep:
    subq $8, %rsp
    cmpl $0, g_fb_console_enabled(%rip)
    je .Lfbprep_done
    call fb_diag_clear
    leaq fb_msg_fwprep2_title(%rip), %rsi
    call fb_diag_write_cstr
    call fb_diag_newline
    leaq fb_msg_fwprep2_sub(%rip), %rsi
    call fb_diag_write_cstr
    call fb_diag_newline
    call fb_diag_newline
    leaq fb_msg_fwprep2_status(%rip), %rsi
    call crn_bm_ga10x_fwsec_prepare_status
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwprep2_reason(%rip), %rsi
    call crn_bm_ga10x_fwsec_prepare_reason
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwprep2_vga(%rip), %rsi
    call crn_bm_ga10x_fwsec_prepare_vga_raw
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwprep2_vgaws(%rip), %rsi
    call crn_bm_ga10x_fwsec_prepare_vga_workspace
    movq %rax, %rdi
    call fb_diag_line_hex
    leaq fb_msg_fwprep2_fb(%rip), %rsi
    call crn_bm_ga10x_fwsec_prepare_usable_fb
    movq %rax, %rdi
    call fb_diag_line_hex
    leaq fb_msg_fwprep2_heap(%rip), %rsi
    call crn_bm_ga10x_fwsec_prepare_heap_bytes
    movq %rax, %rdi
    call fb_diag_line_hex
    leaq fb_msg_fwprep2_frts(%rip), %rsi
    call crn_bm_ga10x_fwsec_prepare_frts_off
    movq %rax, %rdi
    call fb_diag_line_hex
    leaq fb_msg_fwprep2_wprs(%rip), %rsi
    call crn_bm_ga10x_fwsec_prepare_wpr_start
    movq %rax, %rdi
    call fb_diag_line_hex
    leaq fb_msg_fwprep2_wpre(%rip), %rsi
    call crn_bm_ga10x_fwsec_prepare_wpr_end
    movq %rax, %rdi
    call fb_diag_line_hex
    leaq fb_msg_fwprep2_bytes(%rip), %rsi
    call crn_bm_ga10x_fwsec_prepare_fwsec_bytes
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwprep2_sig(%rip), %rsi
    call crn_bm_ga10x_fwsec_prepare_sig_off
    movl %eax, %edi
    call fb_diag_line_hex
    leaq fb_msg_fwprep2_restore(%rip), %rsi
    call crn_bm_ga10x_fwsec_prepare_restored_cmd
    movl %eax, %edi
    call fb_diag_line_hex
    call crn_bm_ga10x_fwsec_prepare_status
    cmpl $0xFF, %eax
    jne .Lfbprep_blocked
    call crn_bm_ga10x_fwsec_prepare_reason
    testl %eax, %eax
    jne .Lfbprep_blocked
    call fb_diag_newline
    leaq fb_msg_fwprep2_pass(%rip), %rsi
    call fb_diag_write_cstr
    jmp .Lfbprep_done
.Lfbprep_blocked:
    call fb_diag_newline
    leaq fb_msg_fwprep2_blocked(%rip), %rsi
    call fb_diag_write_cstr
.Lfbprep_done:
    addq $8, %rsp
    ret
.size fb_diag_show_fwprep, .-fb_diag_show_fwprep
.endif

.type fb_diag_mark_self_ready, @function
fb_diag_mark_self_ready:
    subq $8, %rsp
    cmpl $0, g_fb_console_enabled(%rip)
    je .Lfbself_done
    call fb_diag_newline
    leaq fb_msg_self_ready(%rip), %rsi
    call fb_diag_write_cstr
.Lfbself_done:
    addq $8, %rsp
    ret
.size fb_diag_mark_self_ready, .-fb_diag_mark_self_ready

.section .rodata,"a"
.align 16
fb_font5x7:
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x1F,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0x00,0x0C,0x0C,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x0E,0x11,0x13,0x15,0x19,0x11,0x0E,0x04,0x0C,0x04,0x04,0x04,0x04,0x0E
    .byte 0x0E,0x11,0x01,0x02,0x04,0x08,0x1F,0x1E,0x01,0x01,0x0E,0x01,0x01,0x1E
    .byte 0x02,0x06,0x0A,0x12,0x1F,0x02,0x02,0x1F,0x10,0x10,0x1E,0x01,0x01,0x1E
    .byte 0x0E,0x10,0x10,0x1E,0x11,0x11,0x0E,0x1F,0x01,0x02,0x04,0x08,0x08,0x08
    .byte 0x0E,0x11,0x11,0x0E,0x11,0x11,0x0E,0x0E,0x11,0x11,0x0F,0x01,0x01,0x0E
    .byte 0x00,0x0C,0x0C,0x00,0x0C,0x0C,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x1F,0x00,0x1F,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00
    .byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x0E,0x11,0x11,0x1F,0x11,0x11,0x11
    .byte 0x1E,0x11,0x11,0x1E,0x11,0x11,0x1E,0x0E,0x11,0x10,0x10,0x10,0x11,0x0E
    .byte 0x1E,0x11,0x11,0x11,0x11,0x11,0x1E,0x1F,0x10,0x10,0x1E,0x10,0x10,0x1F
    .byte 0x1F,0x10,0x10,0x1E,0x10,0x10,0x10,0x0E,0x11,0x10,0x17,0x11,0x11,0x0F
    .byte 0x11,0x11,0x11,0x1F,0x11,0x11,0x11,0x0E,0x04,0x04,0x04,0x04,0x04,0x0E
    .byte 0x01,0x01,0x01,0x01,0x11,0x11,0x0E,0x11,0x12,0x14,0x18,0x14,0x12,0x11
    .byte 0x10,0x10,0x10,0x10,0x10,0x10,0x1F,0x11,0x1B,0x15,0x15,0x11,0x11,0x11
    .byte 0x11,0x19,0x15,0x13,0x11,0x11,0x11,0x0E,0x11,0x11,0x11,0x11,0x11,0x0E
    .byte 0x1E,0x11,0x11,0x1E,0x10,0x10,0x10,0x0E,0x11,0x11,0x11,0x15,0x12,0x0D
    .byte 0x1E,0x11,0x11,0x1E,0x14,0x12,0x11,0x0F,0x10,0x10,0x0E,0x01,0x01,0x1E
    .byte 0x1F,0x04,0x04,0x04,0x04,0x04,0x04,0x11,0x11,0x11,0x11,0x11,0x11,0x0E
    .byte 0x11,0x11,0x11,0x11,0x11,0x0A,0x04,0x11,0x11,0x11,0x15,0x15,0x15,0x0A
    .byte 0x11,0x11,0x0A,0x04,0x0A,0x11,0x11,0x11,0x11,0x0A,0x04,0x04,0x04,0x04
    .byte 0x1F,0x01,0x02,0x04,0x08,0x10,0x1F
fb_msg_title:      .asciz "CRN GA10X REAL HARDWARE"
fb_msg_mode:       .asciz "GOP DIAGNOSTIC MIRROR"
fb_msg_device:     .asciz "GPU DEVICE "
fb_msg_bdf:        .asciz "BDF "
fb_msg_bar0:       .asciz "BAR0 "
fb_msg_probe:      .asciz "PROBE "
fb_msg_substrate:  .asciz "UPSTREAM SUBSTRATE "
fb_msg_status:     .asciz "HW STATUS "
fb_msg_reason:     .asciz "REASON "
fb_msg_orig:       .asciz "ORIG CMD "
fb_msg_enabled:    .asciz "ENABLE CMD "
fb_msg_pmc:        .asciz "PMC BOOT0 "
fb_msg_restored:   .asciz "RESTORE CMD "
fb_msg_pass:       .asciz "WRITE GATE PASS"
fb_msg_blocked:    .asciz "WRITE GATE NOT COMPLETE"
fb_msg_self_ready: .asciz "SELF READY"
fb_msg_fwpre_status:  .asciz "FW PRE STATUS "
fb_msg_fwpre_reason:  .asciz "FW PRE REASON "
fb_msg_fwpre_boot42:  .asciz "PMC BOOT42 "
fb_msg_fwpre_vram:    .asciz "VRAM MIB "
fb_msg_fwpre_fsp:     .asciz "FSP BOOT "
fb_msg_fwpre_wprp:    .asciz "WPR2 PFB "
fb_msg_fwpre_wprh:    .asciz "WPR2 HUB "
fb_msg_fwpre_gsp:     .asciz "GSP HWCFG2 "
fb_msg_fwpre_priv:    .asciz "PRIV MASK "
fb_msg_fwpre_vbios:   .asciz "VBIOS OFF "
fb_msg_fwpre_pcir:    .asciz "PCIR OFF "
fb_msg_fwpre_restore: .asciz "PRE RESTORE "
fb_msg_fwpre_pass:    .asciz "FW PREFLIGHT PASS"
fb_msg_fwpre_blocked: .asciz "FW PREFLIGHT BLOCKED"
fb_msg_fwdisc_status:  .asciz "FW DISC STATUS "
fb_msg_fwdisc_reason:  .asciz "FW DISC REASON "
fb_msg_fwdisc_bit:     .asciz "BIT OFF "
fb_msg_fwdisc_desc:    .asciz "FWSEC DESC "
fb_msg_fwdisc_img:     .asciz "FW IMAGE "
fb_msg_fwdisc_dmem:    .asciz "FW DMEM "
fb_msg_fwdisc_if:      .asciz "FW IF "
fb_msg_fwdisc_descsize:.asciz "DESC SIZE "
fb_msg_fwdisc_ucode:   .asciz "UCODE ID "
fb_msg_fwdisc_eng:     .asciz "ENGINE MASK "
fb_msg_fwdisc_sig:     .asciz "SIG MASK "
fb_msg_fwdisc_sigcount:.asciz "SIG COUNT "
fb_msg_fwdisc_restore: .asciz "DISC RESTORE "
fb_msg_fwdisc_pass:    .asciz "FWSEC DESC PASS"
fb_msg_fwdisc_blocked: .asciz "FWSEC DESC BLOCKED"
fb_msg_fwplan_status:   .asciz "FW PLAN STATUS "
fb_msg_fwplan_reason:   .asciz "FW PLAN REASON "
fb_msg_fwplan_ucode:    .asciz "PLAN UCODE "
fb_msg_fwplan_freg:     .asciz "FUSE REG "
fb_msg_fwplan_fraw:     .asciz "FUSE RAW "
fb_msg_fwplan_fver:     .asciz "FUSE VER "
fb_msg_fwplan_sidx:     .asciz "SIG INDEX "
fb_msg_fwplan_soff:     .asciz "SIG OFFSET "
fb_msg_fwplan_restore:  .asciz "PLAN RESTORE "
fb_msg_fwplan_pass:     .asciz "FWSEC PLAN PASS"
fb_msg_fwplan_blocked:  .asciz "FWSEC PLAN BLOCKED"
fb_msg_fwprep2_title:    .asciz "CRN GA10X FWSEC FRTS PREP"
fb_msg_fwprep2_sub:      .asciz "PINNED R610 UPSTREAM LAYOUT"
fb_msg_fwprep2_status:   .asciz "PREP STATUS "
fb_msg_fwprep2_reason:   .asciz "PREP REASON "
fb_msg_fwprep2_vga:      .asciz "VGA RAW "
fb_msg_fwprep2_vgaws:    .asciz "VGA WORKSPACE "
fb_msg_fwprep2_fb:       .asciz "USABLE FB "
fb_msg_fwprep2_heap:     .asciz "GSP HEAP "
fb_msg_fwprep2_frts:     .asciz "FRTS OFFSET "
fb_msg_fwprep2_wprs:     .asciz "WPR START "
fb_msg_fwprep2_wpre:     .asciz "WPR END "
fb_msg_fwprep2_bytes:    .asciz "FWSEC BYTES "
fb_msg_fwprep2_sig:      .asciz "SIG OFFSET "
fb_msg_fwprep2_restore:  .asciz "PREP RESTORE "
fb_msg_fwprep2_pass:     .asciz "FWSEC FRTS PREP PASS"
fb_msg_fwprep2_blocked:  .asciz "FWSEC FRTS PREP BLOCKED"

hex_digits:          .ascii "0123456789ABCDEF"
msg_alive:           .asciz "CRN bare-metal runtime alive\r\n"
msg_elf:             .asciz "runtime=ELF64 freestanding\r\n"
msg_idt_ready:       .asciz "idt=exceptions-ready\r\n"
msg_multiboot:       .asciz "handoff=multiboot-smoke\r\n"
msg_handoff_uefi:    .asciz "handoff=uefi-crn-bootinfo-v1\r\n"
msg_ebs_exited:      .asciz "boot_services=exited\r\n"
msg_private_paging:  .asciz "paging=crn-private\r\n"
msg_mmap_bytes:      .asciz "mmap.bytes="
msg_desc_size:       .asciz " desc.size="
msg_acpi_ok:         .asciz "acpi.rsdp.valid="
msg_acpi_none:       .asciz "acpi.rsdp=unavailable\r\n"
msg_fb_base:         .asciz "gop.base="
msg_fb_size:         .asciz " size="
msg_fb_width:        .asciz " width="
msg_fb_height:       .asciz " height="
msg_fb_stride:       .asciz " stride="
msg_fb_format:       .asciz " format="
msg_fb_none:         .asciz "gop.framebuffer=unavailable\r\n"
msg_fb_diag_mirror:  .asciz "gop.diag.mirror="
msg_acpi_root:       .asciz "acpi.root="
msg_mcfg:            .asciz "acpi.mcfg="
msg_ecam_base:       .asciz "pcie.ecam.base="
msg_ecam_segment:    .asciz " segment="
msg_ecam_bus_start:  .asciz " bus.start="
msg_ecam_bus_end:    .asciz " bus.end="
msg_ecam_unmapped:   .asciz "pcie.ecam=outside-bootstrap-map\r\n"
msg_pci_fn:          .asciz "pci.fn="
msg_pci_id:          .asciz " id="
msg_pci_class:       .asciz " class="
msg_pci_total:       .asciz "pci.total="
msg_pci_nvidia:      .asciz " nvidia="
msg_pci_net:         .asciz " net="
msg_pci_display:     .asciz " display="
msg_pci_xhci:        .asciz " xhci="
msg_pci_truncated:   .asciz " truncated="
msg_pcie_no_acpi:    .asciz "pcie.discovery=no-valid-rsdp\r\n"
msg_pcie_no_root:    .asciz "pcie.discovery=no-valid-root-sdt\r\n"
msg_pcie_no_mcfg:    .asciz "pcie.discovery=no-mcfg\r\n"
msg_pcie_bad_mcfg:   .asciz "pcie.discovery=invalid-mcfg\r\n"
msg_smp_madt:         .asciz "smp.madt="
msg_smp_lapic:        .asciz " lapic.base="
msg_smp_bsp:          .asciz " bsp.apic="
msg_smp_detected:     .asciz "smp.detected="
msg_smp_aps:          .asciz " aps="
msg_smp_online:       .asciz "smp.online="
msg_smp_target:       .asciz " target="
msg_smp_no_madt:      .asciz "smp=disabled:no-valid-madt\r\n"
msg_smp_x2apic:       .asciz "smp=deferred:x2apic-mode\r\n"
msg_bad_bootinfo:    .asciz "FATAL: invalid CRN BootInfo v1\r\n"
msg_fault_test:      .asciz "fault_test=UD2\r\n"
msg_self_ready:      .asciz "SELF_READY\r\n"

msg_rust_core_linked:    .asciz "rust.core=linked phase="
msg_rust_self_ready:     .asciz "rust.phase=self-ready code="
msg_rust_control_ready:  .asciz "rust.phase=control-ready code="
msg_rust_routable:       .asciz "rust.phase=routable code="
msg_rust_node:           .asciz " node="
msg_rust_exec_status:    .asciz "rust.exec.status="
msg_rust_exec_state:     .asciz " state="
msg_rust_exec_epoch:     .asciz " epoch="
msg_rust_exec_result:    .asciz " result="
msg_rust_exec_reserved:  .asciz " reserved.slots="
msg_rust_exec_active:    .asciz " active.slots="
msg_rust_exec_committed: .asciz " committed.stage="
msg_rust_exec_workers:   .asciz " workers="
msg_rust_exec_chunks:    .asciz " chunks="
msg_rust_exec_executor:  .asciz " executor="
msg_ga10x_probe:         .asciz "gpu.ga10x.probe="
msg_ga10x_device:        .asciz " device="
msg_ga10x_bdf:           .asciz " bdf="
msg_ga10x_bar0:          .asciz " bar0="
msg_ga10x_cmd:           .asciz " cmd="
msg_ga10x_substrate:     .asciz "gpu.substrate.upstream="
msg_ga10x_substrate_abi: .asciz " abi="
msg_ga10x_hwgate:       .asciz "gpu.hwgate.status="
msg_ga10x_hwgate_reason:.asciz " reason="
msg_ga10x_hwgate_orig:  .asciz " orig.cmd="
msg_ga10x_hwgate_enabled:.asciz " enabled.cmd="
msg_ga10x_hwgate_restored:.asciz " restored.cmd="
msg_ga10x_hwgate_pmc:   .asciz " pmc.boot0="
msg_fwpre_status:    .asciz "gpu.fwpre.status="
msg_fwpre_reason:    .asciz " reason="
msg_fwpre_boot0:     .asciz " boot0="
msg_fwpre_boot42:    .asciz " boot42="
msg_fwpre_vram:      .asciz " vram.mib="
msg_fwpre_priv:      .asciz " priv.mask="
msg_fwpre_vbios:     .asciz " vbios.off="
msg_fwpre_pcir:      .asciz " pcir.off="
msg_fwpre_restored:  .asciz " restored.cmd="
msg_fwdisc_status:     .asciz "gpu.fwdisc.status="
msg_fwdisc_reason:     .asciz " reason="
msg_fwdisc_bit:        .asciz " bit.off="
msg_fwdisc_desc:       .asciz " desc.off="
msg_fwdisc_img:        .asciz " image.off="
msg_fwdisc_dmem:       .asciz " dmem.off="
msg_fwdisc_if:         .asciz " if.off="
msg_fwdisc_descsize:   .asciz " desc.size="
msg_fwdisc_ucode:      .asciz " ucode.id="
msg_fwdisc_eng:        .asciz " engine.mask="
msg_fwdisc_sigmask:    .asciz " sig.mask="
msg_fwdisc_sigcount:   .asciz " sig.count="
msg_fwdisc_restore:    .asciz " restored.cmd="
msg_fwplan_status:      .asciz "gpu.fwplan.status="
msg_fwplan_reason:      .asciz " reason="
msg_fwplan_ucode:       .asciz " ucode.id="
msg_fwplan_freg:        .asciz " fuse.reg="
msg_fwplan_fraw:        .asciz " fuse.raw="
msg_fwplan_fver:        .asciz " fuse.ver="
msg_fwplan_sidx:        .asciz " sig.index="
msg_fwplan_soff:        .asciz " sig.off="
msg_fwplan_restore:     .asciz " restored.cmd="
msg_fwprep2_status:      .asciz "gpu.fwprep.status="
msg_fwprep2_reason:      .asciz " reason="
msg_fwprep2_vga:         .asciz " vga.raw="
msg_fwprep2_vgaws:       .asciz " vga.workspace="
msg_fwprep2_fb:          .asciz " usable.fb="
msg_fwprep2_heap:        .asciz " gsp.heap="
msg_fwprep2_frts:        .asciz " frts.off="
msg_fwprep2_wprs:        .asciz " wpr.start="
msg_fwprep2_wpre:        .asciz " wpr.end="
msg_fwprep2_bytes:       .asciz " fwsec.bytes="
msg_fwprep2_sig:         .asciz " sig.off="
msg_fwprep2_restore:     .asciz " restored.cmd="
msg_exc_vector:      .asciz "[CRN EXCEPTION] vector="
msg_exc_rip:         .asciz " rip="
msg_exc_error:       .asciz " error="
msg_exc_cr2:         .asciz " cr2="
msg_crlf:            .asciz "\r\n"

.align 8
isr_stub_table:
    .quad isr_stub_0,  isr_stub_1,  isr_stub_2,  isr_stub_3
    .quad isr_stub_4,  isr_stub_5,  isr_stub_6,  isr_stub_7
    .quad isr_stub_8,  isr_stub_9,  isr_stub_10, isr_stub_11
    .quad isr_stub_12, isr_stub_13, isr_stub_14, isr_stub_15
    .quad isr_stub_16, isr_stub_17, isr_stub_18, isr_stub_19
    .quad isr_stub_20, isr_stub_21, isr_stub_22, isr_stub_23
    .quad isr_stub_24, isr_stub_25, isr_stub_26, isr_stub_27
    .quad isr_stub_28, isr_stub_29, isr_stub_30, isr_stub_31

/* 64-bit GDT. */
.align 8
gdt64:
    .quad 0x0000000000000000
    .quad 0x00AF9A000000FFFF
    .quad 0x00CF92000000FFFF
gdt64_end:

.section .data,"aw"
.align 8
gdt64_ptr:
    .word gdt64_end - gdt64 - 1
    .quad gdt64

idt64_ptr:
    .word (32 * 16) - 1
    .quad idt64

.global mb_magic_seen
.global mb_info_ptr
mb_magic_seen: .long 0
mb_info_ptr:   .long 0

.section .bss,"aw",@nobits
.align 4096
pml4_table:
    .skip 4096
.align 4096
pdpt_table:
    .skip 4096
.align 4096
pd_tables:
    .skip (16 * 4096)
/* Dedicated tables for a GOP framebuffer above the normal 16-GiB window. */
.align 4096
fb_pdpt_table:
    .skip 4096
.align 4096
fb_pd_tables:
    .skip (2 * 4096)
.align 8
g_fb_phys_mapped:
    .skip 4
g_serial_usable:
    .skip 4
g_fb_console_enabled:
    .skip 4
g_fb_console_width:
    .skip 4
g_fb_console_height:
    .skip 4
g_fb_console_stride:
    .skip 4
g_fb_console_fg:
    .skip 4
g_fb_cursor_x:
    .skip 4
g_fb_cursor_y:
    .skip 4
.align 8
g_fb_console_base:
    .skip 8
g_fb_console_size:
    .skip 8
g_fb_hexbuf:
    .skip 17
.align 8
g_fb_map_end:
    .skip 8
g_root_sdt:
    .skip 8
g_mcfg:
    .skip 8
.global g_vnet_cfg
g_vnet_cfg:
    .skip 8
.global g_nvidia_cfg
g_nvidia_cfg:
    .skip 8
.global g_nvidia_id
g_nvidia_id:
    .skip 4
.align 8
.global g_nvidia_bdf
g_nvidia_bdf:
    .skip 8
.global g_nvidia_bar0
g_nvidia_bar0:
    .skip 8
.global g_nvidia_command
g_nvidia_command:
    .skip 4
g_root_entry_size:
    .skip 4
g_pci_count:
    .skip 4
g_pci_nvidia:
    .skip 4
g_pci_net:
    .skip 4
g_pci_display:
    .skip 4
g_pci_xhci:
    .skip 4
g_pci_printed:
    .skip 4
g_pci_truncated:
    .skip 4
.align 16
idt64:
    .skip (32 * 16)
.align 16
.align 64
g_smp_apic_base:
    .skip 8
g_smp_madt:
    .skip 8
g_smp_detected:
    .skip 4
.global g_smp_online
g_smp_online:
    .skip 4
g_smp_ap_count:
    .skip 4
g_smp_target_aps:
    .skip 4
g_smp_bsp_apic:
    .skip 4
g_smp_next_slot:
    .skip 4
g_smp_apic_ids:
    .skip CRN_MAX_CPUS
g_smp_ap_seen:
    .skip 256

.if CRN_RUST_CORE
/* One 64-byte slot per CPU: partial(u64), chunks(u32), done_gen(u32). */
.align 64
g_cpu_pool_slots:
    .skip (CRN_MAX_CPUS * 64)
.align 64
g_cpu_pool_gen:
    .skip 4
g_cpu_pool_stop:
    .skip 4
g_cpu_pool_last_workers:
    .skip 4
g_cpu_pool_last_chunks:
    .skip 4
g_cpu_pool_next:
    .skip 8
g_cpu_pool_total:
    .skip 8
.endif

.align 64
ap_stacks:
    .skip (CRN_MAX_CPUS * AP_STACK_SIZE)

.align 16
bootstrap_stack:
    .skip 16384
bootstrap_stack_top:
