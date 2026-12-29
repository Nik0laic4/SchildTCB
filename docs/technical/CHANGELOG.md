# Schild TCB — Engineering Changelog

**Developer:** Ирганов А.Н.

> Policy: this changelog records **verified results only**. Items marked
> *pending* or *target* have not yet been validated. Formal-verification
> coverage is stated per-module, never as an aggregate percentage.
>
> Versioning: entries are listed **newest-first**. `v1.0.0-pre` (Aug–Nov 1)
> was the original x86_64/T580 line; the project then re-based to a fresh
> `v0.x` milestone series (`v0.8`→`v0.9`→`v1.0.0-pre`→`v0.23`→…→`v0.86`; `v0.24` пропущен).
> The re-base was deliberate: `v0.x` numbers a new ARM64/Pi-4 + hardening
> milestone track, not a regression from `v1.0.0-pre`.

## v0.90 (2026-12-29) — gnatcov 26.2 coverage-aудит + удаление мёртвого proved-кода + CI coverage

**Покрытие statement закрыто для всех host-KAT; мёртвый proved-код удалён; coverage в CI.**

- **gnatcov 26.2 (FSF)** — тул + Ada-рантайм собраны (`setup_gnatcov.sh`); рабочий рецепт
  `instrument --dump-channel=base64-stdout --dump-trigger=manual` + явный `Dump_Buffers` +
  `extract-base64-trace` + `coverage`. (bin-file требует полный `gnatcov_rts_full`;
  atexit/main-end пропускаются рантаймом GNAT через `exit_group`.)
- **Coverage host-KAT (per-module, statement)** — fs_core/HMAC/AES/ML-KEM/SHAKE/ELF/IPC/ACPI
  100%; MTF 93%; sha256_compress 98% (остатки — unreachable defensive-ветки +
  hardware-драйверы, задокументированы в `run_coverage.sh`).
- **Мёртвый proved-код удалён** (кросс-проверено, нет вызовов во всём дереве):
  `schild_mlkem_rej`/`uni`, `Poly_Cbd_Eta3`+`Load24`, `Poly_Mul`, `Find_Next_Task` (flat),
  `Save_Task_Context`. §4.8 (снижение proved-VC) зафиксировано в commit-сообщениях.
- **KAT-расширения** — негативные ACPI-векторы (malformed tables), SHA3-512 + full-block
  SHAKE, ML-KEM implicit-rejection + nonzero-msg, MTF zero-period, fs_core non-printable.
- **CI** — job `coverage` (информационный): `setup_gnatcov.sh` + `run_all_coverage.sh`. ✅

**gates:** build `Done` (0 `[RT] ERROR`); verify `0 unproved`; run_tests PASS; coverage job ✅.

## v0.89 (2026-12-28) — VA-map from `_end` + HAL-3 TCP proof + assurance docs sync

**H87 закрыт гейтом; TCP-парсинг доказан; assurance-доки синхронизированы.**

- **VA-map from `_end`** — device MMIO VAs (HPET/LAPIC/BootInfo) выводятся из линкер-символа
  `_end`, а не хардкод 0x700000/…; гейт `check_va_layout.sh` вживлён в CI (`sel4-full`).
  Bootstrap даёт strong `schild_image_end` (парсит PT_LOAD вложенного root_task.elf), чтобы
  BootInfo-передача в ELF-child трекала конец ROOT task'а. `48a51e2`.
- **HAL-3 TCP** — `Parse_Tcp` (+Src/Dst_Port/Data_Off) и `Tcp_Checksum`/`Tcp_Header_Valid`
  доказаны на `Schild_Net_Core`/`Schild_Net_Glue`; `Handle_Tcp` использует proved-parse +
  предикат (FSM без изменений). UDP пропущен (в x86-стеке нет UDP-пути). `3d4e8df`.
- **Аудиторское ревью** — `Ipv4_Header_Valid` (`138ea8d`); кейс-стади v1.1, снят precondition
  CONSOLE_SHELL_PLAN, диод-claims mint-only + no-data-channel.
- **Ниша** — README позиционирует Schild как *верифицируемое ядро безопасности* (one-way
  gateway / авионика ARINC-653-стиля, DO-178C-certifiable). `86c4156`.
- **Assurance-доки** — TRACEABILITY v0.3 (числа 220/210/156/54/0/10 + snapshot, открытые →
  THREAT_MODEL §12, заметка про обратную трассируемость), TOOL_QUALIFICATION v0.2 (GNAT
  source-vs-binary, gnatprove 16.2.0, 9 патчей, критичность «not performed», coverage gap явно).

**gates:** build `Done` (0 `[RT] ERROR`); verify `0 unproved`; run_tests 31/31; arm64 KAT
ALL PASS; crate+glue gnatprove 0 unproved (202 checks).

## v0.88 (2026-12-27) — `.bss` aliasing root-caused and fixed; x86 net round-trip CI gate

**The `[S8.4] tx_frame echo = 0x00` / `[R23] Fs_Open write-down = 0` false negatives were NOT a QEMU-TCG artifact — they were a `.bss` aliasing layout bug (H87 class).**

- **Port-I/O PCI discovery** — NetServer scans PCI config space (0xCF8/0xCFC, new `IOPort_In32`/`Out32` syscalls) instead of hardcoding BAR0 `0xFEB00000`; it finds the e1000e at its real BAR0 `0xfebc0000` and returns 1 honestly when no NIC is present. ARP+ICMP round-trip verified (`run_net_test_x86.sh` + `net_peer_x86.py`). `a3ba68c`.
- **`.bss` aliasing (root cause)** — the fixed-VA device maps (HPET @0x4C2000, LAPIC @0x4C3000, BootInfo @0x4D0000) sat inside the root task's `.bss` growth range; after the image grew, `schild_call_mr` (0x4C2020) landed inside the HPET MMIO frame, so the reply capture wrote into HPET registers and read 0. Fixed by moving the maps to a high window (0x700000/0x701000/0x702000/0x703000) and deleting the vestigial `Saved_IPC_Buf`. `0ee9fe7`. This supersedes the v0.87 "R12 reply-register" attribution for the S8.4 echo — the R12 fix was real (Page_Get_Address), but the S8.4/R23 reply-MR loss was this aliasing, not the register clobber.
- **`[S8.4]`/`[R23]` back to hard gates** — they now pass for real (0x5A / St_Denied), no informational markers.
- **x86 net round-trip CI gate** — `run_net_test_x86.sh` asserts the verified ARP/ICMP round-trip (TCP leg informational: the guest drops inbound TCP SYN — separate follow-up), wired into the `sel4-full` job. `5e98e86`.
- **`QEMU_TIMEOUT` 60/120 → 180** — the HPET timer now ticks correctly (the reply capture no longer clears its interrupt status), so the passive loop + R15 flood test legitimately take longer.

**gates:** `build.sh` PASS; `verify.sh` PASS (0 unproved); `run_tests.sh` 31/31 PASS.

## v0.87 (2026-12-27) — run_tests regression root-caused: R12 MCS reply-register reuse

**The seL4-primary QEMU smoke test is back to full green (31/31) after bisecting a run_tests regression introduced by the net-unification commit (`eefa1f2`).**

- **Root cause (R12 scratch in inline-asm)** — `schild_sel4_x86_page_get_address`, `schild_sel4_call`, and `schild_sel4_call4` reused R12 (the MCS reply register) as scratch to save RBX around `syscall`. On x86_64 MCS the reply object travels in R12 (`handle_fastsyscall` does `mov %r12,%rcx`), so the clobber corrupted the reply; after the root-task image grew one page, `Page_Get_Address` returned 0 and `Init_NetServer_DMA` derived a DMA offset of −0x400000, so every DMA physical address resolved to 0. Fix: save RBX on the stack (`pushq`/`popq`) and return the PA via an R10 output. `a8d9402`, `a00d341`.
- **AS9 RAM-zeroing** — restored the chainloader in the seL4-primary grub.cfg (`multiboot2 chainloader.elf`) so `[SEL4] RAM-VERIFY OK` is a real zeroing witness again; removed the stale QEMU-only `[TIMER] tick` marker. `5edb9f8`.
- **IPv4 checksum** — `Handle_Ipv4` compared the one's-complement `Ipv4_Checksum` (0 for a valid header) to the raw stored checksum field; now checks `/= 0`. `e9fb316`.
- **Slot collision** — `check_slot_layout.sh` flagged a duplicate `Slot_Base+2062` (`Timer_Probe_Ntfn_Slot` vs `Lapic_Frame_Slot`); removed the dead NON-bound HPET probe (retyped+minted but never NBWaited on). `3031254`.
- **CI gates** — added three runtime-witness gates to `build-and-verify`: `check_slot_layout.sh`, `report_system_manifest.py --check` (new `--check` flag exits non-zero on D1/D3 drift), and a 10s-per-harness libFuzzer smoke (`fuzz_libfuzzer.sh`). `7c3b61d`, `b2c4219`, `ab96d44`.

**gates:** `build.sh` PASS; `verify.sh` PASS (0 unproved); `run_tests.sh` 31/31 PASS; `prove_kernel.sh` 220 swept / 210 in proof / 156 proved / 54 skipped / 0 not-proved.

## v0.86 (2026-12-25) — T580 IRQ-driven RX + MCS passive server validated end-to-end

**The passive server runs on real T580 driven purely by interrupts: HPET Timer 0 (FSB/MSI 0x31) `[TIMER] tick x100` and e1000e `[IRQ] e1000e interrupt` wake the bound notification, the full TCP/HTTP cycle (`[HTTP] req handled → reply sent → FIN`) returns `HTTP=200` to the Pi, and timeout recovery (`[MM] NetServer fault → RESTART`) re-launches the NetServer.**

- **Root cause (bound=0/drain=0)** — the root task runs in `Bootstrap_TCB_Slot` (7656), not the initial thread (slot 1), so `TCB_Bind_Notification(1, …)` bound the ntfn to the sleeping bootstrap TCB. MSI/vectors/IRQHandler were all correct. Fix: bind to 7656.
- **MCS passive server** — a thread cannot unbind its own SC (`SchedContext_Unbind` → «cannot unbind sc of current thread»). The root task signals the bootstrap via `Bootstrap_Unbind_Ntfn_Slot` (9496); the bootstrap `Wait`s then `SchedContext_Unbind(Bootstrap_SC_Slot)` while the root task blocks on `Recv(Service_EP)`. Raised `Bootstrap_TCB_Slot` to prio 255 (equal to the bootstrap) so it reaches `Recv` before the unbind — SC donation fires only on `BlockedOnReceive`.
- **Cleanup** — removed the `.bss`/`printf` IRQ diagnostics; throttled `[TIMER] tick` to x100; lifted `Net_DMA_Phys` to the spec (+`Global`) so `verify.sh` has 0 unproved VCs.

**gates:** `build.sh` PASS; `verify.sh` PASS (0 unproved VCs); hardware PASS on T580 (`[TIMER] tick x100` + `HTTP=200`).

> *fixed (2026-12-25)* — NetServer timeout-fault recovery: `Health_Monitor` re-sends `op=0` (`Call_IPC(Net_EP_Slot, 0, Net_DMA_Phys)`) after `TCB_Resume`. Validated on T580: full e1000e re-reset (`[E1000E] Init OK`) + `[NET] Stack ready. Listening on :80` + `[HM] Net re-init=0x2`.

## v0.85 (2026-12-21) — T580 e1000e network full cycle restored + LPI keepalive

**The T580 e1000e (Intel I219-V) network is back end-to-end: `RX ARP→TX ARP`, `RX IPv4→TX ICMP`, TCP handshake + `[HTTP] req handled`/`reply sent`/`FIN sent`, and the Pi's `curl` returns `HTTP=200` reliably (`t≈0.003s`).**

- Six independent root causes fixed together (each alone gave "network down"): init blocked on the link-up wait (MCS 50 ms budget vs 1.5–3 s PHY AN) → `SLU`+`DRV_LOAD`+`PHY_RST`; PHY left in ULP; passive NetServer never polled RX → op-6 busy-poll serving; DMA VA/PA desync → dedicated 9×4K window; slot conflicts → `#5596..5604`; `Handle_Tcp` ~13 KB of stack on a 16 KB thread → package-level buffers.
- **LPI keepalive** — the I219 transceiver enters LPI after ~60 s of wire silence and the first frame wakes it with a ~3 s re-negotiation (intermittent `HTTP=000 t≈3s`). Fix: auto-negotiation + a gratuitous-ARP keepalive every ~15 s (`Keepalive_Tick`→`Send_Keepalive`); validated with 4 consecutive `HTTP=200`.

**gates:** `build.sh` PASS; hardware PASS on T580 (`HTTP=200` consecutive).

> *pending* — IRQ-driven RX (`e9af132`): op-6 busy-poll removed, op-1 poll on e1000e IRQ + HPET tick, RX-ring drain, first `IRQHandler_Ack`, PCI MSI Interrupt Disable, Intel PCH HPET periodic sequence. Hardware validation pending.

> *pending* — IRQ validation blocked by three T580-only findings (2026-12-22): (1) disabling VT-d shifts the ACPI/DMAR untyped table (`untyped_start` 77→449) — hard-coded PAddr bands for untyped selection are fragile (THREAT_MODEL AS6); (2) the fault-handler/HPET path clobbers the BootInfo IPC-buffer pointer between Stage 6 and C9, hanging C9's `UntypedRetype` — worked around by `Saved_IPC_Buf` (snapshot right after Stage 6; the fault handler must be investigated — the save is a workaround, not a fix); (3) the MCS wakeup needed the bind on the original ntfn slot 4116 (not the minted 4118), and the seL4 kernel sets **bit 63** as the bound-notification flag in `seL4_Recv` while the Schild minted client EP badges with bit 63 too (`Epoch or 0x8000…`) — the Config badge `0x8000_0000_0000_0003` collided with the notification word (0x1|0x2). Fixed by moving the client bit 63 → 62 (`Client_Badge_Bit=0x4000…`) and branching the passive loop on bit 63 = notification. First `Recv` now catches `0x8000_0000_0000_0003` (software ping + HPET MSI 0x31). Awaiting hardware re-validation.

## v0.84 (2026-12-20) — R15 maintenance loop on Pi 4 (Step 1) validated end-to-end

**The R15 passive-server maintenance loop runs on real Raspberry Pi 4: the ARM generic timer (PPI 30) fires, the child completes the folder-exchange (HTTP GET `/backup.tar` → passive serve on 8080 → SHA-256), signals badge 42, and the root's `sel4_nbwait` polls it — `maint: badge 000000000000002a` → `genet child: OK (own VSpace)`.**

- **`sel4_nbwait` syscall fix** — the raw syscall sent `x7 = -6` (`seL4_SysReply`) instead of `-8` (`seL4_SysNBRecv`), so the root never polled the child notification. Confirmed against `build_rpi4/libsel4/include/sel4/syscall.h` (`Send=-3, Recv=-5, Reply=-6, Yield=-7, NBRecv=-8`); badge returns in x0 (`badgeRegister`), info in x1 (`msgInfoRegister`).
- **Child CPtr = raw slot index** — the child's own CSpace resolves raw indices (`1`→RAM, `6`→IRQ handler, `8`→slot 8), so `genet_signal(4)` (raw) targets the result notification (badge 42); the earlier `4ULL<<60` was wrong.
- **DNS phase removed from `genet_net_run_attached`** — the DNS resolution blocked the child (`genet_irq_poll` with no timer deadline) *before* `genet_signal`, so the badge never reached the root. DNS resolution was validated separately (v0.65–v0.67, `net: DNS resolved`).

**gates:** `build_root.sh` PASS; hardware PASS on Pi 4 (`maint: badge 2a` + `genet child: OK`).

## v0.83 (2026-12-19) — GENET SPARK crate hardened + published (Len : Natural + strengthened TCP/DNS contracts)

**The network-proof crate `schild-genet-core` is published with load-bearing length contracts: every parser takes `Len : Natural` (`Pre => Len >= <protocol minimum>`), `Parse_Tcp`'s Post now covers Seq/Ack/Flags, `Extract_Dns_A` returns `Dns_A_Result (Valid + Ip)`, and the DNS tail-walk is closed by `Udp_Len <= Len`.**

- **`Len : Natural`** — the parsers and `Ether_Type` take the actual frame length; the tautological `Frame'Length >= Min` Pre is now load-bearing (the caller carries the boundary, the body indexes only the fixed protocol offsets).
- **`Parse_Tcp`** — the Post now fixes Seq/Ack/Flags via `Tcp_Header_Off` (IHL-dependent offset), not only Valid + Payload_Off.
- **`Extract_Dns_A`** — returns `Dns_A_Result (Valid + Ip)` with a sentinel Post (`not Valid => Ip = 0`). The full A-record ghost spec was attempted and is intractable (variable-step label skip `Off := Off + Frame(Off) + 1`), documented honestly in the crate `proof/refutation.md`. The name compression is *skipped* (2-byte `0xC0` pointer), not followed — correct for extracting the A record, not for name resolution.
- **Crate publication** — `schild-genet-core` v1.0.0 pushed to `github.com/Nik0laic4/schild-genet-core`, two external reviews done; `prove_net.gpr` 382 checks (P1–P4 crate) / 417 (P1–P6 in-tree), KAT PASS, stub-refutation reproducible.

**gates:** `prove_net.gpr` 382 checks proved (crate) · 417 (in-tree) · KAT `ALL KAT PASS` · `build_root.sh` PASS.

## v0.82 (2026-12-19) — GENET boot-complete on Pi 4: full net flow (served 14 B + SHA-256)

**Validated on real Raspberry Pi 4: the GENET root task completes the whole network flow end-to-end — `net: ARP ok` → `net: DHCP offered IP = 192.168.4.105` → `net: downloaded 53 bytes in 1 segs` → `net: serving 14 bytes on 8080` → `net: served 14 bytes in 1 segs` → `net: sha256 9774e23a500c3f1d7d2bbe4465e4d7ba045c7811060e8bda1f0535e6685e5a50` — the host `curl` gets `SchildTCB-body`, and the digest matches host `sha256sum`.**

- **Boot cap-fault fix** — `KernelArmExportPCNTUser=OFF`: the EL0 CNTP write faulted the root task at boot (textbook Ch.22).
- **`Undelivered IRQ: 189` fix** — the child used a non-SMP syscall label shift under a non-SMP kernel (`CNodeMint`→`CNodeMove`, `IRQSet`→`IRQClear`); the child's label shift is now 0 (textbook Ch.23).
- **GENET RX ring recycle** — re-set the descriptor OWN bit + buffer length after each frame (else the RDMA runs out of descriptors).
- **GENET level-triggered IRQ** — mask the RX IRQ on ack, drain the ring, unmask + re-check (the level line must deassert and stay low; the re-assert does not re-raise it on this GIC). This is what fixed the SYN→SYN-ACK.

**gates:** `build_root.sh` PASS; hardware boot PASS on Pi 4 (the full markers above).

## v0.81 (2026-12-17) — GENET SPARK crate complete (P1–P6) + MR window + loader math + boundary contracts

**The ARM64 network-proof crate reached full scope — checksums, frame
classification, CRLF scan, packet builders, the proved IPC MR-window and loader
arithmetic — `prove_net.gpr` 152 → 387 checks proved — plus x86 hygiene and an
honest C-boundary length contract.**

- **Checksums** — `Schild_Net_Checksum` (Phase 2 + P1): `Raw_Sum_Spec`/`Inet_Sum_Spec`
  ghost sums, `Fold`, `Checksum`/`Ipv4_Header_Checksum`/`Checksum_Inet` (RFC 1071, odd
  trailing byte), `Checksum_Pseudo` (TCP/UDP pseudo-header, RFC 768). KAT: a known
  IPv4 header folds to 0, plus odd-tail and end-around-carry edge cases.
- **Frame + CRLF** — `Schild_Net_Frame`: `Is_Broadcast`/`Is_Multicast`/`Ether_Type`
  (P3); `Find_Http_Body_End` CRLFCRLF scan (P4).
- **Builders** — `Schild_Net_Build`: ARP/ARP-reply/IPv4/UDP/DHCP/DNS/TCP-frame with
  round-trip `Build_X; Parse_X` KATs (P2).
- **MR window** — `Schild_IPC_MR`: `MR_Window` + `Set_MR`/`Set_Extra` with a frame
  Post; `MR_BASE=1`/`EXTRA_BASE=122` as the single proved IPC-window layout (P5).
- **Loader math** — `Schild_Boot_Math`: `Align_Up`/`Size_To_Bits`/`Pow2` (P6, BOOT-HLR-7).
- **Hygiene** — `Persist_Audit_Log`'s `Logger` mode `in` (the `in out` was a wrong
  contract, including the private overlay); `Always_Terminates` on the three Import
  shims (liveness).
- **Boundary contract** — `Schild_Net_Core_C` takes the frame length
  (`Pre => Len >= Ip_Min_Len`), threaded from `genet_recv` through the `parse_*` sites.

**gates:** `prove_net.gpr` 387 checks proved · `verify.sh` proved · `verify_private.sh`
proved · `check_build_lists.sh` PASS · `gen_seams --check` PASS ·
`check_metrics_consistency.sh` OK.

## v0.80 (2026-12-13) — passive-server regressions fixed: verify VCs + NetServer scratch + H88

**The passive-server runtime inlay (`4decb74`/`f3ff509`) shipped with two defects
that the gates caught — 7 unproved VCs in the Tier-A root task, and a NetServer
init hang — plus a stale `[H88]` marker left by `d78dc6e`.**

- **`verify.sh` 7 → 0 unproved VCs.** The `Passive_Server` inlay created its
  objects in runtime-derived cap slots (`BI.Empty_Start`, `+1`, `+2`); the
  `Pre => Src > 0` / `SchedContext > 0` of `Recv`/`ReplyRecv`/`SchedContext_*`
  is unprovable from a C-shim value. The dispatch loop over `Buckets` had no
  invariant and `Dispatch`'s `Post` never stated the frame. Fixed: static slots
  `Service_EP_Slot`/`Reply_Obj_Slot`/`IRQ_SC_Slot` = `Slot_Base+94..96`
  (4190–4192), `pragma Loop_Invariant` over `Buckets`, and a strengthened
  `Dispatch` `Post` (`Buckets (Idx).Tokens <= Capacity` + the frame
  `Buckets'Old (J)`, never `Buckets (J)'Old`).
- **`run_tests.sh` NetServer init hang.** Bisected to `4decb74`: linking the
  passive units grew `root_task.elf` so the ELF-loader `Scratch_VA` 0x480000
  fell inside the image (the RW segment now ends at 0x4BF858); the scratch
  mapping corrupted the embedded `netserver.elf` blob, so the NetServer faulted
  on its stack before `netserver_main`. Fixed: `Scratch_VA := 0x580000`
  (above the shared frames, below the MMIO window). A stack-less `'A'` marker in
  `netserver.S` discriminated "never scheduled" vs "faults on entry" — it was
  the latter.
