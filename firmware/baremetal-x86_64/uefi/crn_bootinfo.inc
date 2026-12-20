; CRN BootInfo ABI v1
; Keep in lock-step with crates/crn-boot-abi/src/lib.rs.
; NASM syntax for the llm.asm-derived UEFI loader.

%define CRN_BOOTINFO_MAGIC          0x31544F4F424E5243 ; "CRNBOOT1"
%define CRN_BOOTINFO_VERSION        1

%define CRN_BI_MAGIC                0
%define CRN_BI_VERSION              8
%define CRN_BI_STRUCT_SIZE          12
%define CRN_BI_FLAGS                16
%define CRN_BI_UEFI_MMAP_PTR        24
%define CRN_BI_UEFI_MMAP_SIZE       32
%define CRN_BI_UEFI_DESC_SIZE       40
%define CRN_BI_UEFI_DESC_VERSION    48
%define CRN_BI_RESERVED0            52
%define CRN_BI_RSDP                 56
%define CRN_BI_MODULES_PTR          64
%define CRN_BI_MODULES_LEN          72
%define CRN_BI_RESERVED1            76
%define CRN_BI_FRAMEBUFFER          80
%define CRN_BI_SIZEOF               112

%define CRN_FB_BASE                 0
%define CRN_FB_SIZE                 8
%define CRN_FB_WIDTH                16
%define CRN_FB_HEIGHT               20
%define CRN_FB_PIXELS_PER_SCANLINE  24
%define CRN_FB_FORMAT               28
%define CRN_FB_SIZEOF               32

%define CRN_MOD_KIND                0
%define CRN_MOD_FLAGS               4
%define CRN_MOD_BASE                8
%define CRN_MOD_LEN                 16
%define CRN_MOD_SIZEOF              24

%define CRN_BOOT_FLAG_UEFI          (1 << 0)
%define CRN_BOOT_FLAG_FRAMEBUFFER   (1 << 1)
%define CRN_BOOT_FLAG_ACPI_RSDP     (1 << 2)
%define CRN_BOOT_FLAG_MODULES       (1 << 3)

; Kernel-side discovery header, kept near the Multiboot header in the ELF.
%define CRN_UEFI_KHDR_MAGIC         0x31494645554E5243 ; "CRNUEFI1"
%define CRN_UEFI_KHDR_VERSION       1
