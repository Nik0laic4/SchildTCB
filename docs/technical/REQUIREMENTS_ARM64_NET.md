# Schild TCB — Требования и трассируемость: ARM64 net-модуль (пилот)

**Version:** v1.1 | **Date:** 2026-11-30
**Scope:** `src/schild_core/arm64/ada/` — seL4 AArch64 + virtio-net (QEMU) + **GENET (Pi 4)** + изоляция + валидация.
**Цель:** пилот формата «требование → дизайн → код → тест» как шаг к DO-178C / DO-333 /
Common Criteria (см. `DEVELOPMENT_VECTORS.md`).
**Связанные:** `ROADMAP.md` (§6), `ARM64_VIRTIO_NET.md`.

> Каждое требование механически проверяемо (маркер в UART-выводе QEMU, в сборке или в
> харнессе). Никаких «агрегатных» утверждений без per-component проверки.

---

## 1. Схема идентификаторов

| Префикс | Уровень |
|---|---|
| `ARM64-SYS-` | системное требование (направление целиком) |
| `ARM64-HLR-` | software high-level requirement (что делает софт) |
| `ARM64-LLR-` | software low-level requirement (производное, близко к коду) |

---

## 2. Системные требования (SYS)

| ID | Требование | Верификация |
|---|---|---|
| `ARM64-SYS-1` | Полный цикл seL4 AArch64: elfloader → ядро → root task → вывод по UART | маркер `==== Schild TCB: Ada/SPARK seL4 root task (AArch64) ====` |
| `ARM64-SYS-2` | virtio-net драйвер + полный протокольный стек работают под seL4 | маркер `virtio-net: OK (own VSpace + ELF child)` |
| `ARM64-SYS-3` | Сетевой драйвер + протокол выполняются в изолированном child-процессе с отдельным VSpace | тот же маркер + `[irq] N` |
| `ARM64-SYS-4` | Валидация повторяема и детерминирована (без SLIRP-зависимостей) | `[harness] PASS`, `[dns] 1.2.3.4` (фиксированный IP) |

---

## 3. High-level требования (HLR)

| ID | Требование |
|---|---|
| `ARM64-HLR-1` | Root task стартует на AArch64, печатает через `seL4_SysDebugPutChar` и завершает тест корректно |
| `ARM64-HLR-2` | virtio-mmio устройство обнаруживается, маппится, читается MAC |
| `ARM64-HLR-3` | Протокольный стек: ARP → ICMP echo → DHCP → TCP-клиент/HTTP → TCP-сервер → DNS |
| `ARM64-HLR-4` | IRQ-путь драйвера выполняется в child-домене со своим CSpace (уведомления + waiter-тред) |
| `ARM64-HLR-5` | Полная process-изоляция: net-драйвер + протокол в ELF-child с отдельным VSpace |
| `ARM64-HLR-6` | Принятые TCP-данные подтверждаются ACK (нет ретрансмитного шума) |
| `ARM64-HLR-7` | Валидация автоматизирована: сборка → inject → QEMU → проверка маркера, exit 0/1 |

---

## 4. Low-level требования (LLR)

| ID | Требование |
|---|---|
| `ARM64-LLR-2.1` | MMIO маппится через `UntypedRetype` (2 MiB large page) + `ARMPageMap` в VSpace |
| `ARM64-LLR-3.1` | Split-virtqueue: RX-пул буферов + ротация TX, рециклинг через used-ring по `id` |
| `ARM64-LLR-4.1` | IRQ: `IRQControl_Get` → badged Notification → waiter-TCB (`seL4_Wait`) → `IRQHandler_Ack` → signal |
| `ARM64-LLR-5.1` | Создание VSpace: retype `VSpaceObject` + `ARMASIDControlMakePool` + `ARMASIDPoolAssign` |
| `ARM64-LLR-5.2` | Иерархия page table (L2/L1/L0) + загрузка `PT_LOAD` (код RX / данные RW+NX) |
| `ARM64-LLR-5.3` | Child CSpace: self CNode + RAM untyped + IRQ handler + VSpace + result ntfn (badge 42) |
| `ARM64-LLR-6.1` | Pure-ACK сегмент (флаги `ACK`, `ack = seq + len`) после принятых данных |

---

## 5. Матрица трассировки

