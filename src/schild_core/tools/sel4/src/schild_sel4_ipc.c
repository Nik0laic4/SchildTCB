/*
 * Copyright (C) 2026 Aleksandr Irganov
 * SPDX-License-Identifier: GPL-2.0-only
 */

/* Schild TCB Stage 5 — IPC buffer helpers for complex seL4 syscalls.
 *
 * seL4 x86_64 CONFIG_SYSCALL:
 *   - RSI = message info (label<<12 | capsUnwrapped<<9 | extraCaps<<7 | length)
 *   - MR[0..N-1] at IPC buffer word offset 1+N
 *   - Extra caps at IPC buffer word offset seL4_MsgMaxLength+2+N = 122+N
 *     (seL4_MsgMaxLength = 120 on x86_64, so byte offset = 976+N*8)
 *
 * Method labels (!MCS): UntypedRetype=1, TCBSetSpace=10
 * Object types: seL4_NotificationObject=3
 */

typedef unsigned long long u64;
typedef          long long i64;

/* H87: byte copy for the ELF loader (image -> freshly-retyped frame). */
void schild_memcpy(u64 dst, u64 src, u64 n) {
    volatile unsigned char *d = (volatile unsigned char *)dst;
    const volatile unsigned char *s = (const volatile unsigned char *)src;
    for (u64 i = 0; i < n; i++) d[i] = s[i];
}
/* H87: zero the .bss tail of a freshly-retyped frame. */
void schild_memset_zero(u64 dst, u64 n) {
    volatile unsigned char *d = (volatile unsigned char *)dst;
    for (u64 i = 0; i < n; i++) d[i] = 0;
}

volatile u64 schild_ipc_buf_addr = 0;
void schild_set_ipc_buf_addr(u64 addr) { schild_ipc_buf_addr = addr; }
i64 schild_test_ipc_writable(void) { volatile u64 *b=(volatile u64*)schild_ipc_buf_addr; u64 o=b[0]; b[0]=0xDEAD; __asm__("":::"memory"); i64 ok=b[0]==0xDEAD; b[0]=o; return ok; }

/* Safe IPC buffer init — reads BootInfo.IPC_Buffer WITHOUT writing.
 * Old Dump_Raw_BI wrote test cookie to buf[122] which COULD CORRUPT
 * BootInfo if IPC buffer overlaps BootInfo frame in physical memory.
 * This function ONLY reads — guaranteed safe. */
void schild_dump_raw_bootinfo(u64 bi_frame) {
    volatile u64 *b = (volatile u64*)bi_frame;
    schild_ipc_buf_addr = b[4];  /* BootInfo.IPC_Buffer at offset 0x20 */
}

#define MR_BASE 1
#define EXTRA_BASE 122

/* X86 arch invocation labels (offset from nSeL4ArchInvocationLabels).
 *
 * CONFIG_IOMMU inserts three extra labels (X86IOPageTableMap,
 * X86IOPageTableUnmap, X86PageMapIO) BEFORE X86PageMap / X86PageGetAddress,
 * shifting every later label.  The root task is built with -DSCHILD_IOMMU when
 * the kernel was built with KERNEL_IOMMU=ON. */
#ifdef SCHILD_IOMMU
#  define LBL_X86PAGEMAP         47   /* +2: two IOPT labels inserted */
#  define LBL_X86PAGEGETADDR     50   /* +3 */
#  define LBL_X86ASIDPOOLASSIGN  52   /* +3 */
#  define LBL_X86IRQIOAPIC       60   /* +3 */
#  define LBL_X86IRQMSI          61   /* +3 */
#  define LBL_X86IOPAGETABLEMAP  45   /* IOMMU-only */
#  define LBL_X86IOPAGETABLEUNMAP 46  /* IOMMU-only */
#  define LBL_X86PAGEMAPIO       49   /* IOMMU-only */
#else
#  define LBL_X86PAGEMAP         45
#  define LBL_X86PAGEGETADDR     47
#  define LBL_X86ASIDPOOLASSIGN  49
#  define LBL_X86IRQIOAPIC       57
#  define LBL_X86IRQMSI          58
#endif

