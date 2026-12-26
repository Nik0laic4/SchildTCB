# T580 network bring-up — debug log (appendix to the case study)

**Date:** 2026-12-20 → 2026-12-25 · **Status:** closed (validated on hardware)

System: Schild TCB — the seL4 microkernel (x86_64) + an Ada/SPARK root task + daemon
domains; the network stack is `Schild_Net_Core` with an e1000e driver. Platform: Lenovo
ThinkPad T580 (Kaby Lake-R, Intel I219-V). Task: restore the HTTP request/response cycle
after a regression (a home-router → Pi 4 (NAT) → T580 path, with the Pi DNAT-ing port 80
to the T580).

Each block below follows: **symptom → hypothesis → what was excluded → root cause → fix**.

## Summary of fixes (9)

1. e1000e init hung on a blocking wait-link-up → removed (rings programmed immediately).
2. PHY stayed in ULP → `CTRL.SLU` + `DRV_LOAD` + **PHY_RST ~10 ms** → link UP.
3. NetServer is passive → op 6 `for(;;) schild_net_poll()` (busy-poll; later IRQ-driven).
4. DMA VA↔PA desync → a dedicated 9×4 KB window, `phys = DMA_base + (va − vbase)`.
5. DMA-window slots collided with daemons (`#4454/#4546/#4616/#5096`) → final **#5596**.
6. DMA window over-mapped by MLS rings at VA `0x520000` → moved to **0x580000**.
7. TX markers → ARP/ICMP (`[NET] RX ARP → TX ARP`, `[NET] RX IPv4 → TX ICMP`).
8. Stack overflow in `Handle_Tcp` (~13 KB of local buffers on a 16 KB stack) → packet-level
   buffers → TCP/HTTP works.
9. I219 transceiver LPI after ~60 s of silence → ~3 s wake on the first frame → auto-negotiation
   restored + **gratuitous ARP keepalive every ~15 s** → `HTTP=200` stable.

**Result:** the full network cycle on the T580 is restored and stable.

## Findings

### 1. e1000e init hung on wait-link-up (`STATUS.LU` + DMoff)
Symptom: the log stopped after `[E1000E] EEPROM done`, before `Ring addr programmed`. Cause:
the blocking `STATUS.LU` loop waited for PHY auto-negotiation (1.5–3 s), but the NetServer's
MCS budget is 50 ms → the thread was pre-empted before the rings were programmed. Fix: drop
the blocking wait; program rings + `RCTL`/`TCTL` + LSC right after EEPROM, link comes up
asynchronously. File: `src/01_hardware/schild_e1000e.adb`.

### 2. PHY stayed in ULP → `[NET] link DOWN`
Symptom: `[NET] link DOWN STATUS=0x2` with the cable plugged. Cause: on I219 (PCH-LP), a
PXE-less BIOS leaves the PHY in ULP (`FEXTNVM11`/`EXTCNF_CTRL`). Fix (in init, after EEPROM):
`CTRL.SLU` (bit 6) + reset `FRCSPD/FRCDPX/GIO_M_D`, `CTRL_EXT.DRV_LOAD` (take driver ownership),
and **hold PHY_RST (CTRL bit 31) ~10 ms** (the earlier "delay" was one MMIO read — too short).
Result: `[NET] link UP STATUS=0x2`.

### 3. Passive NetServer did not poll RX → ARP unanswered
Symptom: link UP but `ERR_ADDRESS_UNREACHABLE`, no `[NET] RX ARP`. Cause: NetServer is a
passive IPC server (`ReplyRecv`); nothing polled the RX ring. Fix (temporary): op 6 `for(;;)
schild_net_poll()`. The right scheme — IRQ-driven (e1000e MSI vector 0x30 → ntfn badge 0x0001
→ `seL4_Wait` + ICR + `IRQHandler_Ack`) — was deferred until the polling worked.

### 4. DMA VA↔PA desync (the core of the error)
Symptom: `RDH=7` (the chip writes) but `RxIdx=0, S=00` (the CPU reads zeros). Cause:
`schild_dma_phys(va) = va + fixed_offset(0x21000)` — the offset was computed from the *first*
ELF page (`.text` `0x400000 → 0x421000`), but the `.bss` pages (rings/buffers) are loaded
**non-contiguously**, so `RDBAL` pointed at the wrong frame. Fix: a dedicated 9×4 KB window at a
fixed VA `0x520000`, the exact physical base read via `Page_Get_Address`, and
`phys = DMA_base + (va − 0x520000)`; `RDBAL/RDBAH/TDBAL/TDBAH` written 64-bit.

