/* ============================================================================
 * chainloader.c — Schild TCB stage-0 chainloader (ring-0 C, no libc).
 *
 * chainload(mbi, magic):
 *   - finds the seL4 kernel module (the FIRST Multiboot2 module), ELF-loads it
 *     to its linked virtual address (1 MiB) — the module is a raw ELF, GRUB
 *     does not relocate it;
 *   - re-tags that module MB2_TAG_HIDDEN so seL4 sees the root task as module
 *     #0 (its `mod_count == 0` rule);
 *   - zeroes every E820_RAM region above [0 .. chainloader_end) (the boot-reuse
 *     window: seL4 kernel + modules + MBI + this chainloader) with non-temporal
 *     stores and read-back verification.
 *
 * Returns the seL4 32-bit entry point.
 * ==========================================================================*/

typedef unsigned long long u64;
typedef unsigned int       u32;
typedef unsigned short     u16;
typedef unsigned char      u8;

#define MB2_TAG_END      0
#define MB2_TAG_MODULE   3
#define MB2_TAG_MMAP     6
#define MB2_TAG_HIDDEN   0x7FFF
#define PT_LOAD          1

typedef struct { u64 base_addr; u64 length; u32 type; u32 reserved; } mmap_t;
typedef struct { u32 mod_start; u32 mod_end; u32 string; u32 reserved; } mod_t;

extern char chainloader_end[];
extern unsigned long long multiboot_mbi;

static void uart_putc(char c) {
    __asm__ volatile ("outb %0, %1" : : "a"(c), "Nd"(0x3F8));
    /* Mirror to the VGA text buffer (0xB8000) so the chainloader log is
     * visible on hardware without a serial port (ThinkPad T580). */
    static volatile unsigned char *vga = (volatile unsigned char *)0xB8000;
    static int col = 0, row = 0;
    if (c == '\r') { col = 0; return; }
    if (c == '\n') {
        col = 0; row++;
        if (row >= 25) row = 0;
        return;
    }
    vga[(row * 80 + col) * 2] = (unsigned char)c;
    vga[(row * 80 + col) * 2 + 1] = 0x07;
    col++;
    if (col >= 80) { col = 0; row++; if (row >= 25) row = 0; }
}
static void uart_puts(const char *s) {
    int i;
    for (i = 0; s[i]; i++) uart_putc(s[i]);
}
static void uart_put_hex(u8 v) {
    static const char h[] = "0123456789abcdef";
    uart_putc(h[v >> 4]);
    uart_putc(h[v & 15]);
}
static void uart_put_hex64(u64 v) {
    int i;
    for (i = 60; i >= 0; i -= 4)
        uart_put_hex((u8)(v >> i));
}

static u64 rd64(u8 *p) {
    return (u64)p[0] | ((u64)p[1] << 8) | ((u64)p[2] << 16) | ((u64)p[3] << 24)
         | ((u64)p[4] << 32) | ((u64)p[5] << 40) | ((u64)p[6] << 48) | ((u64)p[7] << 56);
}
static u32 rd32(u8 *p) {
    return (u32)p[0] | ((u32)p[1] << 8) | ((u32)p[2] << 16) | ((u32)p[3] << 24);
}
static u16 rd16(u8 *p) {
    return (u16)p[0] | ((u16)p[1] << 8);
}

/* ELF64: e_entry + ELF-load all PT_LOAD segments to their p_vaddr. */
static u32 elf_load(u32 mod_start) {
    u8 *e = (u8 *)(u64)mod_start;
    if (e[0] != 0x7F || e[1] != 'E' || e[2] != 'L' || e[3] != 'F') return 0;
    if (e[4] != 2) return 0;                       /* ELFCLASS64 only        */

    u64 phoff  = rd64(e + 32);
    u16 phent  = rd16(e + 54);
    u16 phnum  = rd16(e + 56);
    u32 entry  = rd32(e + 24);                     /* e_entry (low 32 bits)  */
    int i;

    for (i = 0; i < phnum; i++) {
        u8  *ph = e + phoff + (u64)i * phent;
        u32 typ = rd32(ph + 0);
        if (typ != PT_LOAD) continue;
        u64 off  = rd64(ph + 8);
        u64 paddr = rd64(ph + 24);   /* load at PHYSICAL address (seL4 is a
                                        high-half kernel: p_vaddr is the
                                        0xffffffff8010_0000 window) */
        u64 fsz  = rd64(ph + 32);
        u64 msz  = rd64(ph + 40);
        u64 j;
        for (j = 0; j < fsz; j++)
            *((u8 *)(u64)(paddr + j)) = e[off + j];
        for (j = fsz; j < msz; j++)
            *((u8 *)(u64)(paddr + j)) = 0;
    }
    return entry;
}