/* P5 MR-врезка: the packing is proved in Ada (Schild_IPC_MR); these shims only
 * compute the window base address and call the proved packer.  The raw C stores
 * remain as the oracle in the host-side comparison test. */
extern void schild_set_mr(void *w, int n, u64 v);
extern void schild_set_extra(void *w, int n, u64 v);

void set_mr(int n, u64 v) { volatile u64 *b=(volatile u64*)schild_ipc_buf_addr; schild_set_mr((void*)(b + MR_BASE), n, v); }
void set_ec(int n, u64 v) { volatile u64 *b=(volatile u64*)schild_ipc_buf_addr; schild_set_extra((void*)(b + EXTRA_BASE), n, v); }

i64 raw_send(u64 dest, u64 info) {
    i64 r;
    /* MR[0..3] must be in R10, R8, R9, R15 (hardware msg registers).
     * MR[4+] go via IPC buffer. */
    volatile u64 *b = (volatile u64*)schild_ipc_buf_addr;
#ifdef SCHILD_FUZZ_NO_SYSCALL
    /* Host fuzz build: the seL4 `syscall` instruction is not host-fuzzable.
     * Keep the MR buffer reads (the memory-safety-relevant path) and skip the
     * actual syscall.  Inert in the real (bare-metal) build. */
    (void)dest; (void)info;
    r = (i64)(b[1] ^ b[2] ^ b[3] ^ b[4]);
#else
    register u64 mr0 asm("r10") = b[1];
    register u64 mr1 asm("r8")  = b[2];
    register u64 mr2 asm("r9")  = b[3];
    register u64 mr3 asm("r15") = b[4];
    __asm__ volatile(
        "pushq %%rbx;"          /* save RBX on the stack (MCS: R12 = reply) */
        "movq %%rsp,%%rbx;"     /* user RSP for kernel */
        "movq $-1,%%rdx;"       /* SysCall */
        "syscall;"
        "movq %%rbx,%%rsp;"     /* restore RSP */
        "popq %%rbx;"           /* restore RBX */
        : "=S"(r)
        : "D"(dest), "S"(info),
          "r"(mr0), "r"(mr1), "r"(mr2), "r"(mr3)
        : "rdx","rcx","r11","memory");
#endif
    return r;
}

/* TCBSetSpace (label=11, MCS): 2 words + 3 extra caps.
 * MCS signature: fault_ep is a CPtr RESOLVED IN THE CALLER'S CSpace and COPIED
 * into the TCB (it must carry Write + Grant/GrantReply rights), NOT a word
 * resolved in the target TCB's CSpace as on non-MCS.
 *   MR[0]=cspace_root_data, MR[1]=vspace_root_data
 *   EC[0]=fault_ep, EC[1]=cspace_root, EC[2]=vspace_root */
i64 schild_sel4_tcb_set_fault_handler(u64 tcb, u64 fault_ep,
                                     u64 cspace, u64 cspace_data,
                                     u64 vspace, u64 vspace_data) {
    u64 info = (11ULL<<12)|(3ULL<<7)|2ULL;  /* label=11, extraCaps=3, len=2 */
    set_mr(0, cspace_data);   /* MR[0]=cspace_root_data (0=keep) */
    set_mr(1, vspace_data);   /* MR[1]=vspace_root_data (0=keep) */
    set_ec(0, fault_ep);      /* extra cap 0 = fault endpoint CPtr */
    set_ec(1, cspace);        /* extra cap 1 = CSpace root */
    set_ec(2, vspace);        /* extra cap 2 = VSpace root */
    return raw_send(tcb, info);
}

