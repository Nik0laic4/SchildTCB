# Schild TCB — GENET TX/RX: журнал отладки (находки и грабли)

**Дата:** 2026-11-28 · **Статус:** **РЕШЕНО полностью** — `genet: ARP+ICMP OK` end-to-end.
Три корня: (1) DMA читал чужой U-Boot-дескриптор → сброс `TDMA/RDMA PROD/CONS` в 0;
(2) PHY-reset/autoneg ломал RGMII-RX → takeover (не трогать PHY, брать линк U-Boot);
(3) нулевые IP/ICMP-суммы → RFC 1071. Детали — §5 (TX) и §5a (RX).
**Связь:** `GENET_DRIVER_DESIGN.md`, `ARM64_VIRTIO_NET.md`, `REQUIREMENTS_ARM64_NET.md`,
`../methodology/gotchas.md`, `../methodology/textbook_*.md` (Глава 16).
**Код:** `src/schild_core/arm64/ada/genet.{c,h}`, `sel4_mmio.c`.

> Рабочий журнал отладки реального железа (Pi 4 / BCM2711 / GENETv5 под seL4 AArch64 non-SMP).
> Фиксирует, что подтверждено, что исключено, и какие грабли уже наступались.

---

## 1. Текущее состояние

| Узел | Состояние |
|---|---|
| MMIO GENET (0xfd580000) | ✅ маппится |
| MDIO / PHY BCM54210E | ✅ линк 1000Base-T (`G=0x71e7 L1 S1`) |
| RGMII OOB (`EXT_RGMII_OOB_CTRL=0xf10050`) | ✅ совпадает с U-Boot |
| UMAC (`UMAC_CMD=0x0b` = 1000 + TX_EN + RX_EN) | ✅ |
| Кольца дескрипторов (v4/v5, 40-бит) | ✅ записываются/читаются |
| DMA включён (`DMA_STATUS` бит0=0, `CTRL=0x20001`, `RING_CFG=0x10000`) | ✅ |
| TX-DMA потребляет дескриптор | ✅ `TDMA_CONS` уходит за `PROD`, `pkts=1` |
| **dst классифицируется верно** | ✅ после фикса `CONS/PROD=0` (`bcast=1`/`mca=1`) |
| **кадр выходит на провод** | ✅ (tcpdump: `88:a2:9e:d0:99:79 > ff:ff:ff:ff:ff:ff ARP`) |
| **внутренний loopback** | ✅ после фикса (`l1`, `g` = корректный dst) |
| **RX из провода** | ✅ после takeover без PHY-reset (`ucast=1`, §5a) |
| **ARP+ICMP end-to-end** | ✅ `genet: ARP+ICMP OK` |

---

## 2. Подтверждено железом (не перепроверять)

### 2.1. DRAM содержит кадр — и при кэшируемом, и при Device-маппинге

- Device-чтение (`r`) кадра через remap в Device даёт корректные байты dst.
- После перевода **всего** DMA-кадра на **Device-маппинг (attr=0, nGnRnE)** — запись CPU идёт
  напрямую в DRAM без кэша, `f`-чтение = корректный dst. **`uc=1` не изменился.**

Вывод: кэш/когерентность **окончательно исключены**.

### 2.2. Дескриптор корректен

`a=0x3b080000` (ADDRESS_LO), `h=0` (ADDRESS_HI), `d=0x3c7fc0`
(LENGTH_STATUS = len 60<<16 | QTAG 0x3f<<7 | APPEND_CRC | SOP | EOP).
Layout `STATUS@0x00, ADDRESS_LO@0x04, ADDRESS_HI@0x08`, stride 12 — идентичен Linux/U-Boot/Zephyr.

### 2.3. Регистры/кольца совпадают с U-Boot (полный дамп)