/* Non-temporal zero of [addr, addr+len), then read-back verify. */
static int nt_zero_and_verify(u64 addr, u64 len) {
    volatile u64 *p = (volatile u64 *)(u64)addr;
    u64 n = len >> 3, i, acc = 0;
    for (i = 0; i < n; i++)
        __asm__ volatile ("movnti %0, (%1)" :: "r"(0ULL), "r"(&p[i]) : "memory");
    __asm__ volatile ("sfence" ::: "memory");
    for (i = 0; i < n; i++)
        acc |= p[i];
    return acc != 0;
}

static u64 max_u64(u64 a, u64 b) { return a > b ? a : b; }

/* True iff [addr, addr+size) lies entirely inside an E820_RAM (type 1) region.
 * Used to prove the fixed staging windows (0x500000/0x900000/0xa00000) are
 * safe on real firmware (UEFI often reserves ACPI/SMM/PCI there). */
static int in_e820_ram(u8 *mbi, u32 total_size, u64 addr, u64 size)
{
    u8 *tag = mbi + 8;
    u8 *tag_end = mbi + total_size;
    while (tag < tag_end) {
        u32 type = *(u32 *)tag;
        u32 tsize = *(u32 *)(tag + 4);
        if (type == MB2_TAG_END) break;
        if (type == MB2_TAG_MMAP) {
            u32 entry_size = *(u32 *)(tag + 8);
            u8  *entries   = tag + 16;
            u32 n = (tsize - 16) / entry_size;
            u32 i;
            for (i = 0; i < n; i++) {
                mmap_t *e = (mmap_t *)(entries + i * entry_size);
                if (e->type != 1) continue;          /* E820_RAM only       */
                if (addr >= e->base_addr && addr + size <= e->base_addr + e->length)
                    return 1;
            }
        }
        tag += (tsize + 7) & ~7U;
    }
    return 0;
}

static void halt_ram_conflict(u64 addr, u64 size)
{
    uart_puts("\r\n[CHAIN] STAGING-RAM CONFLICT at 0x");
    uart_put_hex64(addr);
    uart_puts(" size=0x");
    uart_put_hex64(size);
    uart_puts("\r\n[CHAIN] firmware-reserved region overlaps the staging "
              "window — halting (would corrupt ACPI/SMM/PCI)\r\n");
    for (;;) __asm__ volatile ("hlt");
}

