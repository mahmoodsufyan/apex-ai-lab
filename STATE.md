# STATE — Current State

> Update this file at the end of each work session. It is your primary defense against loss of momentum.

---

## Now

| | |
|---|---|
| **Phase** | Phase 0 - Laboratory: **CLOSED** (2026-11-20); Phase 1 - Hands-On APEX 26.1: **CLOSED** (2026-11-25) |
| **Step** | Phase 1 closure complete - Phase 2 next |
| **Last Updated** | 2026-11-25 |
| **Status** | Phase 1 CLOSED: 7/7 components metadata-verified; 10/10 runtime checks owner-attested. Phase 2 NEXT (not started). |

---

## Phase 0 — Progress Board

### Installation

```
[x]  1. Environment audit — install nothing before knowing what is present
[x]  2. JDK 21 LTS                      Temurin 21.0.12+8 (ADR-001)
[x]  3. Review environment variables     Nothing deleted — audit proved clean
[x]  4. Oracle AI Database 26ai Free    23.26.2.0.0 · FREE / FREEPDB1
[x]  5. SGA=1536M + PGA=512M            Configured by installer automatically
[x]  6. WORKAREA_SIZE_POLICY = AUTO     Automatic
[x]  7. ORDS 26.2.2                     D:\oracle\ords + separate config
[x]  8. APEX 26.1.0                     VALID · 0 invalid objects
[x]  9. Patch Set Bundle                ⛔ Bypassed — ADR-002
[x] 10. SQLcl 26.1.2                    D:\oracle\sqlcl · thin mode
[x] 11. REST-enable schema APEXLAB       ORDS id 10441 · BASE_PATH/apexlab · ENABLED · catalog auth ENABLED · 0 objects
[x] 12. Git + VS Code + Oracle SQL Developer extension   Git 2.50.1 · VS Code 1.145.2 · oracle.sql-developer 26.3.0
[x] 13. Ollama + local model + Generative AI Service in APEX
                                       mistral:7b Q4_K_M · ollama-local · Gate B5-D PASS (2026-11-20)
[x] 14. npx skills add oracle/skills    .agents/skills (uncommitted)
```

### Definition of Done

```
[x] docs/00-input/environment-audit.md written and committed
[x] java -version                           → 21.0.12
[x] SHOW PARAMETER sga_target               → 1536M
[x] SHOW PARAMETER pga_aggregate_target     → 512M
[x] SHOW PARAMETER workarea_size_policy     → AUTO
[x] ORDS responds on :8080/ords
[x] SELECT version_no FROM apex_release;    → 26.1.0
[x] Patch number documented in REFERENCES.md → Bypassed via ADR-002
[x] sql -version                            → 26.1.2
[x] Project schema REST-enabled            → ORDS id 10441 · BASE_PATH/apexlab · 0 published objects
[x] 1-page sample test app created manually → app 100 "test"
[x] apex export -exptype apexlang           → Succeeded
[x] Manual edit of page title in .apx file
[x] apex validate                           → Succeeded
[x] apex import                             → Succeeded
[x] ⭐ Modified application opens and works in browser   → browser PASS 2026-11-20 · app 100 / page 1 · `/ords/r/apexlab/test/home`
[x] Ollama responds to call from APEX       → APEX_AI.GENERATE · 46 chars · 29.4 s (native DB-session path)
[x] oracle/skills present in .agents/skills/
```

**Phase 0 closure (owner-approved, 2026-11-20):** checklist **14/14** · Definition of Done **18/18**.
Browser acceptance verified with ORDS on its existing configuration and operator sign-in; see
`D:\apex-ai-lab-evidence\2026-11-20-phase0-browser`.

> ⛔ **Gate:** Do not advance to Phase 1 before **all** checklist items are complete.
> ⭐ **Most important completed item:** The `export → edit → validate → import` cycle works manually,
> and the edit rendered in the browser. This is the foundation for everything that follows.

---

## Phase 1 - Closure Summary

| Item | Result |
|---|---|
| Status | **CLOSED** - 2026-11-25 (owner-approved) |
| Components | 7/7 metadata-verified: Interactive Report (p2), Form (p4), Faceted Search (p5), Modal Dialog (p4), Validation (p4), Process (p4), Branch (p5) |
| Runtime acceptance | 10/10 owner-attested (manual exercises; no automated runtime suite) |
| Reference export | App 101, 26 files, `apex/apexlang/p1lab/`, preservation commit `8b94764` |
| Export classification | EXPORTED / PRESERVED / NOT VALIDATED / NOT IMPORT-READY / NOT RELEASE-READY |
| Credential metadata | Tracked; metadata only, no credential secret (F-APXL-004 resolved) |
| Practice database | `db/tables/p1_lab_items.sql`; seed rows 1-6 and retained test rows 21, 41 under `db/seed/` |
| Test rows | 21 and 41 retained with owner approval |
| Baseline app | App 100 unchanged (`apex/apexlang/test/`) |
| Closure record | `docs/phase1-closure.md` |
| Phase 2 | NEXT - APEXlang in Depth (not started) |
| Open findings | F-APXL-001, F-APXL-002, F-APXL-003, F-APXL-005 (see `docs/phase1-apexlang-compatibility.md`) |

