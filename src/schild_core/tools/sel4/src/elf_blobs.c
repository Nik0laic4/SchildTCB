/* Schild TCB — daemon-ELF blob accessors (H87).
 * These symbols are produced by `ld -r -b binary <daemon>.bin` and embedded only
 * in root_task.elf (NOT in the daemon ELFs). This file is compiled/linked ONLY
 * into root_task.elf, so the accessors never pollute the daemon ELF link. */
typedef unsigned long long u64;

extern unsigned char _binary_obj_root_task_fs_daemon_elf_start[];
extern unsigned char _binary_obj_root_task_fs_daemon_elf_end[];

u64 schild_fs_daemon_elf_start(void) {
    return (u64)_binary_obj_root_task_fs_daemon_elf_start;
}
u64 schild_fs_daemon_elf_size(void) {
    return (u64)(_binary_obj_root_task_fs_daemon_elf_end -
                 _binary_obj_root_task_fs_daemon_elf_start);
}

extern unsigned char _binary_obj_root_task_mls_daemon_elf_start[];
extern unsigned char _binary_obj_root_task_mls_daemon_elf_end[];

u64 schild_mls_daemon_elf_start(void) {
    return (u64)_binary_obj_root_task_mls_daemon_elf_start;
}
u64 schild_mls_daemon_elf_size(void) {
    return (u64)(_binary_obj_root_task_mls_daemon_elf_end -
                 _binary_obj_root_task_mls_daemon_elf_start);
}

extern unsigned char _binary_obj_root_task_config_daemon_elf_start[];
extern unsigned char _binary_obj_root_task_config_daemon_elf_end[];

u64 schild_config_daemon_elf_start(void) {
    return (u64)_binary_obj_root_task_config_daemon_elf_start;
}
u64 schild_config_daemon_elf_size(void) {
    return (u64)(_binary_obj_root_task_config_daemon_elf_end -
                 _binary_obj_root_task_config_daemon_elf_start);
}

extern unsigned char _binary_obj_root_task_netserver_elf_start[];
extern unsigned char _binary_obj_root_task_netserver_elf_end[];

u64 schild_netserver_elf_start(void) {
    return (u64)_binary_obj_root_task_netserver_elf_start;
}
u64 schild_netserver_elf_size(void) {
    return (u64)(_binary_obj_root_task_netserver_elf_end -
                 _binary_obj_root_task_netserver_elf_start);
}

/* M20: build-time self-test switch for the Ada root task. Returns 1 only when
 * SCHILD_SELFTEST is defined (the QEMU containment/timeout self-tests); a
 * production build returns 0 and the root task skips the fault-injection
 * driver entirely.  Lives here (not in schild_sel4_ipc.c) so the daemon ELFs,
 * which also link schild_sel4_ipc.o, keep their layout unchanged. */
u64 schild_selftest_enabled(void) {
#ifdef SCHILD_SELFTEST
    return 1;
#else
    return 0;
#endif
}

/* ─── R15 Step 1: IOPort for the PIT (root-task-only, H87 size-sensitivity) ──
 * These wrappers live in elf_blobs.c — linked ONLY into root_task.elf, never
 * into the daemon ELFs — so netserver.elf's layout stays fixed when they grow.
 * They reuse schild_sel4_ipc.c's set_mr/set_ec/raw_send (now non-static). */
extern long long raw_send(u64 dest, u64 info);
extern void set_mr(int n, u64 v);
extern void set_ec(int n, u64 v);

/* X86IOPortControlIssue (label=50, MCS non-IOMMU): issue an I/O port sub-range.
 *   EC[0] = root CNode (destination), MR[0]=first_port, MR[1]=last_port,
 *   MR[2]=index (dest slot), MR[3]=depth (64 = wordBits for the root CNode). */
long long schild_sel4_ioport_control_issue(u64 ioport_control, u64 first_port,
                                           u64 last_port, u64 root, u64 index,
                                           u64 depth) {
    u64 info = (50ULL<<12)|(1ULL<<7)|4ULL;  /* X86IOPortControlIssue */
    set_mr(0, first_port);
    set_mr(1, last_port);
    set_mr(2, index);
    set_mr(3, depth);
    set_ec(0, root);
    return raw_send(ioport_control, info);
}

/* X86IOPortOut8 (label=54, MCS non-IOMMU): write a byte to an I/O port.
 *   MR[0]=port, MR[1]=data.  No extra caps. */
long long schild_sel4_ioport_out8(u64 ioport_cap, u64 port, u64 data) {
    u64 info = (54ULL<<12)|(0ULL<<7)|2ULL;  /* X86IOPortOut8 */
    set_mr(0, port);
    set_mr(1, data);
    return raw_send(ioport_cap, info);
}

/* CNodeDelete (label=19, MCS): delete a capability from a CNode.
 *   MR[0]=index, MR[1]=depth (64 = wordBits for the root CNode). */
long long schild_sel4_cnode_delete(u64 cnode, u64 index, u64 depth) {
    u64 info = (19ULL<<12)|(0ULL<<7)|2ULL;  /* CNodeDelete */
    set_mr(0, index);
    set_mr(1, depth);
    return raw_send(cnode, info);
}

/* Program the PIT (Intel 8253/8254, channel 0) to ~100 Hz (period 10 ms):
 *   1. Issue an IOPort cap for 0x40..0x43 into ioport_slot.
 *   2. Out8(0x43, 0x34)  — channel 0, lobyte/hibyte, mode 2 (rate generator).
 *   3. Out8(0x40, lo)    — divider low byte.
 *   4. Out8(0x40, hi)    — divider high byte (11932 → ~100 Hz).
 *   5. CNode_Delete(ioport_slot) — revoke the I/O port right (fail-closed).
 * No direct outb: every access goes through the IOPort syscall. */
long long schild_sel4_program_pit(u64 ioport_control, u64 ioport_slot, u64 cnode) {
    long long r;
    u64 divider = 11932ULL;
    r = schild_sel4_ioport_control_issue(ioport_control, 0x40ULL, 0x43ULL,
                                         cnode, ioport_slot, 64ULL);
    if (r != 0) return r;
    r = schild_sel4_ioport_out8(ioport_slot, 0x43ULL, 0x34ULL);
    if (r != 0) return r;
    r = schild_sel4_ioport_out8(ioport_slot, 0x40ULL, divider & 0xFFULL);
    if (r != 0) return r;
    r = schild_sel4_ioport_out8(ioport_slot, 0x40ULL, (divider >> 8) & 0xFFULL);
    if (r != 0) return r;
    return schild_sel4_cnode_delete(cnode, ioport_slot, 64ULL);
}