/* TCBSetIPCBuffer (label=10, MCS): 1 word + 1 extra cap (buffer frame) */
i64 schild_sel4_tcb_set_ipc_buffer(u64 tcb, u64 buf_cap, u64 buf_addr) {
    u64 info = (10ULL<<12)|(1ULL<<7)|1ULL;  /* label=10, extraCaps=1, len=1 */
    set_mr(0, buf_addr);
    set_ec(0, buf_cap);
    return raw_send(tcb, info);
}

/* TCBSetPriority (label=6, MCS): change the target TCB's priority.
 * authority = TCB cap used for the MCP check (extra cap); priority = MR[0]. */
i64 schild_sel4_tcb_set_priority(u64 tcb, u64 authority, u64 priority) {
    u64 info = (6ULL<<12)|(1ULL<<7)|1ULL;  /* label=6, extraCaps=1, len=1 */
    set_mr(0, priority);
    set_ec(0, authority);
    return raw_send(tcb, info);
}

/* Generic UntypedRetype for any object type */

i64 schild_sel4_retype_object(u64 untyped, u64 obj_type, u64 size_bits,
                             u64 root, u64 depth, u64 slot, u64 num) {
    u64 info = (1ULL<<12)|(1ULL<<7)|6ULL;
    set_mr(0, obj_type); set_mr(1, size_bits); set_mr(2, 0);
    set_mr(3, depth); set_mr(4, slot); set_mr(5, num);
    set_ec(0, root);
    return raw_send(untyped, info);
}

/* CNodeMint (label=22, MCS): copy a capability from src CNode to dest CNode.
 *   dest = dest CNode cap (the invoked capability), EC[0] = src CNode cap.
 *   MR[0]=dest_index, MR[1]=dest_depth, MR[2]=src_index, MR[3]=src_depth,
 *   MR[4]=rights, MR[5]=badge.
 * For the root CNode use src_depth = wordBits (64): its guard size is
 * wordBits - radix, so the total resolve depth is 64 bits. */
i64 schild_sel4_cnode_mint(u64 dest_cnode, u64 dest_index, u64 dest_depth,
                           u64 src_root, u64 src_index, u64 src_depth,
                           u64 rights, u64 badge) {
    u64 info = (22ULL<<12)|(1ULL<<7)|6ULL;  /* label=22, extraCaps=1, len=6 */
    set_mr(0, dest_index);
    set_mr(1, dest_depth);
    set_mr(2, src_index);
    set_mr(3, src_depth);
    set_mr(4, rights);
    set_mr(5, badge);
    set_ec(0, src_root);
    return raw_send(dest_cnode, info);
}

/* X86ASIDPoolAssign (label=49, MCS): bind a VSpace root (PML4) to an ASID.
 *   dest = ASID pool cap, EC[0] = VSpace root cap. No MRs. */
i64 schild_sel4_x86_asid_pool_assign(u64 pool, u64 vspace) {
    u64 info = (LBL_X86ASIDPOOLASSIGN<<12)|(1ULL<<7)|0ULL;  /* X86ASIDPoolAssign */
    set_ec(0, vspace);
    return raw_send(pool, info);
}

/* X86PDPTMap (label=39, MCS): map a PDPT into a VSpace root (PML4).
 *   dest = PDPT cap, EC[0] = PML4 (VSpace root). MR[0]=vaddr, MR[1]=attr. */
i64 schild_sel4_x86_pdpt_map(u64 pdpt, u64 vspace, u64 vaddr) {
    u64 info = (39ULL<<12)|(1ULL<<7)|2ULL;
    set_mr(0, vaddr);
    set_mr(1, 0ULL);
    set_ec(0, vspace);
    return raw_send(pdpt, info);
}

/* X86PageDirectoryMap (label=41, MCS): map a PD into a PDPT (via the VSpace root).
 *   dest = PD cap, EC[0] = PML4 (VSpace root). MR[0]=vaddr, MR[1]=attr. */
i64 schild_sel4_x86_page_directory_map(u64 pd, u64 vspace, u64 vaddr) {
    u64 info = (41ULL<<12)|(1ULL<<7)|2ULL;
    set_mr(0, vaddr);
    set_mr(1, 0ULL);
    set_ec(0, vspace);
    return raw_send(pd, info);
}

