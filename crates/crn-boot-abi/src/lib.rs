#![no_std]

//! Stable handoff ABI between the CRN UEFI loader and the freestanding ELF.
//!
//! The layout is intentionally plain C ABI: no pointers with Rust provenance,
//! no `Vec`, no references and no allocator-owned objects cross the boundary.

pub const CRN_BOOTINFO_MAGIC: u64 = 0x31544F4F424E5243; // "CRNBOOT1"
pub const CRN_BOOTINFO_VERSION: u32 = 1;

pub const BOOT_FLAG_UEFI: u64 = 1 << 0;
pub const BOOT_FLAG_FRAMEBUFFER: u64 = 1 << 1;
pub const BOOT_FLAG_ACPI_RSDP: u64 = 1 << 2;
pub const BOOT_FLAG_MODULES: u64 = 1 << 3;

pub const MODULE_KIND_CONFIG: u32 = 1;
pub const MODULE_KIND_KERNEL_PACK: u32 = 2;
pub const MODULE_KIND_MANIFEST: u32 = 3;
pub const MODULE_KIND_OPAQUE: u32 = 0xFFFF_FFFF;

pub const FB_FORMAT_UNKNOWN: u32 = 0;
pub const FB_FORMAT_RGB: u32 = 1;
pub const FB_FORMAT_BGR: u32 = 2;
pub const FB_FORMAT_BITMASK: u32 = 3;

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct BootModule {
    pub kind: u32,
    pub flags: u32,
    pub base: u64,
    pub len: u64,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct FramebufferInfo {
    pub base: u64,
    pub size: u64,
    pub width: u32,
    pub height: u32,
    pub pixels_per_scanline: u32,
    pub format: u32,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct BootInfo {
    pub magic: u64,
    pub version: u32,
    pub struct_size: u32,
    pub flags: u64,

    pub uefi_mmap_ptr: u64,
    pub uefi_mmap_size: u64,
    pub uefi_desc_size: u64,
    pub uefi_desc_version: u32,
    pub reserved0: u32,

    pub rsdp: u64,

    pub modules_ptr: u64,
    pub modules_len: u32,
    pub reserved1: u32,

    pub framebuffer: FramebufferInfo,
}

impl BootInfo {
    pub const fn expected_struct_size() -> u32 {
        core::mem::size_of::<Self>() as u32
    }

    pub const fn is_compatible_header(&self) -> bool {
        self.magic == CRN_BOOTINFO_MAGIC
            && self.version == CRN_BOOTINFO_VERSION
            && self.struct_size >= Self::expected_struct_size()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn boot_abi_sizes_are_frozen() {
        assert_eq!(core::mem::size_of::<BootModule>(), 24);
        assert_eq!(core::mem::size_of::<FramebufferInfo>(), 32);
        assert_eq!(core::mem::size_of::<BootInfo>(), 112);
    }

    #[test]
    fn compatible_header_requires_magic_version_and_size() {
        let mut info = BootInfo {
            magic: CRN_BOOTINFO_MAGIC,
            version: CRN_BOOTINFO_VERSION,
            struct_size: BootInfo::expected_struct_size(),
            ..BootInfo::default()
        };
        assert!(info.is_compatible_header());

        info.version += 1;
        assert!(!info.is_compatible_header());
    }
}
