/* ============================================================================
 * chainloader.S — Schild TCB stage-0 chainloader (A-clean AS9 discharge).
 *
 * A minimal multiboot2 kernel that:
 *   1. saves the Multiboot2 magic (EAX) and info pointer (EBX) from GRUB;
 *   2. identity-maps 0..512 GiB (1 GiB pages) and enters 64-bit long mode;
 *   3. calls the C routine `chainload()` — it zeroes every E820_RAM region
 *      above the kernel/root-task image (non-temporal + read-back), finds the
 *      seL4 kernel module and its ELF entry, and marks that module tag
 *      non-module so seL4 sees the root task as the first module;
 *   4. leaves long mode back to 32-bit protected mode (the state GRUB would
 *      have handed to seL4), restores EAX=magic / EBX=MBI, and far-jumps to
 *      the seL4 entry — a *honest* multiboot2 handoff, not a "jump without
 *      magic and hope it falls through".
 * ==========================================================================*/

.section .multiboot
.align 8
multiboot_header:
    .long 0xE85250D6                       /* magic                         */
    .long 0x00000000                       /* architecture = i386          */
    .long multiboot_header_end - multiboot_header
    .long -(0xE85250D6 + 0x00000000 + (multiboot_header_end - multiboot_header))
    /* Framebuffer request tag (type 5): ask GRUB to set up a framebuffer and
     * report it back via the Multiboot2 type-8 tag, which the seL4 framebuffer
     * console parses into SEL4_BOOTINFO_HEADER_X86_FRAMEBUFFER (T580 has no
     * serial port, so this is the boot log). */
    .align 8
    .word 5                                /* type = framebuffer request   */
    .word 1                                /* flags: bit 0 = any mode ok   */
    .long 20                               /* size                        */
    .long 0                                /* width  (0 = any)            */
    .long 0                                /* height (0 = any)            */
    .long 0                                /* depth  (0 = any)            */
    .align 8
    /* End tag (required by the Multiboot2 spec). */
    .word 0                                /* type = END                   */
    .word 0                                /* flags                        */
    .long 8                                /* size                         */
multiboot_header_end:

.section .bss
.align 16
stack_bottom:
    .skip 65536                           /* 64 KiB stack                  */
stack_top:

.align 16
pml4_table:
    .skip 4096
pdpt_table:
    .skip 4096

/* Saved Multiboot2 state (written in 32-bit, read in 64-bit). */
.align 8
multiboot_magic:
    .skip 8
.global multiboot_mbi
multiboot_mbi:
    .skip 8
seL4_entry:
    .skip 8                              /* 64-bit copy of the seL4 entry */

.section .text
.code32
.global _start
_start:
    cli
    cld

    /* Save the Multiboot2 magic (EAX) and info pointer (EBX). */
    mov %eax, multiboot_magic
    mov %ebx, multiboot_mbi
    mov $stack_top, %esp

    /* Identity-map 0..512 GiB with 1 GiB pages (PDPT entries, PS=1). */
    call setup_paging

    /* Enable PAE, LME, PG — enter long mode. */
    mov %cr4, %eax
    or  $0x00000020, %eax                /* CR4.PAE                      */
    mov %eax, %cr4
    mov $0xC0000080, %ecx
    rdmsr
    or  $0x00000100, %eax                /* EFER.LME                     */
    wrmsr
    mov %cr0, %eax
    or  $0x80000000, %eax                /* CR0.PG                       */
    mov %eax, %cr0

    lgdt gdt_descriptor
    ljmp $0x08, $long_mode_entry

setup_paging:
    push %eax; push %ecx; push %edi

    /* Zero PML4 + PDPT (2 pages = 2048 dwords). */
    mov $pml4_table, %edi
    mov $2048, %ecx
    xor %eax, %eax
    rep stosl

    /* PML4[0] -> PDPT. */
    mov $pdpt_table, %eax
    or  $0x03, %eax                       /* present + writable           */
    mov %eax, pml4_table

    /* PDPT[0..511] = 512 x 1 GiB pages. */
    mov $pdpt_table, %edi
    mov $0x83, %eax                       /* phys=0, P+RW+PS               */
    mov $512, %ecx
1:  mov %eax, (%edi)
    add $0x40000000, %eax                 /* next 1 GiB                    */
    add $8, %edi
    loop 1b

    mov $pml4_table, %eax
    mov %eax, %cr3
    pop %edi; pop %ecx; pop %eax
    ret

.code64
long_mode_entry:
    mov $0x10, %ax
    mov %ax, %ds
    mov %ax, %es
    mov %ax, %ss

    /* chainload(mbi, magic) -> returns the seL4 32-bit entry in RAX. */
    mov multiboot_mbi(%rip), %rdi
    mov multiboot_magic(%rip), %rsi
    call chainload
    mov %rax, seL4_entry(%rip)

    /* ---- leave long mode: 64-bit -> 32-bit protected mode ---- */
    /* 1. Far-jump to the 32-bit code segment (switches CS to 32-bit
     *    compatibility mode; identity map is still active). */
    lgdt gdt_descriptor
    push $0x18                            /* 32-bit code selector         */
    push $go32
    lretq

.code32
go32:
    /* 2. Clean CR0: clear PG(31) CD(30) NW(29); keep PE+ET. */
    mov %cr0, %eax
    and $0x1FFFFFFF, %eax                 /* ~(PG|CD|NW)                  */
    mov %eax, %cr0

    /* 3. Clean EFER: clear SCE(0) LME(8) NXE(11). */
    mov $0xC0000080, %ecx
    rdmsr
    and $0xFFFFF6FE, %eax                 /* ~(SCE|LME|NXE)               */
    wrmsr

    /* 4. Clean CR4: clear PAE(5) PGE(7) LA57(12) PCIDE(17) OSXSAVE(18). */
    mov %cr4, %eax
    and $0xFFF9DF5F, %eax                 /* ~(PAE|PGE|LA57|PCIDE|OSXSAVE)*/
    mov %eax, %cr4

    /* 5. Reload the data segment (0x10 = flat data, valid in the seL4 GDT). */
    mov $0x10, %ax
    mov %ax, %ds
    mov %ax, %es
    mov %ax, %ss

    /* 6. Honest Multiboot2 handoff: EAX=magic, EBX=MBI, jump to seL4. */
    cld
    mov multiboot_magic, %eax
    mov multiboot_mbi, %ebx
    mov seL4_entry, %edx                  /* 32-bit entry                 */
    jmp *%edx

1:  hlt
    jmp 1b

.section .rodata
.align 8
gdt:
gdt_null:   .quad 0
gdt_code64: .quad 0x0020980000000000      /* 0x08: 64-bit code, L=1        */
gdt_data:   .quad 0x00CF92000000FFFF      /* 0x10: data, flat 4 GiB, D/B=1 */
gdt_code32: .quad 0x00CF9A000000FFFF      /* 0x18: 32-bit code             */
gdt_end:
gdt_descriptor:
    .word gdt_end - gdt_null - 1
    .quad gdt