/* TCBResume (label=13, MCS): start the thread */
i64 schild_sel4_tcb_resume(u64 tcb) {
    u64 info = (13ULL<<12)|(0ULL<<7)|0ULL;
    return raw_send(tcb, info);
}

/* TCBWriteRegisters (label=3): set RIP+RSP for a suspended thread.
 * seL4 ABI: MR[0]=resume_target, MR[1]=count (number of registers),
 * MR[2..]=registers in seL4_UserContext order: rip, rsp, rflags, rax, ... */
i64 schild_sel4_tcb_write_registers(u64 tcb, u64 rip, u64 rsp) {
    u64 info = (3ULL<<12)|(0ULL<<7)|5ULL;  /* label=3, extraCaps=0, len=5 */
    set_mr(0, 0ULL);        /* resume_target=0 (resume separately) */
    set_mr(1, 3ULL);        /* count=3 registers */
    set_mr(2, rip);         /* FaultIP (RIP) */
    set_mr(3, rsp);         /* RSP */
    set_mr(4, 0x202ULL);    /* FLAGS: IF=1 */
    return raw_send(tcb, info);
}

/* Reply MR[0..3] captured by schild_sel4_call (seL4 x86_64: delivered in R10/R8/R9/R15) */
extern volatile u64 schild_call_mr[4];

/* ─── Stage 7.7: PageMap + dedicated IPC buffer for MLS server ─── */

/* X86PageMap (label=45, MCS): map a 4K frame into a VSpace.
 *   MR[0]=vaddr, MR[1]=rights(3=RW), MR[2]=attr(0)
 *   extra cap 0 = VSpace root
 *   dest = page frame cap */
i64 schild_sel4_x86_page_map(u64 page, u64 vspace, u64 vaddr) {
    u64 info = (LBL_X86PAGEMAP<<12)|(1ULL<<7)|3ULL;
    set_mr(0, vaddr);
    set_mr(1, 3ULL);        /* seL4_ReadWrite */
    set_mr(2, 0ULL);        /* VM attributes = default */
    set_ec(0, vspace);
    return raw_send(page, info);
}

/* X86PageMap (label=45, MCS) with explicit VM rights (CapRights layout:
 * bit0=Write, bit1=Read): 3=ReadWrite, 2=ReadOnly.
 * R4 directional mapping: producer page RW, consumer page RO (and vice versa). */
i64 schild_sel4_x86_page_map_rights(u64 page, u64 vspace, u64 vaddr, u64 rights) {
    u64 info = (LBL_X86PAGEMAP<<12)|(1ULL<<7)|3ULL;
    set_mr(0, vaddr);
    set_mr(1, rights);      /* seL4_ReadWrite=3 or seL4_CanRead=2 */
    set_mr(2, 0ULL);
    set_ec(0, vspace);
    return raw_send(page, info);
}

/* X86PageTableMap (label=43, MCS): map a page-table object into a VSpace.
 *   MR[0]=vaddr, MR[1]=attr(0)
 *   extra cap 0 = VSpace root
 *   dest = page-table cap */
i64 schild_sel4_x86_page_table_map(u64 pt, u64 vspace, u64 vaddr) {
    u64 info = (43ULL<<12)|(1ULL<<7)|2ULL;
    set_mr(0, vaddr);
    set_mr(1, 0ULL);        /* VM attributes = default */
    set_ec(0, vspace);
    return raw_send(pt, info);
}

/* X86PageGetAddress (label=47, MCS): query a frame's physical address.
 * The reply MR[0] (the physical address) arrives in R10; return it directly.
 * RBX is saved on the stack, NOT in R12 — R12 is the MCS reply register and
 * must not be reused as scratch (it corrupts the fastpath reply object). */
