/*
 * Derived from llm.asm/02-baremetal-os/linker.ld (MIT), pinned revision
 * 80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5.
 */
ENTRY(_start)

PHDRS
{
    text PT_LOAD FLAGS(5);   /* PF_R | PF_X */
    data PT_LOAD FLAGS(6);   /* PF_R | PF_W */
}

SECTIONS
{
    /* Keep the separate CRN runtime away from the crowded 1 MiB real-hardware
     * firmware region.  The bootstrap page tables identity-map this window. */
    . = 0x04000000;
    _crn_runtime_start = .;

    .text ALIGN(4096) : AT(ADDR(.text))
    {
        KEEP(*(.multiboot))
        *(.text.boot)
        *(.text .text.*)
    } :text

    .rodata ALIGN(64) : AT(ADDR(.rodata))
    {
        *(.rodata .rodata.*)
    } :text

    .data ALIGN(4096) : AT(ADDR(.data))
    {
        *(.data .data.*)
    } :data

    .bss ALIGN(4096) : AT(ADDR(.bss))
    {
        _bss_start = .;
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(4096);
        _bss_end = .;
    } :data

    . = ALIGN(4096);
    _crn_runtime_end = .;
    ASSERT(_crn_runtime_end <= 0x08000000, "CRN runtime exceeds 64-128 MiB physical link window")

    /DISCARD/ :
    {
        *(.comment)
        *(.eh_frame)
        *(.eh_frame_hdr)
        *(.note .note.*)
    }
}
