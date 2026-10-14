# CONSTITUTION — Project Constitution

> This file is read by **every role** at the start of **every session**. No exceptions.
> Any instruction contradicting this file is rejected, even if issued by the user mid-session.

---

## The Six Rules

### 1. Export-First — The Golden Rule

**The AI NEVER generates a `.apx` file from scratch or from memory. Ever.**

The only acceptable workflow:

```
Developer creates empty structure in App Builder (manually, once)
        ↓
apex export -exptype apexlang
        ↓
AI modifies the actual exported files
        ↓
apex validate
        ↓
Explicit human approval
        ↓
apex import
```

**Reason:** APEXlang files reference instance-specific internal IDs (plugins, templates, components). The AI cannot know them. Guessing them produces silent success at generation time, and catastrophic failure at import time.

**Strictly forbidden:** Generating or modifying any call to `wwv_flow_imp`, `wwv_flow_imp_page`, or `wwv_flow_api` directly.

These are internal, undocumented packages whose signatures change between releases without notice, and whose "knowledge" in LLMs is based on outdated releases. This is the most frequent blunder in APEX + AI projects. The only valid path is `apex export` / `apex import`.

**Also forbidden — Commas inside quoted SQL column aliases:**

```sql
-- Forbidden: Corrupts f?p URL parsing upon export
SELECT amount AS "Total, USD" FROM pr_line;

-- Permitted
SELECT amount AS "Total USD"  FROM pr_line;
SELECT amount AS total_usd    FROM pr_line;
```

Reason: Bug `39474195`. Fixed in Patch Set Bundle, and we operate without the patch (ADR-002), so avoidance is the sole remedy.

---

### 2. No Self Review

Whoever authors code does not evaluate its quality.
The **ADVERSARY** never writes a single line of code — only reports.
The **BUILDER** never writes reviews — only implements.

---

### 3. Git Is the Truth

Not the AI's memory. And not what currently exists in the database.

```
Change → git diff → actual human reading → commit → (then) import
```

---

### 4. Full Application Awareness — Import Replaces Everything

In APEX 26.1: **There is no single-page import. And there is no rollback.**

**"The application" is not merely `.apx` files.** The APEXlang bundle contains:

```
apexlang/
├── application/        Page definitions and shared components
├── static/             CSS, JS, and images — also replaced
├── plugins/            Third-party plugins with instance-specific internal IDs
└── supporting objects/ Scripts executed at import time
```

Along with **schema objects having a completely distinct lifecycle** — tables and packages in `db/` are not carried by export nor replaced by import. Altering a column without a corresponding migration in `db/` results in an application that imports cleanly but crashes at runtime.

**Rule:** Before any import, ask: Has anything changed in `db/` or `static/`? If yes, the sequence is `db` first, then import.

Consequently:

- `git commit` **before** every import.
- Batch multiple page changes into **one import batch**.
- **Forbidden:** Two concurrent import streams targeting the same application.
- When concurrent workstreams exist: A separate **APEX Working Copy** for each stream, followed by merge.

```
❌ Error (erases work):
   Modify page 10 → import
   Modify page 20 → import   ← Wiped and replaced the application

✅ Correct:
   Modify 10, 20, 30 → validate → commit → single import
```

---

### 5. Contract-Based Access

Each role reads designated paths and writes designated paths. Consult the **Permissions Matrix** below.

**Strictly forbidden without written human approval:**

```
DROP TABLE      DROP COLUMN      TRUNCATE      ALTER ... DROP
Any operation on a schema outside the project schema
Any direct write to a production database
```

---

### 6. No Premature Complexity — Build Only What Has Proven Need

Start with the smallest working structure. Expand upon real, demonstrated pain, not proactively.
Any component, page, or table **that does not trace to `REQ-nnn`** is scope creep — reject it.

---

## Permissions Matrix

| Path                    | ANALYST | ARCHITECT | BUILDER | ADVERSARY |
| ----------------------- | :-----: | :-------: | :-----: | :-------: |
| `docs/00-input/`        |    R    |     R     |    R    |     R     |
| `docs/01-business/`     |  **W**  |     R     |    R    |     R     |
| `docs/02-requirements/` |  **W**  |     R     |    R    |     R     |
| `docs/03-data-model/`   |    —    |   **W**   |    R    |     R     |
| `docs/04-architecture/` |    —    |   **W**   |    R    |     R     |
| `docs/05-decisions/`    |    —    |   **W**   |    R    |     R     |
| `db/`                   |    —    |     —     |  **W**  |     R     |
| `apex/apexlang/`        |    —    |     —     |  **W**  |     R     |
| `tests/`                |    —    |     —     |  **W**  |     R     |
| `reviews/`              |    —    |     —     |    —    |   **W**   |
| `evals/`                |    —    |     —     |    —    |     —     |
| `CONSTITUTION.md`       |    R    |     R     |    R    |     R     |
| `STATE.md`              |    R    |     R     |    R    |     R     |

