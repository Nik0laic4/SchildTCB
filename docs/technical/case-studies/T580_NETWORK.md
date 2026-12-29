# T580 network bring-up: IRQ-driven I219-V under seL4 on real x86_64 hardware

**Date:** 2026-12-25 · **Status:** complete (validated on hardware) · **Version:** v1.0 · **Track:** T580

## TL;DR

Schild TCB runs a Ring-3 network server on a Lenovo ThinkPad T580 under the seL4
microkernel. Bringing back the HTTP cycle after a regression took four independent
root causes: a DMA **VA↔PA desync** (a fixed offset that broke on non-contiguous
`.bss` frames), a **slot collision** (a 9-frame DMA window that collided with daemon
slots and was later **over-mapped by MLS rings**), a **16 KB stack overflow** in the
TCP handler, and — the last one — an IRQ **bound-notification bound to the wrong TCB**
(`seL4_CapInitThreadTCB = 1`, the sleeping bootstrap thread, instead of the running
child `Bootstrap_TCB_Slot`). All four are closed; the network is now IRQ-driven with a
passive server and survives a timeout-fault restart.

## Context

Schild TCB is an Ada/SPARK root task on top of the seL4 microkernel (MCS scheduler).
On x86_64 the target is a ThinkPad T580 with an Intel I219-V (`8086:15d8`) NIC behind
PCIe, MSI interrupts, and a Kaby Lake chipset. The network daemon (`netserver`) runs in
Ring 3: its own CSpace/VSpace, an e1000e driver in Ada, a TCP/IP stack, and an HTTP
 listener on port 80. The task was to restore a working HTTP request/response cycle on
 real hardware after a network regression (`poll=0`, the browser timing out on SYN retries
 with `HTTP=000`).

## Method

Every finding below followed the same loop: **symptom → hypothesis → what we excluded →
root cause → fix → hardware marker**. This matters more than usual because x86_64 seL4 on
real hardware is a chain of *trusted values the BIOS can silently move* — physical-address
bands, ACPI/DMAR tables, APIC IDs, IRQ routing. Guessing at any of them wastes hours; the
only reliable order is to verify each trusted value from its source (CPUID, the kernel's
own register math, the BootInfo table) and to instrument the kernel through a channel that
does not race the framebuffer.

Three of the four root causes in this bring-up — the DMA-window slot collision, the fixed
VA↔PA offset, and the over-mapped MLS window — are placement/selection errors that
manifest-driven selection would have made impossible: the tier manifest treats *trust* as
data, the slot map treats *placement* as data, and BootInfo treats the *platform* as data.
This is the same principle the assurance case rests on.

## Findings (grouped by class, not chronology)

### 1. DMA and slots

**Symptom.** The chip reported `RDH=7` (it was writing RX descriptors) but the CPU read
`RxIdx=0, S=00` — the ring looked empty.

**Root cause — a fixed VA↔PA offset.** `schild_dma_phys(va)` returned `va + 0x21000`, an
offset computed from the *first* ELF page (`.text` at `0x400000 → 0x421000`). The ring and
buffer pages live in `.bss` and are loaded *non-contiguously*, so `RDBAL` pointed at the
wrong physical frame. Fix: a dedicated **9×4 KB DMA window** at a fixed VA with the physical
base read via `Page_Get_Address`, and `phys = DMA_base + (va − 0x520000)`; the four ring
registers are written 64-bit (`RDBAL/RDBAH/TDBAL/TDBAH`).

**Root cause — a slot collision.** Those 9 root-CNode slots collided with daemon slots, in a
chain the kernel reported as `Slot #N … non-empty`: `#4454..4462` (Config Daemon image/mint,
`#4460`), `#4546..4554` (FS daemon), `#4616..4624` (NVMe-before-retype), `#5096..5104` (MMIO
retype). The MMIO map runs from slot 4608 up past `#5208`, so everything below ~`#5217` is
taken. Final placement: `Net_DMA_Frame_Base = Slot_Base + 1500` (`#5596`), above MMIO and
below `Service_EP` (`#6144`).

