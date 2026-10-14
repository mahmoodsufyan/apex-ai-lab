# REFERENCES — References & Installed Versions

> **This is the single location where version numbers are recorded.**
> The Constitution contains the rules; this file contains the numbers. Numbers age — rules do not.
>
> On any upgrade: update here, and document the rationale in `docs/05-decisions/` as an ADR.

Last reviewed: **2026-08-17**

---

## 1. Reference Stack

| Component | Approved Version | Note |
|---|---|---|
| Operating System | Windows 11 Pro x64 | — |
| Database | Oracle AI Database 26ai Free | SID=`FREE` · PDB=`FREEPDB1` |
| Minimum Database Version | **23.26.0** (October 2025) | APEX 26.1 requirement on 26ai |
| APEX | **26.1** + latest Patch Set Bundle | See §3 (and ADR-002) |
| ORDS | **26.1.1+** | Installed **before** APEX — see §4 |
| Java | **JDK 21 LTS** | Oracle documents support for 17 and 21; 21 selected as LTS baseline |
| SQLcl | **26.1.2** | ⛔ **Not 26.2** — see §5 |
| Export Format | APEXlang (`-exptype apexlang`) | — |
| Skills Library | `oracle/skills` | `npx skills add` |
| Local LLM | Ollama | — |
| Editor | VS Code + Oracle SQL Developer extension | — |
| Version Control | Git + GitHub | — |
| Testing | utPLSQL | — |
| CI/CD | GitHub Actions | — |
| Advanced AI | OCI · Vector · RAG · Select AI · MCP | **Phase 8 only** — see §6 |

---

## 2. Official Installation Requirements