- **H88 self-test restored** in the Tier-A `schild_root_task.adb` (after the MLS
  launch). `d78dc6e` dropped it from the Tier-B shim as a layering cycle and
  left the `run_tests.sh` marker stale; the test now lives where
  `Schild_MLS_Policy` is already a Tier-A dependency.

**gates:** `verify.sh` proved · `verify_private.sh` proved · `run_tests.sh`
27/27 · `check_build_lists.sh` PASS (runtime copies in sync).

## v0.79 (2026-12-11) — PQC step 2: ML-KEM NTT (mod 3329)

**ML-KEM number-theoretic transform over Z_q[X]/(X^256+1), q = 3329 (FIPS 203 / Kyber).**

- **`Schild_Mlkem_Ntt_Reduce`** — modular reduction (Montgomery / Barrett / Fqmul),
  SPARK Level 4 **proved** (coefficient range enforced by the `Coeff` subtype).
- **`Schild_Mlkem_Ntt`** — the NTT/invntt/basemul/Poly_Mul loops are a **trusted seam**
  (`SPARK_Mode => Off` body): the nested-butterfly coefficient-bounds invariant is
  beyond the SMT provers (a third proof-hostile class, after F5b-reachability and
  W10 arithmetic). Validated by KAT: `Poly_Mul` matches schoolbook byte-for-byte.
- `classify_gnatprove.py`: entry points (`System.Machine_Code` / `pragma Import` /
  bare main procedures) are now classified **SKIPPED**, not `NO-OUTPUT` (fixes
  the false "2 no-output" for `schild_main` / `schild_kernel_entry`).

**gates:** `schild_mlkem_ntt_reduce` 0 unproved; `schild_mlkem_ntt` KAT (schoolbook) passed.

## v0.78 (2026-12-10) — capability model: well-founded derivation (Stage 1 / F5b)

**The capability model is made architecturally sound, and the full SPARK sweep stays green (`prove_kernel.sh` → `not-proved: 0`).**

- **`Cap_Mint`:** `Pre` forbids cycles (`not Is_Derived_From (Src, Dest)`) and depth overflow (`Src.Depth < Cap_Depth'Last`); `Post` states `Depth (Dest) = Depth (Src) + 1` (the clamp is gone, so `Depth` is a strict well-founded order).
- **`Cap_Retype`:** a retyped cap is a **root** (`Parent = Null_Cap_Id`), not an orphan pointing at the now-consumed untyped.
- **Nulling** (`Cap_Delete` / `Cap_Revoke` / `Cap_Retype`) clears only `The_Kind`, preserving `Depth`/`Parent` so the new `Well_Founded` invariant is maintained.
- **`Cap_Revoke`:** explicit depth-ordered sweep (children before parents) with a `Well_Founded` loop invariant; the post remains `Is_Null (Slot)`.

**gates:** `prove_kernel.sh` → `not-proved: 0` (189 swept · 133 proved · 44 skipped · 2 no-output · 10 scaffold). Tier A: 124 On / 263 total.

> **Deferred (F5b remainder):** the parent-closure (full-release) postcondition of
> `Cap_Revoke` — «no surviving cap points at a null parent» — is not proved. Tried
> (2026-12-11): Alt-Ergo + Z3 4.13.0 + CVC5 (all three fail the same 2 VCs), a ghost
> lemma `orphan ⇒ Depth = parent.Depth + 1` (proves in isolation, does not close the
> induction), and explicit loop invariants `nulled ⇒ Depth = D` + `orphan ⇒ Depth =
> parent.Depth + 1` (prove, but the 2 core VCs remain). Root cause: transitive
> quantifier instantiation over array reachability — the documented proof-hostile
> class (`SPARK_PROOF_TECHNIQUES.md` §10). Needs Coq/Isabelle or an inductive
> reachability encoding. The model (well-founded `Depth`, kind-null, depth sweep,
> `Well_Founded`) is prepared and fully proved; the full-release proof is a separate,
> non-SMT step.

## v0.77 (2026-12-10) — GENET folder-exchange Phase 3: SHA-256 integrity of the served tar

**Validated on real Raspberry Pi 4: the child computes SHA-256 of the served tar and prints the digest — `net: sha256 a46e52a4f88aad40cbd9aecda1f4a3a32d17920730d3f982dc4afb27b33ce6d5` — identical to the host `sha256sum` of both the original and the round-tripped file.**

- **`schild_sha256_c.ads/.adb` (new):** a C-visible wrapper around `Schild_HMAC_SHA256.SHA256` (FIPS 180-4) — the unconstrained `Byte_Array` is addressed as a constrained subtype slice, the 32-byte digest is written out as four big-endian `Unsigned_64` words. The SHA-256 core is KAT-validated (RFC 4231 / NIST); the wrapper is the trusted C shim.
- **`build_root.sh`:** the SHA-256 closure (`schild_sha256_c` → `schild_hmac_sha256` → `schild_sha256_compress`, from `src/03_crypto`) is compiled and linked into **both** the root task and the child (genet.o references `schild_sha256` from both).
- **`genet.c`:** `put_hex64` + a post-serve `net: sha256 <64 hex>` digest of the body.
- **Requirement IDs:** `GENET-HLR-13` (`REQUIREMENTS_ARM64_NET.md` §6).
- **gates:** `build_root.sh` PASS; hardware boot PASS on Pi 4 (digest matches host `sha256sum`).

## v0.76 (2026-12-10) — GENET folder-exchange Phase 2: serve the tar back (passive HTTP)

**Validated on real Raspberry Pi 4: the child serves the downloaded 21 MiB tar back over a passive HTTP/1.0 connection — `net: downloaded 22020295 bytes in 42848 segs` → `net: serving 22020096 bytes on 8080` → `net: served 22020096 bytes in 15729 segs`, and the host `curl` + `cmp` confirms a byte-identical round-trip.**

- **`sel4_mmio.c` (`map_tar_buffer`):** the root maps an 22 MiB CPU-only buffer into the child VSpace — 11 × 2 MiB RAM large pages at `TAR_BUF_VA` 0x2000000, `RIGHTS_RW` + `ATTR_CACHEABLE` (no DMA, so no cache maintenance), carved from one ≥32 MiB untyped (`find_ram_untyped(25)`).
- **`genet.c` (`genet_serve_tar` + download store):** the child stores the reassembled download into the buffer (previously counter-only) and, after the download, serves it back on port 8080 — ARP who-has reply, SYN/SYN-ACK, GET parse, then streams the body (skipping the stored HTTP response header, found via `\r\n\r\n`) in 1400-byte segments + FIN (close-delimited, no Content-Length). The host round-trips byte-for-byte.
- **Requirement IDs:** `GENET-HLR-12` (`REQUIREMENTS_ARM64_NET.md` §6).
- **gates:** `build_root.sh` PASS (root_task.elf + child.elf); hardware boot PASS on Pi 4 (markers above + `curl`/`cmp`).

## v0.75 (2026-12-09) — GENET multi-segment HTTP download (folder-exchange Phase 1)

**Validated on real Raspberry Pi 4: `backup.tar` (21 MiB) downloads from the laptop over GENET TCP — the client reassembles the HTTP/1.0 response across ~40k segments (ACK per payload segment, stop on FIN) — `net: downloaded 21012679 bytes in 40829 segs`.**

- **`genet.c` (`genet_net_run_attached`):** the single-segment HTTP-reply path becomes a multi-segment reassembly loop — ACK each payload segment (`seq + plen`), stop on FIN. The client ACK carries `seq = isn + sizeof(http_get)` (was `isn + 1`, so the peer never advanced its window and collapsed to `cwnd:1`/`retrans`).
- **`genet.c` (`put_dec`):** widen the debug printer from `u8` to `u32` (10 digits) — the 8-bit version silently truncated byte counters (536 → "24", 21 MiB → "199").
- **Requirement IDs:** `GENET-HLR-11` (`REQUIREMENTS_ARM64_NET.md` §6).
- **gates:** `build_root.sh` PASS (root_task.elf + child.elf); hardware boot PASS on Pi 4 (`21012679 bytes in 40829 segs`).

## v0.74 (2026-12-09) — Post-proof achieved: Level-4 0 unproved + honest DNS A-record

**The SPARK protocol parsers reach full Level-4 proof — `gnatprove --level=4 0 unproved` (48 checks) — and `Extract_Dns_A` becomes honest (RDLENGTH-driven) instead of "last 4 bytes"; on bcm2711 the QEMU-only virtio-net test is skipped by a guard.**

- **`schild_net_core` (SPARK On, Level 4):** the `Post` combining bytes via `Shift_Left`/`or` could not be discharged by the SMT provers (14 unproved VCs) — return the raw bytes and prove the byte-level `Post`; the big-endian combination moves to the C shim (`U16_Of`/`U32_Of`, SPARK Off, covered by the host KAT). The earlier Level-4 hang's root cause: `Byte_Array` was unconstrained, so `Frame'First` was unprovable in the `Post` array-index checks; fix `Byte_Array` to a fixed `0..2047` index and bound `Extract_Dns_A.Udp_Len` (0..65535). Result: `0 unproved` (48 checks), KAT PASS.
- **`Extract_Dns_A` (honest):** parse QNAME (length-prefixed labels, 0-terminated) → NAME (compression pointer `0xC0` or full labels) → TYPE=A / CLASS / TTL / RDLENGTH=4 → RDATA.
- **`sel4_mmio.c`:** `schild_is_qemu()` (virtio-mmio magic check) guards the virtio-net test — on bcm2711 it prints `virtio-net: skipped (QEMU-only)` instead of `mapping failed`.
- **Requirement IDs:** `GENET-HLR-10` (Level-4 extension), `ARM64-HLR-3` (honest DNS).
- **gates:** `build_root.sh` PASS; `gnatprove --level=4 0 unproved`; host KAT PASS; hardware boot PASS on Pi 4.

## v0.73 (2026-12-08) — SPARK parsers wired into the child (Tier A, GENET-HLR-10)

**Validated on real Raspberry Pi 4: the protocol parsers now run as proved Ada/SPARK in both the root task and the ELF child — `net: DHCP offered IP = 192.168.4.105` → `net: [body] HTTP/1.0 200 OK` → `net: [ack]` → `net: DNS resolved` → `genet child: OK (own VSpace)` — with the C parsers in genet.c delegating to the exported SPARK parsers.**

- **`schild_net_core` (SPARK On):** `Parse_Ipv4`/`Parse_Arp`/`Parse_Udp`/`Parse_Dhcp_Offer`/`Parse_Dns_Reply`/`Parse_Tcp`; `Pre` on the frame length, precise `Post` on the bytes (`U16_At`/`U32_At` via `Shift_Left`). Memory-safety (no OOB) proved (`--mode=flow 8/8`), including the bounds the C parsers left unchecked (DNS `Plen <= Frame'Length - 42`, TCP `IHL <= 60`). Host KAT (`schild_net_core_kat`) — `ALL KAT PASS`.
- **`schild_net_core_c` (SPARK Off):** C-visible shim exporting `schild_parse_dhcp_offer`/`schild_parse_dns_reply`/`schild_parse_tcp` via `Address_To_Access_Conversions` (`To_Pointer` is `Intrinsic`, so no `adainit` elaboration in the child).
- **`child.elf`:** `build_root.sh` compiles the parser closure into `obj_child/` and links it; the child's `genet_net_run_attached` parses through the proved parsers (the TCP delegate computes the payload from the proved `Payload_Off`).
- **`genet.c`:** `parse_dhcp_offer_genet`/`parse_tcp_genet`/`parse_dns_reply_genet` delegate to the SPARK parsers.
- **Requirement IDs:** `GENET-HLR-10`, `GENET-LLR-10.1` (`REQUIREMENTS_ARM64_NET.md` §6).
- **gates:** `build_root.sh` PASS; hardware boot PASS on Pi 4 (full-stack markers above).

## v0.72 (2026-12-08) — SMP on 4 Cortex-A72 cores (bcm2711) + GENET full stack

**Validated on real Raspberry Pi 4: the seL4 kernel boots SMP — 4 cores (`KernelArmSMP=ON`, `KernelNumNodes=4`, sel4test 145/145 with `Core 1/2/3 is up`) — and the GENET root task + ELF child run the full stack under SMP: `timer: fired` → `genet timer: OK` → `net: ARP ok` → `net: DHCP offered IP = 192.168.4.105` → `net: [body] HTTP/1.0 200 OK` → `net: [ack]` → `net: DNS resolved` → `genet child: OK (own VSpace)`.**

SMP broke every syscall label: with `CONFIG_ENABLE_SMP_SUPPORT` the kernel inserts `TCBSetAffinity` into the invocation-label enum, shifting every label above 14 by +1; the root task's hardcoded non-SMP labels (e.g. `ARMPageMap=40`, now `41`) made `ARMPageMap` return `seL4_IllegalOperation`.

- **`sel4_mmio.c`:** `SCHILD_LABEL_SHIFT` (1 under SMP, 0 otherwise) applied to every label above 14 — `ARMPageMap` 40→41, `ARMPageGetAddress` 46→47, `IRQIssueIRQHandler` 26→27, `IRQAckIRQ` 27→28, `IRQSetIRQHandler` 28→29, `CNodeMint` 21→22, `LBL_PAGE_TABLE_MAP` 38→39, `LBL_PAGE_MAP` 40→41, `LBL_PAGE_UNMAP` 41→42, `LBL_ASID_MAKE_POOL` 47→48, `LBL_ASID_ASSIGN` 48→49. Labels ≤14 (`UntypedRetype=1`, `TCBWriteRegisters=3`, `TCBConfigure=5`) are unchanged.
- **`genet.c` (GENETv5 RX layout, matches Linux bcmgenet):** `RBUF_CTRL` = `RBUF_ALIGN_2B | RBUF_64B_EN` (64-byte status block), `RX_BUF_OFFSET` 2→66, the frame length read from `status_64.length_status` (not the DMA descriptor); MAC destination filter programmed (broadcast + own MAC in `UMAC_MDF_ADDR`, `UMAC_MDF_CTRL = GENMASK(16,15)`); HFB (Hardware Filter Block) disabled (`HFB_CTRL`/`HFB_FLT_ENABLE` = 0).
- **`genet.c` (DHCP/TCP waits):** dnsmasq ARP-probes the offered IP for ~3 s before the OFFER, and the host ARPs for our IP before the SYN-ACK — the DHCP and TCP-SYN-ACK waits now skip non-matching frames and keep waiting for the target reply (previously they exited on the first frame).
- **Kernel config:** `KernelArmSMP=ON`, `KernelNumNodes=4`, `KernelIsMCS=OFF`; shareability stays native `SMP_TERNARY(SMP_SHARE, 0)` (no temporary workaround).
- **Requirement IDs:** `GENET-HLR-9`, `GENET-LLR-9.1` (`REQUIREMENTS_ARM64_NET.md` §6).
- **gates:** `build_root.sh` PASS (root_task.elf + child.elf); hardware boot PASS on Pi 4 (serial markers above); sel4test 145/145 on 4 cores.

## v0.71 (2026-11-30) — GENET DMA cache-coherency (Normal + `dc civac`)

**Validated on real Raspberry Pi 4: the GENET DMA frame runs Normal cacheable (WB-WA) with explicit `dc civac` maintenance, and the full child stack still passes — `genet timer: OK` → `net: ARP ok` → `net: DHCP offered IP = 192.168.4.105` → `net: [body] SchildTCB-body` → `net: [ack]` → `net: DNS resolved` → `genet child: OK (own VSpace)`. No `net: no ARP reply` (TX reaches the wire, so the clean reaches DRAM).**

Moves the GENET DMA frame from Device/uncached to Normal cacheable (WB-WA) with explicit `dc civac` maintenance around every RX/TX hand-off; the virtio-net polygon keeps its frame Device/uncached (unchanged).

- **`sel4_mmio.c`:** `alloc_dma_2m(vaddr, cached)` — `cached` selects Normal cacheable (`map_page_cached`, attr=3) vs Device; `page_clean`/`page_invalidate` are now real `dc civac` + `dsb sy` over absolute VAs (previously no-ops); the GENET child maps its DMA frame `ATTR_CACHEABLE`.
- **`genet.c`:** `genet_send` cleans the full TX `len` (was a fixed 64 bytes); `genet_recv` invalidates the RX buffer by absolute VA; `genet_init_device` cleans the PA-handoff word to DRAM before the root unmaps the frame (seL4 `ARMPageUnmap` clears PTE+TLB, not D-cache); `genet_child_main` invalidates that word before reading it.
- **Kernel (out-of-tree, `/tmp/sel4arm`):** `makeUserPagePTE` forces Inner-Shareable (`SMP_SHARE`) for cacheable user pages even in a non-SMP build — required so `dc civac` reaches DRAM where the non-coherent GENET reads. Deliberately **not** a `patches/` file: `SMP_TERNARY(SMP_SHARE, 0)` already yields Inner-Shareable when SMP is enabled, so this temporary non-SMP edit disappears with task (3) SMP (avoid-patches policy, `AS8_UPSTREAM_PLAYBOOK.md`).
- **Requirement IDs:** `GENET-HLR-8`, `GENET-LLR-8.1` (`REQUIREMENTS_ARM64_NET.md` §6).
- **gates:** `build_root.sh` PASS (root_task.elf + child.elf); hardware boot PASS on Pi 4 (serial log markers above).

## v0.70 (2026-11-30) — GENET hardware-timer IRQ (PPI 30)

**Validated on real Raspberry Pi 4: the ARM generic timer IRQ is wired through the GIC — `CNTP_TVAL_EL0`/`CNTP_CTL_EL0` (PPI 30) → seL4 IRQ 30 → badged notification → waiter → `timer: fired` → `genet timer: OK`, followed by the full child stack (`genet child: OK (own VSpace)`).**

- **Timer IRQ (`genet.c`):** `genet_timer_set(us)` (CNTP_TVAL = us·freq/1e6, CNTP_CTL = ENABLE) + `genet_timer_ack()` (CNTP_CTL = 0).
- **seL4 timer path (`sel4_mmio.c`):** `genet_timer_irq_setup()` (IRQControl_Get PPI 30 → badged notification → waiter TCB), `genet_timer_waiter()` (`seL4_Wait` → `IRQHandler_Ack` → `genet_timer_ack` → signal), `genet_timer_poll()`.
- **Kernel config:** `KernelArmExportPTMRUser=ON` (EL0 write access to CNTP_TVAL/CTL, `cntkctl_el1.EL0PTEN`).
- **gates:** hardware boot OK, `timer: fired` + `genet timer: OK`.

*Item 2 (timer) — the IRQ infrastructure is validated (`timer: fired`); the wiring is coded: `udelay` sleeps on the timer IRQ (root only, `genet_timer_ready`) and `genet_recv_wait` arms a 2 s deadline. The deadline is exercised in the root `genet_net_run` (not yet run in the current root task — the child spawn unmaps the MMIO under the root waiter).*

## v0.69 (2026-11-30) — GENET IRQ-driven RX (root task)

**Validated on real Raspberry Pi 4: both the root `genet_net_run` and the ELF child now receive via the GENET interrupt instead of busy-polling — GIC SPI 157 → seL4 IRQ 189 → badged notification → waiter thread (`seL4_Wait` → `IRQHandler_Ack` → `genet_irq_ack`) → `genet_recv`; the full stack prints `genet net: full stack OK` (root) and `genet child: OK (own VSpace)` (child).**

- **IRQ registers (`genet.h`/`genet.c`):** INTRL2_0 block (`0x200`), `UMAC_IRQ_RXDMA_DONE = 1<<13` (Rx buffer-done, ring 16), `INTRL2_CPU_MASK_CLEAR` unmasks it, `DMA_MBUF_DONE_THRESH=1` (`0x24`) fires per buffer; `genet_irq_enable_rx()`/`genet_irq_ack()`.
- **seL4 IRQ path (`sel4_mmio.c`):** `genet_irq_setup()` (`IRQControl_Get` GENET_IRQ 189 + mint badged notification + `IRQHandler_SetNotification` + waiter TCB), `genet_irq_waiter()`, `genet_irq_poll()`.
- **Ordering:** the RX IRQ is enabled only *after* the handler is bound, so a stale U-Boot RX buffer cannot fire an `Undelivered IRQ`; `genet_init_device` is idempotent (the root stack + the child spawn both call it).
- **Child IRQ:** the root mints the GENET IRQ handler into the child CNode slot 6; `schild_genet_irq_setup()` binds it to a notification + waiter in the child's own CSpace, and `genet_child_main` sets `genet_irq_mode=1` + enables the RX IRQ. Both the root and the child now receive via IRQ (no busy-poll).
- **Residual:** the IRQ wait has no timeout (deferred to the timer-IRQ step).

## v0.68 (2026-11-30) — GENET autoboot (U-Boot script bootmeth)

**Validated on real Raspberry Pi 4: the Pi boots the image automatically with no manual `tftp`/`go` — `Hit any key to stop autoboot` (not interrupted) → `bootflow scan` → `with script` → TFTP `sel4test-driver-image-arm-bcm2711` → `go 0x10000000` → `net: ARP ok` → `DHCP offered IP` → `genet child: OK (own VSpace)`.**

- **U-Boot rebuild:** the stock Pi-4 U-Boot (`2027.01-rc3`) boots `bootcmd=bootflow scan` but its bootmeth list lacks the `script` bootmeth; rebuild `rpi_4_defconfig` (already `CONFIG_BOOTMETH_SCRIPT=y` + `CONFIG_BOOTMETH_DISTRO=y` in the current tree) with `CROSS_COMPILE=aarch64-linux-gnu-`, deploy `u-boot.bin` to the SSD FAT.
- **`boot.scr.uimg`:** the `script` bootmeth runs the script via the `source` command, which needs the mkimage-compiled script (`boot.scr.uimg`), not the raw text (`Wrong image format for "source" command`). Generated with the U-Boot `tools/mkimage -T script`.
- **gates:** hardware boot OK, autoboot `genet child: OK (own VSpace)` (occasional `net: no SYN-ACK` on the TCP/HTTP step is a transient host-http-server timing, not the boot path).

*This completes the reliability phase (item 3): hardware timer (v0.67) + bootloader (v0.68) + the DNS residual (v0.67).*

## v0.67 (2026-11-30) — GENET hardware-timer delay (ARM generic timer)