### 5. DMA-window slot selection collided with daemons (main cause of `#4129`)
Root: the 9 DMA-window slots in the root CNode hit already-occupied daemon slots. The chain of
attempts (`Slot #N … non-empty`): `#4454..4462` (Config Daemon image/mint, `#4460`),
`#4546..4554` (FS daemon), `#4616..4624` (NVMe-before-retype), `#5096..5104` (MMIO retype) →
final **`#5596..5604`** (free). The MMIO map runs from slot 4608 up past `#5208`, so everything
below ~`#5217` is taken. `Net_DMA_Frame_Base = Slot_Base + 1500` (`#5596`).

### 6. DMA window over-mapped by MLS rings at VA 0x520000
Diagnostic: `RxAtInit=7E804100` vs `RxAddr=00000000`, even with **zero** packets (RDH=0,
GPRC=0, RNBC=0) — so the clobber was pure software, not DMA/cache. False trails excluded: Ada
elaboration (`:= 0` + `Relaxed_Initialization`), `.bss`, `C_ClFlush` (cache), `Schild_Net_Stack`.
Real cause: stage R4 (`Init_Mls_Rings`) ran **after** the NetServer launch and mapped the MLS
rings into the NetServer VSpace at `Data_Base=0x520000` — exactly over the DMA window. Fix: move
the window to **`0x580000`** (between the shared frame `0x560000` and MMIO `0x600000`). Confirmed:
`RxAddr=7E804100`, `S=01`, `[NET] RX ARP → TX ARP`, `[NET] RX IPv4 → TX ICMP`.

### 7. Regression closed — full network cycle
Two-way DMA (RX+TX e100e rings) works: the card reads/writes descriptors from the window
(`0x7E800000` phys, VA `0x580000`); ARP and ICMP echo-reply work (`[NET] TX ARP`/`[NET] TX ICMP`).

### 8. TCP/HTTP works
Chain on one `curl`: `RX TCP → [TCP] enter → TX TCP` (SYN-ACK) → `RX TCP` (ACK) → `TX TCP` +
`[HTTP] req handled` + `[HTTP] reply sent` + `[TCP] FIN sent` → FIN-ACK. The Pi logger shows
`HTTP=200 t=0.003s`. Cause of the 8th problem: `Handle_Tcp` held ~13 KB of local buffers on a
16 KB stack (`Net_Stack=0x404018`, inside `.text`) → the thread silently died before `Parse_Tcp`.
Fix: move `Tcp_Reply_Buf`/`Tcp_Frame_Buf`/`Tcp_Tx_Buf`/`Http_*_Buf` to packet-level statics.

### 9. Reliability: transceiver LPI → gratuitous ARP keepalive
Symptom: HTTP worked, but ~97% of requests gave `HTTP=000 t≈3s` (SYN timeout) with link UP and a
clean wire. Diagnosis: `STATUS=40080603` → SPEED=0 (symptom, not cause). Forcing 1000BASE-T made it
worse (`GPRC` stopped growing — 1000BASE-T needs auto-negotiation for the master/slave clock).
Cause: the I219 transceiver entered LPI (EEE low-power idle) after ~60 s of silence; the first
frame woke it with ~3 s re-negotiation. Fix: restore auto-negotiation (`SLU` + reset
`FRCSPD/FRCDPX`, `EEER:=0`) + a periodic **gratuitous ARP every ~15 s** (`Keepalive_Tick` →
`Send_Keepalive`). Confirmed: 4 consecutive `HTTP=200` (`t≈0.003s`).

## IRQ-driven RX

### 10. IRQ-driven RX (`e9af132`; the MSI bring-up is in §11–§12 below)
### 11. VT-d off → BootInfo shift → UntypedRetype hang (worked around)
Symptom: with Intel VT-d disabled in BIOS, boot **deterministically** hung at
`----- C9: Init heartbeat -----` (no `raw=`, no exception). Cause #1: VT-d-off changes ACPI/DMAR,
which shifts the BootInfo untyped table (`untyped_start` 77 → 449; region DMAR #105 @`0x48000000`
freed); the heartbeat and IRQ init selected untyped objects by hard-coded physical-address bands
(`< 0x20000000` / `>= 0x800000`) and landed on occupied regions. Cause #2 (root): between Stage 6
and C9 the fault handler / `Map_Hpet` overwrote the BootInfo page (the `IPC_Buffer` field @`0x20`),
so `schild_ipc_buf_addr = 0` and `set_mr`/`raw_send` wrote to NULL — a page fault the fault handler
parked silently. Workaround: `Saved_IPC_Buf` — snapshot the IPC-buffer address right after Stage 6
and restore it before the C9 retype. Open (honest): *why* the fault handler writes into
BootInfo/`.bss` is unfixed — the workaround masks it.

