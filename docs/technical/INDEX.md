# Schild TCB — Индекс документации (docs/technical)

**Навигация по технической документации.** Держите актуальным при добавлении новых документов.

## Порядок чтения (для нового инженера)

Читайте по главам — от «зачем» к «как доказано»:

| # | Глава | Документы |
|---|---|---|
| 00 | **Зачем** (мотивация) | `../README.md`, `USE_CASE.md` |
| 01 | **Архитектура** (Tier A/B/C) | `ARCHITECTURE.md`, `HARDWARE.md` |
| 02 | **Модель угроз** | `THREAT_MODEL.md` |
| 03 | **Сборка / QEMU** | `BUILD.md`, `../GUIDE.md`, Dockerfile (`docker run`) |
| 04 | **Доказательство** | `SPARK_PROOF_TECHNIQUES.md`, `TOOL_QUALIFICATION.md` |
| 05 | **Философия контрактов** | `../methodology/README.md`, `ASSURANCE.md` §3 (root-cause) |
| 06 | **Разборы демонов** | `ELF_CHILD_LOADER_DESIGN.md`, `ROOT_TASK_ELF_CHILD_DESIGN.md`, `RING3_NETWORK_MIGRATION.md` |
| 07 | **Assurance case** | `ASSURANCE.md`, `TRACEABILITY.md`, `RING0_C_AUDIT.md`, `SEL4_PATCHES_ANALYSIS.md` |
| 08 | **Residuals (принятые риски)** | `ASSURANCE.md` §9, `HEALTH_CHECK_DESIGN.md` (C9), `C4_FUZZING_PLAN.md` (C4) |

## Полный список документов

Полный указатель с каноничным статусом (каноничный / референс / исторический) —
в [`../README.md`](../README.md) §1–§4; там же эталонные числа (§5). Здесь — только
рекомендуемый порядок чтения выше, чтобы не дублировать список.

---

**Глоссарий:** [`../GLOSSARY.md`](../GLOSSARY.md) — VC, Pre/Post, Tier, Capability.
**Методология:** [`../methodology/README.md`](../methodology/README.md) — «конституция ИИ-агента», кейсы.
