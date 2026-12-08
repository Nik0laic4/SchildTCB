# ARM64 (Raspberry Pi 4B) — порт

## Статус
✅ Полный цикл seL4 AArch64 работает в QEMU: **elfloader → ядро → root task → вывод по UART** (`Hello, Schild TCB (ARM64 root task)!`).

✅ **Валидирован на реальном железе Raspberry Pi 4B (bcm2711)** — 2026-11-26: U-Boot (загрузка с USB-SSD) → elfloader (Cortex-A72) → ядро seL4 → Ada root-task:
```
Booting all finished, dropped to user space
==== Schild TCB: Ada/SPARK seL4 root task (AArch64) ====
Root task running under seL4 (DebugPutChar via svc #0).
sum(1..5) = 0x000000000000000f
Hello from Ada (seL4 AArch64 root task)!
virtio-net: mapping failed        ← ожидаемо: у Pi 4 GENET, не virtio
virtio-net elf child: failed
```
- Вывод по UART — PL011 (`serial0`): `config.txt` с `dtoverlay=disable-bt` + смена в `overlay-rpi4.dts` `serial1 → serial0`.
- Загрузка: `config.txt` → `u-boot.bin` → U-Boot `fatload usb 0 0x10000000 <image>` + `go 0x10000000`.
- GENET-драйвер (Ethernet Pi 4) — **почти готов**: `ada/genet.h` (регистровая карта GENETv5) + `ada/genet.c` (`genet_init`/`genet_send`/`genet_recv` — MMIO **`0xfd580000`** через best-match device-untyped `scb` `0xfc000000` + skip-частицы 64КБ; DMA-кольца 256 дескрипторов, RX-буферы 2 МиБ @ `0x800000`; UMAC; PHY BCM54210 по MDIO + autoneg; `genet_arp_icmp_test` — ARP who-has + ICMP echo на `192.168.4.1`). Инициализация проходит целиком; осталось добить TX/RX (линк) — сейчас `no ARP reply` (детали в HANDOFF).

> ⚠️ **Tier-статус:** код этого каталога (включая `ada/`) **не доказан** — SPARK-контракты отсутствуют (Pre=0, Post=0, ~452 строки Ada). Это отдельный arm64-трек, **не часть** доказанного x86_64-ядра (188 модулей, Level 4). Не смешивать с verified-кодом master.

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
- **Ada root-задача** — ✅ валидирована: полный цикл elfloader → ядро → Ada root task работает в QEMU (см. `ada/README.md`).
- **virtio-net в QEMU** — ✅ валидированы TX + RX + ICMP echo + DHCP + TCP/HTTP + TCP-сервер + DNS под seL4 (см. `ada/README.md`).
- Рефакторинг драйвера ✅: кольцо дескрипторов (split-ring: RX-пул + ротация TX, рециклинг через used ring) и маршрутизация virtio-IRQ через seL4 Notifications (`IRQControl_Get` → Notification → блокирующий `seL4_Wait` в waiter-треде + Ack).
- Изоляция (increment 2) ✅: драйвер IRQ-пути + протокол выполняются в child-домене со своим CSpace (self CNode + RAM untyped + IRQ handler + VSpace + result notification); device (MMIO/DMA/queues) инициализирует root-задача, VSpace пока общий.
- Полная process-изоляция (increment 3) ✅: root-задача создаёт **отдельный VSpace** (VSpaceObject + ASID pool + ASID assignment), загружает в него **дочерний ELF** с драйвером + протоколом (код RX / данные RW+NX), передаёт device MMIO + DMA в VSpace ребёнка и запускает child-TCB со своим CSpace + VSpace + IPC-buffer — `virtio-net: OK (own VSpace + ELF child)` (см. `ada/README.md`).
- Драйвер Ethernet **GENET** (Pi 4) — вместо e1000e.