`RBUF_CTRL=0xc042`, `TBUF_CTRL=0`, `RBUF_TBUF_SIZE_CTRL=1`, `TDMA_RING_CFG=0x10000`,
`TDMA_CTRL=0x20001`, `SCB_BURST_SIZE=0x08`, `RING_BUF_SIZE=0x01000800`, `START_ADDR=0`,
`END_ADDR=0x2ff`, `MBUF_DONE_THRESH=1`, `SYS_PORT_CTRL=3`, `EXT_RGMII_OOB_CTRL=0xf10050`,
`UMAC_MAX_FRAME_LEN=0x600`, `DMA_STATUS=0x1fffe` (бит0=0 → включён).

### 2.4. Центральный парадокс (главный неразрешённый факт)

DMA классифицирует кадр как **unicast (`uc=1`)** независимо от:

| Варьировали | Результат |
|---|---|
| dst кадра (broadcast `ff…` / multicast `01:02:03:04:05:06`) | `uc=1` |
| дескрипторный адрес (`0x3b080000` / `0x3b07fffa` = −6) | `uc=1` |
| тип памяти кадра (WB-WA / Device) | `uc=1` |

При этом `bytes=64` (длина 60 из дескриптора читается верно). То есть DMA **не берёт кадр
из `ADDRESS_LO/HI`** — читает фиксированное/мусорное место с байтом I/G=0. Драйвер при этом
побайтово идентичен Linux/U-Boot/Zephyr.

---

## 3. Исключённые гипотезы (с доказательством)

1. **Кэш-когерентность** — `dc civac`, Device-маппинг (запись напрямую в DRAM) — `uc=1` не меняется.
2. **Shareability** — Inner-Shareable (upstream `9ec6c1a`) применён; Outer тоже пробован.
3. **MAIR/TCR/SCTLR/PTE** — корректны.
4. **Адрес DMA** — verbatim ARM-PA (GENET без `dma-ranges`); пробованы 0x680000 / 0x3b080000 /
   0x1ffc80000 / +0xc0000000 bus — всё `uc=1`.
5. **Дескриптор** — layout/порядок/биты (нет OWN/WRAP для TX), ADDRESS_LO/HI — идентичны эталонам.
6. **Буфер-конфиг** — TBUF_64B_EN (регресс `pkts=0`), RBUF_64B_EN/RBUF_CHK_CTRL (не ставить) — приведено к U-Boot.
7. **`dsb`/порядок** — `dsb sy` перед PROD; чистая последовательность без кэш-диагностик — не помогло.
8. **Endianness** — `DMA_LITTLE_ENDIAN_MODE`/`DMA_TSB_SWAP_EN` оставлены в default (как Linux/U-Boot); 0xff симметричен.
9. **ELFLoader-кэш** — `dcache off; icache off` — не помогло.
10. **PROD/CONS маскирование** — `&0xff` корректно (U-Boot fix).
11. **+6-сдвиг кадра** — `ADDRESS-6` не изменил `uc=1` (опровергнуто).
12. **Состояние DMA** — `DMA_STATUS` бит0=0 (включён), `CTRL`/`RING_CFG` корректны.
13. **MIB-смещения** — проверены по `struct bcmgenet_tx_counters`: pkts@+0x28, mca@+0x2c,
    bca@+0x30, bytes@+0x68, pok@+0x6c, uc@+0x70 (абсолют 0xca8/0xcac/0xcb0/0xce8/0xcec/0xcf0).

---

## 4. Грабли (не повторять)

1. **`EXT_RGMII_OOB_CTRL` только read-modify-write** (firmware-биты 20–23 гейтят RGMII-TX).
2. **`TBUF_CTRL.TBUF_64B_EN` (0x600 бит0) → регресс `pkts=0`** (Linux ставит, у нас ломает).
3. **`RBUF_64B_EN` и `RBUF_CHK_CTRL` НЕ ставить** (U-Boot не ставит; `RBUF_CTRL=0xc042`).
4. **TDMA_CONS_INDEX фактически read-only** — выравнивать PROD=CONS и маскировать `&0xff`.
5. **seL4 non-SMP маппит DRAM Non-Shareable** → Inner-Shareable (`9ec6c1a`), не Outer.
6. **Кэш-clean TX: `dc civac`** (U-Boot `flush_dcache_range`), не `dc cvac` (label 44, не 42).
7. **ELFLoader `dc cisw` чистит только L1** — известная проблема загрузки Pi 4.
8. **Device-чтение при WB-WA-записи — «mismatched attributes» (ARM ARM B2.11), ложный результат** —
   для достоверной проверки DRAM надо и писать, и читать через Device (или NC).
