# Schild TCB — Security model

> **Обновлено 2026-12-25:** статусные маркеры приведены в соответствие с текущим кодом;
> каноничные утверждения — в [`ASSURANCE.md`](ASSURANCE.md) и [`ROADMAP.md`](ROADMAP.md).

## 🔒 Security audit (2026-08-11) — all 12 vulnerabilities fixed

| ID | Status | Category | Description |
|----|--------|-----------|----------|
| C1 | ✅ | Crit. | One untyped for 2 objects → 4 separate caps |
| C2 | ✅ | Crit. | `$-1` instead of `$-3` for IPC → `schild_sel4_send_ipc` |
| C3 | ✅ | Crit. | MLS/Config fault handlers were Notification 199/526 → fixed to endpoint (4f87475) |
| H1 | ✅ | High | MR from registers → read from IPC buffer |
| H2 | ✅ | High | Spurious error checks → removed |
| H3 | ✅ | High | .bss collision → flag before stack |
| H4 | ✅ | Med. | Duplicate BI_Access → removed |
| B1 | ✅ | Med. | endpoint=0 → guard + 0xFF marker |
| B2 | ✅ | Med. | Shift_Left overflow → guard < 64 |
| B3 | ✅ | Med. | R11 convention → documented |
| B5 | ✅ | Med. | rt_panic without output → `!` in UART |
| S1 | ✅ | Info | No TCBWriteRegisters → implemented |

## MLS Policy Daemon (Stage 7.2 — SPARK_Mode => On)

Formal verification of Bell-LaPadula in a dedicated SPARK package:
- `Schild_MLS_Policy`: 4 rules with postconditions
- `Schild_Audit_Logger`: ring buffer with severity filter
- 4 new tests (T5-T8) — all pass in QEMU

## Stage 7.3: CSpace Corruption (TCBSetSpace)

**Vulnerability found:** `TCBSetSpace` (label=10) creates a
derived CNode cap with a CNodePtr in **user-space**
(0x7FC00FFD0000) instead of kernel-space (0xFFFFFF80...).

Any subsequent `lookupCapAndSlot` → General Protection Fault.
**Solution:** avoid TCBSetSpace; use direct extra caps.

## MLS (Mandatory Labeling Security)

Bell-LaPadula model with formal SPARK contracts.

### Security levels

| Level | Index | Example processes |
|---------|--------|-------------------|
| **Public** | 1 | Static server, public APIs |
| **Internal** | 2 | HTTP gateway, media server |
| **Confidential** | 3 | Firewall, TLS terminator, DB proxy |
| **Secret** | 4 | Crypto engine, KDF service |
| **Top_Secret** | 5 | Root Task, Audit logger |

> **Bare-metal vs seL4 levels.** The standalone bare-metal kernel uses a
> *different* 4-level scheme — Public, Restricted, Confidential, Secret — with
> no `Top_Secret` and level 2 named `Restricted` (not `Internal`). The seL4
> layer (this table) uses 5 levels (Public..Top_Secret). The two schemes live
> in different images (standalone vs seL4) with no shared runtime seam, so the
> divergence does not break the proven SPARK engine of the standalone kernel;
> cross-references are kept in both `schild_mls_core_engine.ads` (4-level) and
> `schild_config_daemon.ads` (5-level).

### Rules (formally proven)

| Rule | SPARK | Description |
|---------|-------|----------|
| **No Read Up** | ✅ Level 4 | A process reads only ≤ its level |
| **No Write Down** | ✅ Level 4 | A process writes only ≥ its level |
| **Strict IPC** | ✅ Level 4 | IPC only between equal levels |
| **No Control Up** | ✅ QEMU | Only a higher/equal level may terminate |

### Server roles (14)

```
Root_Task(5) → Init_Manager(4) → Crypto_Engine(4) → KDF_Service(4)
                                 → Audit_Logger(5)
                                 → Net_Firewall(3) → Net_Filter(3)
                                 → TLS_Terminator(3)
                                 → HTTP_Gateway(2) → Media_Server(2)
                                 → User_Worker(2)
                                 → DB_Proxy(3) → DB_Engine(4)
                                 → Static_Server(1)
```

## SPARK verification