**Root cause — MLS rings over-mapped the window.** Even with a free slot, `RxAtInit=7E804100`
vs `RxAddr=00000000` persisted *with zero packets* (RDH=0, GPRC=0, RNBC=0) — so the clobber
was pure software, not DMA/cache. Stage R4 (`Init_Mls_Rings`) ran *after* the NetServer launch
and mapped MLS rings into the NetServer VSpace at `Data_Base=0x520000` — exactly over the DMA
window. Fix: move the window to **`0x580000`** (between the shared frame `0x560000` and MMIO
`0x600000`). **Marker:** `RxAddr=7E804100`, `[NET] RX ARP → TX ARP`, `[NET] RX IPv4 → TX ICMP`.

### 2. Stack and environment

**Stack overflow.** `Handle_Tcp` held ~13 KB of local buffers on a 16 KB task stack
(`Net_Stack=0x404018`, inside `.text`); the thread silently died before `Parse_Tcp`. Fix:
move `Tcp_Reply_Buf`/`Tcp_Frame_Buf`/`Tcp_Tx_Buf`/`Http_*_Buf` to packet-level statics.
**Marker:** `[TCP] enter` … `[HTTP] req handled` → `[HTTP] reply sent` → `[TCP] FIN sent`;
on the Pi router the logger shows `HTTP=200 t=0.003s`.

**LPI transceiver sleep.** After the cycle worked, ~97% of requests still timed out
(`HTTP=000 t≈3s`) with link UP and zero RX errors. The I219-V transceiver entered **LPI
(EEE low-power idle) after ~60 s of wire silence**, and the first frame woke it with a ~3 s
re-negotiation. Forcing 1000BASE-T made it worse (`GPRC` stopped growing — 1000BASE-T needs
 auto-negotiation for the master/slave clock). **Mitigated** (keepalive every ~15 s; the
 root cause — EEE sleep — is not eliminated, see Limitations): restore auto-negotiation and
 send a **gratuitous ARP every ~15 s** (`Keepalive_Tick → Send_Keepalive`). **Marker:** 4
 consecutive `HTTP=200` at `t≈0.003s`.

### 3. BootInfo and BIOS

**VT-d changes the untyped table.** Disabling Intel VT-d in BIOS made boot **deterministically**
hang at `----- C9: Init heartbeat -----` (no `raw=`, no exception). VT-d-off changes ACPI/DMAR,
which shifts the BootInfo untyped table (`untyped_start` 77 → 449; region DMAR #105 @
`0x48000000` is freed). The heartbeat and IRQ init selected untyped objects by hard-coded
physical-address bands (`< 0x20000000` / `>= 0x800000`) and landed on occupied regions.

**Fault handler clobbers the IPC buffer.** The deeper cause: between Stage 6 and C9, the fault
handler / `Map_Hpet` overwrote the BootInfo page (the `IPC_Buffer` field @`0x20`), so
`schild_ipc_buf_addr = 0` and `set_mr`/`raw_send` wrote to NULL — a page fault the fault
   handler parked silently. **Workaround:** `Saved_IPC_Buf` — snapshot the IPC-buffer address
   right after Stage 6 and restore it before the C9 retype. **Fixed later (`0ee9fe7`):** the root
   cause was `.bss` aliasing; the workaround was deleted and the fixed-VA maps moved out of the
   `.bss` growth range (see Limitations).

### 4. MSI and bound-notification (the last blocker)

The chain that had to be verified, in order, before the real bug was visible:

- **Vector.** `vector = MR[6] + irq_user_min + IRQ_INT_OFFSET`; on x86_64 `irq_user_min =
  0x30−0x20 = 0x10` and `IRQ_INT_OFFSET = 0x20`, so **vector = MR[6] + 0x30**. Hence
  `Msg_Irq=0 → 0x30` (e1000e) and `Timer_IRQ_Id=1 → 0x31` (HPET). The relative indices 0/1 are
  correct; the kernel ignores `handle` (MR[5]) without VT-d interrupt remapping.
- **APIC ID.** `CPUID EBX[31:24] = 0` → MSI address `0xFEE00000` (Dest ID = 0).
- **TPR.** seL4 keeps `CR8 = 0`, so vectors 0x30/0x31 are not priority-masked.
- **RSI vs RAX.** seL4 returns the syscall result in **RSI**, not RAX; the assembly wrapper had
  to do `movq %rsi, %rax` (before that, the "error code" was garbage `0x1016`).