u64 schild_sel4_x86_page_get_address(u64 page) {
    u64 info = (LBL_X86PAGEGETADDR<<12)|(0ULL<<7)|0ULL;  /* X86PageGetAddress */
    register u64 paddr asm("r10");
    __asm__ volatile(
        "pushq %%rbx\n\t"
        "movq %%rsp,%%rbx\n\t"
        "movq $-1,%%rdx\n\t"       /* SysCall (-1) = Call */
        "syscall\n\t"
        "movq %%rbx,%%rsp\n\t"
        "popq %%rbx\n\t"
        : "=r"(paddr)
        : "D"(page), "S"(info)
        : "rdx","rcx","r11","memory");
    return paddr;
}

/* Dedicated IPC buffer address for the MLS server thread.
 * Set by Ada code before MLS thread is resumed. */
volatile u64 mls_ipc_buf_addr = 0;

/* H87 MLS Stage 1: write ep/reply into the MLS shared frame at 0x540000. */
void schild_mls_shared_write(u64 ep, u64 reply) {
    volatile u64 *sh = (volatile u64 *)0x540000ULL;
    sh[0] = ep;
    sh[1] = reply;
    sh[2] = 0;
}

/* H87 Config Stage 1: write ep/reply into the Config shared frame at 0x550000. */
void schild_config_shared_write(u64 ep, u64 reply) {
    volatile u64 *sh = (volatile u64 *)0x550000ULL;
    sh[0] = ep;
    sh[1] = reply;
    sh[2] = 0;
}

/* H87 NetServer Stage 1: write ep/reply into the NetServer shared frame at 0x560000. */
void schild_net_shared_write(u64 ep, u64 reply) {
    volatile u64 *sh = (volatile u64 *)0x560000ULL;
    sh[0] = ep;
    sh[1] = reply;
    sh[2] = 0;
}

void schild_set_mls_ipc_buf(u64 addr) { mls_ipc_buf_addr = addr; }

/* Return root task's IPC buffer virtual address (for sharing). */
u64 schild_get_ipc_buf_addr(void) { return schild_ipc_buf_addr; }

/* ─── Stage 7.7: IPC Call (Send + wait for Reply) ───
 *
 * SysCall (-1) to an endpoint performs a Call: send MRs, block
 * until receiver Replies.  On return the reply MessageInfo is in
 * RSI (seL4 x86_64 ABI) and the reply MR[0] is in the IPC buffer
 * at offset 1.
 *
 * Returns: reply MessageInfo (RSI).  MR[0] reply at b[1] on success.
 */
i64 schild_sel4_call(u64 dest, u64 mr0, u64 mr1) {
    i64 r;
    volatile u64 *b = (volatile u64*)schild_ipc_buf_addr;
    b[1] = mr0;
    b[2] = mr1;
    register u64 _mr0 asm("r10") = mr0;
    register u64 _mr1 asm("r8")  = mr1;
    register u64 _mr2 asm("r9")  = 0;
    register u64 _mr3 asm("r15") = 0;
    u64 info = 2ULL;  /* length=2 */
    __asm__ volatile(
        "pushq %%rbx\n\t"
        "movq %%rsp,%%rbx\n\t"     /* user RSP for kernel        */
        "movq $-1,%%rdx\n\t"       /* SysCall (-1) = Call        */
        "syscall\n\t"
        "movq %%rbx,%%rsp\n\t"     /* restore RSP after reply    */
        /* Capture the reply MR[0..3]: seL4 x86_64 delivers them in
         * R10/R8/R9/R15, NOT in the IPC buffer. */
        "movq %%r10,schild_call_mr+0(%%rip)\n\t"
        "movq %%r8, schild_call_mr+8(%%rip)\n\t"
        "movq %%r9, schild_call_mr+16(%%rip)\n\t"
        "movq %%r15,schild_call_mr+24(%%rip)\n\t"
        "popq %%rbx\n\t"
        : "=S"(r)                   /* reply MessageInfo in RSI  */
        : "D"(dest), "S"(info),
          "r"(_mr0), "r"(_mr1), "r"(_mr2), "r"(_mr3)
        : "rdx","rcx","r11","memory");
    return r;
}

