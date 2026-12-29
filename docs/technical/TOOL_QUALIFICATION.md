# Schild TCB — Tool Qualification (Assurance Case, Block 4)

**Version:** v0.2 (draft) | **Date:** 2026-12-28
**Scope:** какие инструменты входят в доверенный вычислительный базис (TCB) и как
они квалифицированы (доказаны / доверены / runtime-tested). Это заготовка финального
Assurance Case; дополняется по мере готовности Блока 4.

## 1. Классификация инструментов

| Инструмент | Роль | Квалификация |
|---|---|---|
| **GNAT Pro compiler** (`gnat_native_14.2.1_06bb3def`) | сборка Ada/SPARK root task + daemons | доверен; gnatprove доказывает **контракты на уровне исходника**, НЕ эквивалентность бинарника — binary-level верификация out of scope |
| **gnatprove** | верификация SPARK (контракты, `not-proved: 0`) | доверен (уровень 4 для ядра политики); версия **16.2.0 (FSF)** |
| **gcc / ld** (`-m64 -ffreestanding -nostdlib`) | C-шимы + линковка | доверен; C-шимы runtime-tested (run_tests 25/25) + host-KAT + libFuzzer |
| **seL4 kernel** (9 локальных патчей в `patches/`) | ядро (ring-0), CSpace/VSpace/scheduler | доказан upstream; патчи — `SEL4_PATCHES_ANALYSIS.md` (только `object-zeroing` затрагивает доказанный `createObject`, остальные — boot/MMIO/framebuffer/cache/genet; SMAP merged upstream #1863, локальный `smap.patch` сохраняет CONFIG_PRINTING-включение до обновления базы) |
| **mkschildfs.py** | генерация FS-образа | доверен (offline, host); часть **trusted build chain**, НЕ runtime TCB |
| **QEMU** (i440fx, e1000 82540EM) | runtime-валидация | доверен как test-harness (не TCB) |

## 2. Граница TCB (что входит в доверенный базис)

```
ring 0:  seL4 kernel + boot.S + IDT/APIC + GNAT Rcheck (fail-stop) + mmio-map/phys-write
ring 3:  Ada root task (SPARK On где возможно) + 4 daemon ELF (H87, own PML4/CSpace)
         + C-шимы (syscall seam, SPARK_Mode => Off — доверенная аксиоматика)
```

## 3. Замечания по квалификации

- **GNAT** — компилятор не верифицирован формально; доверие переносится на
  **SPARK-контракты + gnatprove** (проверка контрактов, а не корректность кода).
  Явно: **gnatprove доказывает исходник, не бинарник**; эквивалентность
  source↔binary — out of scope (без сертифицирующего компилятора/линкера).
- **Критичность** — классификация по DAL/ASIL **не выполнена**. Это research
  prototype, НЕ сертифицированный продукт; квалификация инструментов не
  проводится (не заменяет DO-178C процесс).
- **seL4 патчи** — 6/7 не затрагивают доказанный код; `object-zeroing` затрагивает
  `createObject` (жизненный цикл объекта, security-relevant) — см. `SEL4_PATCHES_ANALYSIS.md`
  §5/§7. Альтернатива — «root task как ELF-child» (L-работа).
- **C-шимы** — `SPARK_Mode => Off`, доверены как аксиоматика (`SYSCALL_SEAM_ABI_SPEC.md`),
  валидированы runtime (run_tests + host-KAT `seam-abi`/`elf-kat`/`fs-core-kat`).

## 4. Что осталось для финальной версии (Block 4)

- **Coverage — РАБОТАЕТ (рецепт закрыт 2026-12-29).** `gnatcov` **26.2 (FSF)** +
  рантайм Ada-only (`gnatcov_rts`, собран `gnatcov setup`; при установке нужен симлинк
  `share/gnatcoverage/gnatcov_rts → gnatcov_ada_rts` из-за stale-рантайма 2021).
  Рабочий рецепт: `instrument --dump-channel=base64-stdout --dump-trigger=manual` +
  явный `GCVRT.DB_manual_<proj>.Dump_Buffers ("<prefix>")` перед `end main` +
  `gprbuild --src-subdirs=<instr-dir> --implicit-with=gnatcov_rts.gpr` → запуск
  (base64 в stdout) → `extract-base64-trace` → `coverage --level=stmt -cstmt`.
  **Не работают:** `bin-file` (нужен полный рантайм `gnatcov_rts_full`, не Ada-only),
  `atexit`/`main-end` (рантайм GNAT выходит через `exit_group` мимо atexit).
  `base64-stdout` + `manual` — канон и для bare-metal. `gcov` (C) — пилот есть.
  Покрытие заявлено per-module, не агрегатным %.
- Фиксация **точных версий** инструментов (sha256) в `RELEASE_NOTES` при v1.0.0.
- Ревью каждого пункта §1 перед включением в Assurance Case.
