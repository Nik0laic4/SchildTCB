# Schild TCB — Use case: защищённый сетевой шлюз с MLS

> Конкретный пилотный сценарий, на котором проверяются заявления проекта
> (per-component, без агрегатных «high-assurance»). Каждый пункт трассируется в
> модуль и в механическую проверку. Статус: **пилот / целевое описание** — не все
> шаги ещё валидированы на железе; отмечено явно.

## 1. Цель

Развернуть Schild TCB как **сетевой шлюз с мандатным управлением доступом**
(MLS Bell-LaPadula) между тремя зонами сети: **WAN** (интернет, уровень Public),
**LAN** (рабочая сеть, Internal/Confidential) и **DMZ** (публикуемые сервисы).
Шлюз должен гарантировать, что трафик из менее привилегированной зоны **не может
читать вверх и писать вниз** по уровням секретности — это свойство доказывается
формально, а не декларируется.

## 2. Топология

```
        WAN (Public)                      DMZ (Public..Confidential)       LAN (Internal..Secret)
   ──────────────────┐                 ┌──────────────────────────────┐  ┌────────────────────
   internet ──► [ NetServer: e1000e ] ─►  Static_Server (Public)      │  │  HTTP_Gateway (Internal)
                     │                 │  Net_Firewall (Confidential) │  │  DB_Proxy (Confidential)
                     └─────────┬───────┴──────────────────────────────┘  │  Crypto_Engine (Secret)
                               │                                          └────────────────────
                     Schild TCB root task (Top_Secret) — MLS policy, capability model
```

Один физический интерфейс (e1000e/I219-V) или два — логическая сегментация по
уровням MLS, не по портам. Уровни и роли — из `schild_server_security_policy`
(`02_security`).

## 3. Требования (пилот)

| ID | Требование | Проверка |
|----|-----------|----------|
| UC-1 | Запрос из WAN (Public) может достичь только `Static_Server` (Public) и не выше | `Can_Read`/`Can_Write` в `schild_server_security_policy` (SPARK L4) + QEMU-маркер |
| UC-2 | `HTTP_Gateway` (Internal) не может записать в `Net_Firewall` (Confidential) — no write down | `Can_Write` Post (L4) |
| UC-3 | `Crypto_Engine` (Secret) читает ключевой материал только у равного/выше уровня | `Can_Read` Post (L4) |
| UC-4 | Порты из blocklist (`schild_firewall`) дропаются до диспетчеризации | `schild_firewall` (7 подпрограмм, L4) + QEMU |
| UC-5 | Пакет, который роняет драйвер, не доходит до ядра (containment) | `[CONTAINMENT] core alive after fault` (QEMU) |
| UC-6 | Парсеры ARP/IPv4/ICMP/UDP/TCP не читают за границей буфера | `prove_kernel.sh` → `not-proved: 0` (T1) |

## 4. Конфигурация (пилот)

Уровни (5, Bell-LaPadula): `Public < Internal < Confidential < Secret < Top_Secret`.

| Компонент | Роль (`Server_Role`) | Уровень |
|---|---|---|
| Root task / Audit logger | `Role_Root_Task` / `Role_Audit_Logger` | Top_Secret |
| Crypto engine / KDF | `Role_Crypto_Engine` / `Role_KDF_Service` | Secret |
| DB engine | `Role_DB_Engine` | Secret |
| Firewall / Net filter / TLS / DB proxy | `Role_Net_Firewall` / `Role_Net_Filter` / `Role_TLS_Terminator` / `Role_DB_Proxy` | Confidential |
| HTTP gateway / Media / User worker | `Role_HTTP_Gateway` / `Role_Media_Server` / `Role_User_Worker` | Internal |
| Static server | `Role_Static_Server` | Public |

Правила (доказаны): связь только на одном уровне (`Can_Communicate`), чтение — только
доминирование читателя (`Can_Read`), запись — только доминирование цели (`Can_Write`).

Firewall: blocklist портов + лимитер (`schild_firewall`, `schild_net_limiter`).

## 5. Tier-разбиение (что чем закрыто)

| Tier | Компоненты | Claim | Механизм |
|------|-----------|-------|----------|
| **A** | MLS policy, capability model, process table, firewall verdicts | формально доказано | `prove_kernel.sh` / `verify.sh` (0 unproved VCs) |
| **B** | e1000e, NVMe, сетевой стек | скомпрометированная периферия не доходит до A | containment (NetServer + FS daemon в Ring 3) |
| **C** | packet-filter crypto, полные правила firewall | явно помечено «scaffold», не заявлено | комментарий + `ROADMAP.md` |

**Честное ограничение:** DMA-изоляции нет (нет IOMMU на целевой T580-конфигурации,
на Pi 4 нет SMMU) — см. `THREAT_MODEL.md` §8. Поэтому «изоляция периферии» здесь —
процессная, не шинная.

## 6. Карта угроз (что закрывает пилот)

- **T1** (P1 парсит стек): парсеры L4-доказаны; драйвер/C-шимс — containment.
- **T3** (P1/P2 MLS-bypass): `schild_mls_policy` + `schild_server_security_policy` + `schild_process_manager`.
- **T4** (uninit/overflow/OOB в ядре): `prove_kernel.sh` → `not-proved: 0`.
- **T8** (P1 эксплойт C-шимсов): containment — единственный backstop.

## 7. Критерий приёмки

1. `bash scripts/prove_kernel.sh` → `not-proved: 0`; `bash scripts/verify.sh` → passed.
2. QEMU: `run_tests.sh` — 23 (seL4) / 6 (standalone) маркеров.
3. Ручная демонстрация UC-1/UC-4: запрос с WAN к `Static_Server` проходит; к
   `HTTP_Gateway` — отклоняется (no read up).