- **bit 63.** seL4 does **not** set bit 63 for a bound notification — the badge is the OR of the
  signal badges (`0x1|0x2`), without the top bit. The old `0x8000…0003` was a *client* endpoint
  badge, not a notification. The client bit was therefore moved 63 → 62 (`Client_Badge_Bit`).
- **The actual root cause.** `TCB_Bind_Notification(1, IRQ_Ntfn_Slot)` bound the IRQ
  notification to `seL4_CapInitThreadTCB = 1` — the **sleeping bootstrap/initial thread**. But
  under Schild's bootstrap pattern the root task runs in a *child* TCB
  (`Bootstrap_TCB_Slot = 7656`), created by `schild_bootstrap.adb`. Result: `bound=0` (the ntfn
  was not bound to the running TCB) and `drain=0` (`receiveIPC` never drained it) — despite
  perfectly correct MSI, vectors, and IRQHandler. **Fix:** `TCB_Bind_Notification(Bootstrap_TCB_Slot,
  IRQ_Ntfn_Slot)`. **Marker:** `[TIMER] tick` (HPET FSB/MSI 0x31) and `[IRQ] e1000e interrupt`
  → `[NET] RX IPv4 → TX ICMP` in one event loop.

**The passive server is a bootstrap pattern.** The running thread cannot unbind its own
scheduling context (`schedcontext.c:285`), and the bootstrap's higher priority (255) would
pre-empt the root task before it blocks — so the passive server is entered via a helper
(equalised to priority 255) that un-binds the SC and blocks on `Recv(Fault_EP)`. This is
bootstrap plumbing, not part of the network bring-up proper; it is only noted because the
final `Recv` lives there.

**Timeout-fault recovery (follow-up).** After the passive server worked, a NetServer timeout
fault (sporadic SC budget exhausted) triggered the health monitor's `TCB_Write_Registers` +
`TCB_Resume` restart — but the HTTP listener never came back. Cause: `netserver_main` blocks on
`Recv`, and the init (`op=0 → schild_net_init`) is sent by the root task **once at launch**; the
restart never re-sent it. Fix: after `TCB_Resume`, the health monitor re-sends
`Call_IPC(Net_EP_Slot, 0, Net_DMA_Phys)`. **Marker (commit `5a45822`, hardware-validated):**
full e1000e re-reset (`[E1000E] Init OK`) + `[NET] Stack ready. Listening on :80` +
`[HM] Net re-init=0x2`.

## Lessons (a checklist, ordered for the next person on the same path)

1. **`UntypedRetype` hangs with no marker and no exception** → print `ipcbuf=0x…` first: if 0,
   the IPC buffer was clobbered (fault handler / mapping) — snapshot it early and restore it.
   A fault handler that prints nothing masks the real failure.
2. **Selecting untyped by hard-coded physical-address bands is fragile** — a BIOS flag (VT-d)
   shifts ACPI/DMAR and `untyped_start`. Select by computed BootInfo bounds / a manifest.
