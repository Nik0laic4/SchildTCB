/* Schild TCB — mini-bootstrap (root task as ELF-child).
 *
 * The Ada body (schild_bootstrap.adb) is the loader: it reads BootInfo, retypes
 * a PML4 + page tables, Load_Elf(root_task.elf) and TCB_Resume's the root task.
 * This C file only exposes the embedded blob's start/size accessors.
 */

/* Embedded root_task.elf blob (ld -r -b binary) — Phase B Load_Elf input. */
extern unsigned char _binary_root_task_elf_start[];
extern unsigned char _binary_root_task_elf_end[];

unsigned long bootstrap_root_task_elf_start(void) {
    return (unsigned long)_binary_root_task_elf_start;
}

unsigned long bootstrap_root_task_elf_size(void) {
    return (unsigned long)(_binary_root_task_elf_end -
                           _binary_root_task_elf_start);
}

/* Strong override of schild_image_end (message_info.c defines the weak
 * default that reads this binary's _end).  The device MMIO VAs live in the
 * ROOT TASK's VSpace, so the bootstrap must derive them from the root task's
 * image end — which equals the embedded root_task.elf's max PT_LOAD end
 * (p_vaddr + p_memsz), i.e. the root task's linker _end symbol — not from
 * bootstrap.elf's own (larger) _end. */
static unsigned long rt_read_u64(const unsigned char *p) {
    return (unsigned long)p[0] | ((unsigned long)p[1] << 8) |
           ((unsigned long)p[2] << 16) | ((unsigned long)p[3] << 24) |
           ((unsigned long)p[4] << 32) | ((unsigned long)p[5] << 40) |
           ((unsigned long)p[6] << 48) | ((unsigned long)p[7] << 56);
}
static unsigned long rt_read_u32(const unsigned char *p) {
    return (unsigned long)p[0] | ((unsigned long)p[1] << 8) |
           ((unsigned long)p[2] << 16) | ((unsigned long)p[3] << 24);
}
static unsigned long rt_read_u16(const unsigned char *p) {
    return (unsigned long)p[0] | ((unsigned long)p[1] << 8);
}

unsigned long schild_image_end(void) {
    const unsigned char *e = _binary_root_task_elf_start;
    unsigned long phoff, phentsize, phnum, i, end = 0;
    /* ELF64 header: magic at 0..3, EI_CLASS=2 at 4. */
    if (e[0] != 0x7f || e[1] != 'E' || e[2] != 'L' || e[3] != 'F' || e[4] != 2)
        return 0;
    phoff = rt_read_u64(e + 32);       /* e_phoff */
    phentsize = rt_read_u16(e + 54);   /* e_phentsize */
    phnum = rt_read_u16(e + 56);       /* e_phnum */
    for (i = 0; i < phnum; i++) {
        const unsigned char *ph = e + phoff + i * phentsize;
        unsigned long type = rt_read_u32(ph + 0);    /* p_type */
        unsigned long vaddr, memsz, segend;
        if (type != 1)                              /* PT_LOAD */
            continue;
        vaddr = rt_read_u64(ph + 16);               /* p_vaddr */
        memsz = rt_read_u64(ph + 40);               /* p_memsz */
        segend = vaddr + memsz;
        if (segend > end)
            end = segend;
    }
    return end;
}
