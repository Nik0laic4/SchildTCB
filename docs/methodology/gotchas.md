# Карта граблей (что ломает сборку и загрузку)

> Источник: оперативный журнал проекта, раздел «Карта граблей» (санитизировано). Это «практикум»
> учебника: каждый пункт — реальная ошибка, уже совершённая в этом репозитории.
> Для последователя — что проверить, когда что-то не собирается/не грузится.

## Сборка

1. **Два списка, а не один (H67).** `build_rt.sh` имеет compile-список (`for spec`)
   и link-список (`.o`). Новый модуль добавляется в оба, иначе SEL4_PRIMARY
   сломан. Ловится `check_build_lists.sh`.
2. **`Done: sel4_primary.iso` ≠ PASS.** При ошибке Ada сборщик продолжает и
   собирает ISO из старого ELF. Всегда grep `[RT] ERROR` в выводе, не верь
   `Done`.
3. **`[RT] ERROR` при `Done`.** Класс H67: убрали тело из body, оставили в spec
   → `missing body` в логе, но `182 objects, 0 errors` и `Done`, exit 0.

## Runtime / seL4

4. **`Yield` не гарантирует CPU.** После `TCB_Resume` демон не стартовал
   (alive=0) из-за Yield-loop. Фикс: блокирующий `Call(init)`.
5. **UT filter QEMU 512M.** RAM кончается на `0x20000000`; filter
   `>= 0x20000000` не находит ничего. Диапазон `0x800000..0x20000000`.
6. **Новый VSpace = нет PT.** `Page_Map @0x620000` вернул `0x6003`
   (FailedLookup): у нового VSpace нет page-table на этот адрес. Нужен
   `Page_Table_Map` перед `Page_Map`.
7. **MCS fault endpoint в caller CSpace.** `TCBSetSpace` резолвит fault_ep в
   root CSpace, не в daemon CSpace.
8. **CPtr = `index << 60`, а не raw `index` (свой CSpace).** H112: у 4-радиксного
   CNode CPtr — `index << (wordBits - radix)` = `index << 60`. raw `signal(2)`
   резолвится в слот 0 (null cap → `Attempted to invoke a null cap`); нужен
   `signal(2ULL << 60)`. Сверяй с `resolveAddressBits` (kernel `cspace.c`:
   `offset = capptr >> (wordBits - radix)`).

## SPARK

9. **`Pre` не enforced у Off-callers.** SPARK доказывает для Pre-вызовов;
   Off-caller не проверяет → runtime guard обязателен на месте вызова.
10. **Тавтологичный `Post` не ловится.** gnatprove ловит недостижимый Pre, не
   тавтологичный Post — это ловит только ревью (см. [`cases.md`](cases.md) W11.1).
11. **Публичный spec и приватное тело — два места.** H89-оверлей: поле в
    публичном типе → синхронно обновить `private/root_task/*.adb`, иначе
    `verify_private.sh` падает `no selector`.
12. **Proof-hostile вложенные циклы (рост коэффициентов).** Прувер *вешается*
    (не выдаёт конкретный VC, просто не завершается) на NTT-подобных циклах:
    кванторный инвариант «все коэффициенты в диапазоне», constrained-тип,
    unroll и 32-битная редукция — не помогают. Решение — **split**: доказуемую
    арифметику вынести в отдельный `On`-пакет, а цикл пометить `Off` + KAT
    (`schild_mlkem_ntt_reduce` vs `schild_mlkem_ntt`). Альтернативы и почему
    отвергнуты — `textbook` §Глава 18.

## GENET (Pi 4 Ethernet, BCM2711)

13. **`TBUF_CTRL` — смещение `0x900`, НЕ `0x600`.** TBUF-блок внутри RBUF:
    `GENET_RBUF_OFF(0x300) + tbuf_offset(0x600) = 0x900`. Запись по `0x600`
    бьёт в чужой регистр (артефакт «TBUF_64B_EN → pkts=0»).
14. **`RBUF_64B_EN` сдвигает кадр на `+66`.** Он включает 64-байтовый RSB
    (Receive Status Block), кадр переезжает на `+66`, а не `+2`. Не ставить без
    смены `RX_BUF_OFFSET`.
15. **PHY-reset / autoneg-restart ломает RGMII-RX.** Любая переинициализация
    PHY (BMCR soft-reset, `ANRESTART`, RGMII-shadow) гасит RXC-выход. Фикс —
    takeover: не трогать PHY, брать линк, поднятый U-Boot.
16. **ICMP/IP контрольные суммы обязательны.** Ядро Linux дропает echo-request
    с суммой 0 — считать по RFC 1071.
