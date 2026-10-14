# Oracle APEX AI Lab

An AI-assisted Oracle APEX engineering lab, built on **APEX 26.1 + APEXlang + Oracle AI Database 26ai**.

> **The golden rule to remember:**
> The AI never writes `.apx` from scratch. It modifies real exported files, and these are validated before import.

---

## Getting Started

```bash
# 1. Connection settings (SCR-001)
cp scripts/env.local.template.sh scripts/env.local.sh
# Edit SQLCL_CONNECTION, APEX_WORKSPACE and APEX_APP_ID as declarative data only

# 2. Official Oracle Skills
npx skills add oracle/skills/apex
npx skills add oracle/skills/db

# 3. Execution permissions
chmod +x scripts/*.sh

# 4. First export
sh scripts/export.sh
```

---

## Repository Structure

```
CONSTITUTION.md      ← The Constitution: The Six Rules and permissions matrix
REFERENCES.md        ← Versions and installation prerequisites — single location for numbers
STATE.md             ← Where you are now — update each session

.claude/
  CLAUDE.md          ← Environment context (Codex: copy to AGENTS.md)
  skills/            ← From oracle/skills — never author manually

roles/               ← Contracts for the four roles
  1-analyst/         ← Requirements
  2-architect/       ← Data model + architecture
  3-builder/         ← Implementation
  4-adversary/       ← Security + performance + review

docs/
  00-input/          ← Raw inputs
  01-business/       ← ANALYST
  02-requirements/   ← ANALYST
  03-data-model/     ← ARCHITECT
  04-architecture/   ← ARCHITECT
  05-decisions/      ← ARCHITECT (ADRs)

db/                  ← BUILDER
apex/apexlang/       ← BUILDER — source of truth for the application
tests/               ← BUILDER
reviews/             ← ADVERSARY only
evals/               ← Role quality evaluation
scripts/             ← Automation
```

---

## Roles

```
      Your Input
         │
         ▼
    [1] ANALYST      Requirements + acceptance criteria
         │
      🚦 Human Gate
         ▼
    [2] ARCHITECT    ERD + page map + ADRs
         │
      🚦 Human Gate
         ▼
    [3] BUILDER      PL/SQL API → APEXlang
         │
      🤖 validate + utPLSQL
         ▼
    [4] ADVERSARY    Security + performance + code review
         │
      🚦 PASS / FAIL / BLOCKED
         ▼
    [5] RELEASE      Script, not AI
```

**The Orchestrator is you.** The gates are your decision points.

### Usage Pattern

At the start of each session:

```
Read CONSTITUTION.md and roles/2-architect/ROLE.md.
You are now ARCHITECT. Adhere to the permissions matrix.
Task: <...>
```

Then provide **relevant files only** — not the entire repository.

---

## Commands

| Command | Function |
|---|---|
| `sh scripts/export.sh` | APEX → `apex/apexlang/` — run first, always |
| `sh scripts/validate.sh` | Validate before import |
| `sh scripts/import.sh` | ⚠️ Replaces entire application — explicit approval only |
| `sh scripts/release.sh` | Release gate GO/NO-GO |

---

## Environment

```
Oracle AI Database 26ai Free   ← 2 CPU · 2 GB RAM · 12 GB
Oracle APEX 26.1               ← (+ Patch Bundle 39179920 where supported; see ADR-002)
ORDS 26.1.1+                   ← Installed before APEX
SQLcl 26.1.2                   ← Not 26.2
JDK 21 LTS
Ollama                         ← Local LLM, zero cost
```

⚠️ **Real memory constraint:** APEX alone claims SGA 1200MB + PGA 300MB out of 2 GB. Effective headroom is ~500 MB. Design accordingly.

---

## Reference Documents

| File | Content | When to Read |
|---|---|---|
| `CONSTITUTION.md` | Binding rules | **Every session, every role** |
| `STATE.md` | Current status | Beginning and end of each session |
| `docs/PLAN.md` | Approved plan — 8 phases / 40 weeks | At start of each phase |
| `REFERENCES.md` | Versions · prerequisites · patching policy | Upon install or upgrade |

In case of conflict: **`CONSTITUTION.md` takes precedence over `docs/PLAN.md`.**
Version numbers live in `REFERENCES.md` **alone** — not duplicated elsewhere.

---

## Known Constraints in APEX 26.1

```
❌ No single-page import — full application replacement only
❌ No rollback after import
❌ Runtime data is not exported (report settings, subscriptions, workflow instances)
⚠️ Requires at least one REST-enabled schema
⚠️ SQLcl 26.2 corrupts static files — remain on 26.1.2
```
