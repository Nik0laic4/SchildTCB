# Schild TCB

**Доверенная вычислительная база (TCB)** — исследовательский прототип: формально верифицированное ядро (**seL4** + **Ada/SPARK 2022**) со средой изолированной периферии.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/04_wordmark_mono_512.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/brand/04_wordmark_mono_512.png">
    <img alt="Schild TCB" src="assets/brand/04_wordmark_mono_512.png" width="400">
  </picture>
</p>

[![OpenSSF Best Practices](https://www.bestpractices.dev/projects/16898/badge)](https://www.bestpractices.dev/projects/16898)
[![DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.24446687.svg)](https://doi.org/10.5281/zenodo.24446687)
[![CI (build+verify)](https://github.com/Nik0laic4/SchildTCB/actions/workflows/ci.yml/badge.svg)](https://github.com/Nik0laic4/SchildTCB/actions/workflows/ci.yml)
[![ARM64 virtio-net](https://github.com/Nik0laic4/SchildTCB/actions/workflows/arm64-net.yml/badge.svg)](https://github.com/Nik0laic4/SchildTCB/actions/workflows/arm64-net.yml)
[![SPARK Level 4](https://github.com/Nik0laic4/SchildTCB/actions/workflows/spark-badge.yml/badge.svg)](https://github.com/Nik0laic4/SchildTCB/actions/workflows/spark-badge.yml)
[![License: GPL-2.0-only](https://img.shields.io/badge/License-GPL--2.0--only-blue.svg)](LICENSE)

📄 **Препринт:** [*Schild TCB: A Reference Architecture for Formally Verified Services on seL4*](https://doi.org/10.5281/zenodo.25132092) (v1.2, 2026-12-12) · [Zenodo](https://zenodo.org/records/25132092)

---

## Что это

Schild TCB — исследовательский прототип доверенной вычислительной базы на микроядерной архитектуре. Это **три артефакта, а не один**:

1. **Автономная ОС (bare-metal)**, написанная с нуля на Ada — загрузчик, драйвер NVMe, драйвер e1000e, стек TCP/IP, HTTP-сервер. Работает на ThinkPad T580 и в QEMU. Отвечает на вопрос *«работает ли?»*.
2. **Слой seL4** — микроядро это upstream seL4 (формально верифицированное; локально патченное для x86_64 MCS и поддержки железа, см. [`SEL4_PATCHES_ANALYSIS.md`](docs/technical/SEL4_PATCHES_ANALYSIS.md)), вклад проекта — **root-задача** на Ada/SPARK и несколько демонов. Сеть и хранилище работают **изолированно в Ring 3**, общаясь через IPC. Отвечает на вопрос *«доказано ли?»*.
3. **Методология и корпус кейсов** — построение формальной системы требует большего, чем компилятор; требуется процесс. Мы документируем грабли ИИ-ассистированной формальной верификации, «мёртвые гейты», которые проходили вакуумно, и изоляцию демонов — практический справочник по инженерии высоконадёжных систем ([`textbook_ru.md`](docs/methodology/textbook_ru.md), оригинал · [`textbook_en.md`](docs/methodology/textbook_en.md)).

**Это не продукт, не замена Linux и не сертифицированная система.** Это открытая референсная архитектура и методология построения доверенных вычислительных баз на seL4. Ценность в подходе, assurance-кейсе и задокументированных инженерных решениях, а не в поставке готовой к использованию ОС.

**Позиционирование (ниша).** Реалистичная цель Schild — *верифицируемое ядро безопасности (safety/security)*: база для однонаправленного шлюза данных (data diode, см. [`DEVELOPMENT_VECTORS.md`](docs/technical/DEVELOPMENT_VECTORS.md) §7) и для приложений повышенной критичности (авионика в стиле ARINC 653, сертифицируемая по DO-178C), где дифференциатор — доказанная изоляция (MLS, capability, временное сдерживание), а не число функций. Поверхности ОС общего назначения (полный POSIX, USB, Wi-Fi, графика, звук) — **не текущий фокус** и остаются *возможными в дальнейшем* — только при конкретной потребности и никогда в ущерб дисциплине верификации.

**Почему seL4, а не более простое MPU-ядро (класса eChronos).** На ядре без MMU (только MPU) ядро не может изолировать себя от пользовательского кода, а пользовательский код — друг от друга, поэтому гарантия верифицированного MPU-ядра *условна* (выполняется, только если пользовательский код не злонамерен). Модели угроз Schild (P1–P4) нужна изоляция, выполняющаяся *независимо* от поведения user-space — именно это свойство даёт модель capability/MMU у seL4, помимо функциональной корректности.

## Метод и роли

Репозиторий сделан задокументированным **человеко-машинным конвейером**, а не одиночной разработкой:

- **Автор (человек)** — архитектура, требования, аудит-реестр и контроль; держит границу Tier A и все assurance-claims.
- **ИИ-агент** — генерирует код, правит контракты, ищет дефекты; ничего не проходит мимо гейтов и ревью человека.
- **SPARK/gnatprove** — неподкупный оракул; `not-proved: 0` — это машинный факт, а не заявление.

Правила конвейера («конституция ИИ-агента»), модель эскалации и разобранные кейсы (например, H61 — баг с misaligned стеком, который прувер не мог поймать) — в [`docs/methodology/`](docs/methodology/).

## Ключевые характеристики

- **Формальная верификация** — канонические числа SPARK Level 4 генерируются из `obj/proof/metrics.json` (см. [`ASSURANCE.md`](docs/technical/ASSURANCE.md) §2.2):

<!-- METRICS:START (generated by scripts/generate_metrics.py — do not edit) -->
**SPARK metrics** (commit `2f91400`, 2026-12-30): **220 прогнано** · **210 в proof-наборе** (156 доказано · 54 skipped · 0 no-output) · **10 scaffold исключено** · **0 непроверенных VC**.
**Tier A**: **127 subprograms On / 305 total** (178 Off — trusted seams: syscall shim, drivers).

Схема учёта: `swept` = все модули; `in_proof` = `swept` − `scaffold_excluded`; `proved + skipped + no_output + not_proved` = `in_proof`. Источник: `obj/proof/metrics.json`.
<!-- METRICS:END -->

Ещё 8 proof-юнитов root-задачи (root-задача + 7 библиотек/моделей — политика MLS, модели capability/процессов/firewall, загрузчик, HM/launch-модели, watchdog) доказаны.
- **Изолированная периферия** — сеть (e1000e → I219-V) и хранилище (NVMe + SchildFS) работают в изолированном Ring-3 **NetServer**; сбой там не достигает доказанного ядра.
- **MLS Bell-LaPadula** — 5 уровней в слое seL4 (Public..Top_Secret), 4 в bare-metal ядре.
- **Сдерживание сбоев** — сбой драйвера перехватывается и изолируется без перезагрузки платформы.
- **Загрузка на реальном железе** — ThinkPad T580 (32 ГБ) и QEMU.
- **Уроки из окопов** — сборник-учебник кейсов: как полностью верифицированный модуль HMAC молча завис из-за смещения стека на 8 байт, почему тавтологический контракт прошёл все гейты, и мёртвый гейт, который не мог упасть. [`textbook_ru.md`](docs/methodology/textbook_ru.md) / [`textbook_en.md`](docs/methodology/textbook_en.md).

## Архитектура

| Слой | Назначение |
|------|-----------|
| `01_hardware` | MMU, APIC/IOAPIC, NVMe, e1000e, SMP, таймер PIT |
| `02_security` | MLS Bell-LaPadula, модель возможностей, шлюз IPC, файрвол |
| `03_crypto` | AES-NI, SHA-256, HMAC-SHA256 (FIPS 198-1), ГПСЧ |
| `04_userland` | SchildFS/VFS, сокеты, сетевой стек (ARP/IPv4/TCP/UDP/HTTP) |

## Статус верификации (честные границы)

| Уровень | Код | Утверждение |
|---------|-----|-------------|
| **A — Доказанное ядро** | политика MLS, модель возможностей, таблица процессов, вердикты файрвола | *Формально верифицировано* (SPARK, 0 непроверенных VC) |
| **B — Изолированная периферия** | e1000e, NVMe, сетевой стек | *Сдержано* — компрометация не достигает уровня A |
| **C — Каркас** | крипто фильтра пакетов, полные правила файрвола | *Не реализовано в этой сборке*, явно помечено |

Драйверы (NVMe, e1000e, сетевой стек) **не доказаны** и не заявляются таковыми — у аппаратуры нет формальной спецификации. Вместо этого они изолированы в отдельные домены.

> **Примечание про `schild_firewall`:** он разделён по tiers — **вердикты** пакетов (token-bucket limiter) — Tier A и доказаны, а полный **ruleset/крипто** — Tier C-каркас (не реализован). Это осознанная граница, а не отсутствующий файрвол.

Известные ограничения upstream (не в этом коде):

- **IOMMU (VT-d)** — experimental/flaky upstream (спорадическая гонка scheduling-context на x86_64 MCS). DMA-изоляция отложена.
- **SMP** — `KernelMaxNumNodes` форсируется в 1 на x86_64 **MCS** (ограничение upstream).
- **x86_64 MCS** формально верифицирован **слабее, чем ARM MCS** (официальный статус upstream).

## Порт ARM64 (Raspberry Pi 4B)

Порт ARM64 (на `master`) нацелен на **Raspberry Pi 4B** (BCM2711) — **формально верифицированную AArch64**-платформу seL4 (4× Cortex-A72, SMP, отладка по UART):

- Полный цикл в QEMU работает: ELF loader → ядро seL4 → root task → вывод по UART.
- **virtio-net в QEMU** — валидирован end-to-end: ARP → ICMP → DHCP → TCP/HTTP → TCP-сервер → DNS, с split-ring кольцом дескрипторов, IRQ через seL4 Notifications (блокирующий `seL4_Wait` в waiter-треде) и драйвером + протоколом в **изолированном child-домене** со своим CSpace.
- **GENET (Pi 4, BCM2711)** — валидирован end-to-end на 4 ядрах SMP: IRQ-driven RX (GIC SPI 157 → seL4 IRQ 189), аппаратный таймер-IRQ, кешируемый DMA (Normal + `dc civac`) и полный стек (ARP→DHCP→TCP/HTTP; DNS валидирован в v0.65–v0.67, DNS-фаза убрана в R15 passive-server) в **изолированном ELF-child со своим VSpace** (`genet child: OK`). Протокольные парсеры недоверенного ввода (ARP/IPv4/UDP/DHCP/DNS/TCP) **доказаны в SPARK** (memory-safety, `--mode=flow 8/8`) и вшиты в root и child. См. [`CHANGELOG.md`](docs/technical/CHANGELOG.md) v0.60–v0.73.
- Инструментарий: QEMU aarch64, `gcc/g++-aarch64-linux-gnu`, `gnat-aarch64`, `repo`, `protoc`, `dtc`.
- У Raspberry Pi **нет SMMU**, поэтому DMA-изоляция на этой платформе вне скоупа.

См. [`src/schild_core/arm64/README.md`](src/schild_core/arm64/README.md).

## Сборка (x86_64)

**Быстрый старт (Docker, без установки тулчейна):**

```bash
docker build -t schild-tcb .
docker run --rm -v "$PWD":/repo schild-tcb    # сборка + SPARK-проверка (зелёный = "proof passed")
```

Требования (нативно): GNAT (Ada/SPARK 2022) + gprbuild (рекомендуется Alire `gnat_native` 14.2.1), grub-mkrescue, QEMU.

```bash
cd src/schild_core

# Автономное ядро (bare-metal)
./build.sh

# Интеграционный слой seL4 (root-задача Ada/SPARK), QEMU
SEL4_PRIMARY=1 ./build.sh

# Формальная верификация
bash scripts/verify.sh          # демоны root-задачи, SPARK Level 4
bash scripts/prove_kernel.sh    # полный прогон ядра (220 swept / 210 in proof)

# Прогон в QEMU
SKIP_BUILD=1 SEL4_PRIMARY=0 bash scripts/run_tests.sh
```

## CI (GitHub Actions)

- **Push / PR в `master`** → автоматически выполняются `build` (bare-metal ядро + ISO) и `verify` (8 proof-юнитов root-задачи, SPARK Level 4).
- **Вручную** (`Actions` → `CI` → *Run workflow*) → задача `prove-full` выполняет полное доказательство (220 swept / 210 in proof) на SPARK Level 4 (`scripts/prove_kernel.sh`) и загружает `obj/proof/report.txt` как артефакт.

## Участие

Вклад и обратная связь приветствуются — см. [`CONTRIBUTING.md`](CONTRIBUTING.md) и [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md). Об уязвимостях сообщайте приватно — см. [`SECURITY.md`](SECURITY.md).

## Документация

- [`docs/README.md`](docs/README.md) — указатель документации и единый источник истины.
- [`docs/GLOSSARY.md`](docs/GLOSSARY.md) — глоссарий (VC, Pre/Post, Tier A/B/C, Capability).
- [`docs/methodology/`](docs/methodology/) — «конституция ИИ-агента» и разборы кейсов.
- [`docs/technical/ASSURANCE.md`](docs/technical/ASSURANCE.md) — assurance-кейс и план укрепления.
- [`docs/technical/THREAT_MODEL.md`](docs/technical/THREAT_MODEL.md) — модель угроз и модель нарушителя.
- [`docs/technical/ARCHITECTURE.md`](docs/technical/ARCHITECTURE.md) — технический data-sheet.
- [`docs/technical/ROADMAP.md`](docs/technical/ROADMAP.md) — каноничное «что дальше».
- [`docs/technical/CHANGELOG.md`](docs/technical/CHANGELOG.md) — только проверенные результаты.
- [`docs/SCHILD_TCB_AUDIT_REPORT.md`](docs/SCHILD_TCB_AUDIT_REPORT.md) — внутренний технический обзор (самооценка автора).
- [`docs/technical/AI_BLIND_AUDIT_2026-11.md`](docs/technical/AI_BLIND_AUDIT_2026-11.md) — независимый статический аудит (отчёт и [ответ автора](docs/technical/AI_BLIND_AUDIT_RESPONSE.md)).

## Благодарности

Архитектура проекта опирается на десятилетия исследований в области микроядер, формальной верификации и безопасности информационных потоков. Полный список исследователей, чьи работы вдохновили этот проект, — в [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md).

## Лицензия

Собственный код проекта распространяется под **GPL-2.0-only** (см. [`LICENSE`](LICENSE)). Сторонние компоненты — под своими лицензиями, см. [`NOTICE.md`](NOTICE.md):

- Микроядро seL4 — GPL-2.0-only (Data61/CSIRO)
- GNAT Runtime Library — GMGPL (GPL + runtime exception)

GPL-2.0-only — осознанный выбор: она гарантирует, что производные работы останутся открытыми. Для коммерческого использования в закрытых продуктах возможна отдельная лицензионная договорённость — свяжитесь с автором.

## Автор

Александр Ирганов (Aleksandr Irganov).

- vc.ru: [«Зачем сварщику микроядро?»](https://vc.ru/id79615/3203908-zachem-svarshchiku-mikroyadro-sel4-i-proyekt-schild-tcb-na-ada-spark)
- Reddit (r/ada): [«I'm a 38-year-old welder…»](https://www.reddit.com/r/ada/s/XSFhtr1EzA)

© 2026 Александр Ирганов.