u64 chainload(u32 mbi_addr, u32 magic)
{
    (void)magic;

    /* 0. Copy the MBI to a safe high address FIRST: the ELF-load below will
     *    overwrite low RAM (0x100000..0x420000), which includes the original
     *    MBI (GRUB places it around 0x100578).  The kernel must receive an
     *    intact copy, not the zeroed original. */
    u32 total_size = ((u32 *)(u64)mbi_addr)[0];

    /* Prohibit the staging windows from landing in firmware-reserved RAM
     * (ACPI/SMM/PCI) — real UEFI (T580) reserves parts of the low 16 MiB. */
    if (!in_e820_ram((u8 *)(u64)mbi_addr, total_size, 0xa00000ULL, (u64)total_size))
        halt_ram_conflict(0xa00000ULL, (u64)total_size);

    u8  *mbi       = (u8 *)(u64)0xa00000ULL;
    u32 k;
    for (k = 0; k < total_size; k++)
        mbi[k] = ((u8 *)(u64)mbi_addr)[k];
    multiboot_mbi = 0xa00000;                 /* pass the safe copy to seL4  */
    uart_puts("\r\n[CHAIN] MBI copied\r\n");

    u8  *tag      = mbi + 8;
    u8  *tag_end  = mbi + total_size;
    u64 skip_end  = (u64)chainloader_end;          /* boot-reuse + chainloader */
    u32 entry     = 0;
    u32 next_mod  = 0x500000;                      /* relocation target > kernel */
    int sel4_staged = 0;
    int fail      = 0;

    /* Pass 1: stage ALL modules to safe addresses.  The ELF-load below will
     * overwrite low RAM (0x100000..0x421000), so the non-kernel modules (root
     * task, FS daemon) must be copied out of that window FIRST, and the raw
     * seL4 module must be staged to 0x900000 before it is ELF-loaded. */
    while (tag < tag_end) {
        u32 type = *(u32 *)tag;
        u32 size = *(u32 *)(tag + 4);
        if (type == MB2_TAG_END) break;
        if (type == MB2_TAG_MODULE) {
            mod_t *m = (mod_t *)(tag + 8);
            u32 msz = m->mod_end - m->mod_start;
            if (!sel4_staged) {
                /* the seL4 kernel: stage to 0x900000, ELF-load AFTER the loop */
                u8 *tmp = (u8 *)(u64)0x900000ULL;
                if (!in_e820_ram((u8 *)(u64)mbi_addr, total_size, 0x900000ULL, (u64)msz))
                    halt_ram_conflict(0x900000ULL, (u64)msz);
                for (k = 0; k < msz; k++)
                    tmp[k] = ((u8 *)(u64)m->mod_start)[k];
                sel4_staged = 1;
                *(u32 *)tag = MB2_TAG_HIDDEN;   /* root task becomes mod #0 */
            } else {
                /* non-kernel module: relocate above the kernel + rewrite MBI */
                u32 nstart = (next_mod + 0xFFF) & ~0xFFFU;   /* 4 KiB-aligned */
                if (!in_e820_ram((u8 *)(u64)mbi_addr, total_size, (u64)nstart, (u64)msz))
                    halt_ram_conflict((u64)nstart, (u64)msz);
                for (k = 0; k < msz; k++)
                    ((u8 *)(u64)nstart)[k] = ((u8 *)(u64)m->mod_start)[k];
                m->mod_start = nstart;
                m->mod_end   = nstart + msz;
                next_mod     = nstart + msz;
            }
            skip_end = max_u64(skip_end, (u64)m->mod_end);
        }
        tag += (size + 7) & ~7U;
    }

    /* ELF-load the staged seL4 kernel now that every module is safely out of
     * the low window. */
    entry = elf_load(0x900000);
    uart_puts("[CHAIN] seL4 ELF-loaded\r\n");

    skip_end = max_u64(skip_end, 0xa00000ULL + total_size);

    if (entry == 0) {
        uart_puts("\r\n[CHAIN] FAIL: no seL4 module / bad ELF\r\n");
        for (;;) __asm__ volatile ("hlt");
    }

    /* Safety net: verify the ELF-load copied _start correctly (0x89 = mov eax,edi). */
    if (*((u8 *)(u64)entry) != 0x89) {
        uart_puts("\r\n[CHAIN] ELF-LOAD MISMATCH at entry\r\n");
        for (;;) __asm__ volatile ("hlt");
    }

    /* Pass 2: zero E820_RAM above skip_end. */
    uart_puts("[CHAIN] zeroing RAM...\r\n");
    tag = mbi + 8;
    while (tag < tag_end) {
        u32 type = *(u32 *)tag;
        u32 size = *(u32 *)(tag + 4);
        if (type == MB2_TAG_END) break;
        if (type == MB2_TAG_MMAP) {
            u32 entry_size = *(u32 *)(tag + 8);
            u8  *entries   = tag + 16;
            u32 n = (size - 16) / entry_size;
            u32 i;
            for (i = 0; i < n; i++) {
                mmap_t *e = (mmap_t *)(entries + i * entry_size);
                if (e->type != 1) continue;          /* E820_RAM only       */
                u64 base  = e->base_addr;
                u64 end   = base + e->length;
                u64 start = base;
                if (start < skip_end) start = skip_end;
                if (start >= end) continue;
                if (nt_zero_and_verify(start, end - start)) fail = 1;
            }
        }
        tag += (size + 7) & ~7U;
    }

    if (fail) {
        uart_puts("\r\n[SEL4] RAM-VERIFY FAIL\r\n");
        for (;;) __asm__ volatile ("hlt");
    }
    uart_puts("\r\n[SEL4] RAM-VERIFY OK\r\n");
    return (u64)entry;
}