## 8. Что ещё не валидировано (не входит в пилот)

- GENET-драйвер на Pi 4 (валидирован end-to-end, v0.64–v0.86), DMA-изоляция, signed boot.

## 9. Use case: data diode (однонаправленный шлюз) — целевое описание

> Статус: **целевое описание, не реализовано** (вектор `DEVELOPMENT_VECTORS.md` §7,
> чек-лист в роадмапе). Ниже — что будет заявлено и чем, когда компоненты появятся.

### Теорема диода (claim-first)

**Claim.** Каждый байт данных из `Domain_Low` (ingress, Public) в `Domain_High` (collector,
Top_Secret) идёт по единственному mint-only send-каналу; **обратного канала передачи данных нет**.

| Слой | Что даёт | Статус |
|---|---|---|
| seL4 | изоляция: дизъюнктные VSpace/CSpace, связь только IPC поверх endpoint'ов | seL4 + патчи, reviewed ≠ re-proven |
| Capability | `Diode_EP`: **send-only** (mint) у `Domain_Low`, **receive** у `Domain_High`; нет reverse-cap | mint-only (на revoke/F5b НЕ опирается) |
| MLS | no-write-down: `Domain_High` (Top_Secret) не пишет в `Domain_Low` (Public) | **F5a `Prove_Diode_One_Way` — доказано** (`9c87c2a`) |
| Парсеры | memory-safe санитизация ввода | ARP/IPv4 (T1); TCP — follow-up |

**Вне скоупа (явно):** временны́е каналы (общий HPET/планировщик), DMA (VT-d = v2),
физическая однонаправленность (software-enforced, не оптическое звено).
**НЕ опирается на:** F5b (revoke), отсутствие временны́х каналов, DMA-изоляцию.

### 9.1 Цель

Однонаправленный шлюз данных (telemetry-диод): низкий (ingress) домен принимает
недоверенный сетевой трафик → доказанные парсеры санитизируют его → **односторонний**
поток в высокий (collector) домен (логгер/накопитель). **Обратного канала передачи
данных нет** — и это доказывается, а не декларируется.

### 9.2 Топология

```
Domain_Low (Public, ingress) ── mint send-only ──► Domain_High (Top_Secret, collector)
      ▲                                                │
      │ недоверенная сеть (e1000e / 2× I210)           ▼ append-only лог/накопитель
```

Два ELF-child'а (свой VSpace+CSpace). Канал — **mint send-only endpoint**
`Domain_Low → Domain_High`; у `Domain_High` нет capability на обратное направление,
у `Domain_Low` нет capability читать из `Domain_High`.

### 9.3 Требования (целевые)

| ID | Требование | Проверка |
|----|-----------|----------|
| UC-D1 | `Domain_Low` не может читать из `Domain_High` (no read up) | `Can_Read` Post (L4) |
| UC-D2 | `Domain_High` не может писать в `Domain_Low` (no write down) | **`Prove_Diode_One_Way`** (F5a, `9c87c2a`) — read/write взаимоисключающие между уровнями |
| UC-D3 | Нет capability на обратное направление | mint-only конструкция (без reverse-cap; на F5b/revoke НЕ опирается) |
| UC-D4 | Парсеры санитизируют ввод без OOB | ARP/IPv4 доказаны (T1); TCP — follow-up |

### 9.4 Конфигурация (целевая)

| Компонент | Уровень | Роль |
|---|---|---|
| `Domain_High` (collector) | Top_Secret | принимает, накапливает append-only |
| `Domain_Low` (ingress) | Public | принимает недоверенный трафик, парсит, шлёт вверх |

### 9.5 Tier-разбиение

| Tier | Компонент | Claim |
|---|---|---|
| **A** | MLS-политика (`Mls_Authorize_Op`), cap-model (mint send-only) | однонаправленность доказана (F5a) |
| **B** | e1000e/I210, парсеры, драйвер | компрометация не доходит до A (containment) |
| **C** | полный стек (TCP/UDP), I210-драйвер v2 | явно помечено, не заявлено |

### 9.6 Честный scope (claims)

- «software-enforced one-way flow» (логическая однонаправленность), **НЕ** «physically unidirectional».
- Доверительная база = seL4 (+патчи, reviewed≠re-proven) + доказанная MLS + корректный mint без reverse-cap.
- «Нет обратного канала» = нет канала **передачи данных**; временны́е каналы (общий HPET/планировщик) — out-of-scope (SC1/SC2).
- **Сравнение с аппаратными диодами:** аппаратный диод = физическое однонаправленное звено (P3-класс, VT-d/оптика); Schild = программная изоляция с **проверяемым** claim'ом «нет обратного канала по данным» — против «поверь нам» у железных. P3 (DMA) закрывается отдельным слоем (Diode v2, VT-d).

### 9.7 Критерий приёмки (целевой)

1. `prove_kernel.sh` → `not-proved: 0`; `Prove_Diode_One_Way` (F5a) — доказана.
2. Живое демо: два изолированных сегмента, поток строго в одну сторону (без reverse-cap).

### 9.8 Что НЕ валидировано / не делаем

- Компоненты диода (`Domain_Low`/`Domain_High`, non-MCS seam) — не реализованы.
- Аппаратный диод (физическое однонаправленное звено), VT-d/IOMMU — Diode v2.
- Reverse-канал «для удобства» (health-ack — только отдельным явно ограниченным каналом, если понадобится).