| ID | Дизайн (файл) | Код (функция) | Тест (маркер) |
|---|---|---|---|
| `ARM64-SYS-1` / `HLR-1` | `root_start.S`, `sel4_stubs.c`, `schild_arm_root_task.adb` | `_sel4_start` → `_ada_schild_arm_root_task`; `schild_sel4_debug_putchar` | `==== Schild TCB ... ====`, `Hello from Ada (seL4 AArch64 root task)!` |
| `ARM64-HLR-1` | `build_root.sh` | `_ada_schild_arm_root_task`, `schild_sel4_debug_putchar` | сборка: `svc #0` present, `_sel4_start` present, Ada entry present |
| `ARM64-HLR-2` | `sel4_mmio.c` | `schild_map_mmio`, `schild_virtio_mac` | `virtio-net MAC = 52:54:00:12:34:56` |
| `ARM64-LLR-2.1` | `sel4_mmio.c` | `retype_large_page`, `map_page` | (покрывается `HLR-2`) |
| `ARM64-HLR-3` | `net_test.c` | `build_arp_request`, `build_tcp_frame`, `parse_tcp`, `build_dhcp_frame`, `parse_dhcp_offer`, `build_dns_frame`, `parse_dns_reply`, `schild_virtio_net_run_test` | `[body] SchildTCB-body`, `[dns] 1.2.3.4` |
| `ARM64-LLR-3.1` | `sel4_mmio.c` | `setup_queue`, `rx_post`, `rx_poll`, `rx_frame`, `virtio_net_tx_send` | (покрывается `HLR-3`) |
| `ARM64-HLR-4` | `sel4_mmio.c` | `virtio_net_init_irq`, `irq_waiter`, `irq_poll` | `[irq] N` |
| `ARM64-LLR-4.1` | `sel4_mmio.c` | `sel4_irq_control_get`, `sel4_irq_handler_set_ntfn`, `sel4_irq_handler_ack`, `sel4_wait` | (покрывается `HLR-4`) |
| `ARM64-HLR-5` | `sel4_mmio.c`, `child_start.S`, `child_linker.ld` | `vspace_new`, `map_page_table`, `elf_load_segment`, `schild_net_elf_child_test`, `schild_net_elf_child_main` | `virtio-net: OK (own VSpace + ELF child)` |
| `ARM64-LLR-5.1..5.3` | `sel4_mmio.c` | `vspace_new`, `map_page_table`, `map_frame`, `sel4_cnode_mint`, `sel4_tcb_configure` | (покрывается `HLR-5`) |
| `ARM64-HLR-6` | `net_test.c` | (ACK после HTTP-ответа) | `[ack]` |
| `ARM64-LLR-6.1` | `net_test.c` | `build_tcp_frame` (флаги `0x10`, `ack = seq2 + pl2`) | `[ack]` |
| `ARM64-HLR-7` | `run_net_test.py`, `net_peer.py` | `run_net_test.py` (build→inject→QEMU→poll), `net_peer.py` (ARP/ICMP/DHCP/TCP/DNS) | `[harness] PASS: virtio-net E2E in an ELF child (own VSpace)` |

---

## 6. GENET (Pi 4, BCM2711) — расширение трассируемости

**Tier:** драйвер/стек — **Tier B** (isolated periphery; контейнмент — единственный backstop
по `THREAT_MODEL` §7-T8). Протокольные парсеры/билдеры — кандидаты в Tier A (пункт 5 дорожной
карты `ROADMAP` §6).

### 6.1 Системные требования

| ID | Требование | Верификация (маркер) |
|---|---|---|
| `GENET-SYS-1` | GENET-драйвер (BCM2711) + полный стек работают под seL4 на Pi 4 | `genet net: full stack OK` |
| `GENET-SYS-2` | Драйвер + стек изолированы в ELF-child со своим VSpace | `genet child: OK (own VSpace)` |
| `GENET-SYS-3` | Образ грузится без ручного `tftp`/`go` (автозагрузка) | `with script` → TFTP → `## Starting application` |
| `GENET-SYS-4` | RX по прерыванию (не busy-poll) в root и в child | `genet net: full stack OK` + `genet child: OK` (без `Undelivered IRQ`) |

### 6.2 High-level требования