17. **`TDMA/RDMA PROD/CONS` сбрасывать в 0**, не выравнивать `PROD=CONS` + `&0xff`
    (иначе DMA читает чужой U-Boot-дескриптор — «центральный парадокс», см.
    [`cases.md`](cases.md)).
18. **`put_dec` принимал `u8` — молча обрезал счётчики до 8 бит.** Отладочная
    печать в `genet.c` резала всё >255 до младшего байта: длина сегмента `536`
    печаталась как `24`, скачанный tar `21 012 679` байт — как `199`. Рабочая
    загрузка выглядела «зависшей на 199 байтах» и съела часы. Фикс: `put_dec(u32)`
    + десятизначный цикл (было 3 `if` до 999).
19. **ACK клиента обязан продвигать seq на длину payload.** После `GET` (28 байт)
    ACK уходил с seq `isn + 1` вместо `isn + 1 + 28`: peer не двигал окно приёма и
    вставал в ретрансмит (`cwnd:1`, `retrans`, `lost`). Фикс:
    `isn + sizeof(http_get)`. Проверка — `ss -tni` со стороны сервера: нет
    `retrans`/`cwnd:1` после старта отдачи.
20. **`seL4_SysNBRecv = -8`, а не `-6`.** `sel4_nbwait` слал `x7 = -6` (= `seL4_SysReply`)
    → notification не поллился (child-сигнал не приходил). Enum: `Send=-3, Recv=-5,
    Reply=-6, Yield=-7, NBRecv=-8`. ABI: badge в x0 (`badgeRegister`), info в x1
    (`msgInfoRegister`); `sel4_call` возвращает x1.
21. **DNS-фаза блокирует ребёнка ДО `genet_signal`.** `genet_net_run_attached`
    содержит DNS-фазу ПОСЛЕ `net: sha256`; `genet_recv_wait` → `genet_irq_poll()`
    блокируется навсегда (DNS-ответ не приходит, у child нет таймер-дедлайна
    `genet_timer_ready=false`). → `maint: deadline`, хотя весь net-флоу прошёл.
    Сигналь результат ДО DNS или дай child таймер-дедлайн.

## Сессия 27–28.12 (x86 / размещение / assurance)

22. **Новый Ada/C-юнит → зарегистрируй в двух местах.** (а) `tier_manifest.toml` —
    без записи `check_tier_deps` красный в CI («not in tier A/B manifest»), так было
    с `Schild_Slot_Map`; (б) новый C-шим/`Off`-экспорт → `gen_seams.py` (SEAMS.md),
    иначе «SEAMS.md is stale», так было с `schild_mmio_ops_c`. До коммита:
    `check_tier_deps.sh` + `report_system_manifest.py --check` + `gen_seams.py`.
23. **Сборка smoke — только `SCHILD_SELFTEST=1`.** Без флага Stage 9 (containment)
    и timeout-тест молча пропускаются (`schild_selftest_enabled`), при этом build
    всё равно `Done` и тесты зелёные — по маркерам не видно.
24. **Слот-карта генерируется, не редактируется.** Источник —
    `tools/sel4/src/slot_map.toml`; `gen_slot_map.py` генерит `schild_slot_map.ads`
    и падает на дубле имени/офсета. Руками `.ads` не трогать.
25. **VA устройств — от `_end`, не хардкод.** HPET/LAPIC/BootInfo =
    `Schild_Platform_Config.*` (вывод `round_up(_end, 4K)`). Хардкод `0x700000/…` —
    класс H87 (`.bss`-алиас), кусал трижды.
26. **QEMU-e1000 (82540EM) роняет inbound TCP SYN.** ARP/ICMP проходят, TCP-нога в
    QEMU не валидируется (TCP/HTTP-маркеры — informational); на железе (I219-V)
    работает.
27. **Метрики автогенерируются.** После правок `.adb` гнать `generate_metrics.py`
    (README/docs/index.html), иначе числа дрейфуют (H99 snapshot).

## Прочее

- **Stateful FS.** Next_Free_LBA, Strict_Read_Only — глобалы: boot 1 PASS ≠
  boot 2 PASS (multi-boot regression).
- **`PYTHONHOME`/`PYTHONPATH` ломают python3** (среда харнесса): системный
  `python3` падает `Failed to import encodings`. Фикс: `env -u PYTHONHOME -u
  PYTHONPATH bash scripts/...`.
- **Патчи вставляли снизу вверх** — перезапись файла. Фикс: по одной команде +
  проверка `wc -l`/`grep` после.

---

Это «глава 5» учебника: после `docker run` (быстрый старт) последователь
должен прочитать эти пункты — они превращают «почему у меня красное» в
«я знаю, где искать».
