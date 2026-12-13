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

u64 chainload(u32 mbi_addr, u32 magic)
{
    (void)magic;

    /* 0. Copy the MBI to a safe high address FIRST: the ELF-load below will
     *    overwrite low RAM (0x100000..0x420000), which includes the original
     *    MBI (GRUB places it around 0x100578).  The kernel must receive an
     *    intact copy, not the zeroed original. */
    u32 total_size = ((u32 *)(u64)mbi_addr)[0];
    u8  *mbi       = (u8 *)(u64)0xa00000ULL;
    u32 k;
    for (k = 0; k < total_size; k++)
        mbi[k] = ((u8 *)(u64)mbi_addr)[k];
    multiboot_mbi = 0xa00000;                 /* pass the safe copy to seL4  */

    u8  *tag      = mbi + 8;
    u8  *tag_end  = mbi + total_size;
    u64 skip_end  = (u64)chainloader_end;          /* boot-reuse + chainloader */
    u32 entry     = 0;
    u32 next_mod  = 0x500000;                      /* relocation target > kernel */
    int fail      = 0;

    /* Pass 1: find the seL4 module (first module), ELF-load it, hide it. */
    while (tag < tag_end) {
        u32 type = *(u32 *)tag;
        u32 size = *(u32 *)(tag + 4);
        if (type == MB2_TAG_END) break;
        if (type == MB2_TAG_MODULE) {
            mod_t *m = (mod_t *)(tag + 8);
            if (entry == 0) {
                /* ELF-load overlap: the raw seL4 module sits in low RAM and
                 * its PT_LOAD targets (0x100000..) overwrite it as we copy.
                 * Stage the module to a high temp buffer first, then load. */
                u32 msz = m->mod_end - m->mod_start;
                u8  *tmp = (u8 *)(u64)0x900000ULL;
                u32 k;
                for (k = 0; k < msz; k++)
                    tmp[k] = ((u8 *)(u64)m->mod_start)[k];
                entry = elf_load(0x900000);
                *(u32 *)tag = MB2_TAG_HIDDEN;       /* root task becomes mod #0 */
            } else {
                /* Relocate the non-kernel modules (root task, FS daemon) above
                 * the kernel (0x421000) — GRUB placed them inside the kernel's
                 * load window, so the ELF-load above would clobber them. */
                u32 msz = m->mod_end - m->mod_start;
                u32 nstart = (next_mod + 0xFFF) & ~0xFFFU;
                u32 k;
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