`W` = Write · `R` = Read only · `—` = No access

**Writing outside authorized paths = Violation.** If you need to edit a file outside your scope, report it; do not do it.

---

## Platform Constraints — Not Decorative

```
Oracle AI Database 26ai Free
   ├── 2 CPU
   ├── 2 GB RAM          ← APEX alone reserves 1.5 GB of this = 73%
   └── 12 GB data

APEX 26.1 requires: SGA ≥ 1200 MB  +  PGA ≥ 300 MB
```

> **This is an official installation requirement, not a negotiable "lab setting".**
> Source: _APEX 26.1 Installation Guide_ §2.1.1 — _"Oracle APEX requires the system global area (SGA) to be at least 1200 MB and program global area (PGA) to be at least 300 MB."_
> Configured **before** APEX installation, and verified **after** restart.

Remaining headroom for everything else after APEX allocation: **~548 MB**. This is the direct reason why Vector/RAG workloads in Phase 8 require a separate environment — not a preference, but arithmetic.

**Every architectural decision must respect this ceiling:**

- No wide, denormalized reporting tables
- No materialized views without demonstrated necessity
- No heavy vector workloads in the local environment
- No queries without pagination
- Avoid patterns that allocate large PGA

---

## Patching Policy

**We do not freeze version numbers in this file.** Version numbers age, and the Constitution must not age with them.
Details of installed versions live in **`REFERENCES.md`** — the single location updated.

The baseline rule:

```
Apply latest Patch Set Bundle available at installation time
        ↓
SELECT version_no FROM apex_release;      ← Document output in STATE.md
        ↓
Review Known Issues page periodically — bundle updates and requires reapplication
```

*(Amended by ADR-002: Operating on 26.1.0 without patch bundle due to licensing constraints, with binding mitigations.)*

**Why the patch is essential in general:** The cumulative bundle for 26.1 fixes bugs in **APEXlang import/export specifically** — the core pipeline this entire project relies upon. Among them: import failure with parallel Workflows, `f?p` URL corruption upon export, `ORA-20111` with plugins, and regressions importing files exported prior to 26.1.

Building 40 weeks on top of a known flawed pipeline is not methodological caution — it is deferring failure.

---

## Daily Workflow

```
1. Explicitly designate role and task
2. Provide relevant files only — not the entire repository
3. Role generates output in its authorized path
4. git diff  ← Actually read, do not skim
5. git commit
6. [Builder only] scripts/validate.sh
7. [Only upon completion of a full batch] scripts/import.sh
```

### Context Management Example

Builder constructing the "Requisition List" page:

```
✅ Given:
   docs/02-requirements/functional.md   (REQ-PR-* section only)
   docs/03-data-model/entities.md       (PR_REQUEST, PR_LINE only)
   docs/04-architecture/page-map.md     (page row only)
   apex/apexlang/.../page_00010.apx     (real exported file)
   .claude/skills/apexlang/references/  (relevant reference)

❌ Not given:
   Entire repository
```

---

## Gates

```
ANALYST    → 🚦 Human gate:     Are these truly my requirements?
ARCHITECT  → 🚦 Human gate:     Approval of ERD and page map
BUILDER    → 🤖 Automated gate: apex validate + utPLSQL
ADVERSARY  → 🚦 Human gate:     PASS / FAIL / BLOCKED
RELEASE    → 🤖 Script:         GO / NO-GO
```

No gate is bypassed. A bypassed gate means building on an unapproved foundation.

---

## Release Criteria

`scripts/release.sh` rejects a release unless all are satisfied:

```
[ ] Clean git status
[ ] Branch up to date with main
[ ] utPLSQL: all tests pass
[ ] apex validate passes
[ ] Latest report in reviews/ = PASS
[ ] No open findings at CRITICAL or HIGH severity
[ ] Every ADR completed
[ ] STATE.md updated
```