| Module | Level | Result |
|--------|-------|--------|
| Schild_Mls_Policy | Level 4 | Bell-LaPadula: 11/11 subprograms, 0 unproved |
| Schild_Config_Daemon | Level 4 | Validate_Config/Commit/Rollback — proved |
| Schild_Audit_Logger | Level 4 | Initialize/Log_Event/Read_Event — proved |
| Schild_Boot_Manager | Level 4 | 21 подпрограмм (A/B failover, health-gated commit, Load/Save + byte-упаковка) — proved |
| Schild_HM_Model | Level 4 | partition lifecycle: Launch (one-shot) + Evaluate (escalation) — proved |
| Schild_Launch_Model | Level 4 | Launch-последовательности MLS/NetServer/Config — proved |
| Schild_Watchdog | Level 4 | 5 подпрограмм (Initialize/Kick/Tick/Expired) — proved |
| Schild_Root_Task | Level 4 | 76 checks — proved |

`verify.gpr` (run by `scripts/verify.sh`) proves these **8** root-task units
(root task + 7 library/model units) plus `src/03_crypto` (`schild_hmac_sha256`).
Полные (private) тела трёх из них доказывает `scripts/verify_private.sh`
(`not-proved: 0`; `audit_logger`/`config_daemon`/`boot_manager`), кроме
`Persist_Audit_Log` (`Off`, I/O) и C-шимса `schild_net_runtime.c` — см.
`docs/README.md` §6. Прочие модули ядра — либо `SPARK_Mode => Off`
(HW/driver/crypto), либо вне proof-скоупа (см. `ASSURANCE.md`).

## Vulnerability audit

| CVE | Date | Vulnerabilities | Status |
|-----|------|-------------|--------|
| [CVE-2026-SCHILD-01](security/CVE-2026-SCHILD-01.md) | 2026-08-05 | 8 | ✅ Fixed |
| [CVE-2026-SCHILD-02](security/CVE-2026-SCHILD-02.md) | 2026-08-09 | 5 (5 fixed — #005 PID reuse closed in M1) | ✅ |

## Hardware countermeasures (x86_64 seL4 kernel)

Checked against the seL4 boot code (`src/arch/x86/kernel/boot.c`) for the kernel
built by `scripts/build_sel4_kernel.sh` (`X64_verified.cmake`, `CONFIG_PRINTING=1`):

| Control | State | Why |
|---------|-------|-----|
| CR0.WP (write-protect) | ✅ ON | enabled unconditionally |
| SMEP (supervisor-mode exec protection) | ✅ ON | `CONFIG_DANGEROUS_CODE_INJECTION` off |
| SMAP (supervisor-mode access protection) | ✅ ON | `seL4-smap.patch`: enabled with `CONFIG_PRINTING`; stack trace reads via kernel window |
| IBRS (Spectre v2) | ✅ attempted | `init_ibrs()` at boot |
| VT-x | ❌ OFF | verified-config default (`CONFIG_VTX` disabled) |

**SMAP enabled (2026-10-04):** `patches/seL4-smap.patch` enables SMAP even with
`CONFIG_PRINTING=1`. The upstream comment claimed the user stack trace reads user
memory (which SMAP would fault); in fact `Arch_userStackTrace` reads via
`readWordFromVSpace → paddr_to_pptr` (the supervisor-mapped kernel window), so
SMAP is safe. SMEP and CR0.WP also remain active.

## Audit v0.5.0-pre (session 2026-08-09)

### QEMU tests
```
[E1000E] Scanning PCI...
[PCI] Device found
[E1000E] Device found, MMIO mapped
[E1000E] Ring addr programmed
[E1000E] Init OK
[E1000E] TX test frame sent
[INTR] IDT loaded, interrupts initialized
[AUDIT] Test1 Root: PASS
[AUDIT] Test2 SameLevel: PASS
[AUDIT] Test3 CrossLevel: PASS
[AUDIT] Test4 Terminate: PASS
[AUDIT] Test4 Reap: PASS
[AUDIT] Test5 MLS Terminate: PASS
[LOGIC] Preemptive scheduler ready (PIT 100Hz)
[LOGIC] Entering kernel loop (busy-wait)...
```

### Security status

> **Historical snapshot (2026-08-09)** — актуальный статус выше в таблицах
> (`verify.gpr` доказывает 8 proof units (1 daemon + 7 библиотек/моделей); CVE-2026-SCHILD-02 = 5 fixed).

- ✅ MLS Bell-LaPadula: 8/8 tests
- ✅ SPARK Level 4 (verify.gpr): MLS policy + 3 daemons, 0 unproved
- ✅ CVE-2026-SCHILD-01: 8 fixed
- ✅ CVE-2026-SCHILD-02: 5 fixed
- ✅ Scheduler: honest PIT timer (100 Hz, IRQ0) + sti/hlt idle (no busy-wait)