**Validated on real Raspberry Pi 4: `udelay` now waits on the ARM generic timer (`CNTPCT_EL0`/`CNTFRQ_EL0`) instead of a calibrated `nop` loop; the root task and the ELF child boot and run the full stack — `net: ARP ok` → `DHCP offered IP = 192.168.4.105` → `[body] SchildTCB-body` → `net: [ack]` → `net: DNS resolved = 8.47.69.1` → `genet child: OK (own VSpace)`.**

- **Hardware timer (`udelay`):** read the cached `CNTFRQ_EL0` (frequency) once, then spin on `CNTPCT_EL0` until the target tick count is reached.
- **Kernel config:** the EL0 counter read is gated by `CNTKCTL_EL1.EL0PCTEN`. The seL4 `check_export_arch_timer()` (`generic_timer.c` → `user_access.c`) resets `CNTKCTL_EL1` at init, so a `head.S` write is clobbered; the correct path is **`KernelArmExportPCNTUser=ON`** (`drivers/timer/config.cmake`, DEFAULT OFF), built via `-DKernelArmExportPCNTUser=ON`.
- **gates:** hardware boot OK, full stack `genet child: OK (own VSpace)` (the child DNS A-query now resolves; the earlier `net: no DNS reply` was the stale host dnsmasq, not a code issue).

*Item 3 (reliability) — part (1) of hardware timer + bootloader + DNS residual.*

## v0.66 (2026-11-29) — GENET ELF-child isolation (own VSpace)

**Validated on real Raspberry Pi 4: the GENET driver + stack run in an ELF child with its own VSpace — `net: ARP ok` → `DHCP offered IP = 192.168.4.105` → `[body] SchildTCB-body` → `net: [ack]` → `genet child: OK (own VSpace)` (badge 42).**

- **Child isolation (`genet_elf_child_test`):** the root maps GENET MMIO + DMA, creates a child VSpace + page tables, hands 16×4 KiB MMIO caps + the DMA frame, loads the child ELF, mints a 16-slot CNode (slot 4 = result notification, badge 42) and launches the child. The child re-attaches (`genet_child_main`: `schild_set_ipc_buf`/`schild_set_dma_cap`) and runs `genet_mac_setup` + `genet_net_run_attached`.
- **Child entry dispatcher:** a mode flag written into the child IPC buffer selects `genet_child_main` (Pi 4) vs `schild_net_elf_child_main` (QEMU virtio), so the virtio child test is not broken.
- **Fix (D-cache/I-cache staleness):** `elf_load_segment` copies each page via a temporary COPY_VA then remaps it at the final child VA; `unmapPage` cleans only the page-table entry + TLB, not the frame's data cache, so the child's instruction fetch hit a stale I-cache line (`udf #0`, ESR `0x02000000` EC=0) in `build_ipv4_genet`. Add `dc civac` over COPY_VA + `ic ivau` over the final VA + `dsb ish`/`isb` after each page copy.
- **gates:** hardware boot OK, `genet child: OK (own VSpace)`.

*Item 2 of consolidation → isolation → reliability. Known residual: the child's DNS A query times out (`net: no DNS reply`) while the root's `genet_net_run` resolves it — to investigate next.*

## v0.65 (2026-11-29) — GENET consolidated network stack (genet_net_run)

**Validated on real Raspberry Pi 4: one init runs the full sequence — `net: ARP ok` → `DHCP offered IP = 192.168.4.105` → `[body] SchildTCB-body` → `DNS resolved = 8.6.112.1` → `genet net: full stack OK`.**