9. **MIB-смещения не путать с RX-MIB** (TX-MIB база 0x480, абсолют 0xca8+).

---

## 5. РЕШЕНО: почему DMA игнорировал `ADDRESS_LO/HI` (корневая причина)

**Корень:** DMA читал **чужой (U-Boot-овский) TX-дескриптор**, а не тот, что писал драйвер.

Доказательство (аппаратно, методом «заливка 2‑МБ кадра + MIB»):
- заливка всего кадра `0xff` → `bcast=1` (DMA читает внутри кадра, но не `tx_buf`);
- линейная `fill[i]=i` → `ucast=1` (слово чётное), `fill[i]=i|1` → `mcast=1` (слово-выравненное);
- заливка «только слово 0 = mcast» → `ucast=1` (не слово 0);
- заливка «только `tx_buf` = mcast» → … (не `tx_buf`);
- бисекция сузила слово в `[0x2AAAA, 0x40000)` — это **образ U-Boot в ОЗУ**;
- `md.l 0xfd584000` в U-Boot показал его TX-дескрипторы: `ADDRESS_LO = 0x3b0ed280`
  (= слово `0x3B4A0`, точно в найденном диапазоне) — это **U-Boot-овский TX-буфер**;
- заливка «только слово `0x3B4A0` = mcast» → `mcast=1` — подтверждено: DMA читает `0x3b0ed280`.

**Механизм:** драйвер писал дескриптор в слот `tx_index = TDMA_CONS_INDEX & 0xff = 80`,
а DMA реально брал дескриптор из слота ~0..8 (U-Boot-овский остаток, `ADDRESS = 0x3b0ed280`).
`CONS` после U-Boot не сбрасывается и не указывает на слот драйвера.

**Фикс (по образцу Linux `bcmgenet_init_tx_ring`):** в `genet_init` вместо выравнивания
`PROD=CONS` + `&0xff` — **сбросить `TDMA/RDMA PROD/CONS` в 0** и вести индекс с 0:
```c
wr(TDMA_PROD_INDEX, 0); wr(TDMA_CONS_INDEX, 0); tx_index = 0;
wr(RDMA_PROD_INDEX, 0); wr(RDMA_CONS_INDEX, 0); rx_c_index = rx_index = 0;
```
(грабля №4 «CONS read-only» устарела: после отключения DMA регистры пишутся).

**Верификация:** `MT: bcast=1` (broadcast) / `mca=1` (multicast), `l1`, `g=0xffffffff`/`0x01020304`
— DMA читает ровно кадр из `tx_buf`.

---

## 5a. РЕШЕНО: RGMII-RX (провод→PHY→UMAC)

**Корень:** наш **PHY-reset (`BMCR reset` + re-autoneg)** ломал RGMII-RX. U-Boot'овский TFTP
уже поднял линк и принял образ — а порт при переинициализации сбрасывал PHY (`mdio_write(BMCR,0x8000)`)
и заново гонял autoneg + RGMII-shadow-записи, после чего RXC-путь PHY не восстанавливался.
RX-MIB до фикса: `pkts=1 bcast=1 ucast=0 good=1` (только loopback).

**Фикс (takeover без PHY-reset):** в `genet_init` НЕ трогать PHY вовсе — не сбрасывать BMCR,
не перезапускать autoneg, не писать RGMII-shadow (U-Boot оставил рабочий линк 1000).
Только прочитать статус `L/S` и выставить MAC-сторону. Дополнительно включить
`CMD_PROMISC` (bit 4 UMAC_CMD) на время отладки. RX-MIB после фикса: `pkts=2 ucast=1 good=2`.

