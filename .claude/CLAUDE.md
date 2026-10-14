# Project Context — Oracle APEX AI Lab

> The AI reads this file automatically. It contains environment facts and strict rules.
> (For Codex users: copy this to `AGENTS.md` in the project root.)

---

## Environment

```
Oracle AI Database : 26ai Free   (SID=FREE, PDB=FREEPDB1)
  Constraints      : 2 CPU · 2 GB RAM · 12 GB data
Oracle APEX        : 26.1  (+ Patch Bundle 39179920 where applicable; see ADR-002)
ORDS               : 26.1.1+   (port 8080)
SQLcl              : 26.1.2    ← Not 26.2
Java               : JDK 21 LTS
LLM Provider       : Local Ollama (Generative AI Service in APEX)
```

### Connection

```
SQLcl connection : apexlab
APEX workspace   : APEXLAB
Application ID   : 100
Schema           : APEXLAB   (REST-enabled)
```

> Configure values in `scripts/env.local.sh`, not here.

---

## Commands

```bash
sh scripts/export.sh      # APEX → apex/apexlang/   (run first, always)
sh scripts/validate.sh    # Validate before import
sh scripts/import.sh      # ⚠️ Replaces entire application — explicit approval only
sh scripts/release.sh     # Release gate GO/NO-GO
```

---

## Strict Rules

### 1. Export-First — The Most Critical

**Never author a `.apx` file from scratch or from memory. Ever.**

APEXlang files reference instance-specific internal IDs. Guessing them = catastrophic failure at import time.

The sole permitted sequence: Developer creates structure in App Builder → `export.sh` → modify actual files → `validate.sh` → approval → `import.sh`.

If the required file does not exist in `apex/apexlang/`, **STOP** and say:
> "Page X has not been created and exported yet. Create it in App Builder and run `scripts/export.sh`."

### 2. Skills First

Before authoring any APEXlang component, read the reference from `.claude/skills/apexlang/references/`.
Never guess a property name or valid value. What is not in the reference is not used.

### 3. Forbidden: `wwv_flow_imp`

This legacy format (SQL split) requires workspace context and instance-specific identifiers.
**APEXlang DSL only.** If `wwv_flow_imp_page.create_page_plug` or similar appears — stop immediately.

### 4. Import Replaces the Entire Application

No rollback. No single-page import.
- `git commit` before every import
- Batch modifications into a single import
- Forbidden: two concurrent imports targeting the same application

### 5. Roles

Operate in one designated role per session. Read its contract from `roles/`:

| Role | Writes to |
|---|---|
| ANALYST | `docs/01-business/` · `docs/02-requirements/` |
| ARCHITECT | `docs/03-data-model/` · `docs/04-architecture/` · `docs/05-decisions/` |
| BUILDER | `db/` · `apex/apexlang/` · `tests/` |
| ADVERSARY | `reviews/` only |

Writing outside authorized paths = violation. Report; do not act.

### 6. Forbidden Without Written Approval

```
DROP TABLE   DROP COLUMN   TRUNCATE   ALTER ... DROP
Any operation on a schema outside APEXLAB
```

### 7. Memory Ceiling

2 GB total, with APEX taking 1.5 GB. Effective headroom is ~500 MB.

- Every report: pagination mandatory
- No `SELECT *`
- `BULK COLLECT` with `LIMIT` always
- No materialized views without written justification

---

## PL/SQL Standards

```
- Bind variables always — no concatenation in SQL
- Every public procedure: explicit EXCEPTION block
- Every package: separate .pks and .pkb
- Transaction boundaries in API layer, never in APEX
- No COMMIT inside a business procedure unless it owns the transaction
- Set-based SQL over row-by-row loops (justify any cursor loop)
```

---

## Build Order

```
db/tables → db/constraints → db/indexes → db/views
  → db/packages (API layer) → tests/unit → apex/apexlang
```

Do not start APEXlang work until the API layer exists and passes tests.

---

## Traceability

Every entity and page must trace to `REQ-nnn`.
Untraced work = scope creep. Report it; do not build it.

---

## Style Guidelines

- No em dashes in generated content
- English for all technical prose, technical terms, and object names
- Database object names: English, singular, `<TABLE>_ID` for primary keys