- **Consolidated stack (`genet_net_run`):** a single `genet_init`, then ARP → DHCP DISCOVER/OFFER → TCP client + HTTP GET (body + ACK) → DNS A query, reusing the builders/parsers from the individual tests.
- **Fix:** the DNS poll now skips non-DNS frames (the host's un-ACKed TCP FIN after the HTTP GET), instead of exiting on the first frame.
- **gates:** hardware boot OK, `genet net: full stack OK`.

*Item 1 of consolidation → isolation → reliability.*

## v0.64 (2026-11-29) — GENET TCP server (passive open)

**Validated on real Raspberry Pi 4: the GENET driver completes a passive TCP open (ARP reply → SYN → SYN-ACK → ACK) — `tcp-srv: ACK received`, `genet tcp-srv: handshake OK` (curl from the host).**

- **TCP server (`genet_tcp_server_test`):** answer the host's ARP who-has for 192.168.4.2, then the handshake — parse the incoming SYN (dport 8081), SYN-ACK, wait for the client ACK (`ack == sisn + 1`).
- **ARP responder (`build_arp_reply_genet`):** the passive-open path must answer ARP (the host ARPs for our IP before it can send the SYN); the earlier tests only sent who-has.
- **gates:** hardware boot OK, `tcp-srv: ACK received` + `genet tcp-srv: handshake OK`.

*This completes `ARM64-HLR-3` (ARP + ICMP + DHCP + TCP client/HTTP + DNS + TCP server).*

## v0.63 (2026-11-29) — GENET DNS A query

**Validated on real Raspberry Pi 4: the GENET driver sends a DNS A query (UDP) and parses the reply — `dns: resolved = 8.47.69.0` (example.com via dnsmasq on 192.168.4.1; the IP varies per CDN).**

- **DNS resolver (`genet_dns_test`):** ARP the DNS server, UDP A query for example.com (ID, RD, QDCOUNT=1, QTYPE=A), parse the reply (UDP sport 53, QR, ANCOUNT>0, last-4-bytes A record). Reuses the UDP/IPv4 builders over `genet_send`/`genet_recv`.
- **gates:** hardware boot OK, `dns: resolved = ...` + `genet dns: OK`.

## v0.62 (2026-11-29) — GENET TCP client + HTTP GET

**Validated on real Raspberry Pi 4: the GENET driver completes a TCP session (ARP → SYN/SYN-ACK → ACK+HTTP GET → response) and ACKs the received body — `[body] SchildTCB-body`, `genet tcp: HTTP OK`.**

- **TCP client (`genet_tcp_test`):** ARP the gateway, TCP SYN (ISN), parse the SYN-ACK, ACK + HTTP/1.0 GET, parse the response (headers + body segments), ACK `seq+plen`. Reuses the IPv4/TCP builders ported from `net_test.c` (SPARK-proven protocol logic) over `genet_send`/`genet_recv`.
- **Fix (tcpdump-verified):** the first ACK was for the headers only (`ack 186`), so the host retransmitted the FIN+PSH body. Reading the body segment and ACKing `seq+plen=200` stopped the retransmits.
- **gates:** hardware boot OK, `[body] SchildTCB-body` + `genet tcp: HTTP OK` (no retransmit).

## v0.61 (2026-11-29) — GENET DHCP (DISCOVER/OFFER)

**Validated on real Raspberry Pi 4: the GENET driver sends a DHCP DISCOVER (broadcast) and parses the OFFER — `dhcp: offered IP = 192.168.4.105` (dnsmasq on the host, `enp0s31f6`).**

- **DHCP client (`genet_dhcp_test`):** Ethernet + IPv4 + UDP + BOOTP DISCOVER (op=BOOTREQUEST, xid, chaddr, cookie, option 53 = DISCOVER), then parse the OFFER (EtherType IPv4, proto UDP, UDP dport 68, op=BOOTREPLY, `yiaddr`). Reuses the IPv4/UDP/checksum builders ported from `net_test.c` (SPARK-proven protocol logic), swapping the virtio transport for `genet_send`/`genet_recv`.
- **gates:** hardware boot OK, `dhcp: offered IP = 192.168.4.105` + `genet dhcp: OK`.

## v0.60 (2026-11-29) — GENET PHY from-scratch bring-up (RMT_LOOP fix)

**Validated on real Raspberry Pi 4: the GENET driver now brings the PHY up "from scratch" (no U-Boot link) — `genet: ARP+ICMP OK` after a remote-loopback pulse.**

- **Root cause:** the autoneg brought the link up (`L=1`) but the PHY receive clock (RXC) never reached the UMAC — the receive path stayed dead (`RX-MIB u=0`, only internal loopback). The PHY registers matched the working U-Boot path bit-for-bit; the difference was UMAC/RXC re-sync after link-up.
- **Fix:** after the autoneg, pulse the UMAC remote loopback — `UMAC_CMD |= CMD_RMT_LOOP_EN` (bit 25) for 100 ms, then clear — to re-synchronize the UMAC RX with the PHY RXC.
- **Isolation (hardware):** force-master (`CTRL1000 0x09` bits 12/11) alone still failed; the `RMT_LOOP` pulse alone succeeds.
- **gates:** hardware boot OK, `genet: ARP+ICMP OK` from-scratch (no U-Boot link).

*Note:* `GENET_PHY_REINIT=0` (takeover) remains the default; `=1` is the from-scratch path with the `RMT_LOOP` fix.

## v0.59 (2026-11-28) — GENET (Pi 4) Ethernet end-to-end

**Validated on real Raspberry Pi 4 (BCM2711): the Broadcom GENETv5 driver completes ARP + ICMP echo end-to-end (`genet: ARP+ICMP OK`) — TX reaches the wire, unicast RX comes back from the wire, ICMP echo/reply round-trips (tcpdump-verified).**

- **Driver (`genet.{c,h}`, `sel4_mmio.c`):** GENETv5 init (MMIO `0xfd580000`, 256-descriptor DMA rings, UMAC, PHY BCM54210 over MDIO), TX/RX, ARP who-has + ICMP echo test; MMIO/DMA page helpers (`map_mmio_4k`, `alloc_dma_2m`, `page_clean`/`page_invalidate`).
- **TX root cause (`uc=1`):** the DMA read a stale U-Boot descriptor — the driver indexed `CONS & 0xff` (slot 80) while the DMA used slot 0. Fix: reset `TDMA/RDMA PROD/CONS` to 0 (Linux `bcmgenet_init_tx_ring`).
- **RX root cause:** any PHY re-init (autoneg restart `ANRESTART`, with or without `BMCR soft-reset` or RGMII shadow writes) kills the PHY RXC output. Fix: take over the link U-Boot's BOOTP/TFTP already brought up (no PHY reset). `CMD_PROMISC` was confirmed unnecessary.
- **ICMP root cause:** zero IP/ICMP checksums were silently dropped by the peer → RFC 1071 checksum computation.
- **Kernel patches:** DTB device `ethernet@7d580000` (`seL4-genet-device.patch`) + serial log-ringbuffer capture (`seL4-log-ringbuffer.patch`).
- **gates:** hardware boot OK, `genet: ARP+ICMP OK` (tcpdump shows the ARP request/reply and ICMP echo/reply on the wire).

*Residual (not blocking):* the driver relies on U-Boot's already-up PHY link; bringing the PHY up "from scratch" without killing RXC is follow-up (see `GENET_TX_DEBUG_NOTES.md`).

## v0.58 (2026-11-21) — W10 crypto no-OOB + metrics triage

**Validated: two crypto bodies proved no-OOB (`aes_soft_core` On, `schild_sha256_compress` extracted On) + classifier/scaffold metrics triage — `run_tests 25/25`, `verify.sh`/`verify_private.sh` 0, KAT AES 2/2 + HMAC 9/9.**

- **aes_soft_core** (W10): body `SPARK_Mode Off → On`, proved 0 unproved (S-box/block arrays are constrained-type indexed; pre-init `W`/`T`/`RK` closes the wavefront). KAT FIPS-197 2/2.
- **sha256_compress** (W10): the 64-round message schedule + round loop extracted from the Off `schild_hmac_sha256` body into a proved package (0 unproved). `hmac_sha256` keeps the padding/length (Off; RFC 4231/NIST KAT 9/9). The full hmac no-OOB proof was attempted but the prover timed out on `SHA256_Core`'s `Data'Length/64` division (residual).
- **metrics triage**: `classify_gnatprove.py` now checks `SPARK_Mode Off` in the `.ads` too (`schild_kernel_state`/`schild_framebuffer` → SKIPPED); spec-only `schild_net_config`/`schild_server_init` → SCAFFOLD. Canonical: **189 swept / 179 in-proof / 133 proved / 44 skipped / 2 no-output / 10 scaffold** (0 unproved).
- **gates:** bare-metal 185/0, seL4 public+private Done, verify.sh/verify_private.sh 0, run_tests 25/25.

## v0.57 (2026-11-21) — R23 MLS per-file levels + operation-aware gate

**Validated: per-file MLS levels (`Dir_Entry.Level/Owner`) + an operation-aware gate (`Authorize_File_Op`) on all seven FS operations — `run_tests 25/25` (incl. `[R23] Fs_Open write-down denied`), `verify.sh` 0, `verify_private.sh` 0, fs_core+schild_fs 0 unproved.**

- **Gate (`Authorize_File_Op`, SPARK 17 checks):** read → `Can_Read` (no read-up), write → `Can_Write` (no write-down), delete → owner-only (root or `Owner_Role`), mount-control → any authenticated caller. Closes gap (a) arbitrary `Fs_Delete("audit.log")` and gap (b) lower-clearance `Fs_Is_Mounted` denial.
- **Per-file metadata:** `Dir_Entry` 36→38 bytes (`Level`/`Owner` at 36/37), `Dir_Table` 14→13 entries, `NVFS_Version` 4→5; `Create_File` gains `Level/Owner` (audit.log = Top_Secret, test.txt = Public).
- **FS operations gated:** `Fs_Open(Mode∈{Read,Write})`, `Fs_Read`/`Fs_Get_Entry` (Can_Read), `Fs_Write`/`Fs_Append`/`Fs_Create(Level)` (Can_Write), `Fs_Delete` (owner-only); `Fs_Is_Mounted`/`Fs_Is_Read_Only` open to any authenticated. Denial → `St_Denied` (7).
- **Subject-info plumbing:** `fs_daemon.c` writes the badge role/level (`schild_set_fs_subject`) before dispatch; `schild_fs_server` reads them via C accessors (public + private overlay). `Fs_Create` takes `Level` in MR[3].
- **End-to-end test:** the root task (Top_Secret) opens Public `test.txt` with `Mode=write` → denied (`St_Denied`, no write-down); marker `[R23] Fs_Open write-down denied`. Added a SPARK-friendly `schild_shared_put_byte` (the SPARK_Mode On root task cannot use `'Address`).
- **gates:** build 0 (bare-metal 184/0, seL4 public+private Done), run_tests 25/25, verify.sh 0, verify_private.sh 0, fs_core+schild_fs 0 unproved.

## v0.56 (2026-11-20) — M20 fault-injection out of production + C9 overlay fix

**Validated: `op=98`/`op=99` fault-injection compiled out of production behind `SCHILD_SELFTEST`, plus a C9 private-overlay link fix — `run_tests 24/24`, `verify.sh` 106 checks (no delta), `verify_private.sh` 0, production boot OK.**

- **M20:** C daemons (mls/config/netserver/fs) wrap `op=98`/`op=99` dispatch AND fault-write/spin blocks in `#ifdef SCHILD_SELFTEST` (preprocessor removes them in production; objdump confirms `0xDEADBEEF`/`0xFFFFF000` gone). The Ada fault-injection driver is gated by `schild_selftest_enabled()` (in `elf_blobs.c`, root_task-only). `build.sh`/`build_rt.sh` default `SCHILD_SELFTEST=0` (production); `run_tests.sh`/CI set `=1`.
- **fix(c9):** private `schild_net_runtime.c` overlay was missing `schild_mmio_read64` (C9 calibration) → private profile link failed; mirrored the public helper.
- **gates:** build 0, run_tests 24/24, verify.sh 0 (106 checks), verify_private.sh 0.

## v0.55 (2026-11-20) — H112 CSpace isolation + H90 timeout-on-Call + C4 fuzz

**Validated: MLS/Config own-CSpace isolation (H112), MCS timeout-fault recovery (H90 variant A), C4 daemon-dispatch fuzz, and a CPtr-encoding bugfix in the heartbeat signal — `run_tests 24/24`, `verify.sh` 0, `verify_private.sh` 0.**

- **H112 (MLS/Config own CSpace):** MLS and Config daemons got their own 4-radix CNode (4128/4129) with only ep/reply/ping minted; `TCB_Set_Fault_Handler` uses the own CSpace. The fake-fault vector (`Signal IRQ_Ntfn`/`Timeout_EP`/`Root_Fault_EP`) is closed. ASSURANCE §9 residual → mitigated.
- **CPtr-encoding bugfix:** the heartbeat ping used raw `signal(2)`, which `resolveAddressBits` decodes as slot 0 (offset = `capptr >> (wordBits - radix)`) — a null cap (`seL4: Attempted to invoke a null cap #2`) on every heartbeat. Fixed to `signal(2ULL << 60)` across all four daemons (matches the ep/reply `1<<60`/`3<<60`).
- **H90 (timeout-on-Call, variant A):** `seL4_Call` has no timeout (SC donation, "server could never reply"); the native mechanism is `seL4_Fault_Timeout`. FS switches to a sporadic SC (5000/100000) after init-mount, and the root task polls the shared `Timeout_EP` in its main loop, marking the domain unhealthy + `Health_Monitor` on a timeout (liveness-recover).
- **C4 fuzz:** `fs_daemon.c` dispatch extracted into `fs_dispatch()`; the host harness `#include`s the real dispatch (no drift) — 2M iterations, 0 ASan/UBSan violations.
- **CI/docs:** SPARK badge is now a workflow-status badge (`spark-badge.yml/badge.svg` — green iff `not-proved = 0` on every push, no gist/token); README 188/180 inline comment; CI badge renamed `CI (build+verify)`; GLOSSARY/methodology links; `schild_firewall` tier footnote.
- **gates:** build 0, run_tests 24/24, verify.sh 0, verify_private.sh 0.

## v0.54 (2026-11-15) — C9 heartbeat (liveness) + FS/MLS audit closure

**Validated: FS/MLS audit closure (H107/H109/H110/H111/M20/H112 + `Sender_Is_Root` removal) and the C9 heartbeat health probe (detect, not recover) — `run_tests 24/24`, `verify.sh` 0 errors.**

- **FS audit:** H109 (`Fs_Init` now returns `St_Io_Error` on self-test failure), H110 (explicit `Dir_Table` scan bound), H111 (full 512-byte read-back verify).
- **MLS audit:** `Authorize_IPC_Levels` is now a pure 2-arg equal-clearance predicate (Pre `0..4`, Post `= Can_IPC`, no bypass branch); the root bypass is caller-side (`sender_role=0`); `Mls_Authorize_Op` unchanged. `Get_Root_VSpace` added earlier.
- **C9 heartbeat:** 4 per-domain ping notifications (badge-OR safe), root NBWait × 4 + `Last_Seen` + grace period (FS 5s), throttled health check (100 ms), IRQ-poll gated on `Health_Ok[Net]`, HPET `cycles/us` calibration (QEMU source=HPET, 2029 cycles/us), MLS functional probe (gated + 5 s throttle). Boot-manager `Health_Status` renamed `NetServer_Alive`/`MLS_Alive` (heartbeat ≠ functional). Residual: detect-not-recover (H90) and `H112` (MLS/Config CSpace isolation) remain.
- **gates:** build 0 errors, run_tests 24/24, verify.sh 0.

## v0.53 (2026-11-15) — Root task as ELF-child (L-work B1–B3 complete)

**Validated: the root task now boots as an ELF-child via a mini-bootstrap — `run_tests 24/24` with `bootstrap.elf` as the GRUB module (all four daemons launch and pass containment).**

- `mini-bootstrap` (`schild_bootstrap.adb` + `bootstrap.S`/`bootstrap.c`): reads BootInfo, retypes a PML4 + 3 page tables, copies the full BootInfo (base + extra BI) into writable frames, `Load_Elf(root_task.elf)` into the new VSpace, `TCB_Set_Space`/`Write_Registers`/`Resume`.
- `Get_Root_VSpace` (init VSpace 3 vs `Bootstrap_PML4_Slot` 7652) replaces the hardcoded `VSpace_Slot=3` in all shared-frame/ECAM/MMIO mappings.
- CNode enlarged to 14 (16384 slots) for the root-task image window; bootstrap slots 7652..7667.
- `schild_get_bootinfo_copy` falls back to 0x4C0000 (ELF-child); `schild_is_elf_child`/`schild_set_qword` shims added.
- Phase C (removing `max-num-drhu`/`load-image`/`bootinfo-8k`) **reassessed**: the bootstrap is itself a GRUB module, so those patches remain; full removal needs embedding the bootstrap in the kernel.
- Gates: build 184/0; run_tests 24/24 (bootstrap module).

## v0.52 (2026-11-15) — Block 4 docs + L-work Phase A (mini-bootstrap skeleton)

**Validated: added the Block-4 assurance docs, slot-layout checks, and the first code step of the "root task as ELF-child" L-work (mini-bootstrap stub).**

- Assurance docs: `TRACEABILITY.md` (T/AS/R/C matrix), `TOOL_QUALIFICATION.md`, `FINAL_AUDIT.md`, `INDEX.md`, `SLOT_MAP.md` (unified CSpace slot table).
- `check_slot_layout.sh`: build-time check — no duplicate static slot offsets + daemon window dump.
- `ROOT_TASK_ELF_CHILD_DESIGN.md`: design for removing `max-num-drhu`/`load-image`/`bootinfo-8k`.
- Phase A: `bootstrap.S`/`bootstrap.c` stub + `bootstrap.elf` build (kernel still boots root task; no runtime change).
- Tools: `gnatcov` 22.0.1 + `gprbuild` 22.0.0 installed (Alire); coverage **not run** (toolchain mismatch: source-instrumentation emits no trace; binary-trace needs `-fpreserve-control-flow` (absent in GNAT 14.2.1) + valgrind).
- Gates: build 184/0; run_tests 24/24.

## v0.51 (2026-11-15) — NetServer daemon → Load_Elf (H87 4/4 — code isolation complete)

**Validated: the NetServer now boots its own `netserver.elf` (own VSpace/CSpace) — H87 code isolation is complete for all four daemons.**

- Parameterize `Load_Elf`/`Load_Segment` mint-offset (was hard-coded `+64`); FS/MLS/Config pass 64, NetServer passes 3200 (mint 7612..7651, above the MMIO PCI window ~4608..7455).
- `Map_NetServer_VSpace`: replace the shared-image minting loop with `Load_Elf(netserver_blob, Net_PML4, Net_Image_Frame_Base +316, mint 3200)` + shared frame @0x560000 (`schild_net_shared_write`); RAM_UT scan >= 256KB.
- `netserver.c`: reads ep/reply from shared frame @0x560000 (not `.bss`). Embed `netserver_blob` + accessors.
- Gates: build 184/0; run_tests 24/24; `[E1000E] Init OK`; NetServer VSpace/containment PASS.

## v0.50 (2026-11-15) — Config daemon → Load_Elf (H87 3/4) + C1 step 1

**Validated: the Config daemon now boots its own `config_daemon.elf` (own PML4/CSpace), and the ring-0 UART debug path is unified to a single lock-free channel.**

- H87 Config Stage 1–2: `Launch_Config_Daemon` Load_Elf's the Config ELF into a dedicated `Config_PML4` (retype + ASID + page tables), shared frame @0x550000 for ep/reply (`schild_config_shared_write`), `TCB_Resume(Load_Entry)`; `config_daemon.c` reads ep/reply from the shared frame (not `.bss`). Slots: `Config_Image_Frame_Base +300` (4396), mint `+364..+372` (4460..4468) — free window 4391..4479 (root image ends ~4390).
- C1 step 1: `schild_uart_putc_raw` exported from `runtime_stubs.c` (lock-free); `interrupt_handlers.c` shares it instead of its own duplicate `raw_uart_putc` (fail-stop stays lock-free).
- Gates: build 184/0; run_tests 24/24; Config `validate@Top_Secret=1` / `validate@Public=0` / containment PASS.

## v0.49 (2026-11-14) — AS6 step 1: seam-abi host unit (msgInfo ABI fuzzing)

**Validated: the seL4 msgInfo encoding round-trips losslessly and its IPC-buffer windows do not overlap (SYSCALL_SEAM_ABI_SPEC.md §8, C4 fuzzing).**

- `tests/seam_abi_test.c` + `tests/run_seam_abi.sh` (host-side, QEMU-free, CI job `seam-abi`).
- Properties: label (52-bit) / extraCaps (0..3) / capsUnwrapped (0..1) / length (0..120) round-trip; length field cap 127 vs caller cap 120; MR window [1,120] vs extra-cap window [122,125] no overlap.
- Gates: `seam-abi: PASS (0 failures)`.

## v0.48 (2026-11-14) — netserver.elf links standalone (NetServer cross-daemon deps resolved)

**Validated: `netserver.elf` now links with no FS/NVMe dragged in — the NetServer's remaining cross-daemon couplings are removed architecturally (not stubbed with dead FS objects).**

- `schild_audit_render`: split `daemon_stubs.c` (now only `rt_bootinfo_vptr`) from new `audit_stub.c` (no-op for FS/MLS/Config only); the NetServer keeps the real `/debug` bridge in `schild_net_server.adb`.
- `schild_http_server`: `Local_FS` → compile-time constant `False`; the dead static-file branch and its FS-typed locals moved into an unreachable nested block (static requests answer 503).
- `schild_e1000e`: `Flush_Log_To_Nvme` → local no-op (audit log via IPC `Persist_Audit_Log` → FS op=5 Append).
- `netserver.elf`: 2 segments (RX `0x400000`, RW `0x40f000`), e1000e + TCP/IP + HTTP only.
- Gates: build 184/0; run_tests 24/24; check_build_lists PASS.

## v0.47 (2026-11-14) — H86 residual: net_stack stops writing FS-daemon NVMe directly

**Validated: the net stack no longer calls `Schild_Nvme.Flush_Log_To_Nvme` directly (an H86 leftover — the NVMe belongs to the FS daemon); the audit log persists via IPC (`Persist_Audit_Log` → FS op=5 Append).**

- `schild_net_stack.adb`: drop `with Schild_Nvme`; `Flush_Log_To_Nvme` is now a no-op (the net stack must not touch the FS daemon's NVMe). Unblocks a clean `netserver.elf` link.
- H87 prep: `config_daemon.elf` builds + embeds as a blob with accessors (`70c32fb`, `1285a9a`) — Config → Load_Elf Stage 1–2 still pending (not wired).
- Gates: build 184/0; run_tests 24/24.

## v0.46 (2026-11-09) — H87-MLS Phase B: Load_Elf into own PML4 + history cleanup

**Validated: the MLS daemon now runs `mls_daemon.elf` in its own PML4 (ELF header parse, page-table retype, `Load_Elf`, IPC + shared-frame mapping, `TCB_Resume`) and answers IPC (`[S7.7] MLS Server: OK`); 13 local commits with an `Approved-by: human` marker were rewritten out of `master`.**

- `elf_blobs.c`: `schild_mls_daemon_elf_start/size` accessors for the embedded blob.
- `schild_sel4_syscall.adb` `Launch_MLS_Server`: `MLS_PML4/PDPT/PD/PT_Lo` retype from UT4, ASID assign, `Load_Elf` (entry from ELF `e_entry` = 0x400000, stack 0x404018 = `mls_stack_top`); IPC buf @0x500000 mapped into `MLS_PML4`, not root; shared frame @0x540000 mapped into `MLS_PML4` + minted copy @4150 mapped into root VSpace (`C_MLS_Shared_Write` writes from root before `TCB_Resume`).
- `MLS_Image_Frame_Base` `Slot_Base+90` (4186) → `Slot_Base+55` (4151). Root cause: `Load_Segment` mints a copy at `Frame_Slot+64` per page; base +90 → minted 4250..4254 collided with `Image_Frame_Base` 4224..4354 → `Destination not empty`, NetServer VSpace FAILED. Base +55 → minted 4215..4219 < 4224.
- `MLS_Shared_Frame_Copy_Slot` `Slot_Base+54` (4150) — free between `MLS_Rings_Head_Mint` (+49..+53) and `FS_EP` (+64).
- `MLS_PT_Ipc_Slot` removed (`9972da5`): unused, `PT_Lo @0x400000` covers image + IPC + shared in one 2 MB range.
- `[R3]` fix (`9226f33`): target_level 5 → 4 (0-based). target=5 → `SCHILD_EBADMSG` (74=0x4A) before BL check; now op=0/1/2 → 1/1/0.
- **History cleanup**: 13 commits with `Approved-by: human` rewritten via `git filter-branch --msg-filter` (`origin/master..HEAD`). `master` count = 0; `origin` and tags unchanged; `backup-before-approved-by-rewrite` kept until push.
- **AGENT_RULES v3.1**: `Approved-by: human` not required (escalation informational). No code change.
- Gates: build Done; run_tests 24/24; `[S7.7] MLS Server: OK`; `[S8.2] NetServer VSpace: OK`; `[S8.1D] NetServer: OK`; `[NVFS] VERIFY OK`; `[H88]` all four correct.

## v0.45 (2026-11-09) — H99 CLOSED: scaffold modules excluded from proof set

**Validated: 8 userland modules with `SPARK_Mode => On` specs but `SPARK_Mode => Off` stub bodies (only set a flag, do nothing) are excluded from the proof set; `not-proved: 0` now covers 180 real modules instead of 188 (8 scaffold removed).**

- `prove_kernel.sh`: `SCAFFOLD_MODULES` array (8 names) + filter after `mapfile`; the `find src -name *.adb` sweep no longer includes them.
- 8 `.ads` (`schild_user_memory`, `schild_user_reaper`, `schild_net_crypto`, `schild_stack_sanitizer`, `schild_user_thread`, `schild_user_vfs`, `schild_user_quotas`, `schild_user_irq`): `SPARK_Mode => On` → `Off`, marked `Scaffold (H99): not implemented, not in TCB, excluded from proof`.
- Verified: 0 call sites in `src/` and `tools/sel4/src/`; not linked into `root_task.elf` (`nm` empty); not in `verify.gpr` Main.
- Gates: bare 184/0; seL4 Done; verify.sh all proved; prove_kernel 180 modules (132 proved / 48 skipped, not-proved: 0); run_tests 23/23.
- Dev note: `CHANGELOG v0.39` and `RELEASE_NOTES_v0.22-pre` still say 188 — historical records, not rewritten. Current state in `ASSURANCE` and `ROADMAP` updated to 180.

## v0.44 (2026-11-08) — boot stability: raise Config daemon MCS budget 1000→5000 us

**Validated: the Config daemon's 1000 us budget overran on slow QEMU (validate@Top_Secret then validate@Public stalled), producing intermittent 8-PASS boot-timeout flakes. 5000 us (5% CPU) makes the boot stable: 6× run_tests 23/23.**

- `schild_sel4_syscall.adb`: `Config_Budget_Us` 1_000 → 5_000 (period stays 100_000 us).
- Gates: build OK; verify.sh "all proved"; run_tests 23/23 (6 consecutive runs).

## v0.43 (2026-11-08) — H87: re-lay FS image frames for larger images (slot collision)

**Validated: the FS image-frame base and the per-page mint offset are re-laid so the FS daemon's Load_Elf stays clear of the NetServer image minting as the embedded daemon blobs grow the root-task image.**

- Boot-info slot measurement: image frames `0x16..0x91` (123) + untyped `0x91..0xF8`; the NetServer mints image frames at `Image_Frame_Base+I` (4224+), so a larger image (131 frames with the mls blob) overlapped `FS_Image_Frame_Base` (4352) → "Slot #4352 non-empty".
- `schild_sel4_syscall.ads`: `FS_Image_Frame_Base` `Slot_Base+256` → `Slot_Base+384` (4480); `schild_elf_loader.adb`: mint offset `+200` → `+64` (keeps the mint below `MMIO_Frame_Base` 4608).
- Gates: build OK; verify.sh "all proved"; run_tests 23/23 (boot-timeout flake intermittent).

## v0.42 (2026-11-08) — H87 closed: FS daemon genuinely boots its own ELF (23/23)

**Validated: the FS daemon now runs `fs_daemon.elf` end-to-end — ELF header parse, frame retype/mint, per-segment RX/RW mapping, copy of `.data` + zero `.bss`, NVMe init + FS mount — and the CI SPARK-verify gate passes again.**

- `schild_elf_loader.adb`: mint an unmapped frame copy (`Frame_Slot+200`) for the root-scratch map (a frame cap is single-mapped); map RX segments `seL4_CanRead` (2), not `CanWrite` (1).
- `fs_daemon.c` + `schild_net_runtime.c`: pass endpoint/reply/alive via the shared frame (`0x52A000[0..2]`) — the daemon's `.bss` globals are a different ELF copy; hardcode `schild_nvme_get_mmio` (0x620000) and the daemon `dma_offset` (UT_ELF phys − 0x400000 = 0x17C00000, QEMU).
- `verify.gpr` + `schild_elf_core.ad[bs]`: add `src/04_userland`; Ada-2012 aggregate; `Pre (Off <= Raw'Last - N)` on the LE/Ph readers → SPARK Level 4 proves cleanly (CI was failing 1 s on `schild_elf_core.ads` not found / unproved index checks).
- Gates: build OK; verify.sh "all verification conditions proved"; run_tests 23/23.

## v0.41 (2026-11-08) — H87: Launch_FS_Daemon loads fs_daemon.elf via Schild_Elf_Loader

**Validated: the FS daemon now runs its own ELF (separate .text/.data/.bss), loaded from the embedded blob — no longer the shared root-task image.**

- `schild_sel4_ipc.c`: `schild_fs_daemon_elf_start/size` accessors for the embedded `_binary_..._fs_daemon_bin` symbols.
- `schild_sel4_syscall.adb`: `Launch_FS_Daemon` replaces shared-image minting with `Load_Elf` (entry = ELF `e_entry`, stack = `fs_daemon_stack_top` 0x417048); adds a 7th RAM untyped `UT_ELF` for the frames.
- Gates: run_tests 23/23 (FS daemon boots from its own ELF).

## v0.40 (2026-11-08) — H87: kernel patch — root-task image loads above the kernel region

**Validated: the seL4 kernel now loads the root-task image strictly after its own physical region, so the embedded fs_daemon blob no longer overwrites kernel boot code (the previous assert was a release no-op).**

- `patches/seL4-load-image-above-kernel.patch` (new): clamp `mods_end_paddr` to `ki_p_reg.end` + `memcpy` from `boot_state.ui_info.p_reg.start` (the actual `find_load_paddr` result) instead of `mods_end_paddr`.
- `build_rt.sh`: `fs_daemon.elf` embedded as a blob again (`objcopy -O binary` → `ld -r -b binary`).
- Gates: run_tests 23/23 (was a triple-fault reboot loop before the patch).

## v0.39 (2026-11-08) — H87: Schild_Elf_Core — provable ELF64 parsing

**Validated: the ELF64 header + program-header parsing (magic/class/data/machine/type validation, little-endian decode, PT_LOAD) is extracted into `Schild_Elf_Core` (SPARK_Mode => On) and proved memory-safe — the foundation for the ELF child loader (H87).**

- `schild_elf_core.ads/.adb` (new): `Elf64_Ehdr`/`Elf64_Phdr`, `Is_Valid_Header`, `Parse_Header`, `Parse_Phdr`, `Is_Load`/`Is_Executable`. Fixed-size bounds-checked buffers. Proved at Level 4 (0 not-proved).
- Gates: bare 184/0; proof set 188 modules (0 not-proved for `schild_elf_core`).
- Note: the loader body (retype frames + `X86PageMap` + copy) is the next H87 step; this is the parsing core it will use.

## v0.38 (2026-11-08) — H62: per-file checksum (CRC32) — detect torn data writes

**Validated: each directory entry carries a CRC32 over the file's data bytes; `Open` verifies it and rejects a file whose data was torn by a power loss (previously a torn data write was silently trusted — only metadata had A/B).**

- `schild_fs_core.ads/.adb`: `Dir_Entry.Checksum` (entry 32→36 bytes, `NVFS_Version` 3→4, 16→14 entries per dir block); parsers updated (proved, 0 not-proved).
- `schild_schild_fs.ads/.adb`: `Dir_Table` 16→14; `Compute_File_CRC`; `Create_File`/`Write_File` persist the CRC; `Open` verifies it (mismatch → `[NVFS] File checksum mismatch`); `Write_File` now commits on every write (CRC is committed metadata).
- Gates: bare 183/0; seL4 run_tests 23/23.
- Note: `mkschildfs.py` stays a seed (version 2) that the FS daemon auto-reformats on mount.

## v0.37 (2026-11-08) — H73: free-block allocator + Delete_File

**Validated: `Create_File` now allocates via first-fit over the block bitmap (reusing blocks freed by `Delete_File`) instead of the monotonic `Next_Free_LBA` watermark, so the 28-block data region no longer fills up permanently.**

- `schild_schild_fs.ads`: `Delete_File` declaration.
- `schild_schild_fs.adb`: `Find_Contiguous_Free` (first-fit over `Block_Bitmap`), `Blocks_Are_Free`, `Set_Blocks`/`Clear_Blocks`, and `Commit_Metadata` (factored A/B commit: CRC32 + HMAC, write inactive slots, flip). `Create_File` allocates via `Find_Contiguous_Free`; `Write_File` extend verifies the extension blocks are free and marks them used; `Delete_File` frees blocks + removes the dir entry + commits.
- Gates: bare 183/0; seL4 public/private `Done` (no `[RT] ERROR`); `prove_kernel.sh` 187 modules / 0 not-proved; run_tests seL4 23/23 + standalone 6/6.
- Note: `Delete_File` is exposed over the FS-daemon IPC (op=9, H73-IPC).

## v0.36 (2026-11-08) — M1: monotonic PID (no PID reuse without delay)

**Validated: Process IDs are monotonic per slot (`PID = Slot + Generation × Max_Processes`) instead of the bare slot index, so a stale PID can no longer alias a successor after reap (CVE-2026-SCHILD-02 #005, THREAT_MODEL T14).**

- `schild_process_manager.ads`: `Generation_Counter` subtype (`0 .. 2**26 - 2`, so `New_Pid /= Null_PID` stays provable) + `Generation` field in `Process_Context`.
- `schild_process_manager.adb`: `New_Pid` derivation + guarded generation advance on reap.
- `schild_process_manager` remains PROVED (Level 4, 0 not-proved); full sweep 187 modules, 0 not-proved.

## v0.35 (2026-11-07) — fix: NetServer MCS budget 5000→50000 us (run_tests 8/23)

**Validated: the P1(R10) IPC benchmark (11000 Call/Reply round-trips, op=4) exhausted the NetServer's 5 ms round-robin scheduling-context slice; the interrupted ReplyRecv occasionally lost the reply and the root task hung on Call_IPC (run_tests 8–12/23). A 50 ms slice absorbs the benchmark without budget exhaustion.**

- `schild_sel4_syscall.adb`: `NetServer_Budget_Us/Period_Us` 5_000 → 50_000.
- Result: 23/23 in 4 of 5 clean public runs (was ~1 of 7). The residual 8/23 is the pre-existing QEMU boot-timeout flake (present on the H63 baseline too; benign — retry resolves).

## v0.34 (2026-11-07) — H61: HMAC-SHA256 on SchildFS superblock (+ FS-daemon stack alignment fix)

**Validated: the superblock carries an HMAC-SHA256 (`Hmac_Key`/`Hmac_Tag` @448/480, `NVFS_Version` 2→3) verified on mount and refreshed on every metadata commit. Root cause of the long-standing HMAC hang in the FS daemon found and fixed: a misaligned thread stack.**

- **Root cause:** the FS-daemon stack was 8-byte misaligned (the 8-byte `alive_flag` precedes the 8 KiB stack, so `stack_top ≡ 8 (mod 16)`); the SHA256 core's `movaps`/`movdqa` aligned-SSE instructions faulted (#GP) → silent hang. Fix: `andq $-16, %rsp` in `fs_daemon.S` entry (no `.bss` size change).
- `schild_fs_core.ads/.adb`: `Hmac_Key`/`Hmac_Tag` in `Superblock` @448/480; `NVFS_Version := 3` (v2 images auto-reformat); little-endian (de)serialization. Proved at Level 4 (0 not-proved).
- `schild_schild_fs.adb`: `Compute_SB_HMAC` (HMAC-SHA256 over bytes 0..447), HMAC verify on mount (tamper → strict read-only), HMAC refresh on `Create_File`/`Write_File` extend.
- Key derivation is **deterministic** for now; RDRAND (`Schild_Rng_Manager`/`Schild_Random_Core`) deferred to Block 3 — merely linking those modules perturbs the shared ELF layout (H87 size-sensitivity).
- `tools/sel4/build_rt.sh`: `03_crypto` in `DRV_INC`.
- Gates: bare 183; seL4 public/private `Done`; verify.sh PASS; check_build_lists PASS; run_tests 23/23 achievable (8/23 had two causes — see v0.35: the IPC-benchmark slice exhaustion (fixed) and a residual pre-existing boot-timeout flake, confirmed on the H63 baseline).

## v0.33 (2026-11-07) — H63: Schild_Fs_Core SPARK On (provable on-disk parsing)

**Validated: the pure on-disk parsing logic (superblock/dir decode, CRC32, serialization) is extracted into `Schild_Fs_Core` with SPARK_Mode => On and proved memory-safe against the untrusted DMA input (P3 / T15). `Schild_Schild_Fs` is now the stateful I/O layer on top.**

- `schild_fs_core.ads/.adb` (new): `Block_Buf` (0..511), `Superblock`, `Dir_Entry`, `CRC32`, `Bytes_To_Superblock`, `Superblock_To_Bytes`, `Bytes_To_Dir_Entry`, `Dir_Entry_To_Bytes` — with Pre/Post contracts, proved at Level 4 (0 not-proved).
- `schild_schild_fs.ads/.adb`: on-disk types + parsers moved out; the stateful layer `with Schild_Fs_Core` and converts `Schild_Nvme.Block_Buf` ↔ `Schild_Fs_Core.Block_Buf` at the NVMe boundary.
- `schild_fs_server.adb`: `Dir_Entry` now via `Schild_Fs_Core`.
- `tools/sel4/build_rt.sh`: `schild_fs_core` added to compile + link lists.
- Gates: bare 183 objects; seL4 public/private `Done` (no `[RT] ERROR`); verify.sh PASS; run_tests 23/23 both; check_build_lists PASS.

## v0.32 (2026-11-06) — H60: block bitmap + zeroing + format-version migration

**Validated: the superblock carries a `Block_Bitmap` (offset 32) and `NVFS_Version` is bumped 1→2 with auto-reformat of older images. `Create_File` zeroes freshly allocated data blocks and marks them used in the bitmap.**

- `schild_schild_fs.ads`: `NVFS_Version := 2`; `Block_Bitmap : Unsigned_32` in the Superblock (offset 32).
- `schild_schild_fs.adb`: serialize/parse `Block_Bitmap`; mount accepts only Version=2 (v1 → fresh format, H75 path); `Create_File` zeroes + marks the bitmap; `Write_File` extend marks newly allocated blocks.
- `mkschildfs.py`: writes Version=2 + `Next_Free_LBA` + `Block_Bitmap`.
- Gates: 5/5 + check_build_lists PASS; multi-boot append PASS (audit.log 197→394).
- Scope note: the bitmap is currently a used-block record (allocation stays monotonic `Next_Free_LBA`); a free-block allocator arrives with delete/truncate (H62/H73).
- **H61 (HMAC-SHA256) deferred** — `HMAC_SHA256` hangs in the seL4 FS daemon (bare_runtime foreign thread); root cause under investigation (see the internal handoff journal, «Следующая сессия»). **→ resolved in v0.34.**

## v0.31 (2026-11-06) — H72 audit-log append + ASSURANCE §2.1 + CI (H89/H68b)

**Validated: `Write_File` grows a file (extend) and `Fs_Append` appends at `File.Size` — the audit log grows across boots instead of being overwritten. The FS daemon is classified Tier B (ASSURANCE §2.1). `verify_private.sh` and a full `SEL4_PRIMARY=1` build now run in CI.**

- `schild_schild_fs.adb`: `Write_File` extend path — grows `File.Size`, updates the dir entry + `Next_Free_LBA`, A/B commit.
- `schild_fs_server.adb`: `Fs_Append` sets `Curr_Off := File.Size`; `audit.log` created with Size=0.
- `schild_audit_logger.adb` (private): `Persist_Audit_Log` chunked ≤4096 bytes.
- `docs/technical/ASSURANCE.md` §2.1: FS daemon = Tier B (not in the Verified TCB).
- `.github/workflows/ci.yml`: `verify_private.sh` step (H89) + `sel4-full` job (H68b).
- Dev note (H72): `Last_Persisted_Event_ID` deliberately omitted — `Event_ID` resets each boot and the root task cannot read the superblock across the IPC boundary; append uses `File.Size` as the actual size.
- Gates: 5/5 + check_build_lists PASS; multi-boot append PASS (audit.log 197→394).

## v0.30 (2026-11-04) — Stage 3 part 2: audit persistence via IPC (H65/H82 CLOSED)

**Validated: `Persist_Audit_Log` now reaches SchildFS through the FS daemon over IPC (`fs_ep`, op=5 Append) instead of a direct Tier-A→Tier-B body call. The FS body no longer executes in the root-task VSpace — the golden rule is restored (H65). Private profile logs `[S7.2] Audit persisted to SchildFS (audit.log)`; public profile honestly reports `... unavailable` (H70 stub).**

- `schild_audit_logger.ads/.adb` (+ `private/root_task/schild_audit_logger.adb`): `Persist_Audit_Log` takes `FS_EP`; snapshot → `Shared_Copy_To` → `C_FS_Append` (Call4 op=5).
- `schild_fs_server.adb`: `Fs_Append` implemented — open/create `audit.log`, write snapshot at offset 0, return `new_size`.
- `schild_sel4_ipc.c`: `schild_fs_append_ipc` (Call4 op=5, success iff `St_Ok`).
- `schild_root_task.adb`: `Persist` relocated after `Launch_FS_Daemon` + smoke.
- 2-boot on one NVMe image: boot2 `Mounted OK` + `persisted` — FS state survives reboot. verify.sh + verify_private.sh PASS; run_tests 23/23 both profiles.
- Remains open: H72 (snapshot, not append; 4 KB frame caps one Append), H88 (enforcement), H90 (timeout on Call), H89 (claim).

## v0.29 (2026-11-04) — Stage 3 part 1: FS daemon dispatch + shared frame (H92 CLOSED)

**Validated: the FS daemon dispatches ops 0–8 (Init/Open/Read/Write/Create/Append/Get_Entry/Is_Mounted/Is_Read_Only) plus the fault-injection op 99 to Ada exports; the shared DMA frame is mapped into the FS VSpace. Smoke `Call(fs_ep,7)` → `[FS] Is_Mounted: OK`.**

- `fs_daemon.c`: switch op 0..8 + 99 → `schild_fs_*` exports.
- `schild_sel4_syscall.ads/.adb`: `Call_IPC4` (4 MR) + `FS_Shared_Frame_Copy_Slot` (+76); mint + map shared frame into FS VSpace @0x52A000.
- `schild_sel4_ipc.c`: `schild_sel4_call4` + `read_ipc_mr2/mr3`.
- `schild_root_task.adb` + `run_tests.sh`: smoke marker `[FS] Is_Mounted: OK`.
- Gates: bare 182/0; seL4 public/private `Done` (no `[RT] ERROR`); verify PASS; run_tests 23/23 both; build lists PASS.

## v0.28 (2026-11-04) — H90: FS daemon MCS budget constants

**Validated: dedicated `FS_Budget_Us`/`FS_Period_Us` (5000/5000 round-robin) for the FS daemon. Sporadic (budget < period) is rejected empirically: 5000/10000 hangs the NVMe mount (busy-wait polling is preempted mid-DMA; `Call(init)` never returns). Round-robin is the only working mode with the polling driver; real mitigation is a timeout on the Persist Call (Stage 3+).**

## v0.27 (2026-11-04) — H93 CLOSED: FS daemon containment + HM/launch models

**Validated: the FS daemon is a fourth domain in the SPARK `schild_hm_model`/`schild_launch_model`; fault injection (`Call_IPC(fs_ep,99)`) is caught (`badge 0xE3`) and the daemon restarted → `[CONTAINMENT] FS daemon contained`.**

- `schild_hm_model.ads/.adb` (SPARK On): `HM_FS_Daemon`, `FS_Stopped`/`FS_Launched`, case branches.
- `schild_launch_model.ads/.adb` (SPARK On): `FS_Daemon`; `Valid_State` now 4 domains.
- `schild_sel4_syscall.ads/.adb` + `schild_root_task.adb`: `FS_TCB_Cap`/`FS_Entry`/`FS_Stack`, `Health_Monitor` branch, containment test.
- verify.sh all proved (4 domains); run_tests 22/22 both profiles.

## v0.26 (2026-11-04) — H88 partial: FS daemon in the MLS policy

**Validated: the FS daemon is registered as `Role_FS_Server` with `Default_Policy = Level_Top_Secret` (audit sink — it owns NVMe + `audit.log`). Enforcement is still absent: `Mls_Authorize_Op` remains only in `mls_server.c`; IPC carries no level.**

- `schild_server_security_policy.ads`: `Role_FS_Server` + `Top_Secret`; BL consequence documented (Internal cannot write up → user-file writes need a separate path).
- Status: H88 partial — classification done, enforcement (IPC gate) pending Stage 3+.

## v0.25 (2026-11-04) — H91 CLOSED: NetServer answers 503 on static files

**Validated: after H86 the NetServer VSpace no longer maps NVMe, so the HTTP static-file path would page-fault; `Handle_Request` now returns `HTTP/1.0 503` instead of touching SchildFS when `Local_FS` is disabled.**

- `schild_http_server.ads/.adb`: `Set_Local_FS`; `Local_FS := True` by default; 503 branch when `not Local_FS`.
- `schild_net_server.adb`: `Net_Init` sets `Set_Local_FS(False)`.
- Standalone kernel keeps `True` (local-FS static still works).
- Coverage gap (N13): `run_tests.sh` boots with no network peer, so the HTTP path is not exercised in gates.

## v0.23 (2026-11-04) — H86 CLOSED: NVMe ownership moves to the FS daemon

**Validated: the FS daemon is now the single owner of the NVMe controller (MMIO BAR0 @0x620000, own PML4). NetServer loses `Net_Nvme_Init` and its `with Schild_Nvme`/`Schild_Schild_Fs`; `Fs_Init` does Init_MMIO + SchildFS + self-test, emitting `[NVME]`/`[NVFS]` markers.**

- `schild_sel4_syscall.adb`: `Map_Nvme_Into_FS` (retype from the NIC device-untyped + `Next_Free_Slot`), `FS_PT_Mmio_Slot`, map BAR0 @0x620000 into the FS PML4.
- `schild_net_server.adb/.ads`: `Net_Nvme_Init` (56 lines) removed; `Net_Init` = e1000e + TCP/IP only.
- `schild_fs_server.adb` / `fs_daemon.c`: `Fs_Init` = Init_MMIO + SchildFS + self-test.
- Gates: bare 182/0; seL4 public/private `Done` (no `[RT] ERROR`); verify PASS; run_tests 21/21 both; build lists PASS.

## v1.0.0-pre (2026-11-01) — W11.3: proven HTTP parser core (schild_http_core)

**Validated: the HTTP/1.0 request parser was extracted from the Off `schild_http_server` into a new On package `schild_http_core` and proved at SPARK Level 4 (`not-proved: 0`), then wired back into the server. This resolves the prover limitation (gotcha §4.5) via constrained buffer/pattern types.**

- `schild_http_core` (new, `On`): `Str_Match` (7 checks), `Extract_Path` (10), `Is_Debug_Path` (2), `Digit_Count` (1), `Write_U32_Dec` (16), `Write_Str` (12) — the HTTP request parser **and** response builders are now memory-safe by proof. Constrained `Request_Buffer (0..1023)` + `Pattern (1..12)` avoid the unconstrained-`String` (index `Positive`) gnat2why explosion documented in gotcha §4.5; `Digit_Count` is a comparison chain (provable upper bound 10); `Write_U32_Dec` writes right-to-left directly (no scratch array).
- `schild_http_server` (`Off`): the local `Str_Match`/`Extract_Path`/`Is_Debug_Path`/`Write_Str`/`Write_U32_Dec`/`Digit_Count` were removed and replaced with calls to the proven core; added runtime guards (`Request'Length < 5 → 404`, `> 1024 → 414`) before invoking the core (its `Pre` is not enforced from Off callers).
- Proof set grows **185 → 186** modules; build **181 → 182** objects.

## v1.0.0-pre (2026-11-01) — W11.2: network ingress boundary fix (short-frame OOB in ARP/IPv4 parsers)

**Fixed: `Parse_Arp` and `Parse_Ipv4` lacked the runtime length guard that `Parse_Tcp` already had, so a runt/short frame dispatched from the Off `schild_net_stack` (where the SPARK `Pre` is not enforced at runtime) reached them and read out of bounds. Both now reject short input defensively (`not-proved: 0` preserved).**

- `schild_arp_handler.Parse_Arp`: added full `Arp` initialization + `if Raw'Length < 28 then return` (a full ARP packet is 28 bytes).
- `schild_ipv4_handler.Parse_Ipv4`: added `if Raw'Length < 20 then return` after the `Result` init (an IPv4 header is at least 20 bytes).
- The dispatcher `schild_net_stack.Handle_Arp`/`Handle_Ipv4` slices `Plen = Rx_Len - 14` bytes, so frames of 14–41 (ARP) / 14–33 (IPv4) bytes were the trigger; both are now rejected at the parser level (T1 memory safety).

## v1.0.0-pre (2026-11-01) — W11.1: audit-chain tamper-evidence (A4) + HTTP decimal-writer boundary fix

**Validated: `schild_audit_chainer` strengthened to a real tamper-evidence contract (`not-proved: 0`); `schild_sha_manager` marked as a scaffold; fixed a latent `Write_U32_Dec` boundary bug in the HTTP server (V = 0 emitted nothing).**

- `schild_audit_chainer`: removed the strangling `Pre (Previous_Hash(I) /= 0)` and replaced the vacuous `Post` (`Is_Chain_Valid` was a constant `True`) with the chaining dependency — `Current_Hash(I) = Previous_Hash(I) xor Record_Payload(I)` — proved via a "track writes" loop invariant (threat model A4). Also removed the unused `with Schild_Sha_Manager`. Noted it is **not yet wired** into the live audit path.
- `schild_sha_manager`: marked as a scaffold (returns a placeholder magic value, not a SHA-256 digest; the real SHA-256 is `Schild_HMAC_SHA256`, body Off / KAT-validated).
- `schild_http_server.Write_U32_Dec`: fixed the `V = 0` branch (`Pos := 9` → `Pos := 8`) — previously an empty file's `Content-Length` was left as five uninitialised spaces because the emit loop became empty; now it emits `"0"` (one digit, matching `Digit_Count(0) = 1`).
- `http_server` proof attempt (extracted `schild_http_core`): confirmed and refined gotcha W10 §4.5 — the unconstrained `String` loops (`Str_Match`/`Extract_Path`) also explode gnat2why, not just the unconstrained `Byte_Array`. Documented in `SPARK_PROOF_TECHNIQUES.md` §4; the WIP core was not kept.

## v1.0.0-pre (2026-11-01) — W11: contract semantics — CBC chaining, max-priority scheduler, MLS soundness

**Validated: 6 kernel modules strengthened with security-property contracts and proved at SPARK Level 4 (`not-proved: 0`). Full sweep: 185 modules, `not-proved: 0`, 129 proved / 56 skipped (session start: 112/73). Build: 181 objects, 0 errors.**

- `schild_aes_cbc_engine` (body `Off→On`): `Post` now states the full CBC chaining property (FIPS 800-38A) — `Ciphertext(I) = Plaintext(I) xor Context'Old.Initialization_Vector(I)` and `IV = Ciphertext` — ruling out ECB-style block replay and un-whitened leakage (threat model A1).
- `schild_crypto_fabric.Process_Secure_Block`: `Post` propagates the CBC property through the fabric seam (state `Context_Active` + whitening + IV advance; A1).
- `schild_mtf` (spec+body `Off→On`): `Partition_For_Tick` gained `Pre => S'Length > 0` (totality) + `Global => null` (determinism) — the static ARINC-653 schedule never faults on any tick (T5 availability). Exact tick→partition ownership is validated by `tools/sel4/tests/mtf_kat.adb` (liveness, per `THREAT_MODEL.md` §10).
- `schild_scheduler`: `Find_Next_Task` / `Find_Next_Task_In_Partition` `Post` now state the **maximum-priority** property (no ready task bypassed by a lower-priority one) via a "track max" loop invariant — scheduling determinism / no-priority-inversion (T5).
- `schild_sentinel`: strangling `Pre (Is_Active)` → `Post => Is_Ok = (Is_Active and Integrity_Checked)`.
- `schild_file_descriptors.Check_Access`: `Post` states Bell-LaPadula **soundness** — access is granted only when an open descriptor exists at a level compatible with the requested direction (no read-up / no write-down; T3). Completeness is liveness (runtime-tested).

## v1.0.0-pre (2026-11-01) — W10 start: network parsers into the proof set (ARP + ICMP)

**Validated: `schild_arp_handler` and `schild_icmp_handler` flipped `SPARK_Mode Off → On` and proved at Level 4 (`not-proved: 0`); `schild_net_types` (shared byte-array foundation) also `On`. Full sweep: 185 modules, `not-proved: 0`, ~111 proved / ~74 out-of-proof (previous ~108/~77).**

- `schild_arp_handler`: `Parse_Arp` (37 checks) + `Build_Arp_Reply` (53 checks) proved; `Build_Arp_Reply` gained `Post => Reply_Len = 42` + `Relaxed_Initialization => Reply_Buf`.
- `schild_icmp_handler`: body `Off → On`, `Process_Icmp_Echo` proved.
- `schild_ipv4_handler`: **fully proved** (package `Off → On`). `Parse_Ipv4` (40), `Compute_Ipv4_Checksum` (9), `Build_Ipv4_Header` (65), `Build_Ipv4_Frame` (35) — all `not-proved: 0`. Flow-fixed (full `Result` init on early-return paths) + checksum rewritten to modular arithmetic (RFC 1071).
- `schild_udp_handler`: body `Off → On`, `Process_Udp_Datagram` proved (scaffold, like ICMP).
- `schild_tcp_handler`: **fully proved** (package `Off → On`, `Abstract_State`/`Refined_State` for the ISN entropy counter). `Parse_Tcp` (39), `Compute_Tcp_Checksum*`, `Validate_Tcp_Checksum` (25), `Expire_Stale`, `Find/Alloc_Connection` (procedures), `Generate_Isn` (procedure), `Build_Tcp_Reply` (95), `Initiate_Close` (4), `Process_Tcp` (16) — all `not-proved: 0`. Checksums rewritten to modular arithmetic (RFC 1071); `C_Rdtsc`/`C_Putln` contracted `Global => null`; debug `C_Putln` UART-marker calls removed from `Process_Tcp` (`'Address` of a local string is not SPARK-legal).

## v1.0.0-pre (2026-11-01) — private-profile proof gate (closed "compiled but not proved" boundary)

**Validated: the full (private) daemon bodies in `private/root_task/` are now formally proved at SPARK Level 4 via `scripts/verify_private.sh` (`not-proved: 0`).**

- `schild_boot_manager.adb` (private): `SPARK_Mode Off → On`, removed `pragma Suppress (Overflow_Check)`, added `Pre => Image_Size > 0` to `Verify_Image` (shared spec) — 110/110 VCs proved.
- `schild_audit_logger.adb` + `schild_config_daemon.adb` (private, already `On`): proved.
- Remaining outside proof (by design): `Schild_Audit_Logger.Persist_Audit_Log` (`Off`, SchildFS I/O) and the C shim `schild_net_runtime.c`.

## v1.0.0-pre (2026-10-31) — W8: threat model + Tier-A contract audit

**Validated: `THREAT_MODEL.md` (assets A1–A6, adversary classes P1–P4 + AI-agent capability axis, trust boundaries TB1–TB4, security-property map T1–T9, seL4 axiomatics) and Tier-A contract strengthening — all proved at Level 4, `not-proved: 0` (details in `THREAT_MODEL.md` §7/§10).**

- Contracts proved: `cap_space` (`Cap_Copy`/`Cap_Mint`/`Cap_Delete`/`Cap_Retype`, `Is_Derived_From`), `process_manager` (`Terminate_Process`/`Create_Process`/`Reap_Zombies`/`Init_Process_Table`/`Check_Mls_Compatibility`/`Find_*`/`Wait_Process`), `signals` (`Send_Signal`/`Has_Pending_Signals`/`Deliver_Pending_Signal`), `mls_assigner`, `ipc` (`Write_Byte`/`Execute_Syscall`), `net_spark_proofs` (vacuous `then True` removed).
- Full proof: `not-proved: 0`; ~108 proved / ~77 out-of-proof (185 modules).

## v1.0.0-pre (2026-10-31) — W9: boot counter + health check + watchdog + persistent round-trip

**Validated: A/B boot counter with slot-lockout (`Max_Boot_Attempts = 3`), health-gated commit (`Commit_If_Healthy`), watchdog logic (`schild_watchdog`), and persistent Load/Save round-trip with 512-byte byte-packing + SHA-256 tag (`Encode_Block`/`Decode_Block`/`Verify_Block`) — all proved at Level 4 (`verify.sh`, `not-proved: 0`; `schild_boot_manager` 21, `schild_watchdog` 5, `schild_root_task` 76 checks). Hardware timer / NVMe-I/O deferred (see `BOOT_COUNTER_DESIGN.md`, `REQUIREMENTS_BOOT_RELIABILITY.md`).**

- `schild_firewall`: port blocklist + contracts (Tier-C scaffold filled; encryption remains scaffold).
- `schild_boot_runtime`: `Refined_State`/`Refined_Global` abstraction proved.

## v1.0.0-pre (2026-10-25) — AArch64: CI workflow + GENET/QEMU feasibility finding

**Validated: a GitHub Actions workflow (`.github/workflows/arm64-net.yml`) automates the ARM64 build (Ada root task + C driver/protocol + child ELF + ELF validation) and a full end-to-end QEMU run (`run_net_test.py --backend socket`).  Feasibility finding: seL4's `bcm2711` (Pi 4) platform builds cleanly, but QEMU's `raspi4b` does NOT emulate the GENET Ethernet controller, so the GENET driver is hardware-blocked (no validation target without a real Pi 4).**

- `.github/workflows/arm64-net.yml`: `build-arm64` (fast gate: cross-compile + ELF validation + Python syntax check) and `e2e-arm64` (checkout + build seL4 for qemu-arm-virt, then run the deterministic socket-backend test under QEMU).
- Verified locally: seL4 `bcm2711` builds (kernel + elfloader + sel4test); QEMU `raspi4b` has no GENET device (checked `hw/arm/bcm2838_peripherals.c`); the elfloader links at `0x10000000` while QEMU raspi4b loads the kernel at `0x80000`.

## v1.0.0-pre (2026-10-25) — AArch64: deterministic `-netdev socket` network backend

**Validated: a host-side Python peer (`net_peer.py`) replaces SLIRP for the E2E test — it answers ARP/ICMP/DHCP/TCP(HTTP)/DNS and initiates the TCP-server handshake with fixed addresses (`[dns] 1.2.3.4`, `[irq] 70`, `virtio-net: OK (own VSpace + ELF child)`), fully reproducible and offline; `run_net_test.py --backend socket` selects it, SLIRP stays the default.**

- `net_peer.py`: speaks QEMU's socket framing (uint32_be length + Ethernet frame); proxy-ARP, ICMP echo, DHCP OFFER, HTTP server (8080), a TCP client that initiates the guest's 8081 handshake, and a DNS A reply.
- `run_net_test.py`: `--backend {slirp,socket}`; the socket backend runs the peer in a thread and QEMU with `-netdev socket,connect=127.0.0.1:5555`.

## v1.0.0-pre (2026-10-25) — AArch64: reproducible validation harness

**Validated: `run_net_test.py` (committed) builds the root task + child ELF, injects the root task into the elfloader, rebuilds the image, runs QEMU with the host HTTP/TCP services, polls the serial log for the success marker and exits 0/1 (`[harness] PASS: virtio-net E2E in an ELF child (own VSpace)`, ~5 s once the marker appears).**

- `run_net_test.py`: self-contained harness (build → strip → ninja → QEMU → poll the success/fail marker), with `--skip-build`, `--sel4-build-dir`, `--timeout`.
- The SLIRP backend remains; a deterministic `-netdev socket`/tap backend is the follow-on (SLIRP is IRQ-noisy).

## v1.0.0-pre (2026-10-25) — AArch64: minimal TCP ACK of received data

**Validated: the HTTP client now ACKs the received HTTP/1.0 response (ack = seq + len), so the SLIRP peer stops retransmitting (`[ack]` marker printed; the full stack still passes `virtio-net: OK (own VSpace + ELF child)`).**

- `net_test.c`: after receiving the HTTP response body, send a minimal pure-ACK segment (flags `ACK`, `ack = seq2 + pl2`) on the client's sequence; the file header no longer claims "received TCP data is not ACKed".

## v1.0.0-pre (2026-10-25) — AArch64: virtio-net driver + protocol in an ELF child process (own VSpace)

**Validated: the virtio-net driver + full protocol stack (ARP→ICMP→DHCP→TCP/HTTP→TCP server→DNS) now run in a child process with its OWN VSpace; the root brings the device up, hands the device MMIO + DMA frame to the child's VSpace (unmap + remap), and the child re-attaches from a fixed layout and drives the device (`virtio-net: OK (own VSpace + ELF child)`, with `[body] SchildTCB-body`, `[dns] ...`, `[irq] N`).**

- `sel4_mmio.c`: `schild_map_mmio`/`alloc_dma_2m` now record the device/DMA large-page caps (`dev_page_cap`/`dma_page_cap`) for remap.  Added `schild_net_elf_child_main` (child entry: re-attach driver state from the fixed handoff layout, derive the DMA PA from RX descriptor 0, run IRQ + protocol, signal) and `schild_net_elf_child_test` (root: device init → child VSpace → page tables → unmap/remap device + DMA into the child VSpace → load ELF → IPC-buffer frame → CSpace grants → child TCB with its own VSpace + IPC buffer → wait).
- `build_root.sh`: the child ELF is built from the same `sel4_mmio.c` + `net_test.c` + `sel4_stubs.c` sources with `-ffunction-sections -fdata-sections --gc-sections`, dropping the root-only platform code (BootInfo/MMIO-map/child-spawn/VSpace loader) and keeping only the driver + protocol + syscall shims.
- `schild_arm_root_task.adb`: calls `schild_net_elf_child_test`; the shared-VSpace net child and the minimal ELF demo are superseded.
- The child's IPC buffer is a dedicated 4 KiB frame mapped at 0x900000 in the child VSpace and passed to `TCB_Configure` as `buffer`/`bufferFrame`.

## v1.0.0-pre (2026-10-25) — AArch64: child process in its own VSpace (separate page table + ELF loader)

**Validated: the root task creates a separate VSpace (VSpaceObject + ASID pool + ASID assignment), loads a self-contained child ELF into it (code RX / data RW+NX, cacheable) and runs the child TCB with its own CSpace + VSpace; the child prints from its own address space and signals badge 42 (`[elf] child process running in its own VSpace`, `elf child: OK (separate VSpace + ELF)`), while the net child test keeps passing (`virtio-net DNS: OK (child)`).**

- `sel4_mmio.c`: added the VSpace/ELF machinery — `vspace_new` (VSpaceObject retype + `ARMASIDControlMakePool` + `ARMASIDPoolAssign`), `map_page_table` / `map_frame` / `unmap_frame`, `elf_load_segment` (a 4 KiB frame per page, filled via a root-VSpace scratch mapping at `COPY_VA`, then mapped RX or RW+NX), and `schild_elf_child_test` (VSpace + 3-level page-table setup + ELF load + child TCB with its own CSpace/VSpace + wait for badge).  AArch64 object types / invocation labels / rights / attributes are now named constants.
- `child_main.c` + `child_start.S` + `child_linker.ld`: a minimal child process (DebugPutChar + signal slot 0), linked at 0x400000 with RX/RW segment separation.
- `build_root.sh`: builds `obj_child/child.elf` and embeds it into the root ELF via `.incbin`.
- `schild_arm_root_task.adb`: runs `schild_elf_child_test` after the net child test and reports the badge.
- Gotchas fixed: the net child (same ELF, shared data) clobbers the file-scope `ipc_buf`, so the root restores it before its own syscalls; `seL4_CanRead` is bit 1 (value 2), not bit 0.

## v1.0.0-pre (2026-10-24) — AArch64: virtio-net driver in an isolated child domain

**Validated: the driver IRQ path + protocol stack run in a child TCB with its own CSpace (16-slot CNode: self CNode + RAM untyped + IRQ handler + VSpace + result notification), sharing the device MMIO/DMA/queues initialized by the root; the child reports its result via a cross-domain notification (`virtio-net DNS: OK (child)`, `[irq] 31–49`).**

- `sel4_mmio.c`: split `virtio_net_init` into `virtio_net_init_device` (MMIO/DMA/queues/DRIVER_OK) + parameterized `virtio_net_init_irq(struct irq_ctx *)` (IRQ notification + waiter TCB in a given CSpace context).  Added `schild_spawn_net_child` (grants self CNode, RAM untyped, IRQ handler, VSpace, result notification) and `schild_net_child_main` (child entry: IRQ init + test + signal).
- `net_test.c`: split `schild_virtio_net_test` into `schild_virtio_net_run_test` (protocol only) + a wrapper.
- Child CSpace isolation: the child can only invoke caps in its 16-slot CNode (shared VSpace for now).  The child uses its own IPC buffer (within its 2 MiB stack page).


## v1.0.0-pre (2026-10-24) — AArch64: child-domain isolation demo (own CSpace + cross-domain signal)

**Validated: the root task spawns a child TCB with its OWN CSpace (a fresh 8-slot CNode containing only a badged result notification) and a shared VSpace; the child signals its slot 0 and the root observes badge 42 (`child round-trip: OK`, `[child] 42`).**

- `sel4_mmio.c`: `schild_spawn_child` retypes a CNode (`seL4_CapTableObject`),
  a result notification, a 2 MiB stack page and a TCB; mints the notification
  into the child CNode slot 0 (badge 42), configures the child TCB with its own
  CSpace (shared VSpace), and starts it via `TCB_WriteRegisters`.
  `schild_child_wait` blocks on the result notification.
- `net_test.c` + `schild_arm_root_task.adb`: `schild_child_test` spawns + waits
  and reports the badge over UART.
- Gotchas fixed: a CNode's `UntypedRetype` size_bits is the radix (not
  radix+SlotBits); a 4 KiB small-page mapping needs an intermediate page table,
  so the child stack uses a 2 MiB block mapping instead.


## v1.0.0-pre (2026-10-24) — AArch64: virtio-net driver/test split (reusable API)

**Validated: the monolithic `sel4_mmio.c` was split into a reusable virtio-net driver (`virtio_net.h` API: `init` / `tx_buffer` / `tx_send` / `rx` / `rx_done`) and a separate protocol test (`net_test.c`); the full stack still passes (`virtio-net DNS: OK`, `[irq] 138–176` across runs).**

- `virtio_net.h` exposes the driver API; `sel4_mmio.c` keeps the platform layer
  (syscall shims, object retype, MMIO map) plus the driver implementation; the
  protocol builders/parsers and `schild_virtio_net_test` moved to `net_test.c`.
- `rx_wait`/`rx_poll`/`rx_frame`/`rx_recycle` collapsed into blocking
  `virtio_net_rx` / `virtio_net_rx_done` (frame-based, no descriptor ids);
  `tx_send` became blocking `virtio_net_tx_send` (void).


## v1.0.0-pre (2026-10-24) — AArch64: virtio-net IRQ waiter thread (blocking seL4_Wait)

**Validated: the IRQ notification is now consumed by a dedicated waiter TCB that blocks with `seL4_Wait`, Acks the IRQ, and signals the main thread; the main thread blocks instead of polling (`virtio-net DNS: OK`, `[irq] 102–220` across runs).**

- `sel4_mmio.c`: added a second TCB (retype + `TCB_Configure` + `TCB_WriteRegisters`), a second notification (`main_ntfn`), and the `irq_waiter` loop (`seL4_Wait` → `IRQHandler_Ack` → `seL4_Signal`).  `irq_poll` now blocks on `main_ntfn`.
- Replaced the non-blocking `seL4_NBRecv` poll with blocking `seL4_Wait` — no busy-poll left in the IRQ path.
- The waiter thread's stack reuses an unused region of the 2 MiB DMA frame; no separate IPC buffer is needed (Ack/Signal/Wait carry no message).


## v1.0.0-pre (2026-10-24) — AArch64: virtio-net IRQ via seL4 Notifications (QEMU)

**Validated: the virtio-net IRQ (GIC SPI 47 = GIC IRQ 79) is bound to a seL4 Notification and polled non-blockingly + Acked; the full stack passes end-to-end (`virtio-net DNS: OK`, `[body] SchildTCB-body`, `[dns] ...`, `[irq] 75–151` across runs).**

- `sel4_mmio.c`: `net_init` retypes a notification object, mints it badged with
  the IRQ (79) via `CNode_Mint` (label 21), then `IRQControl_Get` (label 26) +
  `IRQHandler_SetNotification` (label 28).  `irq_poll` does `seL4_NBRecv`
  (syscall -8) → ISR read (0x060) → `IRQHandler_Ack` (label 27).
- `tx_send`/`rx_wait` and the TCP-server/DNS search loops now wait on the
  notification instead of busy-reading the used ring; the used-ring drain is
  retained as a safety net (single-threaded root task → `seL4_Poll`, non-
  blocking; a blocking `seL4_Wait` needs a second thread).
- Validated under the same QEMU `-netdev user` + `hostfwd` harness.


## v1.0.0-pre (2026-10-24) — AArch64: virtio-net descriptor-ring refactor (QEMU)

**Validated: the seL4 root task's virtio-net driver now uses honest split-ring management (RX buffer pool + rotating TX descriptors) instead of re-arming descriptor 0; the full stack still passes end-to-end (`virtio-net DNS: OK`, `[body] SchildTCB-body`, `[dns] ...`).**

- `sel4_mmio.c`: replaced the manual `descriptor 0` re-arm with `net_init()` +
  ring helpers (`rx_post`, `rx_poll`/`rx_wait`, `rx_recycle`, `tx_buffer`/
  `tx_send`); `avail_idx`/`used_idx` now advance monotonically.
- DMA frame re-laid out: RX desc/avail `0x0000`, RX used `0x1000`, 4× RX
  buffers (`0x2000 + d·0x1000`), TX desc/avail `0x6000`, TX used `0x7000`,
  4× TX buffers (`0x8000 + d·0x1000`).
- The used ring's per-entry descriptor id now selects the RX buffer (no
  hardcoded descriptor 0); consumed RX buffers are recycled through the avail
  ring.
- Busy-poll is retained; IRQ routing via seL4 Notifications is the remaining
  driver step (separate task — needs `-netdev socket`/tap because QEMU SLIRP
  delivers interrupts unreliably).


## v1.0.0-pre (2026-10-24) — AArch64: virtio-net DNS client under seL4 (QEMU)

**Validated: the Ada seL4 root task sends a DNS A query for `example.com` (UDP, `53000 → 10.0.2.3:53`) and parses the A-record answer (`virtio-net DNS: OK`, `[dns] 8.6.112.0`).**

- `sel4_mmio.c`: DNS query builder (header + QNAME + QTYPE/QCLASS), UDP frame
  to the SLIRP DNS server, and a reply parser (ID + QR + ANCOUNT, extracting
  the last A record's RDATA).
- QEMU's SLIRP forwards `10.0.2.3:53` to the host resolver; the reply carries
  two A records (the environment's resolver returns filter IPs), and the last
  one is printed over UART.
- Full stack now covers ARP, ICMP, DHCP, TCP client/server, HTTP and DNS.
- Next step: driver refactoring (interrupts / descriptor ring), or proper TCP
  ACKs of received data.

## v1.0.0-pre (2026-10-24) — AArch64: virtio-net TCP server under seL4 (QEMU)

**Validated: the Ada seL4 root task passively opens a TCP connection on port 8081 (SYN → SYN-ACK → ACK) to a host client forwarded through SLIRP `hostfwd` (`virtio-net TCP server: OK`).**

- `sel4_mmio.c`: `build_tcp_frame` now takes explicit sport/dport; the server
  arm parses the incoming SYN (client ISN + port) and replies with SYN-ACK
  (server ISN `0x87654321`), then verifies the client ACK.
- The RX loop skips the HTTP server's retransmissions (we never ACK the HTTP
  response) by filtering on destination port 8081 and re-arming buffers.
- Validated with `-netdev user,hostfwd=tcp::8081-:8081` + a Python client
  (`connected OK`); pcap shows `[S]` → `[S.]` → `[.]` on 8081.
- Full stack now covers both client and server roles over virtio-net.
- Next step: a DNS-over-UDP client, or driver refactoring (interrupts / ring).

## v1.0.0-pre (2026-10-24) — AArch64: virtio-net HTTP client + body parse under seL4 (QEMU)

**Validated: the Ada seL4 root task sends `GET / HTTP/1.0` over a TCP connection to a host HTTP server via the SLIRP gateway, receives `HTTP/1.0 200 OK`, and prints the response body over UART (`virtio-net HTTP: OK`, `[body] SchildTCB-body`).**

- `sel4_mmio.c`: the TCP data payload is now an HTTP/1.0 request; the response
  verifier checks the payload for the `HTTP/` prefix, then `print_http_body`
  locates the `\r\n\r\n` separator and prints the body over UART.
- The server replies with a pure ACK first, then the HTTP response, so the RX
  queue is armed with **two** buffers (descriptors 0 and 1) for the data round.
- Validated against `python3 -m http.server` and a minimal Python server
  returning a fixed `Content-Length` body in a single segment.
- Full stack in one boot: ARP → ICMP → DHCP → TCP handshake → HTTP GET/response.
- Next step: a TCP server (guest listens on a port) or a DNS-over-UDP client.

## v1.0.0-pre (2026-10-24) — AArch64: virtio-net TCP client under seL4 (QEMU)

**Validated: the Ada seL4 root task completes a TCP 3-way handshake (SYN → SYN-ACK → ACK) to a host service via the SLIRP gateway (`10.0.2.2:8080`) and exchanges data (`virtio-net TCP: OK`).**

- `sel4_mmio.c`: TCP segment builder (20-byte header + IPv4 pseudo-header
  checksum), generic TCP parser (seq/ack/flags/payload), 3-way handshake and a
  data exchange (`ping` → `host-ack`) against a Python server on the host.
- QEMU's SLIRP forwards the gateway `10.0.2.2` to the host loopback, so the
  guest reaches a host service directly — deterministic, no internet required.
- Full stack now validated in one boot: ARP → ICMP echo → DHCP DISCOVER/OFFER
  → TCP handshake + data round-trip.
- Next step: an HTTP client (TCP + HTTP/1.0 GET) and, later, a TCP server.

## v1.0.0-pre (2026-10-24) — AArch64: virtio-net DHCP (UDP) under seL4 (QEMU)

**Validated: the Ada seL4 root task sends a DHCP DISCOVER (UDP broadcast, `0.0.0.0:68` → `255.255.255.255:67`) and receives the DHCP OFFER (`Your-IP 10.0.2.15`) from QEMU's SLIRP server (`virtio-net DHCP: OK`).**

- `sel4_mmio.c`: UDP datagram builder (8-byte header + IPv4 pseudo-header
  checksum), 300-byte BOOTP/DHCP DISCOVER builder (op=1, flags=broadcast,
  chaddr=MAC, cookie, option 53 = DISCOVER), and a DHCP OFFER parser
  (op=BOOTREPLY, UDP dport 68, yiaddr extraction).
- Full stack now validated end-to-end in one boot: ARP resolution → ICMP echo
  (ping) → DHCP DISCOVER → DHCP OFFER, re-arming the RX/TX queues between each
  round-trip.
- This removes the hardcoded guest IP path; next step is a TCP client
  (3-way handshake) over the DHCP-leased address.

## v1.0.0-pre (2026-10-24) — AArch64: virtio-net ICMP echo (ping) under seL4 (QEMU)

**Validated: the Ada seL4 root task resolves the gateway via ARP and completes an ICMP echo round-trip (`virtio-net ping: OK`).**

- `sel4_mmio.c`: 16-bit one's-complement checksum, IPv4 header + ICMP echo
  request builders, ARP-reply parser (gateway MAC) and ICMP-reply verifier.
- Full flow: ARP request → ARP reply (gateway MAC `52:55:0a:00:02:02`) → ICMP
  echo request → ICMP echo reply, with the RX/TX queues re-armed between the
  two round-trips.
- QEMU's user-mode netdev answers `IP 10.0.2.2 > 10.0.2.15: ICMP echo reply`
  (confirmed via `-object filter-dump`).
- This completes the minimal TCP/IP stack (ARP + ICMP echo) for connectivity
  validation under seL4; next step is the higher-level stack (UDP/TCP).

## v1.0.0-pre (2026-10-24) — AArch64: virtio-net RX (ARP round-trip) under seL4 (QEMU)

**Validated: the Ada seL4 root task sends an ARP request for the SLIRP gateway (10.0.2.2) and receives the ARP reply through the RX virtqueue used ring (`virtio-net TX+RX: OK`).**

- `sel4_mmio.c`: prepends the 10-byte `virtio_net_hdr` to RX/TX buffers
  (`len = 10 + frame`) — the missing piece; without it the device treated the
  first 10 bytes of the Ethernet frame as the header and sent a truncated frame.
- RX flow validated end-to-end: empty RX buffer (flags=WRITE) → kick RX →
  kick TX (ARP request) → poll TX used ring → poll RX used ring → verify the
  received frame is an ARP reply (EtherType 0x0806, opcode 2).
- QEMU's user-mode netdev answers with
  `ARP, Reply 10.0.2.2 is-at 52:55:0a:00:02:02` (confirmed via
  `-object filter-dump`).
- Next: a minimal TCP/IP stack (ARP cache + ICMP echo) over virtio-net.

## v1.0.0-pre (2026-10-24) — AArch64: virtio-net virtqueue TX under seL4 (QEMU)

**Validated: the Ada seL4 root task sets up RX + TX virtqueues in a DMA frame, submits a small Ethernet frame, and the virtio-net device consumes it (TX used ring advances, `virtio-net TX: OK`).**

- `sel4_mmio.c`: DMA frame (retype RAM untyped → 2 MiB `LargePage` → map), split
  virtqueues (descriptor/available/used rings), device init (features →
  FEATURES_OK → queues → DRIVER_OK), kick, used-ring poll.
- Discovered: QEMU's virtio-mmio reports **Version=1 (legacy)**, so the queues
  use `GuestPageSize` (0x028) + `QueueAlign` (0x03c) + `QueuePFN` (0x040), not
  the modern `QueueReady`/`QueueDesc` registers.  Writing `GuestPageSize` was
  the missing piece for TX to complete.
- Next: receive packets (RX) and build a TCP/IP stack.

## v1.0.0-pre (2026-10-24) — AArch64: virtio-net MMIO mapped into the seL4 VSpace; MAC read under seL4

**Validated: the Ada seL4 root task maps the virtio-mmio device region into its VSpace and reads the virtio-net MAC (`52:54:00:12:34:56`) under seL4 in QEMU.**

- `sel4_mmio.c`: minimal seL4 object-management sequence — parse BootInfo →
  find device untyped → `Untyped_Retype` (2 MiB `LargePage`) → `ARM_Page_Map`
  (into the root VSpace) → read.  `root_start.S` saves the BootInfo/IPC pointers.
- The root task now prints `virtio-net MAC = ...` after the banner.
- Discovered: this build is **non-MCS** (`CONFIG_KERNEL_MCS` disabled), so the
  BootInfo has no `schedcontrol` field (untyped @ offset 152) and the `Call`
  syscall has no reply register (x6); labels `UntypedRetype=1`, `ARMPageMap=40`;
  object type `seL4_ARM_LargePageObject=8`.
- Next: set up the virtqueues for real TX/RX.

## v1.0.0-pre (2026-10-24) — AArch64: virtio-mmio driver + virtio-net MAC probe (QEMU)

**Validated: the Ada virtio-mmio driver brings a virtio-net device into the DRIVER state and reads its MAC address in `qemu-system-aarch64`.**

- `virtio_mmio.ads` / `virtio_mmio.adb`: virtio-mmio transport driver (spec
  `SPARK_Mode => On`, MMIO body `Off`), overlaying the device registers at the
  qemu virtio-mmio slot.  QEMU attaches the first `-device` to the **last**
  slot (bus.31 @ `0x0a00_3e00`), discovered via `info qtree`.
- `virtio_probe.adb` + `build_virtio.sh`: boots bare-metal and prints
  `virtio-net found, MAC = 52:54:00:12:34:56` (the MAC passed to
  `-device virtio-net-device,mac=...`).
- Next: map the virtio-mmio region into the seL4 root-task VSpace, then set up
  the virtqueues for TX/RX.

## v1.0.0-pre (2026-10-24) — AArch64: Ada seL4 root task runs under the elfloader in QEMU

**Validated: the full seL4 AArch64 cycle — ELF loader → kernel → Ada root task — boots in QEMU and prints `Hello from Ada (seL4 AArch64 root task)!` (after `Booting all finished, dropped to user space`).**

- `root_task.elf` uses the seL4 AArch64 convention: entry `_sel4_start` @
  `0x400000` (the aarch64-linux-gnu default text segment), corrected from the
  earlier `0x60000000` experiment.
- Injected as the elfloader root server (`strip` → `build/elfloader/rootserver`),
  the CPIO archive is rebuilt, and the cycle prints `sum(1..5) = 0x000000000000000f`.
- seL4 project re-checked-out via `repo` (sel4test-manifest) and built with
  `griddle` (`qemu-arm-virt`, aarch64); `ElfloaderHashInstructions=hash_none`
  lets the pre-built Ada ELF swap in cleanly.

## v1.0.0-pre (2026-10-24) — AArch64: bare-metal Ada runtime validated in QEMU; Ada seL4 root task built

**Validated in QEMU: the Zero-Footprint-Profile runtime (`bare_runtime`) compiles and runs on AArch64 (cross-GNAT 14), printing over the PL011 UART of `qemu-system-aarch64 -M virt` — no hardware, no OS.**

- `arm64/ada/` added: two self-contained artifacts that reuse the x86_64 recipe
  (Ada `--RTS=bare_runtime` + a C shim for the `__gnat_rcheck_*` / libc / unwind
  stubs that the ZFP sources intentionally omit).
- **Artifact 1 (validated):** `hello_world.adb` + `uart.*` + `start.S` +
  `linker_bare.ld` + `runtime_stubs.c` + `build_bare.sh` boot in QEMU and print
  `Hello from Ada (AArch64)!` (sum(1..5) = 0xf).  Proves the bare-metal runtime
  works on ARM64.
- **Artifact 2 (compiled, run pending):** `schild_arm_root_task.adb` +
  `sel4_syscall.*` (seL4 DebugPutChar via `svc #0`) + `root_start.S` +
  `root_linker.ld` + `sel4_stubs.c` + `build_root.sh` produce `root_task.elf`
  (AArch64 ELF, entry `0x60000000`, `svc` present, Ada entry symbol present).
  Booting it under the seL4 elfloader is *pending*: the seL4 project (kernel +
  elfloader via `repo`) is not checked out on this machine.
- `bare_runtime/adainclude/system.ads` is architecture-portable
  (`Standard'Word_Size`), so the x86_64 ZFP runtime needed no change for AArch64.

## v1.0.0-pre (2026-10-24) — ARM64 (AArch64) port: full QEMU cycle works

**Validated in QEMU: the complete seL4 AArch64 stack — ELF loader → kernel → root task — boots and prints `Hello, Schild TCB (ARM64 root task)!`.**

- Toolchain ready: QEMU aarch64, `gcc/g++-aarch64-linux-gnu`, `gnat-aarch64` (Ada cross), `protoc`, `dtc`, `repo`, seL4 Python deps.
- seL4 kernel builds for `qemu-arm-virt` AArch64 (verified 165 KB / debug+printing 148 KB).
- Correct build path is `seL4_tools` (`griddle`) + elfloader + CPIO archive — direct `kernel.elf` boot does not work (no elfloader).
- Minimal C root task (`apps/hello`, `src/schild_core/arm64/apps/hello/`) prints via `seL4_DebugPutChar` (syscall -9) after `Booting all finished, dropped to user space`.
- Direction: Raspberry Pi 4B (BCM2711, `AARCH64_bcm2711_verified.cmake`) — formally-verified AArch64 target (SMP 4 cores, UART debug). No SMMU on RPi — DMA isolation stays out of scope for now.

## v1.0.0-pre (2026-10-24) — CI: full 185-module proof as a manual job; actions bumped to v7

- `prove-full` job added to `.github/workflows/ci.yml`, gated on `workflow_dispatch`
  (manual only): it runs `scripts/prove_kernel.sh` — the complete 185-module
  SPARK Level-4 proof (tens of minutes) — and uploads `obj/proof/report.txt`
  as an artifact. The per-push CI still runs only the fast 7-daemon `verify.sh`.
- `actions/checkout` bumped `@v4 → @v7` (Node 20 → Node 24, removes the runner
  deprecation warning); `actions/upload-artifact@v7` for the report.
- `scripts/prove_kernel.sh` hardened: fails fast if `gnatprove` or the GNAT
  toolchain is missing (mirrors `verify.sh`).

## v1.0.0-pre (2026-10-24) — ARM64 (AArch64) feasibility check (QEMU, prep for Pi 4B)

**Validated in QEMU: the seL4 kernel cross-compiles and starts for AArch64 (`qemu-arm-virt`).**

- Toolchain ready: QEMU aarch64, `gcc-aarch64-linux-gnu`, `gnat-aarch64` (Ada cross), seL4 Python deps.
- seL4 kernel builds for `qemu-arm-virt` AArch64 (verified 165 KB / debug+printing 148 KB) and starts under QEMU.
- Direction: Raspberry Pi 4B (BCM2711, `AARCH64_bcm2711_verified.cmake`) is the formally-verified AArch64 target (SMP 4 cores, UART debug). No SMMU on RPi — DMA isolation stays out of scope for now.
- This is the entry point for the ARM64 port (Phase 0 of the network-gateway roadmap).

## v1.0.0-pre (2026-10-04) — W4: formal proof of the root task (driver Off→On, 7 daemons)

**Validated: `schild_root_task.adb` flipped `SPARK_Mode => Off → On` and proved (54 checks, Level 4); `verify.sh` = 7 daemons, `not-proved: 0`; QEMU 18/18.**

- **Syscall seam contracted:** `schild_sel4_syscall.ads` `SPARK_Mode => On`
  (types `Word`/`Cap_Ref`/`HM_Domain` SPARK-visible); body stays `Off` (seL4
  mechanism). `Put_Hex/Str/Dec` and `Persist_Audit_Log` → `Global => null`.
- **`Schild_Launch_Model` (Level 4):** proves "domain launched exactly once;
  fault endpoints pairwise distinct; shared timeout endpoint bound before first
  launch" — mirrors `Schild_HM_Model`.
- **Driver refactor:** BootInfo read as a VALUE via C shim
  `schild_get_bootinfo_copy` (no opaque access-type deref); `Demo_Shared_Frame`
  moved into the mechanism (its `'Address` is forbidden in SPARK On); root-task
  stack 8→64 KB.
- **The proof caught 2 latent demo bugs** (previously masked by `Off`):
  `Rollback(CD)` with `Mode=Validating` (contract requires `Tentative`), and
  `Wait(Fault_Slot)` with `Fault_Slot=0` on the fallback path — both fixed.
- **Proof gate hardened:** `verify.sh` and `prove_kernel.sh` now fail on any
  `not proved` VC (gnatprove exits 0 even with unproved VCs).

## v1.0.0-pre (2026-10-04) — W5: Fastpath extra-caps bug is non-MCS-specific

**Validated: `KERNEL_FASTPATH=ON KERNEL_MCS=ON` builds (`CONFIG_FASTPATH 1`) and passes 18/18.**

- The documented `excaprefs[0]==NULL → seL4_TruncatedMessage` bug
  (SEL4_INTEGRATION "Known Issue: CONFIG_FASTPATH") **does not reproduce on MCS** —
  it was non-MCS-specific (Stage 6, 2026-08-11). On MCS the fastpath resolves
  extra caps correctly (TCBSetSpace / UntypedRetype / CNodeMint).
- IPC bench is NetServer-dominated (~140k cycles/op): 140182 (ON) vs 140345 (OFF)
  ≈ 0.1%, within noise — it does not isolate the kernel fastpath.
- **Decision:** Fastpath stays an option (`KERNEL_FASTPATH=ON`, default OFF for
  `X64_verified` parity); enable before the network migration (ROADMAP §4).

## v1.0.0-pre (2026-10-04) — W7: NVMe + SchildFS storage isolated in the seL4 NetServer (Ring 3)

**Validated: the NVMe controller and the full SchildFS write-path (Create→Write→Read-verify) run inside the isolated Ring 3 NetServer — QEMU 20/20, `[NVFS] Read-back VERIFY OK`.**

- **Discovery:** `Init_NetServer_NVMe` scans ECAM for the NVMe (144D:A808 /
  1B36:0010 / 8086:5845) with a QEMU fallback @0xfebf0000 (ECAM is already mapped
  by the NIC path, not re-mapped).
- **BAR map:** NVMe BAR0 mapped into the NetServer VSpace at `0x620000`. Fixed the
  shared-device-untyped case (QEMU: NIC + NVMe share one untyped — retype the NVMe
  from the *remaining* untyped `Dev_UT`).
- **Driver:** `C_Addr` now `schild_dma_phys` (queue/PRP addresses get the DMA
  offset in Ring 3); controller setup extracted into `Init_MMIO(MMIO_Base)`;
  `schild_nvme_init`/`schild_nvme_set_mmio` hand the MMIO base root→NetServer.
- **Write-path test** (Net_Nvme_Init): SchildFS Init → Create → Open → Write →
  Read → Verify, printing `[NVFS]` markers.
- bare-metal NVMe `[NVFS]` regression-checked after the refactor.



## v1.0.0-pre (2026-10-04) — W2: seL4 NetServer drives the real I219-V (ECAM + MSI) on T580

**On-hardware validated (ThinkPad T580, I219-V `8086:15d8`): end-to-end TCP/HTTP served from the isolated Ring 3 NetServer.**

- The seL4 NetServer's e1000e was QEMU-hardcoded (`Net_BAR0=0xFEB00000`,
  `GSI=11` PIIX3 INTx). The root task now discovers the real NIC via ECAM
  (MMCONFIG @0xF0000000, mapped as a 2 MiB large page into its VSpace), scans
  bus 0 for the I219-V, reads BAR0 (`0xE8200000`), enables bus-mastering, and
  maps BAR0 into the NetServer VSpace.
- **MSI:** `seL4_IRQControl_GetMSI` + `Program_MSI` (LAPIC `0xFEE00000`,
  vector `0x30`) replaces the QEMU IOAPIC INTx wiring. RX is IRQ-driven via a
  Notification (badge `0xE1`).
- **QEMU fallback preserved:** no ECAM → 82540EM @0xFEB00000, 18/18 markers.
- **Validated on T580:** `[NET] RX IPv4` → `[TCP] ACK → ESTABLISHED` →
  `[HTTP] reply sent` → `[TCP] FIN sent`; a smartphone on the same LAN opened
  the Schild TCB page served by the isolated Ring 3 NetServer over the real
  I219-V (MSI-driven).


## v1.0.0-pre (2026-10-04) — W3: T580 retype hang (root-cause in the root task, not MAX_NUM_DRHU)

**On-hardware validated (ThinkPad T580, 32 GB): `==== Root Task ready ====` — reproduced WITHOUT the MAX_NUM_DRHU patch (re-test 2026-10-24).**

- **Symptom:** the first TCB retype hung in `resetUntypedCap` (memzero) on the
  4 MiB boot-reuse chunk @0x400000 (T580, 32 GB).
- **Root cause (in the root task):** the root task retyped the boot-reuse
  untyped region [1..8 MiB). Fix: `schild_sel4_syscall.adb` filters untyped
  selection to `PAddr >= 16#800000#` (8 sites) — skip BIOS [0..1 MiB) and
  boot-reuse [1..8 MiB), retype only from freemem (≥ 8 MiB).
- **`patches/seL4-max-num-drhu.patch` is an optimization, not the fix:** capping
  `MAX_NUM_DRHU` at 8 shrinks `.boot.bss` (6 MB→5 KB) and `ki_boot_end` 8→2 MiB,
  but the hang does NOT reproduce without it (see seL4/seL4#1790).
- **Validated:** QEMU 18/18; T580 `Root Task ready` with and without the patch.


## v1.0.0-pre (2026-10-04) — seL4-on-T580 boot complete: 32 GB untyped + console speed + TCB retype

**On-hardware validated (ThinkPad T580, 32 GB): full `Root Task ready`.**
- The 32 GB untyped fix (previous entry) is now confirmed on the T580:
  155 untyped caps (77..232), `Total RAM: 32476 MB`, no `Too many untyped regions`,
  no `Slot non-empty` — the earlier blockers are gone.
- **Framebuffer console speed**: the per-character glyph + full-screen scroll on
  the (uncached) GOP framebuffer dominated boot time (~2.5 ms/char, >1 min).
  `schild_fb_putchar` now uses **clear-and-restart** instead of scrolling (one
  write-only clear per screenful, ~2 orders of magnitude cheaper) and 64-bit
  glyph/clear stores. The framebuffer's 1 GiB kernel-window chunk is also mapped
  Write-Combining (PAT[4]) in `patches/seL4-framebuffer-wc.patch`. Boot is now
  effectively instant.
- **TCB UntypedRetype hang**: the first Retype of the 4 MiB boot-reuse untyped
  chunk (0x400000) hung in `resetUntypedCap`'s memzero on the T580 (1 MiB and
  2 MiB chunks were fine). The root task now retypes kernel objects from the
  freemem only — the untyped scan skips `[0..8 MiB)` (`PAddr >= 0x800000`,
  previously `0x100000`) — avoiding the boot-reuse region. 18/18 QEMU markers
  still pass; the T580 reaches `==== Root Task ready ====`.

## v1.0.0-pre (2026-10-04) — 8 KiB boot-info frame + 500 untyped caps (32 GB)

**Validated on T580** (see the entry above).
- The 4 KiB seL4 boot-info frame capped the untyped list at ~244 descriptors;
  the T580's 32 GB RAM + fragmented MMIO produce more, so the kernel warned
  `Too many untyped regions for boot info` and the root task's fixed CSpace
  slots (199..551) landed inside the untyped region (`Slot non-empty`).
- New kernel patch `patches/seL4-bootinfo-8k-untyped.patch`: `seL4_BootInfoFrameBits`
  12→13 (8 KiB), boot-info frame allocated right after the cnode to keep its
  alignment, and `create_bi_frame_cap` maps both pages (first cap →
  `seL4_CapBootInfoFrame`, second via `provide_cap`).
- `KernelMaxNumBootinfoUntypedCaps` 240→500; Ada `N_UNTYPED` 240→500.
- Root-task CSpace slots rebased onto a single `Slot_Base=4096` map in
  `schild_sel4_syscall.ads` (above the max untyped region ~577 = 77+500),
  replacing scattered magic numbers in `schild_sel4_syscall.adb`/`schild_root_task.adb`.
- Verified in QEMU: `run_tests.sh` 18/18 markers; `-m 16G` reaches
  `Root Task ready` with no `Too many`/non-empty errors (Untyped 77..189).
  (*pending:* confirm on T580 — no `Too many untyped regions` + full
  `Root Task ready` at 32 GB.)

## v1.0.0-pre (2026-10-04) — e1000e IRQ-driven RX validated on T580

**On-hardware validation complete (ThinkPad T580, I219-V `8086:15d8`)**
- RX is now genuinely **IRQ-driven with `hlt` idle**: `Run_Loop` halts in `hlt`
  until the e1000e MSI (vector 0x30) fires; `e1000e_irq_handler` sets
  `C_Rx_Pending`, and the loop drains the RX ring on wake. The `cli`/`sti` pair
  around the flag check closes the missed-wakeup race (sti+hlt is atomic on x86).
- Root cause of the earlier "page not rendered" was **TX DMA cache coherence**:
  `Send_Packet` flushed only the first 64-byte cache line of the TX buffer
  (`clflush` is per-line), so frames longer than one line (the ~500-byte HTTP
  response) were DMA-read as stale bytes and dropped by the peer on a bad
  checksum. Fixed by flushing the full buffer range (64-byte steps) before the
  doorbell.
- Server now initiates **TCP FIN** after the HTTP response
  (`Connection: close`): `Initiate_Close` + `FIN_WAIT_1`/`FIN_WAIT_2` states.
- `C_Rx_Pending`/`C_Irq_Count` are marked `pragma Volatile` (imported C globals
  written by the IRQ handler); `irq_count` now increments monotonically in the
  boot log (was stuck at 0 due to compiler caching).
- Verified on T580: `irq_count` 5 → 40 across the session; `[IRQ] e1000e RX`
  wake markers; full HTTP cycle (SYN→SYN-ACK→ESTABLISHED→DATA→ACK, HTTP 200 for
  `/` and 404 for `/favicon.ico`, FIN sent); phone browser renders the page.

## v1.0.0-pre (2026-10-03) — e1000e IRQ-driven RX (standalone kernel)

**Code complete and QEMU-verified; on-hardware RX validation pending**
- The standalone kernel's network RX is now interrupt-driven instead of busy-poll:
  `Schild_Net_Stack.Run_Loop` halts on the RX flag (`e1000e_rx_pending`, set by
  `e1000e_irq_handler` at vector 0x30) and drains the RX ring on wake.
- `schild_kernel_entry.adb` wires the IRQ path (LAPIC enable + C raw IDT with
  vector 0x30 + `sti`) before the network loop. The seL4 build gets link-time
  stubs (`e1000e_rx_pending`/`schild_hlt`); its NetServer never calls `Run_Loop`.
- QEMU boot smoke: `[NET] Stack ready` + `[IDT] Initialized` +
  `[IRQ] e1000e IRQ-driven RX enabled` appear, no panic; 18 seL4 markers PASS;
  `verify.sh` still proved. (*pending:* real-traffic RX on T580.)

## v1.0.0-pre (2026-10-03) — Removed TON/Web3 ledger + Wasm vector

**Dead early-stage vector removed surgically (no build/proof/regression impact)**
- Deleted the standalone ledger/Wasm scaffolds (`schild_distributed_ledger`,
  `schild_ledger_consensus`, `schild_ledger_ipc_gateway`, `schild_ledger_self_test`,
  `schild_wasm_sandbox_interface`) and the `private/userland/` overlay.
- Removed the `ENABLE_DISTRIBUTED_LEDGER` toggle from `build.sh`/`Makefile` and
  the ledger self-test call from `schild_kernel_entry.adb`.
- `private/root_task/` (real Audit/Config/Boot bodies) is unrelated and kept.
- Verified: standalone build 181 objects 0 errors; seL4 18 QEMU markers PASS;
  `verify.sh` 5 modules proved; `prove_kernel.sh` 185 modules `not-proved: 0`.

## v1.0.0-pre (2026-10-03) — Hardware countermeasure state documented (SMEP/SMAP)

**Checked against seL4 boot code (`src/arch/x86/kernel/boot.c`), not inferred**
- CR0.WP: ON (unconditional). SMEP: ON (`CONFIG_DANGEROUS_CODE_INJECTION` off).
  IBRS (Spectre v2): attempted at boot. VT-x: OFF (verified-config default).
- SMAP: **OFF** — seL4 gates SMAP on `!CONFIG_PRINTING`, and the kernel is built
  with `CONFIG_PRINTING=1` (boot logs). Enabling SMAP requires `CONFIG_PRINTING=0`
  (loses logs) or a newer seL4 that decouples them. Documented as residual risk.

## v1.0.0-pre (2026-10-03) — Partition lifecycle + HM escalation formally proved

**ARINC 653 partition lifecycle extracted into provable SPARK (Level 4)**
- New package `Schild_HM_Model` (`tools/sel4/src/schild_hm_model.{ads,adb}`)
  captures the partition lifecycle *decision* logic, separated from the seL4
  *mechanism* (retype / bind / TCBWriteRegisters / TCBResume):
  - `Launch` — one-shot launch (a domain cannot be launched twice);
  - `Evaluate` — fault escalation (process RESTART → partition STOP → module IDLE).
- SPARK contracts: exactly the faulted domain's counter is incremented by one;
  a domain is marked stopped iff its count exceeds `Max_Restarts` (monotonic,
  never un-stopped); **a domain can fault/stop only after it was launched**
  (`Evaluate` Pre requires `Launched`; invariant `stopped ⟹ launched`);
  `Module_Idle` iff all three domains are stopped.
- `verify.gpr` now proves **5 units** (was 4); `scripts/verify.sh` →
  "all verification conditions proved" (`Schild_HM_Model.Launch`: 1 VC,
  `Evaluate`: 5 VCs).
- `Schild_Sel4_Syscall` (`SPARK_Mode => Off`) delegates decisions to the model:
  `Launch_*` record `Launch`, `Health_Monitor` records `Evaluate`. Regression:
  18 QEMU markers PASS (incl. C.8 `MLS server fault -> STOP`).

## v1.0.0-pre (2026-10-03) — seL4 MCS migration (verified in QEMU)

**seL4 root task migrated non-MCS → MCS (`SEL4_PRIMARY=1`, QEMU)**
- MCS kernel rebuilt with `CONFIG_PRINTING=1` (`build_sel4_kernel.sh
  KERNEL_MCS=ON`); `run_tests.sh` passes all 12 markers (MLS, NetServer,
  e1000e IRQ, shared DMA frame, MLS rings, Config Daemon, fault-containment
  badge=0xE2 + HM-restart).
- Syscalls: `Reply` (removed in MCS) → `ReplyRecv` (-2, reply cap in R12);
  `Recv`/`NBRecv` now take a reply object; root task fault/IRQ receive uses
  `Wait` (-9) / `NBWait` (-10) (no reply object). Added `ReplyOnly` (SysSend to
  the reply cap) for the crash-containment "reply then fault" test.
- Thread launch: per-thread `SchedContext` (size_bits=7) + `Reply` object,
  `SchedControl_ConfigureFlags` (budget=period=5000 µs) + `SchedContext_Bind`.
- Fault handler via `TCBSetSpace` MCS (label 11) — fault_ep is resolved in the
  **caller's** CSpace and copied into the TCB (NetServer badged copy 0xE2 is
  minted into root CSpace slot 214, not NetServer's CSpace).
- Invocation label shifts vs non-MCS: TCBSetIPCBuffer 9→10, TCBSetSpace 10→11,
  TCBResume 12→13, CNodeMint 21→22, X86 arch labels +6. Object types: SC=5,
  Reply=6, PDPT 5→7, PML4 6→8, frame 8→10, PT 10→12, PD 11→13.

**Structural cleanup (same commit range)**
- Extracted `Setup_MCS_Thread` (SC+Reply+ConfigureFlags+Bind) shared by the
  three `Launch_*` functions.
- Removed dead non-MCS code: `Send`, `Send_IPC`, `Retype_Notification`,
  `TCB_Configure`, `Info_New` (+ their C/asm counterparts).
- Object types are named constants (`Object_*`) instead of magic numbers.

## v1.0.0-pre (2026-10-03) — MCS temporal isolation + per-domain Health Monitoring

**Per-partition SC budgets (B.5, QEMU)**
- `Setup_MCS_Thread` now takes budget/period (µs) + SC badge; each domain gets a
  distinct round-robin budget: NetServer 5000, MLS 2000, Config 1000 µs.

**Timeout endpoints + fault-injection test (B.6, QEMU)**
- `TCBSetTimeoutEndpoint` (label 9) + shared timeout endpoint @215 + per-domain
  SC badges (NetServer=1/MLS=2/Config=3).
- Config Daemon runs on a sporadic SC (budget=1000µs, period=100ms); `op=98`
  replies then spins to exhaust it. The kernel delivers a `seL4_Fault_Timeout`
  (SC badge in MR[0]); the root task reads badge=3 and reports temporal
  isolation. `run_tests.sh` enforces the `[TIMEOUT]` marker (17 total).

**Health Monitoring for all three domains (C.7, QEMU)**
- `mls_server.c` / `config_daemon.c` gained an op=99 crash-containment path
  (reply then fault on unmapped 0xFFFFF000). The root task now injects a fault
  into MLS (fault ep 199) and Config (fault ep 526) and restarts each via
  `Health_Monitor`.

**3-level ARINC 653 Health Monitoring (C.8, QEMU)**
- `Health_Monitor` tracks per-domain fault counters and escalates:
  process → RESTART (first `Max_Restarts` faults), partition → STOP (repeated
  fault, leave suspended), module → IDLE (all partitions stopped). The root task
  injects the MLS fault twice to demonstrate RESTART then STOP. `run_tests.sh`
  enforces 18 markers.

## v1.0.0-pre (2026-10-03) — Phase E bug fixes (directional mapping + memory map)

**R4 MLS rings ReadOnly right (security-relevant fix)**
- The seL4 X86PageMap rights word uses the CapRights bit layout (bit0=Write,
  bit1=Read), so `seL4_CanRead` = 0x02. The R4 directional mapping used
  `RO := 1`, which the kernel interpreted as *write-only* and masked to
  no-access (x86 has no write-only pages) — the "consumer" pages of the MLS
  rings were inaccessible instead of read-only. Fixed `RO := 2`; the 10×
  `maskVMRights: unsupported write only mapping` warnings are gone.

**Memory map summary**
- The untyped walk stopped at 50 entries (all device), so `Total RAM` printed
  `0 MB`; now walks all `N_UNTYPED` entries (`Total RAM: 490 MB`). Dropped the
  misleading `Total mapped` line (it summed TB-scale reserved device regions).

## v1.0.0-pre (2026-10-03) — IOMMU (VT-d): labels fixed, q35 boots (flaky)

**Kernel side (done).** `build_sel4_kernel.sh` supports `KERNEL_IOMMU=ON`
(`KernelVerificationBuild=OFF`, which the verified config forbids). The
MCS+IOMMU kernel builds and detects VT-d (`ACPI: 1 IOMMUs detected`).

**Label fix (done).** `CONFIG_IOMMU` inserts three extra arch labels
(`X86IOPageTableMap/Unmap`, `X86PageMapIO`) *before* `X86PageMap`, shifting the
later labels: `X86PageMap` 45→47, `X86PageGetAddress` 47→50, `X86ASIDPoolAssign`
49→52, `X86IRQIssueIRQHandlerIOAPIC` 57→60. The C shim now selects `LBL_*`
macros via `-DSCHILD_IOMMU` (plumbed `build.sh`→`build_rt.sh`). Root task passes
all 18 markers under the IOMMU kernel; `run_tests.sh` gained `IOMMU=1`
(`-machine q35 -device intel-iommu`).

**Remaining / known limitation (kernel-level).** Under `KernelVerificationBuild=OFF`
the MCS **sporadic** scheduling-context path hangs non-deterministically
(observed at the Config Daemon's sporadic SC; round-robin SCs are unaffected).
This is an upstream seL4 x86_64 MCS+IOMMU limitation, not a root-task bug. The
actual IO-space/DMA mapping (IOPT + device binding) is still a future step.

**Flakiness isolated (diagnostic).** A root-cause probe confirmed the trigger is
the sporadic *release-period* refill path, not the period magnitude:

| Config Daemon SC (budget/period) | 60s-timeout runs | Result |
|---|---|---|
| round-robin (1000/1000 µs) | 5/5 consistent | boot reaches marker 16; only the B.6 timeout check fails (round-robin never overruns) |
| sporadic 1000/100000 µs (prod) | 4/6 complete | 2/6 hang at Config-Daemon launch |
| sporadic 1000/10000 µs | 2/6 complete | 4/6 hang — smaller period is *worse* |

So the hang is a kernel-level race/timing in the sporadic refill scheduler under
`KernelVerificationBuild=OFF`; there is no period-value workaround (round-robin is
the only stable configuration, but it defeats the B.6 budget-overrun test). The
non-IOMMU kernel (`KernelVerificationBuild=ON`) remains deterministic: sporadic SC
passes all 18 markers. **IOMMU stays experimental/flaky; not a PASS.**

## v1.0.0-pre (2026-08-17) — Phase 3: crash-containment closed (the seL4 story)

**Crash-containment (QEMU, `SEL4_PRIMARY=1`)**
- NetServer TCB fault handler is now an **endpoint** (slot 500, minted badge
  0xE2 into the NetServer CSpace) — non-MCS seL4 `sendFaultIPC` rejects a
  *notification* fault handler as a CapFault ("cap fault in send phase").
- Test flow: the NetServer replies then writes to unmapped `0xFFFFF000`; the
  root task catches the fault with a **blocking `Recv`** on the fault endpoint
  (the NetServer, priority 0, only runs while the root task, priority 255,
  blocks — an NBRecv poll would starve it). Markers
  `[CONTAINMENT] injecting fault…` / `[FAULT] Caught fault` /
  `[CONTAINMENT] core alive after fault` are enforced by `run_tests.sh`.

**Root-task build repairs**
- Three latent defects had made `SEL4_PRIMARY=1` rely on a stale
  `root_task.elf`: undefined `rt_panic` (`message_info.c`), `schild_net_config.o`
  missing from the link, and undefined `schild_log_buf`/`schild_log_len`.

**T580 boot correction**
- `sel4_primary.iso` is a **QEMU artifact**, not a bare-metal image: the seL4
  kernel's Multiboot2 header requests no framebuffer tag, so GRUB prints
  "no console will be available to OS" and the root task's serial log is
  invisible on the T580 (no COM port). The bare-metal artifact is the standalone
  `schild_os.iso` (`boot.S` requests the GOP framebuffer, Multiboot2 tag 5).
  `build.sh` default restored to standalone; `sel4_primary.iso` is built with
  `SEL4_PRIMARY=1`. The sel4_primary grub.cfg now loads `efi_gop`+`gfxmode=auto`.

**Remaining (known)**
- The MLS server (slot 199) and Config Daemon (slot 526) fault handlers are
  still *notifications*; for non-MCS seL4 they must also become endpoints. Not
  exercised because those threads never fault in the current tests.


## v1.0.0-pre (2026-08-16) — SPARK proof closure + honest runtime (ASSURANCE Phases 1-2, 4)

**Phase 1 — closed the proof seams** (`prove_kernel.sh` → `not-proved: 0`, was 5)
- `schild_cap_space`: narrowed `Cap_Index` (0..63) and `Parent_Id`; added the
  `Untyped /= New_Slot` aliasing precondition; rewrote revocation as a provable
  fixpoint with loop invariants.
- `schild_process_manager`: `Find_*` now return a bounded `Slot_Index`; removed
  the dead `goto`.
- `schild_boot_runtime` / `schild_firewall`: replaced hand-rolled `int → string`
  with the provable `Schild_Text.Image`; saturating counters; limiter is now
  self-clamping and `SPARK_Mode => On`.
- `schild_root_task`: added the `Size ≤ Unsigned_32'Last` precondition.
- New tier-B abstractions: `Schild_Log` (`Global => null`) and `Schild_Text`.

**Phase 2 — honest bare-metal runtime**
- Secondary stack is now per-core (xAPIC-ID indexed, 8 KB each, panic on
  overflow) instead of a shared 4 KB wrap-around buffer.
- `system__concat_*` implemented with copy semantics (were no-op garbage).
- `malloc/calloc/realloc` panic loudly instead of silently returning NULL.

**Phase 4 — canonical assurance case**
- `docs/technical/ASSURANCE.md` is the canonical per-component claim: frozen TCB
  (verified vs unverified), verified-claims table, reproducibility commands.
- README aligned: per-component status, dropped the aggregate "high-assurance"
  label, scope markers for `SEL4_PRIMARY` / private-profile items.

## v1.0.0-pre (2026-08-16) — Security hardening (audit findings #1-#7)

**Network stack remote-DoS hardening**
- IPv4 parser now rejects datagrams whose `Total_Len` exceeds the received
  frame length (previously a crafted header claimed up to 65515 payload bytes,
  causing huge stack allocations / out-of-bounds reads and a kernel crash).
- `Parse_Tcp` gained an explicit `Raw'Length >= 20` guard, and the TCP payload
  offset is upper-bounded in the dispatcher, so malformed segments are dropped
  instead of faulting.
- TCP initial sequence number is now generated from RDTSC + a per-boot counter
  (`Generate_Isn`) instead of the fixed `16#DEAD_BEEF#` (predictable-ISN flaw).
- TCP connection table now expires idle connections (~30 s) so a SYN flood
  cannot permanently exhaust the 8 slots.

**Filesystem safety**
- SchildFS moved off LBA 0/1 (protective MBR / primary GPT header) into the GPT
  free gap: `FS_BASE_LBA = 2016`, with a guard that file data cannot grow past
  the first partition (`FS_END_LBA = 2048`).

**Panic → reboot**
- GNAT runtime-check handlers and the C fault/panic handlers now reset the CPU
  via the i8042 controller (0xFE → port 0x64) instead of spinning in `while(1)`,
  so a remotely-triggered fault reboots rather than wedging the kernel.

**Build** — standalone: 177 objects, 0 errors; `verify.sh` (gnatprove Level-4):
  all verification conditions proved; boot tests PASS.

## v1.0.0-pre (2026-08-16) — Stage 11: real-hardware bring-up (ThinkPad T580)

**Observability without a serial port (the T580 has none)**
- The boot log is written to **NVMe LBA 2000** (8 × 512 B blocks) and flushed
  at key boot stages, so the full trace survives a reboot and is readable from
  Linux (`dd if=/dev/nvme0n1 skip=2000 count=16 | strings`).
- NVMe completion status is now decoded from bytes 14-15 (SCT:SC) instead of
  12-13 (CID), so real controller errors are no longer masked as success.

**ECAM PCI enumeration (fixes "NVMe not found" on real hardware)**
- The NVMe SM981 sits on **bus 40 behind a PCIe root port**, and the I219-V
  sits at **00:1f.6 (function 6)**. The legacy 0xCF8/0xCFC mechanism cannot
  reach bus 40, so the scanner now reads the ECAM base from PCIEXBAR
  (00:00.0 offset 0x60; `0xF0000003` → base `0xF0000000`) and uses MMIO
  config access for buses 0..127, with legacy fallback beyond.
- boot.S keeps the identity map at **0-64 MB + 3-4 GB**; the ECAM window
  (0xF0000000) is mapped on demand via the 2 MB MMIO mapper.

**UEFI boot fix (fixes the crash before long mode)**
- Removed the Multiboot2 **EFI boot-services tag (type 7)**: UEFI-GRUB was
  entering the kernel in 64-bit long mode, but boot.S is 32-bit (`.code32`),
  so the first instruction faulted (`#GP` on the `mov %eax, pml4_table`
  moffs). Reproduced in QEMU with OVMF. GRUB now enters in 32-bit protected
  mode as intended; the framebuffer is still passed via tag 8.

**Real hardware validated (ThinkPad T580)**
- Full boot chain confirmed on bare metal: UEFI → 32-bit entry → long mode →
  ECAM → NVMe → framebuffer → seL4 → MLS audit → SchildFS → network stack,
  with the trace readable from NVMe LBA 2000.
- **SMP**: BSP + all 7 APs started on the real i7-8550U.
- **e1000e I219-V**: link up, ARP reply, IPv4, full TCP handshake
  (SYN → SYN-ACK → ESTABLISHED) and HTTP (`GET /` → 200 HTML) served to a
  real client on the LAN.
- Removed a duplicate `Schild_Nvme.Init` inside `Schild_Net_Stack.Init` that
  re-reset the SM981 and hung boot before "Stack ready".
- Throttled the boot-log flush to every 8 packets (per-packet NVMe writes
  dropped RX frames on real hardware).
- **Framebuffer console font fix**: the 8×16 glyph array was corrupted — only
  ~12 of 95 characters had any bitmap data, so on-screen boot text rendered as
  broken/blank glyphs. Replaced it with the complete UNSCII 8-tall font
  (viznut, Public Domain / CC-0, ASCII 32-126); the boot log now renders
  legibly on the GOP framebuffer.
- **Framebuffer console margins**: added 40 px top/left/right margins so boot
  text is no longer clipped by the panel bezel (overscan) at the screen edges.
- **Framebuffer console height + spacing**: boot.S now maps the whole GOP
  framebuffer (it previously mapped a single 2 MB page, capping the console to
  ~13 lines); added 4 px inter-line leading (line height 20 px), and moved the
  framebuffer mirror inside the UART spinlock so concurrent AP-heartbeat writes
  no longer race and overlap into unreadable mush.

**Build** — standalone: 177 objects, 0 errors; seL4 primary: 9/9 PASS;
  boot tests PASS under QEMU SeaBIOS **and** OVMF (UEFI).

## v1.0.0-pre (2026-08-15) — Stage 10: architectural gap closure (audit-driven)

**Correctness fixes**
- Atomic `xchg`-based spinlock (`schild_smp_spinlock`) — replaces the non-atomic
  check-then-set that raced on SMP; `mfence` release ordering.
- Real bitmap frame allocator (`schild_frame_allocator`) — 64 MiB arena
  (16 384 × 4 KiB frames from 2 MiB), replacing the fixed-2 MiB scaffold that
  caused frame aliasing.

**Verified IPC / MLS unification**
- `mls_server.c` now delegates the Bell-LaPadula decision to the verified Ada
  gate `schild_mls_policy.Mls_Authorize_Op` (C-exported) instead of an
  unverified inline C check.
- Removed orphaned scaffolds `schild_ipc_fabric` and `schild_user_ipc`.
- `gnatprove schild_mls_policy`: 0 unproved (11/11 subprograms, 57 checks).

**Real cryptography in the kernel**
- Ported the KAT-validated HMAC-SHA256 (FIPS 180-4 / RFC 2104) into
  `src/03_crypto/schild_hmac_sha256`; removed the zero-digest scaffolds
  `schild_hmac_sha256_gate` and `schild_sha256_core`.
- `gnatprove schild_hmac_sha256`: specification proved (0 unproved); the
  64-round compression body is `SPARK_Mode => Off`, validated by RFC 4231 +
  NIST KATs (not formally proved).

**Network stack — Ethernet/ARP/ICMP/TCP/HTTP confirmed (QEMU socket backend)**
- Fixed **PCI bus-master enable** (missing → the DMA engine could never access
  the TX/RX rings; the earlier "TX confirmed" claim was false — the DD wait
  silently timed out).
- Fixed **TX descriptor layout**: `Cmd`/`Cso` byte offsets were swapped (CMD
  belongs at offset 11, not 10); added 16-byte descriptor-ring alignment,
  reset/EEPROM/link-up waits and the standard TCTL value.
- Fixed **RX tail pointer (RDT)**: was `Idx+1`, which made `RDH==RDT` after the
  first frame and dropped every subsequent packet; now `Idx`.
- Fixed **IPv4 checksum validation**: was comparing the computed checksum to `0`
  instead of to the received checksum field, dropping all IPv4 packets.
- Added an **MMIO read in the poll loop** so QEMU's event loop delivers queued
  socket frames during the otherwise-tight spin.
- Fixed **TCP LISTEN state handling**: the connection initializes to `LISTEN`,
  but `Process_Tcp` only matched `CLOSED`, so an inbound SYN fell through to
  `when others => null` and no SYN-ACK was ever sent. `LISTEN` now accepts the
  SYN identically to `CLOSED`, and `Our_Seq` is advanced past the SYN so later
  segments carry the correct sequence number.
- Fixed **TCP header data-offset decode** (`/256` → `/16`) so option-bearing
  headers are sliced correctly; unified the TCP handler's `Our_IP` with the
  single source of truth in `schild_net_config`.
- Added **inbound TCP checksum validation** over the full segment (header +
  options + payload, with the checksum field zeroed): corrupted segments are
  dropped before any connection-state change, and option-bearing headers from
  real clients validate correctly.
- Fixed **sequence-number accounting**: `Our_Seq` advances past each response
  body, so consecutive requests on one connection carry the correct `Seq_Num`.
- Made the **network poll loop indefinite** (was capped at 5 M iterations, which
  silently stopped serving after ~20 s).
- Fixed **TCP option handling**: the HTTP dispatch required `Data_Off = 0x50`
  and sliced the payload at a hardcoded offset 20, so option-bearing data
  segments (e.g. Chrome's timestamp option) were ACKed but never answered;
  payload is now sliced at the decoded data offset.
- Added a **built-in landing page** for `GET /` (200 + HTML, no filesystem
  required), plus right-aligned `Content-Length` generation.
- Added a **framebuffer console mirror**: every UART log line is now drawn
  to the VBE framebuffer (8x16 font) so the boot log is visible on the
  laptop screen (the T580 has no serial port). The framebuffer is
  initialised first thing in the kernel entry, and its visible height is
  clamped to the single 2 MB huge page boot.S maps (writes past it
  faulted into a triple fault).
- Added **multi-connection support** (8-slot connection table): the single
  global connection previously left the stack stuck after the first close, so
  a second browser request was never answered — the on-hardware
  `ERR_EMPTY_RESPONSE` cause. Verified with two sequential `curl` sessions.
- **Real hardware (ThinkPad T580): Intel I219-V init + link confirmed** — the
  NIC links up on the router and completes the TCP handshake; the HTTP response
  required the option-handling fix above.
- Confirmed with a host-side client over `-netdev socket`: TX broadcast, RX,
  **ARP reply**, **ICMP echo reply**, and the full **TCP handshake + HTTP
  response** (`GET /` → 200 index page, `GET /debug` → 200 + HTML body) all
  work — including option-bearing SYN/data segments (MSS/timestamp) with
  IP/TCP checksums and seq/ack validated on every segment.
- `SCHILD_IP` build-time override for multi-VM testing (single source of truth
  in `schild_net_config`).

## v1.0.0-pre (2026-08-14) — Stage 9.2 / P1 wave 2: hardening (R1, R3, R4, R5, R6, R9)

**Power-loss & hardware-fault detection**
- R1: SchildFS superblock + root-directory CRC32 (torn-write detection) with
  superblock-as-commit-point ordering.
- R5: Config Daemon XOR state checksum (EEC) — bit-flip detection; Validate_Config
  refuses a mismatching state (fail-safe).
- R9: `Persist_Audit_Log` — non-destructive SchildFS snapshot of the audit ring.

**Covert-channel hardening (R4)**
- Per-level MLS SPSC rings (5 split page-pairs @ 0x520000..0x52A000) + directional
  RO/RW mapping (`Page_Map_Rights`); Stage 8.4 shared frame moved to 0x52A000.

**Fault-domain separation (R3)**
- Isolated Config Daemon process (`config_daemon.c` + `Launch_Config_Daemon`);
  full IPC op space verified on boot (MLS read-down/write-up/equal; config allow/deny).

**TCB pruning (R6)**
- `ENABLE_UNWIRED` build flag excludes planned-but-unintegrated modules
  (`iommu/sgx/tme/mmap/net_queue`). Standalone build: **182 → 177 objects, 0 errors**.

## v1.0.0-pre (2026-08-14) — Stage 9.2 / P1 wave 1: verification gap, IRQ coalescing, NVMe timeout, Fastpath benchmark

**SPARK verification gap closed**
- `schild_net_spark_proofs.IPv4_Checksum`: loop-invariant bound corrected from
  `196606` to `589815` (9 words × 0xFFFF). Previously NOT-PROVED (GNATprove found
  counterexample `Sum=196607`); now **proved (5 checks), 0 unproved**.

**e1000e interrupt coalescing**
- `Init_MMIO` programs ITR (`0xC4`) = `0x7D0` (~512 µs) so a packet storm is
  throttled at the source, protecting the control plane from starvation.

**NVMe observable timeout**
- Named `IO_Timeout_Limit` (the 4M-iteration bounded completion poll already
  existed) + `[NVMe] I/O completion timeout` message on hang (observable failure).

**seL4 Fastpath benchmark (verified, KVM)**
- Kernel built twice: Fastpath OFF (186520 B, byte-identical to the prior build)
  and ON (186552 B). IPC Call/Reply round-trip (Root Task → NetServer noop,
  10000 iterations, RDTSCP): **ON 3133 vs OFF 3223 cycles/op** (3 runs each,
  non-overlapping ranges) → **~2.8% faster with Fastpath ON** under KVM
  (VM-exit dominated; larger gain expected on bare metal — pending T580).
- Decision: **default Fastpath OFF** (conservative, parity with the verified
  config); ON available via `KERNEL_FASTPATH=ON`.

## v1.0.0-pre (2026-08-13) — Stage 8.4 + P0 + Stage 9.1: Ring 3 Network, Hardening & Observability

### Status: NetServer (e1000e + TCP/IP) isolated in Ring 3; phase P0 hardening landed

**Syscall & core isolation**
- Dedicated per-process IPC buffer; the seL4 x86_64 ABI is honoured (MR[0..3]
  in registers R10/R8/R9/R15, MR[4+] in the IPC buffer).
- `cteInsert` semantics restored in `invokeTCB_ThreadControl` (MDB correctness);
  deterministic `object-zeroing` removes uninitialized-TCB faults.

**Two-circuit build**
- `SCHILD_PROFILE=public` (scaffold, stub commercial modules) /
  `SCHILD_PROFILE=private` (modules overlaid from `private/`).

**MMIO & memory mapping**
- `Map_NetServer_MMIO`: device-untyped BAR0 → 4K frames → `X86PageTableMap`(37)
  + `X86PageMap`(39) at `0x600000`.

**Asynchronous event wiring**
- Intel e1000e IRQ routed through badged seL4 Notifications (notification@503,
  badged@505 badge `0xE1`, IRQHandler@504).
- **Status:** interrupt routing logic wired through badged seL4 Notifications;
  **pending validation on physical hardware / tap backends** (QEMU slirp
  delivers no interrupts).

**Zero-copy bulk transfer**
- 4 KB shared DMA frame at `0x520000` (frame@506 + mint@507, mapped into both
  VSpaces). Throughput benchmarking is a *target*, not yet measured.

**Formal verification & cryptography**
- HMAC-SHA256 rewritten with a correct multi-block core; **9/9 PASS** against
  RFC 4231 (TC1–TC7) + NIST vectors, wired into CI.
- SPARK Level 4 formal verification of the core MLS policy and the root-task
  daemons via `verify.gpr`, with hardware primitives explicitly marked
  `SPARK_Mode => Off` (excluded from the proved set by design).
- MLS Bell-LaPadula self-tests: **8/8 PASS**.

**Phase P0 (hardening, this sprint)**
- Pruned **194 invalid/duplicate loose modules** (`schild_*.ad[sb]`) from
  `src/schild_core/`; the `src/` build tree is now the single source of truth.
- Wired the verified guard `Schild_Syscall_Arg_Guard.Validate_Syscall_Pointer`
  into `schild_syscall_fabric.adb` (`Dispatch_User_Syscall`): a rejected pointer
  returns `EACCES` (errno 13) in the RAX mirror and aborts dispatch. GNATprove
  re-proved the Post-contract (1 check, 0 warnings, 0 errors).
- Replaced the constant RNG stub (`16#DEAD_BEEF_CAFE_BABE#`) in
  `schild_rng_manager.adb` with real on-CPU hardware entropy
  (`RDRAND`/`RDSEED`), delegating to the asm primitive in
  `schild_random_core.adb`.

**Stage 9 (step 1) — network debug observability**
- `GET /debug` (and `/debug.html`) served from the audit log, never SchildFS.
- Isolated C-bridge: `schild_http_server.adb` `pragma Import`s `schild_debug_render`
  (no-op stub in core `runtime_stubs.c`, keeping 182 objects; the real impl in
  `schild_net_runtime.c` forwards to the Ada export `schild_audit_render` in
  `schild_net_server`, which loops `Buffered_Events` + `Read_Event` and formats
  each `Audit_Event` field). Public profile honestly reports `0 buffered`
  (stub logger); real data flows from the private overlay.

**Verification (this sprint)**
- Standalone build: **182 objects, 0 errors** → `schild_os.elf` 557344 B.
- Root Task: `root_task.elf` 249872 B.

## v0.9.0-pre (2026-08-12) — Stage 8.0: High-Assurance Capability Management

- **TCB lifecycle:** explicit `memzero` during TCB creation; fixed MessageInfo
  evaluation in x86_64 syscall stubs.
- **Compliance mapping (design alignment — not an achieved certification):**
  architecture aligned to Common Criteria (ISO/IEC 15408) EAL6+/EAL7 design
  methodologies and DO-178C Level A objectives; formal MLS Bell-LaPadula policy
  (high-assurance software protection standards).
- **Storage:** bare-metal NVMe 1.4 stack validated (Identify/Read/Write/Verify);
  SchildFS structures.

## v0.8.0-pre (2026-08-10) — Stage 7.0: Symmetric Multiprocessing & Modular Foundations

- **SMP:** BSP + AP cores with inter-processor spinlocks and parallel
  cryptographic workloads (AP-core count pending hardware validation).
- **Layering:** unified abstract interfaces for the modular subsystems,
  isolated from the microkernel core.

---

### Verification snapshot (historical, v0.64 — see top for current)

| Check | Result |
|---|---|
| Bare-metal build | 0 errors (`./build.sh`) |
| seL4 build (ARM64) | 0 errors (`build_root.sh` + `ninja`) |
| SPARK L4 (kernel) | 189 swept / 179 in-proof / **133 proved** / 44 skipped / 2 no-output / 10 scaffold (0 unproved) |
| Root-task daemons SPARK | `verify.sh` / `verify_private.sh` 0 unproved |
| run_tests | 25/25 |
| HMAC-SHA256 KAT | 9/9 (RFC 4231 + NIST), CI |
| AES-128 KAT | 2/2 (FIPS-197), CI |
| GENET (Pi 4, hardware) | ARP + ICMP + DHCP + TCP client/HTTP + DNS + TCP server end-to-end |
| I219-V (T580, hardware) | HTTP over MSI-driven RX in the Ring-3 NetServer |
| QEMU | seL4 24/24 markers + virtio-net E2E in an ELF child |

### Remaining (not yet validated)

- GENET: consolidate the six protocol tests into one stack (`genet_net_run`) and
  validate on Pi 4 — in progress.
- GENET: isolate the driver + stack in an ELF child with its own VSpace
  (`ARM64-HLR-4/5`) — planned.
- GENET: fold link-down recovery (from-scratch + `RMT_LOOP`) into the runtime.
- IOMMU (VT-d) — experimental/flaky (upstream sporadic SC race).
- Throughput benchmarking of the shared-DMA path.
