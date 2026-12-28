SECTIONS {
    . = 0x400000;
    .text : { *(.text) *(.text.*) }
    .rodata : { *(.rodata) *(.rodata.*) *(.data) *(.data.*) }
    .bss : { *(.bss) *(.bss.*) *(COMMON) }
    _end = .;
    /DISCARD/ : { *(.note.*) *(.comment) *(.eh_frame) }
}