**Энд-ту-энд:** ARP-ответ принят (драйвер выучил MAC ноута `b6:13:d6:ed`), ICMP echo/reply
прошёл → `genet: ARP+ICMP OK`. Для ICMP понадобилось **вычислить IP+ICMP контрольные суммы**
(были 0 — ноут молча дропал echo-request).

**Изоляция (2026-11-28, финал):** PROMISC НЕ нужен (со снятым PROMISC RX жив). Ломает RX именно
**autoneg-restart (`ANRESTART`)** — сам по себе, без BMCR soft-reset и без RGMII-shadow-записей
(проверено: RMW-вариант в стиле U-Boot `BMCR |= ANENABLE|ANRESTART` тоже убивает RX). Т.е. любая
переинициализация PHY, дропающая линк, ломает RXC. Корректный путь для этого boot-flow — takeover
(не трогать PHY, U-Boot уже поднял линк).

**«From scratch» bring-up — полное расследование (2026-11-29):** диагностика `-4` (линк) показала,
что наш autoneg **поднимает линк** (`L=1`), но **RXC не встаёт** — RX-MIB `u=0` (принят только
внутренний loopback, с провода ничего). Проверено на железе 10 вариантов, все `no ARP reply`:

1. `OOB_DISABLE` сброс (EXT_RGMII_OOB_CTRL, как U-Boot `clrsetbits_32`).
2. re-order: MAC-сторона (RGMII_MODE_EN + скорость + TX/RX) ДО autoneg, RGMII_LINK после.
3. advertise (только `MII_CTRL1000=0x0200`, затем полный `MII_ADVERTISE=0x01e1`).
4. loopback (`CMD_LCL_LOOP_EN`) включённым через autoneg («ensure a stable rxclk»).
5. DMA включён ПОСЛЕ link-up.
6. два autoneg (loopback ON → autoneg → OFF → autoneg).
7. полный Linux-конфиг (`config_init`: SMDSP + skew + SCR3 RXCTXC_DIS=1 + APD_EN=1).
8. `GTXCLK_EN=1` (shadow 0x03, как в рабочем состоянии U-Boot).
9. точный U-Boot genphy (полный advertise, без shadow-записей).
10. первый autoneg (loopback ON) ДО DMA + второй ПОСЛЕ DMA (структура `probe → eth_start`).

**Живой дамп регистров из U-Boot (`mdio`, рабочее состояние после `tftp`) — идентичен from-scratch:**

| регистр | рабочий (U-Boot) | from-scratch |
|---|---|---|
| MISC 0x18 | `0x71e7` (RGMII_EN+SKEW_EN) | `0x71e7` |
| SCR3 0x05 | `0x1f` (DLLAPD_DIS=1) | `0x1f` |
| CLK_CTL 0x03 | `0x200` (GTXCLK_EN=1) | =прошивка (=1) |
| APD 0x0a | `0x01` | =прошивка |
| RGMII_MODE 0x0b | `0x00` | `0x00` |
| MODE 0x1f | `0xa0` | `0xa0` |
| EEE MMD7 0x3c | `0x6` | =прошивка |

**РЕШЕНО (2026-11-29):** «from-scratch» заработал. Минимальный фикс — **`RMT_LOOP`-пульс UMAC
после link-up**: `UMAC_CMD |= CMD_RMT_LOOP_EN` (бит 25) на 100 мс, затем снять. Это
пересинхронизирует приёмный тракт UMAC с PHY-RXC. Результат `genet: ARP+ICMP OK` end-to-end без
U-Boot-линка.