/* Read reply MR[0] after a Call.  The reply MR[0] is delivered in R10 on
 * x86_64 and captured by schild_sel4_call into schild_call_mr[0]. */
u64 schild_read_ipc_mr0(void) {
    return schild_call_mr[0];
}

/* Read reply MR[1] after a Call (captured in R8 by schild_sel4_call). */
u64 schild_read_ipc_mr1(void) {
    return schild_call_mr[1];
}

/* Read reply MR[2] / MR[3] after a Call (captured in R9 / R15). */
u64 schild_read_ipc_mr2(void) {
    return schild_call_mr[2];
}
u64 schild_read_ipc_mr3(void) {
    return schild_call_mr[3];
}

/* Call with four message registers (FS IPC contract: MR[0]=op, MR[1..3]=args).
 * Same register dance as schild_sel4_call, length=4. */
i64 schild_sel4_call4(u64 dest, u64 mr0, u64 mr1, u64 mr2, u64 mr3) {
    i64 r;
    volatile u64 *b = (volatile u64*)schild_ipc_buf_addr;
    b[1] = mr0;
    b[2] = mr1;
    b[3] = mr2;
    b[4] = mr3;
    register u64 _mr0 asm("r10") = mr0;
    register u64 _mr1 asm("r8")  = mr1;
    register u64 _mr2 asm("r9")  = mr2;
    register u64 _mr3 asm("r15") = mr3;
    u64 info = 4ULL;  /* length=4 */
    __asm__ volatile(
        "pushq %%rbx\n\t"
        "movq %%rsp,%%rbx\n\t"
        "movq $-1,%%rdx\n\t"
        "syscall\n\t"
        "movq %%rbx,%%rsp\n\t"
        "movq %%r10,schild_call_mr+0(%%rip)\n\t"
        "movq %%r8, schild_call_mr+8(%%rip)\n\t"
        "movq %%r9, schild_call_mr+16(%%rip)\n\t"
        "movq %%r15,schild_call_mr+24(%%rip)\n\t"
        "popq %%rbx\n\t"
        : "=S"(r)
        : "D"(dest), "S"(info),
          "r"(_mr0), "r"(_mr1), "r"(_mr2), "r"(_mr3)
        : "rdx","rcx","r11","memory");
    return r;
}

/* Read recv MR[0] captured by the Wait/Recv stub (e.g. the SC badge carried in
 * a timeout fault: seL4_Fault_Timeout puts the SC badge in MR[0]). */
extern volatile u64 schild_recv_mr[4];
u64 schild_read_recv_mr0(void) {
    return schild_recv_mr[0];
}

/* Root-side FS Append (Stage 3 / H82): Call(fs_ep, op=5, name_len, len).  The
 * root task already placed the snapshot bytes into the shared frame at offset 0.
 * Returns 1 iff the FS daemon replied St_Ok (0). */
u64 schild_fs_append_ipc(u64 fs_ep, u64 name_len, u64 len) {
    (void) schild_sel4_call4(fs_ep, 5ULL, name_len, len, 0ULL);
    return (schild_call_mr[0] == 0ULL) ? 1ULL : 0ULL;
}

/* ─── Stage 8.3: e1000e IRQ via Notification ───────────────────────────── */

/* IRQControl_GetIOAPIC (X86IRQIssueIRQHandlerIOAPIC, label=57, MCS):
 *   Create an IRQHandler cap for an IOAPIC-routed IRQ.
 *   MR[0]=dest index, MR[1]=depth, MR[2]=ioapic, MR[3]=pin (GSI),
 *   MR[4]=level (1=level-triggered), MR[5]=polarity (1=active-low),
 *   MR[6]=irq (relative to irq_user_min=16 → vector = irq+16+0x20).
 *   EC[0] = root CNode (destination). */