| ID | Требование | Статус |
|---|---|---|
| `GENET-HLR-1` | Драйвер: MMIO-мап + PHY-takeover + TX/RX + ARP/ICMP | Closed |
| `GENET-HLR-2` | Консолидированный стек одним init (`genet_net_run`: ARP→DHCP→TCP/HTTP→DNS) | Closed |
| `GENET-HLR-3` | ELF-child изоляция (свой VSpace; D/I-cache flush при загрузке ELF) | Closed |
| `GENET-HLR-4` | Аппаратный таймер `udelay` (`CNTPCT_EL0`/`CNTFRQ_EL0`, `KernelArmExportPCNTUser=ON`) | Closed |
| `GENET-HLR-5` | Автозагрузка (U-Boot `BOOTMETH_SCRIPT` + `boot.scr.uimg`) | Closed |
| `GENET-HLR-6` | IRQ-driven RX (GIC SPI 157 → seL4 IRQ 189 → notification → waiter) в root и child | Closed |
| `GENET-HLR-7` | Таймер IRQ (`CNTP_TVAL/CTL` + PPI 30 → seL4 IRQ 30 → ntfn → waiter) + `udelay`-sleep + deadline (`GENET-LLR-7.2`) | Partial |
| `GENET-HLR-8` | DMA cache-coherency: DMA-фрейм Normal cacheable (WB-WA) + `dc civac` вокруг RX/TX (не Device/uncached) | Closed |
| `GENET-HLR-9` | SMP на 4 ядра (KernelArmSMP=ON, KernelNumNodes=4): root-task и child работают под SMP (сдвиг меток сисколлов учтён) | Closed |
| `GENET-HLR-10` | SPARK-верификация протокольных парсеров (ARP/IPv4/UDP/DHCP/DNS/TCP): memory-safety (no-OOB) доказана, подъём в Tier A (как x86_64 `T1`) | Closed |
| `GENET-HLR-11` | Обмен папкой (folder exchange), Phase 1: клиент качает tar с HTTP-сервера по мульти-сегментному TCP (ACK на каждый payload-сегмент, стоп на FIN) | Closed |
| `GENET-HLR-12` | Обмен папкой (folder exchange), Phase 2: Pi отдаёт скачанный tar назад по пассивному HTTP/1.0 (порт 8080): ARP who-has reply, SYN/SYN-ACK, парсинг GET, поштучная отдача тела (1400-байтные сегменты + FIN, close-delimited). Буфер 22 МиБ в VSpace child (11×2 МиБ large pages) | Closed |
| `GENET-HLR-13` | Обмен папкой (folder exchange), Phase 3: SHA-256 отданного tar через `Schild_HMAC_SHA256.SHA256` (KAT-валидирован), печать дайджеста для сверки с host `sha256sum` | Closed |
| `GENET-HLR-14` | SPARK-верификация контрольных сумм: RFC 1071 internet checksum (IPv4 header + общий с нечётным хвостом) и byte-примитивы U16/U32 — one's-complement сумма + fold + KAT-оракул (Phase 1–2 + P1) | Closed |

### 6.3 Low-level требования

| ID | Требование | Статус |
|---|---|---|
| `GENET-LLR-1.1` | MMIO 16×4 KiB (0xfd580000→0x500000) + DMA 2 MiB; PHY-takeover без reset | Closed |
| `GENET-LLR-3.1` | Child-spawn: VSpace + page tables + ELF-segments + I/D-cache flush после копии страницы | Closed |
| `GENET-LLR-4.1` | `KernelArmExportPCNTUser=ON` (`cntkctl_el1.EL0PCTEN`) — НЕ через `head.S` | Closed |
| `GENET-LLR-6.1` | IRQ: `IRQControl_Get(189)` → badged ntfn → waiter (`seL4_Wait`→`IRQHandler_Ack`→`genet_irq_ack`) | Closed |
| `GENET-LLR-7.1` | `KernelArmExportPTMRUser=ON` (`cntkctl_el1.EL0PTEN`); `IRQControl_Get(30)` → ntfn → timer-waiter | Closed |
| `GENET-LLR-7.2` | RX-deadline на таймере: `genet_recv_wait` вооружает 2-секундный дедлайн; в root-`genet_net_run` прогоняется, в child-спавне дедлайн не изолирован | Partial |
| `GENET-LLR-8.1` | DMA-фрейм маппится Normal cacheable (`ARMPageMap` attr `seL4_ARM_PageCacheable`); `page_clean`/`page_invalidate` = `dc civac` + `dsb sy` по абсолютному VA; handoff-слово (PA) чистится в root до `ARMPageUnmap` и инвалидируется в child до чтения | Closed |
| `GENET-LLR-9.1` | Под SMP ядро вставляет `TCBSetAffinity` в enum invocation-меток → все метки >14 сдвигаются на +1; `SCHILD_LABEL_SHIFT` (1 под SMP) применяется ко всем таким меткам | Closed |
| `GENET-LLR-10.1` | `schild_net_core` (SPARK On): `Parse_Ipv4`/`Parse_Arp`/`Parse_Udp`/`Parse_Dhcp_Offer`/`Parse_Dns_Reply`/`Parse_Tcp`; `Pre` на длину кадра + точные `Post` (`U16_At`/`U32_At` через `Shift_Left`); flow-проверка `not-proved: 0` + host-KAT | Closed |
| `GENET-LLR-10.2` | `schild_net_frame` (SPARK On): `Is_Broadcast`/`Is_Multicast`/`Ether_Type` — классификация MAC/кадра (EtherType big-endian через `U16_Of`), iff-Post | Closed |
| `GENET-LLR-10.3` | `schild_net_frame` (SPARK On): `CRLF_At`/`Find_Http_Body_End` — первый CRLFCRLF = конец HTTP-заголовков, sentinel `Not_Found=0`; Post «результат = первый match либо 0» | Closed |
| `GENET-LLR-10.4` | `schild_net_build` (SPARK On): `Build_Arp`/`Build_Arp_Reply`/`Build_Ipv4`/`Build_Udp` (Post ↔ `Parse_*` round-trip) + `Build_Dhcp_Discover`/`Build_Dns_Query`/`Build_Tcp_Frame` (Post по полям; у DHCP/DNS парсера встречного направления нет — KAT по байтам) | Closed |
| `GENET-LLR-10.5` | `schild_ipc_mr` (SPARK On): `MR_Window`(0..31) + `Set_MR`/`Set_Extra` (Post `W(N)=V ∧ frame`), layout `MR_BASE=1`/`EXTRA_BASE=122` — одна доказанная копия IPC-окна вместо двух C | Closed |
| `GENET-LLR-14.1` | `schild_net_checksum` (SPARK On): ghost-суммы `Raw_Sum_Spec`/`Inet_Sum_Spec`/`Pseudo_Sum_Spec`, `Fold` (двойная свёртка), `Checksum`/`Ipv4_Header_Checksum`/`Checksum_Inet`/`Checksum_Pseudo` (псевдо-заголовок TCP/UDP); KAT в `schild_net_proof_main.adb` | Closed |