### 12. IRQ-driven RX: MSI silent — the chain of exclusions
MSI read-back I219: `ctl=0x81` (64-bit + MSI enable), `addr=0xFEE00000`, `dC=0x30`,
`pci=0x180406` (BME + IntDis), `sts=0x18` (bit 3 Interrupt Status — the controller recorded the
event). MSI I219 (0x30) and FSB MSI HPET (0x31) were silent in the passive loop. Excluded, in
order:
1. **Vector.** `vector = MR[6] + irq_user_min + IRQ_INT_OFFSET`; on x86_64 `irq_user_min = 0x10`,
   `IRQ_INT_OFFSET = 0x20` → **vector = MR[6] + 0x30**. So `Msg_Irq=0 → 0x30`, `Timer_IRQ_Id=1 →
   0x31` — the relative indices 0/1 are correct; the kernel ignores `handle` (MR[5]) without VT-d
   interrupt remapping.
2. **APIC ID.** `CPUID EBX[31:24] = 0` → address `0xFEE00000` (Dest ID = 0).
3. **TPR.** seL4 keeps `CR8 = 0` → 0x30/0x31 are not priority-masked.
4. **MCS binding.** `TCB_Bind_Notification`/`SchedContext_Bind` on the **original ntfn 4116** (not
   the minted 4118) — both `raw=0`.
5. **`schild_sel4_send` returned RAX (garbage `0x1016`), but seL4 puts the result in RSI** →
   `movq %rsi,%rax`. After the fix `Send raw=0` — slot 4118 valid, the signal passes.
Root cause of the false "breakthrough": seL4 does **not** set bit 63 for a bound notification —
the badge is the OR of the signal badges (0x1|0x2), without the top bit. The old `0x8000…0003`
was a *client* endpoint badge, not a notification. The client bit was moved 63 → 62
(`Client_Badge_Bit`), the loop branches on bit 62 (0 = notification, 1 = client) and acks each.
Resolved: `[PASSIVE] timer probe badge=0x2` — HPET MSI (vector 0x31) → LAPIC → kernel → IRQHandler
→ `signal(badge 0x2)` worked; `cfg=0xC03C` (bit 14 = `Tn_FSB_EN_CNF` = FSB delivery enabled).

## Lessons (a checklist for the next person on the same path)

x86_64 seL4 on real hardware (T580) is a chain of *trusted values the BIOS can shift*. Check in
this order:

1. **`UntypedRetype` hangs with no marker and no exception** → print `ipcbuf=0x…` first: if 0, the
   IPC buffer was clobbered (fault handler / mapping) — snapshot it early and restore it.
2. **Selecting untyped by hard-coded physical-address bands is fragile** — a BIOS flag (VT-d)
   shifts ACPI/DMAR and `untyped_start`. Select by computed BootInfo bounds / a manifest.