---

## Installed Environment

| Component | Version | Path |
|---|---|---|
| JDK | Temurin 21.0.12+8 | `C:\Program Files\Eclipse Adoptium\jdk-21.0.12.8-hotspot` |
| JDK (Coexisting) | 26 — **Not deleted** | `C:\Program Files\Java\jdk-26` (ADR-001) |
| Database | 26ai Free 23.26.2.0.0 | `C:\app\HP\product\26ai\dbhomeFree` |
| ORDS | 26.2.2.r2041619 | `D:\oracle\ords` · config: `D:\oracle\ords-config` |
| APEX | 26.1.0 | `D:\oracle\apex` · images: `D:\oracle\apex\apex\images` |
| SQLcl | 26.1.2 | `D:\oracle\sqlcl` |
| Workspace | `APEXLAB` | schema `APEXLAB` · 100 MB |
| Test App | 100 — `test` | `apex/apexlang/test/` |

### Critical Configurations — Do Not Tamper

```
plsql.gateway.mode = proxied      ← Without this, every f?p URL returns 404
db.servicename     = FREEPDB1     ← Not CDB$ROOT
APEX_260100        = LOCKED       ← Engine schema, remains locked
SQLcl connection   = thin         ← Use //host:port/service
PATH               = No dbhomeFree ← Forces SQLcl onto broken OCI
```

---

## Phase Map

| Phase | Description | Duration | Status |
|---|---|---|---|
| 0 | Laboratory | 3 weeks | 🟢 CLOSED — 2026-11-20 |
| 1 | Hands-on APEX 26.1 | 2 | CLOSED - 2026-11-25 |
| 2 | APEXlang in depth | 3 | NEXT - not started |
| 3 | Essential Oracle 26ai | 4 | ⬜ |
| 4 | First role (Analyst) | 2 | ⬜ |
| 5 | Remaining roles | 5 | ⬜ |
| 6 | Applied project | 12 | ⬜ |
| 7 | Hardening | 4 | ⬜ |
| 8 | Conditional exploration | 5 | ⬜ |

🟢 Completed · 🟡 In progress · ⬜ Not started · 🔴 Blocked

---

## Currently Blocked

_(None)_

---

## Pending Decisions

| Decision | Status | Reference |
|---|---|---|
| JDK 21 alongside 26, not replacing it | ✅ Resolved | ADR-001 |
| Proceed without Patch Set Bundle | ✅ Resolved | ADR-002 |
| Enforce LF on APEXlang files | ✅ Resolved | ADR-003 |
| Ollama model: Quantized 7B (Q4) | ✅ Resolved — `mistral:7b` Q4_K_M (2026-11-20) | audit §5.1 · Gate B5-D |

---

## Session Log

| Date | Phase | Completed | Next |
|---|---|---|---|
| 2026-08-16 | Phase 0 | Repository setup, Constitution, role contracts | Environment audit |
| 2026-08-17 | Phase 0 | Aligned repository with v2.1 · Audit template | Execute audit |
| 2026-08-18 | Phase 0 | **Audit · JDK 21 · 26ai · ORDS · APEX · SQLcl · ⭐ Pipeline working** | REST-enable then Ollama |
| 2026-11-20 | Phase 0 | **Step 13 — native APEX→Ollama generation PASS** (Gate B5-D) | Steps 11–12, then Phase 1 |
| 2026-11-20 | Phase 0 | **Step 11 — REST enablement verified** (ORDS id 10441, 0 objects) | Step 12 |
| 2026-11-20 | Phase 0 | **Step 12 — tooling verified** · checklist complete | Phase 0 closure approval |
| 2026-11-20 | Phase 0 | **DoD 16 browser verification PASS — Phase 0 CLOSED** (14/14 · 18/18) | Phase 1 planning only (not started) |
| 2026-11-25 | Phase 1 | **Preservation commit `8b94764`** - app 101 26-file reference export and compatibility report | Owner acceptance |
| 2026-11-25 | Phase 1 | **Phase 1 CLOSED** - 7/7 components metadata-verified; 10/10 runtime checks owner-attested; practice DB definition preserved | Phase 2 |

### Session Details: 2026-08-18

**Completed:**
- Environment audit detected JDK 26 conflict with ORDS prior to installation
- Three documented ADRs (JDK · Patch · LF)
- Full installation in order: JDK → 26ai → ORDS → APEX
- ⭐ `export → edit → validate → import` cycle works and edit displayed in browser

**Obstacles Resolved:**
| Obstacle | Resolution |
|---|---|
| `java -version` failed despite being on PATH | Broken `javapath` symlinks — resolved with `%JAVA_HOME%\bin` at front |
| ORDS connected to `CDB$ROOT` and prompted install on `PDB$SEED` | Aborted and restarted with `S` → `FREEPDB1` explicitly |
| Every `f?p` link returned 404 despite healthy APEX | `plsql.gateway.mode = DISABLED` → `proxied` |
| SQLcl `NoClassDefFoundError` | Truncated `sql.exe` from `dbhomeFree\bin` preceded SQLcl in PATH |
| SQLcl built `jdbc:oracle:oci8:` | Removed `dbhomeFree` from PATH + used `//host:port/service` syntax |
| Git converted LF to CRLF in APEXlang files | `.gitattributes` — ADR-003 |

