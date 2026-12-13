ENTRY(_start)
OUTPUT_FORMAT(elf64-x86-64)
OUTPUT_ARCH(i386:x86-64)

/* Chainloader is loaded at 8 MiB — above the seL4 kernel (linked at 1 MiB)
 * and the GRUB modules, so ELF-loading seL4 to 1 MiB never clobbers us. */
SECTIONS
{
    . = 8M;
    .text : ALIGN(4K) { *(.multiboot) *(.text .text.*) }
    .rodata : ALIGN(4K) { *(.rodata .rodata.*) }
    .data : ALIGN(4K) { *(.data .data.*) }
    .bss : ALIGN(4K) { *(COMMON) *(.bss .bss.*) }
    chainloader_end = .;
}