Source: [APEX 26.1 Installation Guide — Installation Requirements](https://docs.oracle.com/en/database/oracle/apex/26.1/htmig/apex-installation-requirements.html)

### 2.1 Memory — §2.1.1

> *"Oracle APEX requires the system global area (SGA) to be at least 1200 MB and program global area (PGA) to be at least 300 MB."*

```sql
SHOW PARAMETER SGA_TARGET
SHOW PARAMETER PGA_AGGREGATE_TARGET

ALTER SYSTEM SET SGA_TARGET='1200M'          SCOPE=spfile;
ALTER SYSTEM SET PGA_AGGREGATE_TARGET='300M' SCOPE=spfile;

SHUTDOWN
STARTUP
-- Then re-verify
```

> If `SGA_TARGET = 0`, the database uses Automatic Memory Management — adjust `MEMORY_TARGET` instead.

**Impact on 26ai Free:** 1500 MB out of 2048 MB = **73%**. Remaining headroom ~548 MB. This is a permanent architectural constraint.

### 2.2 WORKAREA_SIZE_POLICY — §2.1.2

```sql
SHOW PARAMETER WORKAREA_SIZE_POLICY

-- If MANUAL:
ALTER SESSION SET WORKAREA_SIZE_POLICY = AUTO;
-- Then run installation in the same session

-- In a CDB, this must be system-wide:
ALTER SYSTEM SET WORKAREA_SIZE_POLICY=AUTO SCOPE=BOTH;
```

### 2.3 Disk Space — §2.4

| Item | Space |
|---|---|
| APEX files (English only, `apex_26.1_en.zip`) | 670 MB |
| APEX files (Full, `apex_26.1.zip`) | 1178 MB |
| APEX tablespace | 260 MB |
| `SYSTEM` tablespace | 128 MB |
| Each additional language | 60 MB |

### 2.4 Oracle XML DB — §2.5

Mandatory. **The installer halts without it.** Installing it creates the `ANONYMOUS` user — **must not be deleted**, otherwise workspace provisioning fails.

---

## 3. Patching

| | |
|---|---|
| Cumulative Bundle Number | **39179920** (My Oracle Support) |
| Latest Known Update | **August 10, 2026** |
| `PATCH_VERSION` at time of writing | **3** → Product version **26.1.3** |
| Nature | Cumulative · Updated repeatedly · **Requires reapplication** |

```sql
SELECT version_no FROM apex_release;   -- Expected: 26.1.3 or newer
```

*(Governed by ADR-002: Operating on 26.1.0 without patch bundle due to licensing constraints, with mitigations.)*

### Why This Bundle Is Essential in General

Fixes bugs in **APEXlang import/export specifically** — the core pipeline the project relies upon:

| Bug | Impact |
|---|---|
| `39393807` | Import failure with parallel Workflows |
| `39359834` | "exported from APEX version" field empty in APEXlang UI import |
| `39474195` | Export corrupts `f?p` URL parsing with quoted SQL columns containing commas |
| `39427696` | Regression importing workspace files exported prior to 26.1 |
| `39420516` | Checksum not computed for Master Component |
| `39401806` | Import failure with `ORA-20111` on plugins |
| `39557252` | Import does not preserve application locks |

Release Notes 26.1 dedicates Section **10.1** to *Known Issues for Importing APEXlang Applications in App Builder*.

**Note:** APEX 26.1 was released May 14, 2026, and re-released **May 25** to address bug 39397271. Verify you are on the re-released build.

🔗 [Known Issues page for 26.1](https://www.oracle.com/tools/downloads/apex-downloads/apex-261-known-issues/) — **Review periodically.**

---

## 4. Installation Order

**Changed in 26.1.** From Installation Guide §2.3:

> *"As of Oracle APEX 26.1, Oracle now recommends in new installations, ORDS should be installed before APEX."*

```
JDK 21  →  Database 26ai  →  SGA/PGA + WORKAREA  →  ORDS  →  APEX  →  Patch  →  SQLcl
```

This is the reverse of older releases. Do not follow outdated guides.

---

## 5. Why SQLcl 26.1.2 and Not 26.2

**26.2 corrupts static files in APEXlang export** — it does not clean up legacy files upon re-export, accumulating remnants of prior exports inside the bundle, rendering `git diff` unreliable.

Since Rule 1 is Export-First, and Rule 3 relies on `git diff` for human review, an unclean export undermines both.

**Do not upgrade SQLcl** until this is verified fixed and documented in an ADR.

---

## 6. Removed in 26.1 — Do Not Build Upon

| Removed | Replacement |
|---|---|
| JSON Application Export | APEXlang |
| CKEditor | Built-in Rich Text Editor |
| TinyMCE RTE | Built-in Rich Text Editor |
| CSSO (CSS Optimizer) | — |

**Change in `APEX_AI`:** Functions `CHAT` and `GENERATE` changed signatures. Pre-26.1 examples will not work unmodified.

---

## 7. Platform Limits

```
Oracle AI Database 26ai Free
   ├── 2 CPU
   ├── 2 GB RAM     ← APEX reserves 1.5 GB
   └── 12 GB data
```

**Phase 8 (Vector / RAG):** These workloads do not fit in the ~548 MB headroom. Plan a separate environment — OCI Always Free or another host. Do not attempt to run them locally.

---

## 8. Permanent Links

| Reference | Link |
|---|---|
| Installation Requirements | https://docs.oracle.com/en/database/oracle/apex/26.1/htmig/apex-installation-requirements.html |
| APEX Downloads | https://www.oracle.com/tools/downloads/apex-downloads/ |
| Known Issues 26.1 | https://www.oracle.com/tools/downloads/apex-downloads/apex-261-known-issues/ |
| APEX 26.1 Documentation | https://docs.oracle.com/en/database/oracle/apex/26.1/ |
| ORDS | https://www.oracle.com/database/sqldeveloper/technologies/db-actions/download/ |
| SQLcl | https://www.oracle.com/database/sqldeveloper/technologies/sqlcl/download/ |
| Oracle Skills | https://github.com/oracle/skills |
| utPLSQL | https://www.utplsql.org/ |

---

## 9. Change Log

| Date | Change |
|---|---|
| 2026-08-17 | Initial file creation. Documented official memory requirements, `WORKAREA_SIZE_POLICY`, ORDS-before-APEX installation sequence, and patching policy. |
