/* CRN BootInfo ABI v1 — GNU as syntax.
 * Keep in lock-step with crates/crn-boot-abi/src/lib.rs.
 */
.set CRN_BOOTINFO_MAGIC,          0x31544F4F424E5243
.set CRN_BOOTINFO_VERSION,        1

.set CRN_BI_MAGIC,                0
.set CRN_BI_VERSION,              8
.set CRN_BI_STRUCT_SIZE,          12
.set CRN_BI_FLAGS,                16
.set CRN_BI_UEFI_MMAP_PTR,        24
.set CRN_BI_UEFI_MMAP_SIZE,       32
.set CRN_BI_UEFI_DESC_SIZE,       40
.set CRN_BI_UEFI_DESC_VERSION,    48
.set CRN_BI_RESERVED0,            52
.set CRN_BI_RSDP,                 56
.set CRN_BI_MODULES_PTR,          64
.set CRN_BI_MODULES_LEN,          72
.set CRN_BI_RESERVED1,            76
.set CRN_BI_FRAMEBUFFER,          80
.set CRN_BI_SIZEOF,               112

.set CRN_FB_BASE,                 0
.set CRN_FB_SIZE,                 8
.set CRN_FB_WIDTH,                16
.set CRN_FB_HEIGHT,               20
.set CRN_FB_PIXELS_PER_SCANLINE,  24
.set CRN_FB_FORMAT,               28
.set CRN_FB_SIZEOF,               32

.set CRN_MOD_KIND,                0
.set CRN_MOD_FLAGS,               4
.set CRN_MOD_BASE,                8
.set CRN_MOD_LEN,                 16
.set CRN_MOD_SIZEOF,              24

.set CRN_BOOT_FLAG_UEFI,          (1 << 0)
.set CRN_BOOT_FLAG_FRAMEBUFFER,   (1 << 1)
.set CRN_BOOT_FLAG_ACPI_RSDP,     (1 << 2)
.set CRN_BOOT_FLAG_MODULES,       (1 << 3)

.set CRN_FB_FORMAT_UNKNOWN,        0
.set CRN_FB_FORMAT_RGB,            1
.set CRN_FB_FORMAT_BGR,            2
.set CRN_FB_FORMAT_BITMASK,        3

.set CRN_UEFI_KHDR_MAGIC,         0x31494645554E5243
.set CRN_UEFI_KHDR_VERSION,       1