**Изоляция (2 прогона):** Э6 (принудительный master в `CTRL1000` 0x09) один — `no ARP reply`
(не нужен); Э4 (`RMT_LOOP`-пульс) один — `OK` (достаточно). Т.е. корень — не в Master/Slave и не
в конфиге PHY, а в **пересинхронизации UMAC после link-up**. Регистровая карта (0x18/0x1C/MMD7)
идентична рабочему пути — различие было в динамике UMAC/RXC, которую `RMT_LOOP` чинит.

**Expansion-регистры (0x0F00..0x0FFF через 0x17/0x15)** различаются (`0x0f90`, `0x0f00`), но это
статус, не конфиг: `0x0f00` записывается, но autoneg сбрасывает в 0; `0x0f90` бит 0 read-only
(«RXC остановлен»). Наводку на Э6 (master-форс) дал внешний ИИ-разбор; проверка показала, что
рабочий ход — Э4.

**Код:** `genet_phy_rgmii_config` оставлен неиспользуемым (эталон Linux-конфига).
`GENET_PHY_REINIT=0` — по умолчанию takeover; `=1` — from-scratch с `RMT_LOOP`-фиксом.

**Кабельный тест (takeover хрупок):** `cable-arp1=OK` → выдёргивание патч-корда на 3 с и вставка
обратно → `cable-arp2=FAIL`. Т.е. **takeover не переживает обрыв кабеля**: после любого падения
линка RXC не восстанавливается сама (нужна реинициализация). Для живого сетевого стека это
значит: на link-down надо делать **from-scratch bring-up с `RMT_LOOP`-пульсом** (а не полагаться
на takeover). Это и есть штатный путь восстановления линка.

### Грабли (дополнение к §4)
- **`TBUF_CTRL` — абсолютное смещение `0x900`, НЕ `0x600`** (TBUF-блок внутри RBUF:
  `GENET_RBUF_OFF(0x300) + tbuf_offset(0x600)`). Грабля №2 «TBUF_64B_EN→pkts=0» была
  артефактом записи в чужой регистр `0x600`.
- **`RBUF_64B_EN` НЕ ставить без смены RX-офсета:** он включает 64-байтовый RSB
  (Receive Status Block), и кадр переезжает на `+66` (Linux: `skb_pull(skb, 66)`), а не `+2`.
  С U-Boot-конфигом (без RBUF_64B_EN) RX-офсет `RX_BUF_OFFSET=2` корректен.
- **PHY-reset (BMCR reset) ломает RGMII-RX** при переинициализации после U-Boot — не сбрасывать
  PHY, брать готовый линк (takeover).
- **ICMP/IP контрольные суммы обязательны** — ноут (ядро Linux) дропает echo-request с суммой 0.
- **`RBUF_ENERGY_CTRL` = `GENET_RBUF_OFF + 0x9c` (0x39c)**, биты `RBUF_EEE_EN(0) / RBUF_PM_EN(1)`;
  `CMD_PROMISC` = bit 4 UMAC_CMD.

---

## 6. Диагностические маркеры лога

| Маркер | Значение |
|---|---|
| `I/V/P/B` | map окна MMIO (VA/PA) |
| `C/K/P/Q/F` | clock / power / phy / ext-pwr |
| `D/A` | untyped PA / page_get_address (0x3b000000) |
| `m0` (6×hex) | MIB после reset (должны 0) |
| `Z` (4×hex) | TDMA_STATUS / RDMA_STATUS / TDMA_CTRL / TDMA_RING_CFG |
| `G/L/S/R/U/S/E` | status / link / speed / EXT_RGMII_OOB_CTRL / UMAC_CMD / st / DMA_CTRL |
| `k/K` | page_clean ok/fail |
| `a/h` | descriptor ADDRESS_LO / ADDRESS_HI (readback) |
| `f` | frame dst[0..3] (readback) |
| `d` | descriptor LENGTH_STATUS |
| `p/c` | TDMA_PROD / TDMA_CONS |
| `MT` (6×hex) | MIB TX: pkts/bcast/mcast/ucast/bytes/good |
| `l0/l1` | loopback: кадр не вернулся / вернулся |
