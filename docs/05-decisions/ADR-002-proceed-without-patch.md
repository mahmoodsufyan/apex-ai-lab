# ADR-002 — Proceeding on APEX 26.1.0 Without Patch Set Bundle

| | |
|---|---|
| **Status** | ✅ Accepted |
| **Date** | 2026-08-17 |
| **Phase** | Phase 0 · Step 9 |
| **Amends** | `CONSTITUTION.md` §Patching Policy · `REFERENCES.md` §3 |

---

## Context

`CONSTITUTION.md` originally decided that applying the latest Patch Set Bundle is **mandatory**, because the bundle fixes 7 bugs in APEXlang import/export — the heart of the project pipeline.

Upon reaching implementation, it became clear that the developer **does not possess a My Oracle Support account**, and that the account itself is not granted without a paid support contract:

> *"You **do** need a support contract to obtain a My Oracle Support account. You can download patches and updates only if you have a My Oracle Support account."*
> — [Oracle Docs — Patching FAQ](https://docs.oracle.com/cd/E14571_01/doc.1111/e14143/faq.htm)

> *"Instead of individual patch releases, Oracle provides cumulative Patch Set Bundles, **which require a "My Oracle Support" account for download**."*
> — [endoflife.date/oracle-apex](https://endoflife.date/oracle-apex)

**This is not a solvable technical obstacle, but a licensing constraint.** There is no legitimate way to obtain the bundle without a support contract.

> ⚠️ Public CDN links (`static.oracle.com/cdn/apex/26.1.3/`) serve **static files only** — images, CSS, and JS. They do not contain the patch scripts for the database and are not a substitute.

---

## Options

### A · Purchase an Oracle support contract
- ❌ Thousands of dollars annually for an individual learning project — completely disproportionate

### B · Migrate to Autonomous Database Always Free
- ✅ Oracle applies Patch Set Bundles automatically
- ❌ Invalidates most of Phase 0 (no control over database, no local ORDS)
- ❌ Conflicts with plan goal: building a fully owned local lab
- 💡 **Remains a useful verification option**, not for development — see "Mitigation"

### C · Wait for next major release (26.2)
- ✅ Fixes are merged into free major releases
- ❌ Suspends project for months without benefit

### D · Proceed on 26.1.0 with targeted mitigations ✅ **Selected**
- ✅ Work begins now
- ✅ The 7 bugs are **mostly avoidable** in this specific project context — see analysis
- ⚠️ Requires discipline on two specific points

---

## Analysis: Do the 7 Bugs Actually Affect Us?

I reviewed each bug against this project's context — **single developer · new project · zero plugins · zero workflows initially**:

| Bug | Description | Affects Us? | Why |
|---|---|:---:|---|
| `39393807` | Import failure with parallel Workflows | 🟢 **No** | No Workflows in plan. Purchase Requisition uses PL/SQL processes |
| `39359834` | "exported from APEX version" field empty in **APEXlang UI import** | 🟢 **No** | We import via **SQLcl CLI**, not the App Builder UI |
| `39474195` | Export corrupts `f?p` URL parsing with quoted SQL columns containing **commas** | 🔴 **Yes** | Real risk — see Mitigation #1 |
| `39427696` | Regression importing workspace files exported **prior to 26.1** | 🟢 **No** | Brand new project. Nothing predates 26.1 |
| `39420516` | Checksum not computed for **Master Component** | 🟡 **Maybe** | No shared components in plan. Monitored |
| `39401806` | Import failure with `ORA-20111` on **plugins** | 🟢 **No** | Zero plugins — and Rule 6 prevents premature complexity anyway |
| `39557252` | Import does not preserve **application locks** | 🟢 **No** | Single developer. Locks are for multi-user teams |

### Finding

**Only one bug actually touches us** — `39474195` — and it has a direct avoidance workaround.

This reframes the verdict: my prior assessment that "deferring the patch breaks the pipeline" was sound **as a general rule**, but overstated for this specific context. The 7 bugs afflict advanced use cases — plugins, workflows, shared master components, multi-developer teams, migrations from legacy versions — none of which exist in Phase 0–6.

---

## Decision

**Proceed on APEX 26.1.0 without the patch**, subject to four binding mitigations.

---

## Mitigations

### 1 · ⛔ Forbidden: Commas inside quoted SQL column aliases

This directly avoids `39474195`.

```sql
-- ❌ Forbidden — corrupts f?p parsing upon export
SELECT amount AS "Total, USD"      FROM pr_line;
SELECT name   AS "Last, First"     FROM employee;

-- ✅ Permitted
SELECT amount AS "Total USD"       FROM pr_line;
SELECT amount AS total_usd         FROM pr_line;
SELECT name   AS "Last - First"    FROM employee;
```

**Added to `CONSTITUTION.md` as a constraint on BUILDER, and inspected in `validate.sh`.**

### 2 · Avoid vulnerable components until further notice

| Component | Status |
|---|---|
| Plugins | ⛔ Forbidden — Rule 6 already forbids this |
| Workflows | ⛔ Deferred — Use PL/SQL processes |
| Master Components / Component Sharing | ⛔ Deferred |
| APEXlang UI import (App Builder interface) | ⛔ **Use SQLcl CLI exclusively** |

Any requirement for one of these will open a new ADR revisiting this decision.

### 3 · Backup before every import

The Constitution requires `git commit` before import. **We add database export**:

```sql
-- Before any import affecting schema
-- Or use Working Copy in APEX
```

Without the patch, any import failure is resolved by rolling back, not by in-place fixing.

### 4 · Periodic version verification

```sql
SELECT version_no FROM apex_release;   -- 26.1.0 expected
```

Review the [Known Issues page](https://www.oracle.com/tools/downloads/apex-downloads/apex-261-known-issues/) **monthly**. If a new bug appears that directly impacts our usage, reopen this decision.

---

## Acceptance Criteria

```
[ ] APEX 26.1.0 installed and export→edit→validate→import pipeline works
[ ] "No commas in quoted column aliases" constraint recorded in CONSTITUTION.md
[ ] validate.sh verifies this constraint
[ ] REFERENCES.md §3 updated to reflect that we are on 26.1.0, not 26.1.3
[ ] Forbidden components list documented in BUILDER contract
```

---

## Consequences

### Positive
- Project starts immediately at zero cost
- Imposed constraints (no plugins, no early workflows) **serve Rule 6** — minimal complexity, not excess
- Restriction to SQLcl CLI instead of GUI reinforces automation from day one

### Negative
- Unknown bugs may surface — without an upstream fix path
- **`39474195` remains a latent hazard** if the constraint is neglected
- Reaching Phase 8 (Advanced AI) may require components that collide with deferred bugs

### Reversal

This decision will be reopened upon the earliest of:
1. Gaining MOS access (employment, client, educational program)
2. Release of APEX 26.2 with integrated fixes
3. Occurrence of an unavoidable bug directly impacting our workflow

### 💡 Free Verification Option

**Oracle Autonomous Database Always Free** receives automated patch bundles. When suspecting strange behavior is caused by a patched bug:

```
Export application  →  Import to ADB Always Free  →  Compare behavior
```

If behavior differs, the patch is the cause. This serves as a free diagnostic tool, not a development environment.

---

## References

- [Oracle Patching FAQ — Support contract required for MOS account](https://docs.oracle.com/cd/E14571_01/doc.1111/e14143/faq.htm)
- [endoflife.date/oracle-apex](https://endoflife.date/oracle-apex)
- [APEX 26.1 Known Issues](https://www.oracle.com/tools/downloads/apex-downloads/apex-261-known-issues/)
- `REFERENCES.md` §3 — Patching Policy
- `CONSTITUTION.md` — Patching Policy