i64 schild_sel4_irq_control_get_ioapic(u64 irq_control, u64 index, u64 depth,
                                       u64 ioapic, u64 pin, u64 level,
                                       u64 polarity, u64 irq, u64 root) {
    u64 info = (LBL_X86IRQIOAPIC<<12)|(1ULL<<7)|7ULL;  /* X86IRQIssueIRQHandlerIOAPIC */
    set_mr(0, index);
    set_mr(1, depth);
    set_mr(2, ioapic);
    set_mr(3, pin);
    set_mr(4, level);
    set_mr(5, polarity);
    set_mr(6, irq);
    set_ec(0, root);
    return raw_send(irq_control, info);
}

/* IRQControl_GetMSI (X86IRQIssueIRQHandlerMSI, label=58, MCS):
 *   Create an IRQHandler cap for an MSI (Message Signaled Interrupt).
 *   MR[0]=dest index, MR[1]=depth, MR[2]=pci_bus, MR[3]=pci_dev,
 *   MR[4]=pci_func, MR[5]=handle (MSI data value), MR[6]=irq (rel to
 *   irq_user_min=16).  EC[0] = root CNode (destination). */
i64 schild_sel4_irq_control_get_msi(u64 irq_control, u64 index, u64 depth,
                                     u64 pci_bus, u64 pci_dev, u64 pci_func,
                                     u64 handle, u64 irq, u64 root) {
    u64 info = (LBL_X86IRQMSI<<12)|(1ULL<<7)|7ULL;  /* X86IRQIssueIRQHandlerMSI */
    set_mr(0, index);
    set_mr(1, depth);
    set_mr(2, pci_bus);
    set_mr(3, pci_dev);
    set_mr(4, pci_func);
    set_mr(5, handle);
    set_mr(6, irq);
    set_ec(0, root);
    return raw_send(irq_control, info);
}

/* IRQHandler_SetNotification (label=28): bind an IRQ handler to a notification.
 *   EC[0] = notification cap (must have send rights). No MRs. */
i64 schild_sel4_irq_handler_set_notification(u64 irq_handler, u64 ntfn) {
    u64 info = (28ULL<<12)|(1ULL<<7)|0ULL;  /* label=28, extraCaps=1, len=0 */
    set_ec(0, ntfn);
    return raw_send(irq_handler, info);
}

/* IRQHandler_Ack (label=27): acknowledge the IRQ (unmask it). No MRs/caps. */
i64 schild_sel4_irq_handler_ack(u64 irq_handler) {
    u64 info = (27ULL<<12)|(0ULL<<7)|0ULL;  /* label=27, extraCaps=0, len=0 */
    return raw_send(irq_handler, info);
}

/* ─── MCS scheduling-context helpers ─────────────────────────────────────── */

/* SchedControl_ConfigureFlags (label=33, MCS): populate a scheduling context
 * with a CPU budget.  budget/period are microseconds; budget == period yields
 * a round-robin context.  extra_refills=0 for periodic behaviour.
 *   MR[0]=budget, MR[1]=period, MR[2]=extra_refills, MR[3]=badge, MR[4]=flags
 *   EC[0]=schedcontext */
i64 schild_sel4_schedcontrol_configureflags(u64 schedcontrol, u64 schedcontext,
                                            u64 budget, u64 period,
                                            u64 extra_refills, u64 badge,
                                            u64 flags) {
    u64 info = (33ULL<<12)|(1ULL<<7)|5ULL;  /* label=33, extraCaps=1, len=5 */
    set_mr(0, budget);
    set_mr(1, period);
    set_mr(2, extra_refills);
    set_mr(3, badge);
    set_mr(4, flags);
    set_ec(0, schedcontext);
    return raw_send(schedcontrol, info);
}

/* SchedContext_Bind (label=34, MCS): bind a TCB (or notification) to a
 * scheduling context.  EC[0] = the TCB cap to bind.  No MRs. */
i64 schild_sel4_schedcontext_bind(u64 schedcontext, u64 tcb) {
    u64 info = (34ULL<<12)|(1ULL<<7)|0ULL;  /* label=34, extraCaps=1, len=0 */
    set_ec(0, tcb);
    return raw_send(schedcontext, info);
}