### Session Details: 2026-11-20

**Completed — Step 13 closed (Gate B5-D):**
- Selected local model: `mistral:7b`, quantization Q4_K_M (4.07 GB), provider Ollama
- Integration: native Oracle APEX Generative AI Service, static ID `ollama-local`
- Native APEX Test Connection: PASS (earlier read-only audit)
- Native APEX_AI.GENERATE from an APEX session under `APEXLAB`: PASS
  - App `100` / page `1`, temperature `0`, one generation invocation, zero retries
  - Response: 46 characters — `APEX OLLAMA OK. How can I assist you further?`
  - Duration 29.4 s including cold model load; SQLcl exit code `0`
  - Session created and deleted once; independent check: `0` rows in `apex_workspace_sessions`

**Limitations (recorded, not defects):**
- Exercised the native database-session/SQLcl path only. ORDS and browser-based
  APEX generation were **not** exercised and must not be treated as PASS.
- ~2.20 GB VRAM used with partial CPU offload (Quadro M1200, 4 GB VRAM).
- One successful test says nothing about concurrency or sustained load.
- Prompt compliance was not exact (model appended a follow-up sentence).
- Model choice remains open to later quality/performance evaluation per the plan.

**Environment note:**
- SQLcl 26.1.2 required thin JDBC mode; an Arabic-locale JDBC hostname regex defect
  was worked around with process-scoped `-Duser.language=en -Duser.country=US`.
  No credentials or connection details recorded here.

**Step 11 — REST enablement verified (read-only, ORDS stopped):**
- `USER_ORDS_SCHEMAS`: id `10441` · `BASE_PATH` pattern `apexlab` · `STATUS=ENABLED` · `AUTO_REST_AUTH=ENABLED`
- Published AutoREST objects: `0` · modules / templates / handlers: `0`
- No enablement re-executed. HTTP accessibility was **not** verified — ORDS was stopped.

**Step 12 — tooling verified (read-only):**
- Git `2.50.1.windows.1` · `origin` configured · branch `main`
- VS Code `1.145.2` · `.vscode/settings.json` maps `*.apx` to YAML
- Extension `oracle.sql-developer` `26.3.0` installed; **not** exercised against a database

**Phase 0 closure — DoD 16 browser verification (2026-11-20):**
- Requirement: app opens and works in browser. Result: **PASS**.
- Workspace `APEXLAB` · app `100` (`test`) · page `1` (`Home`) · route `/ords/r/apexlab/test/home`.
- ORDS 26.2.2 started on its existing configuration; responded HTTP `200`.
- Deep link `/ords/f?p=100:1` resolved to the app login (`/ords/r/apexlab/test/login`);
  operator signed in with an existing account — credentials never seen or stored.
- Home page rendered with the expected modified title (`Modified by mahmood 2026-08-18`),
  app shell, theme 42/static resources, and app-icon image; navigation interaction succeeded;
  no blocking console errors.
- ORDS stopped again after the test; port 8080 released. This does not invalidate the test.
- Evidence: `D:\apex-ai-lab-evidence\2026-11-20-phase0-browser` ·
  `evidence-summary.md` SHA-256 `C005203992F4DE5082FF4AEC42034AFCD054FFAD0852C157924F859A2A06284F`.
- Limitations: no screenshot (automation screenshot unavailable; nothing fabricated);
  AI generation through the browser UI was **not** tested.

### Session Details: 2026-11-25

**Phase 1 closure (owner-approved, 2026-11-25):**
- Seven components metadata-verified (7/7); ten runtime checks confirmed by the owner (10/10, owner-attested, manual - no automated runtime suite).
- Application 101 preserved as a 26-file faithful reference export at `apex/apexlang/p1lab/` (commit `8b94764`). Classification: EXPORTED / PRESERVED / NOT VALIDATED / NOT IMPORT-READY / NOT RELEASE-READY.
- Credential metadata artifact tracked without any credential secret; scoped `.gitignore` exception.
- Practice table and data preserved logically: `db/tables/p1_lab_items.sql`, `db/seed/p1_lab_items_seed.sql` (rows 1-6), `db/seed/p1_lab_items_runtime_test_records.sql` (rows 21, 41 retained with owner approval). Scripts were not executed.
- Open findings carried forward: F-APXL-001 (Ollama compiler provider enumeration), F-APXL-002 (Windows export path), F-APXL-003 (validation false-PASS risk), F-APXL-005 (workspace import side effects). F-APXL-004 resolved.
- Hardened export bypass and manual publication remain recorded in `docs/phase1-apexlang-compatibility.md`.
- Application 100 unchanged. Phase 2 is NEXT (not started); educational readiness is separate from application 101 import readiness.