3. **MSI silent with perfect registers** → don't guess the vector: `vector = MR[6] + irq_user_min +
   IRQ_INT_OFFSET` (x86_64: `+0x30`). APIC ID from `CPUID EBX[31:24]`; address `0xFEE00000 |
   (id<<12)`; seL4 TPR = 0 (`CR8`).
4. **seL4 bound-notifications do not set bit 63** — the badge is the OR of signal badges.
5. **`seL4_Recv`/`seL4_Send` return the result in RSI, not RAX** — the asm wrapper must
   `movq %rsi, %rax`.
6. **A signal on a bound ntfn while the thread is Running is lost** (`setRegister` into the running
   thread). Test delivery with the thread *blocked*.
7. **`IRQHandler_Ack` right after `SetNotification`** unmask the MSI (without the first Ack the
   vector stays masked).
8. **To split «MSI arrived» from «bound delivery broke»** use a separate *non-bound* probe ntfn.
9. **Kernel `printf` in IRQ context races the framebuffer cursor** with root-task output — write
   diagnostics to a fixed physical page (or the IPC buffer).
10. **`UntypedRetype` re-creates the frame** — map the diagnostic page *before* the kernel writes
    and read *after*.
11. **`TCB_Bind_Notification` must name the server's *working* TCB**, not `seL4_CapInitThreadTCB=1`.
    Under a bootstrap pattern the server runs in a child TCB (`Bootstrap_TCB_Slot`); binding to
    slot 1 gives `bound=0 / drain=0` with fully correct MSI/vectors/IRQHandler — check this first.

## Root cause (both interrupts)

On x86_64 MCS the Schild root task runs in a child TCB (`Bootstrap_TCB_Slot = 7656`), not in the
initial thread (slot 1). `TCB_Bind_Notification(1, …)` bound the ntfn to the **sleeping bootstrap
thread**, while the real server ran in the child TCB — so `bound=0` (not bound to the running TCB)
and `drain=0` (`receiveIPC` never drained it), despite perfectly correct MSI, vectors, and
IRQHandler. Fix: `TCB_Bind_Notification(Bootstrap_TCB_Slot, IRQ_Ntfn_Slot)`. After that both lines
work on the T580: `[TIMER] tick` (HPET FSB/MSI 0x31) and `[IRQ] e1000e interrupt` → `[NET] RX IPv4
→ TX ICMP` in one bound-notification event loop.

Two corollaries of the bootstrap/TCB model (noted, not part of the network bring-up proper):
- **A thread cannot unbind its own scheduling context** — `SchedContext_Unbind` on the running
  thread fails («cannot unbind sc of current thread», `schedcontext.c:285`); the passive server is
  entered via a bootstrap helper.
- **A priority race** — the bootstrap has `tcbPriority = seL4_MaxPrio` (255) and would pre-empt the
  root task before it blocked; SC donation fires only on `ThreadState_BlockedOnReceive`
  (`notification.c:71`). Fix: `TCB_Set_Priority(Bootstrap_TCB_Slot, 1, 255)`.

**Timeout-fault recovery (follow-up).** After the passive server worked, a NetServer timeout fault
(sporadic SC budget exhausted) triggered the health monitor's `TCB_Write_Registers` + `TCB_Resume`
restart — but the HTTP listener never came back. Cause: `netserver_main` blocks on `Recv`, and the
init (`op=0 → schild_net_init`) is sent by the root task **once at launch**; the restart never
re-sent it. Fix: after `TCB_Resume`, the health monitor re-sends
`Call_IPC(Net_EP_Slot, 0, Net_DMA_Phys)`. Marker (commit `5a45822`, hardware-validated): full
e1000e re-reset (`[E1000E] Init OK`) + `[NET] Stack ready. Listening on :80` + `[HM] Net re-init=0x2`.

## Memory map (BootInfo, T580 32 GB)

```
#120: 0x75600000   2 MB  bits=21   (32-bit RAM tail)
#121: 0x75800000   8 MB  bits=23
#122: 0x76000000  32 MB  bits=25
#123: 0x78000000  64 MB  bits=26
#124: 0x7C000000  32 MB  bits=25
#125: 0x7E000000   8 MB  bits=23
#126: 0x7E800000   4 MB  bits=22   <- selected for DMA_UT (isolated, < 4 GB)
#127: 0x7EC00000   2 MB  bits=21
#128: 0x7EE00000 256 KB  bits=18
#134: 0x100000000 4096 MB bits=32   (high RAM > 4 GB)
#135: 0x200000000 8192 MB bits=33
#136: 0x400000000 16384 MB bits=34
#137: 0x800000000 1024 MB bits=30
```

## Code state (committed)

- `0fb9806` fix(net): full network cycle (DMA window, slots, stack, LPI keepalive).
- `0cc2867` docs: SLOT_MAP + THREAT_MODEL + textbook (chapters 24/25).
- `87049ad` test(net): `run_net_smoke.sh` (QEMU) + DMA-untyped fallback.
- `e9af132` net: IRQ-driven RX (op 6 removed, Ack, HPET sequence, MSI Int Disable).
- `src/01_hardware/schild_e1000e.adb`: wait-link-up removed; PHY_RST 10 ms; SLU/GIO_M_D/DRV_LOAD;
  `RCTL.SECRC`; `RDBAL`/`TDBAH` 64-bit; structures at `0x520000` + `pragma Volatile`.
- `tools/sel4/src/schild_net_runtime.c`: `schild_dma_phys = DMA_base + (va − 0x520000)`.
- `tools/sel4/src/schild_sel4_syscall.{ads,adb}`: 9×4 KB DMA window @`0x520000`,
  `Net_DMA_Frame_Base = Slot_Base+1500` (`#5596`), `Net_DMA_Phys`, fail-closed Config CNode.
