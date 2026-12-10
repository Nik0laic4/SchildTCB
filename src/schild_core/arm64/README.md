# ARM64 (Raspberry Pi 4B) — порт

## Статус
✅ Полный цикл seL4 AArch64 работает в QEMU: **elfloader → ядро → root task → вывод по UART** (`Hello, Schild TCB (ARM64 root task)!`).

✅ **Валидирован на реальном железе Raspberry Pi 4B (bcm2711)** — SMP 4 ядра, полный сетевой стек (обновлено 2026-12-09):
```
Booting all finished, dropped to user space
==== Schild TCB: Ada/SPARK seL4 root task (AArch64) ====
Root task running under seL4 (DebugPutChar via svc #0).
net: ARP ok
net: DHCP offered IP = 192.168.4.105
net: downloaded 21012679 bytes in 40829 segs   ← HTTP GET /backup.tar (21 МБ, мульти-сегментный TCP)
net: DNS resolved = 8.47.69.1
genet child: OK (own VSpace)
virtio-net: skipped (QEMU-only)
```
- Вывод по UART — PL011 (`serial0`): `config.txt` с `dtoverlay=disable-bt` + смена в `overlay-rpi4.dts` `serial1 → serial0`.
- Загрузка: U-Boot → TFTP (`tftpboot 0x10000000 <image>` + `go 0x10000000`); автозагрузка — `GENET-HLR-5`.
- **GENET (Ethernet Pi 4)** — MMIO **`0xfd580000`** (best-match device-untyped `scb` `0xfc000000` + skip-частицы 64КБ), DMA-кольца 256 дескрипторов, RX-буферы 2 МиБ @ `0x800000`, UMAC, PHY BCM54210 (MDIO, takeover). Полный стек одним `genet_net_run_attached` в ELF-child со своим VSpace (badge 42): ARP → DHCP → TCP-клиент/HTTP (мульти-сегментная загрузка tar) → DNS. IRQ-driven RX (GIC SPI 157 → seL4 IRQ 189), аппаратный таймер, DMA Normal-cacheable + `dc civac`, SMP на 4 ядрах.
- **SPARK-парсеры доказаны (Tier A):** `schild_net_core` — `Parse_Ipv4`/`Parse_Arp`/`Parse_Udp`/`Parse_Dhcp_Offer`/`Parse_Dns_Reply`/`Parse_Tcp`; `gnatprove --level=4 0 unproved` (48 checks), memory-safety (no-OOB), host-KAT PASS. DNS честно парсит A-запись по `RDLENGTH` (QNAME → NAME → TYPE/CLASS/TTL → RDATA), а не «последние 4 байта».
- **virtio-net** — QEMU-only; на Pi 4 отключается гардом `schild_is_qemu()`.

> **Tier-статус:** GENET-путь (`genet.c`, `sel4_mmio.c`, C-стек) — **Tier B** (isolated periphery; контейнмент в ELF-child — backstop). Протокольные парсеры (`schild_net_core`) — **Tier A** (доказаны Level 4). Трассируемость — `REQUIREMENTS_ARM64_NET.md` §6 (`GENET-HLR-*`); журнал — `docs/technical/CHANGELOG.md` v0.60–v0.74.

## Структура
- `apps/hello/` — минимальная C root-задача (печать через `seL4_DebugPutChar`, syscall -9).
- `src/` — ранние эксперименты (start.S + debug_io.c, прямая линковка — **не работает без elfloader**, оставлено как история).
- `ada/` — **Ada/SPARK root-задача** + валидация bare-metal runtime на AArch64 (см. `ada/README.md`).

## Сборка и запуск (через seL4_tools)
```bash
# 1. Выкачать каркас (repo)
mkdir sel4proj && cd sel4proj
repo init -u https://github.com/seL4/sel4test-manifest.git --depth=1
repo sync -j8

# 2. Положить hello app в projects/sel4test/apps/hello/ (CMakeLists.txt + src/main.c)
#    и в projects/sel4test/CMakeLists.txt заменить:
#      add_subdirectory(apps/sel4test-driver)  ->  add_subdirectory(apps/hello)

# 3. Собрать
mkdir build && cd build
../griddle --PLATFORM=qemu-arm-virt --SIMULATION=ON --KernelSel4Arch=aarch64
ninja

# 4. Запустить
./simulate
```

## Следующие шаги
- **GENET (Pi 4) полный стек + SMP + IRQ + DMA** — ✅ валидировано (см. «Статус» и `docs/technical/CHANGELOG.md` v0.60–v0.74).
- **SPARK-парсеры (Tier A)** — ✅ доказаны Level 4 (`0 unproved`), вшиты в root + child (v0.73).
- **Обмен папкой (folder exchange)** — Phase 1 (Pi качает tar с ноута) ✅: мульти-сегментный HTTP GET `/backup.tar`, 21 МБ за 40 829 сегментов (v0.74).
  - Phase 2 ✅ (v0.76): Pi отдаёт тот же tar назад — пассивный HTTP/1.0 на порту 8080 (ARP reply + SYN/SYN-ACK + парсинг GET + поштучная отдача 1400-байтными сегментами + FIN), буфер 22 МиБ (11×2 МиБ large pages) в VSpace child; host `curl`/`cmp` — байт-в-байт;
  - Phase 3 ✅ (v0.77): SHA-256 отданного tar через `Schild_HMAC_SHA256.SHA256` (KAT 9/9, C-обёртка `schild_sha256`), дайджест == host `sha256sum`.
- Хранилище на SSD/USB — отдельный трек (нет USB/SSD-драйвера + ФС в root-задаче).