3. **MSI silent with perfect registers** → don't guess the vector: `vector = MR[6] +
   irq_user_min + IRQ_INT_OFFSET` (x86_64: `+0x30`). APIC ID from `CPUID EBX[31:24]`; address
   `0xFEE00000 | (id<<12)`; seL4 TPR = 0 (`CR8`).
4. **seL4 bound-notifications do not set bit 63** — the badge is the OR of signal badges. Don't
   mint client endpoint badges with that same top bit.
5. **`seL4_Recv`/`seL4_Send` return the result in RSI, not RAX** — the asm wrapper must
   `movq %rsi, %rax`.
6. **A signal on a bound ntfn while the thread is Running is lost** (`setRegister` into the
   running thread). Test delivery with the thread *blocked*, not by kicking it before `Recv`.
7. **`IRQHandler_Ack` right after `SetNotification`** unmask the MSI (without the first Ack the
   vector stays masked).
8. **To split «MSI arrived» from «bound delivery broke»** use a separate *non-bound* probe ntfn
   (an unbound signal sets Active and `NBWait` sees it); a bound ntfn wakes the TCB instead.
9. **Kernel `printf` in IRQ context races the framebuffer cursor** with root-task output — write
   diagnostics to a fixed physical page (or the IPC buffer), not `printf`.
10. **`UntypedRetype` re-creates the frame** — map the diagnostic page *before* the kernel writes
    and read *after*; don't retype after the write (it erases the data).
11. **`TCB_Bind_Notification` must name the server's *working* TCB**, not `seL4_CapInitThreadTCB=1`.
    Under a bootstrap pattern the server runs in a child TCB (`Bootstrap_TCB_Slot`); binding to
    slot 1 gives `bound=0 / drain=0` with fully correct MSI/vectors/IRQHandler — check this first.
    (Independent of #6: here the issue is *which* TCB, not the thread state.)

## Limitations / open

- **TCP retransmit/timer** — a residual `HTTP=000 t≈3s` on some requests (separate reliability
  task, does not block the cycle).
- **`sel4_mmio.c` was a coarse seam** (2090 lines) — the SPARK-visible slice (`Schild_MMIO_Ops`
  + the `Schild_MMIO_Ops_C` shim) was extracted and proved; the GENET logic remains a seam.
- **The fault-handler IPC-buffer clobber (`Saved_IPC_Buf`) was the same `.bss` aliasing class** —
   `schild_ipc_buf_addr` landed inside a device frame; the workaround was deleted and the fixed-VA
   maps moved out of the `.bss` growth range (`0ee9fe7`).
- **`tools/sel4/fuzz` is a CI smoke** (`b2c4219`, `ab96d44`) — a 10 s-per-harness libFuzzer run
   covers syscall MR marshalling (`set_mr`/`set_ec`/`set_cap`); it still does **not** cover the
   IRQ path.
- **LPI (EEE sleep) is mitigated, not fixed** — the ~15 s gratuitous-ARP keepalive keeps the
   transceiver awake; the root cause (EEE negotiation) is not eliminated.
- **Verification after the fixes** — `verify.sh`: 0 unproved VCs (3 pre-existing flow/init
   warnings, unrelated to this bring-up).
- **Stack usage is not yet a static gate** — the 13 KB/16 KB figure comes from the observed
   crash; a `-Wstack-usage`/GNATstack threshold is planned, not yet wired into the build.

- **`.bss` aliasing (root cause of the `[S8.4]`/`[R23]` false negatives, fixed `0ee9fe7`)** — the
   fixed-VA device maps (HPET @0x4C2000, LAPIC @0x4C3000, BootInfo @0x4D0000) sat inside the root
   task's `.bss` growth range; `schild_call_mr` (0x4C2020) landed inside the HPET MMIO frame, so
   the reply capture wrote into HPET registers and read 0. Fixed by moving the device maps to a
   high window (0x700000/0x701000/0x702000/0x703000) and deleting the vestigial `Saved_IPC_Buf`.
   Not an emulator artifact — a layout bug (H87 class: hardcoded VAs).

## References

- Repository: `SchildTCB` (this tree) — `src/schild_core/`, root task `tools/sel4/src/`,
  driver `src/01_hardware/schild_e1000e.adb`, stack `src/04_userland/schild_net_stack.adb`.
- Engineering changelog: `docs/technical/CHANGELOG.md` — v0.85 (IRQ-driven RX) and v0.86
  (passive server + restart re-init).
- Slot map: `docs/technical/SLOT_MAP.md`.
- Alire crate: `schild-genet-core` (the ARM64 GENET twin of this stack — it covers the ARM64
  parsers/builders; since v0.86 the x86_64 e1000e stack also uses the published crate for
  ARP parsing — driver and TCP/HTTP remain separate).
- Zenodo record: [10.5281/zenodo.25659738](https://doi.org/10.5281/zenodo.25659738) — this case
  study, its Russian translation, and the debug-log appendix (CC-BY-4.0).
- Preprint / assurance: see `docs/` (assurance case and threat model).
- Full debug chronology (the working log this case study is distilled from):
  `T580_NET_DEBUG_LOG.md` (same directory).