/* SchedContext_Unbind (label=35, MCS): unbind the SC from whatever it is bound
 * to (the initial thread SC — the last active step before going passive).  No
 * MRs, no extra caps. */
i64 schild_sel4_schedcontext_unbind(u64 schedcontext) {
    u64 info = (35ULL<<12)|(0ULL<<7)|0ULL;  /* label=35, extraCaps=0, len=0 */
    return raw_send(schedcontext, info);
}

/* TCB_BindNotification (label=14, MCS): bind a notification to the TCB so a
 * signal on it wakes the thread while it blocks on an endpoint (bound
 * notification — the passive-server IRQ path).  EC[0] = notification cap. */
i64 schild_sel4_tcb_bind_notification(u64 tcb, u64 ntfn) {
    u64 info = (14ULL<<12)|(1ULL<<7)|0ULL;  /* label=14, extraCaps=1, len=0 */
    set_ec(0, ntfn);
    return raw_send(tcb, info);
}

/* TCBSetTimeoutEndpoint (label=9, MCS): set the endpoint that receives timeout
 * faults when this thread's scheduling-context budget is exhausted (sporadic,
 * budget < period).  EC[0] = timeout fault endpoint.  No MRs. */
i64 schild_sel4_tcb_set_timeout_endpoint(u64 tcb, u64 timeout_ep) {
    u64 info = (9ULL<<12)|(1ULL<<7)|0ULL;  /* label=9, extraCaps=1, len=0 */
    set_ec(0, timeout_ep);
    return raw_send(tcb, info);
}

/* ─── P1 (R10): serializing timestamp counter for the IPC benchmark ──────
 * RDTSCP is serializing (available on nehalem+, the target microarch). */
u64 schild_rdtsc(void) {
    unsigned int lo, hi, aux;
    __asm__ volatile("rdtscp" : "=a"(lo), "=d"(hi), "=c"(aux) : : "memory");
    return ((u64)hi << 32) | lo;
}

/* BSP's initial APIC ID via CPUID leaf 1 (EBX[31:24]).  On Kaby Lake-R the
 * BIOS may assign the BSP a non-zero APIC ID, so a compat-format MSI with
 * Destination ID 0 (0xFEE00000) is silently dropped by the chipset. */
u64 schild_get_apic_id(void) {
    unsigned int eax, ebx, ecx, edx;
    __asm__ volatile("cpuid" : "=a"(eax), "=b"(ebx), "=c"(ecx), "=d"(edx) : "a"(1) : "memory");
    return (ebx >> 24) & 0xFF;
}

/* C9: TSC frequency (Hz) via CPUID. Leaf 0x15 (TSC/APERF ratio + crystal) is
 * preferred; leaf 0x16 (base frequency MHz) is the fallback. Returns 0 if
 * neither is exposed (caller falls back to a fixed estimate). */
u64 schild_tsc_hz(void) {
    unsigned int max_leaf, eax, ebx, ecx, edx;
    __asm__ volatile("cpuid" : "=a"(max_leaf) : "a"(0) : "ebx","ecx","edx");
    if (max_leaf >= 0x15) {
        __asm__ volatile("cpuid" : "=a"(eax), "=b"(ebx), "=c"(ecx), "=d"(edx)
                         : "a"(0x15), "c"(0));
        if (eax != 0 && ecx != 0)
            return ((u64)ecx * ebx) / eax;   /* crystal Hz * ratio_den / ratio_num */
    }
    if (max_leaf >= 0x16) {
        __asm__ volatile("cpuid" : "=a"(eax), "=b"(ebx), "=c"(ecx), "=d"(edx)
                         : "a"(0x16), "c"(0));
        if (eax != 0)
            return (u64)eax * 1000000ULL;    /* base frequency MHz -> Hz */
    }
    return 0;
}


/* (FS-daemon entry/stack/alive/cptr accessors moved to fs_daemon.c — H87 shim split) */