### 6.4 Матрица трассировки

| ID | Дизайн | Код | Тест (маркер) |
|---|---|---|---|
| `GENET-SYS-1`/`HLR-1` | `genet.c`, `sel4_mmio.c` | `genet_init_device`, `genet_mac_setup`, `genet_send`/`genet_recv` | `genet: ARP+ICMP OK` |
| `GENET-HLR-2` | `genet.c` | `genet_net_run`, `genet_net_run_attached`, `build_*_genet`, `parse_*_genet` | `genet net: full stack OK` |
| `GENET-HLR-3` | `sel4_mmio.c`, `child_start.S` | `genet_elf_child_test`, `elf_load_segment`, `genet_child_main` | `genet child: OK (own VSpace)` |
| `GENET-LLR-3.1` | `sel4_mmio.c` | `elf_load_segment` (`dc civac` + `ic ivau` после копии) | `genet child: OK` |
| `GENET-HLR-4` | `genet.c` | `udelay` (CNTPCT/CNTFRQ) | boot + полный стек |
| `GENET-LLR-4.1` | ядро seL4 | `KernelArmExportPCNTUser=ON` | `genet net: full stack OK` |
| `GENET-HLR-5` | `boot/boot.scr.uimg`, U-Boot | `bootflow scan` → `script` → `tftp`+`go` | `with script` |
| `GENET-HLR-6` | `sel4_mmio.c`, `genet.c` | `genet_irq_setup`, `genet_irq_waiter`, `genet_recv_wait` | `genet net: full stack OK` + `genet child: OK` |
| `GENET-LLR-6.1` | `sel4_mmio.c` | `sel4_irq_control_get(189)`, `sel4_irq_handler_set_ntfn`, `genet_irq_ack` | (покрывается `HLR-6`) |
| `GENET-HLR-7` | `sel4_mmio.c`, `genet.c` | `genet_timer_irq_setup`, `genet_timer_waiter`, `genet_timer_set`/`genet_timer_ack`, `udelay`, `genet_recv_wait` | `timer: fired` → `genet timer: OK` |
| `GENET-LLR-7.1` | ядро seL4 | `KernelArmExportPTMRUser=ON`; `sel4_irq_control_get(30)` | `genet timer: OK` |
| `GENET-HLR-8` | `sel4_mmio.c`, `genet.c` | `alloc_dma_2m(…, cached)`, `map_page_cached`, `page_clean`/`page_invalidate` (`dc civac`), `genet_send`/`genet_recv` | `genet child: OK (own VSpace)` на cacheable-фрейме (v0.71, Pi 4) |
| `GENET-LLR-8.1` | `sel4_mmio.c` | `cache_maint_va_range` (`dc civac` + `dsb sy`), `map_frame(…, ATTR_CACHEABLE)` | (покрывается `HLR-8`) |
| `GENET-HLR-9` | `sel4_mmio.c`, `genet.c` | `SCHILD_LABEL_SHIFT`, `genet_net_run_attached` (skip non-matching в DHCP/TCP wait) | sel4test 145/145 (4 ядра) + `genet child: OK (own VSpace)` под SMP |
| `GENET-LLR-9.1` | `sel4_mmio.c` | `SCHILD_LABEL_SHIFT` (метки >14: ARMPageMap, IRQ*, CNodeMint, LBL_*) | (покрывается `HLR-9`) |
| `GENET-HLR-10` | `schild_net_core.ads/.adb` | `Parse_*` (6 парсеров), `U16_At`/`U32_At` | `--mode=flow` 8/8 checks proved + `schild_net_core_kat` `ALL KAT PASS` |
| `GENET-LLR-10.1` | `schild_net_core.ads` | `Pre`/`Post` контракты, `Shift_Left` (без `* 256`), без `pragma Assume` | (покрывается `HLR-10`) |
| `GENET-LLR-10.2` | `schild_net_frame.ads` | `Is_Broadcast`/`Is_Multicast`/`Ether_Type` (expression-функции + iff-Post) | proof-KAT `Is_Broadcast(Bc)`/`not Is_Multicast(Uc)`/`Ether_Type=0x0800` |
| `GENET-LLR-10.3` | `schild_net_frame.ads/.adb` | `CRLF_At`/`Find_Http_Body_End` (while-скан + инвариант «нет match до I») | proof-KAT `Find_Http_Body_End("A\r\n\r\nB",0,6)=5` + `(…,2,6)=0` |
| `GENET-LLR-10.4` | `schild_net_build.ads/.adb` | 8 билдеров: ARP/ARP-reply/IPv4/UDP (Post ↔ `Parse_*`) + DHCP/DNS (Post по полям) + TCP-frame (`Build→Parse_Tcp`) | proof-KAT round-trip + прямые assert'ы по байтам (330 checks) |
| `GENET-LLR-10.5` | `schild_ipc_mr.ads/.adb` | `MR_Window`/`Set_MR`/`Set_Extra` (Post `W(N)=V ∧ frame`) + `MR_BASE=1`/`EXTRA_BASE=122` | proof-KAT (`Set_MR` 0/31, `Set_Extra` 7/31 — frame + границы) |
| `GENET-HLR-14` | `schild_net_checksum.ads/.adb` | `Checksum_Inet`/`Checksum`/`Ipv4_Header_Checksum` + ghost-суммы + `Fold` | `prove_net.gpr` 198 checks + proof-KAT `Checksum_Inet(H,0,19)==0` |
| `GENET-LLR-14.1` | `schild_net_checksum.ads` | expression-function ghost + `Subprogram_Variant`, `Fold`, `Checksum_Pseudo` (псевдо-заголовок), без `pragma Assume` | (покрывается `HLR-14`) |
| `GENET-HLR-12` | `sel4_mmio.c`, `genet.c` | `map_tar_buffer` (11×2 МиБ large pages @0x2000000 в VSpace child), `genet_serve_tar` (пассивный HTTP/1.0 на 8080: ARP reply + SYN/SYN-ACK + GET + поштучная отдача + FIN) | `net: served 22020096 bytes in 15729 segs` + host `curl`/`cmp` — байт-в-байт |
| `GENET-HLR-13` | `schild_sha256_c.ads/.adb`, `build_root.sh`, `genet.c` | `Schild_HMAC_SHA256.SHA256` (KAT 9/9) + C-обёртка `schild_sha256` + печать `put_hex64` | `net: sha256 a46e52a4…ce6d5` == host `sha256sum` |

---

## 7. Замечания (пилот)

- Формат «требование → дизайн → код → тест» продемонстрирован на ARM64 net-модуле как
  пилот. Дальнейший шаг (по `DEVELOPMENT_VECTORS.md`): **расставить ID-комментарии в коде**
  (например, `/* ARM64-LLR-5.1: VSpace creation */`) и добавить **покрытие кода** в CI.
- Механические проверки уже существуют (маркеры + `run_net_test.py` + валидация ELF в
  `build_root.sh`); этот документ лишь связывает их с требованиями.
- **Покрытие кода (пилот)**: `build_proto_test.sh` + `proto_test.c` — host-side юнит-тест
  чистой протокольной логики `net_test.c` с `gcov` (покрывает `HLR-3`/`LLR-3.1`,
  `HLR-6`/`LLR-6.1`). Гоняется в CI (джоба `build-arm64`).
