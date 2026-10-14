# STATE — Current State

> Update this file at the end of each work session. It is your primary defense against loss of momentum.

---

## Now

| | |
|---|---|
| **Phase** | Phase 0 — Laboratory |
| **Step** | 11 of 14 — REST-enable project schema |
| **Last Updated** | 2026-08-18 |
| **Status** | 🟢 Pipeline functional — baseline verification complete |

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
[ ] 11. REST-enable schema APEXLAB
[ ] 12. Git + VS Code + Oracle SQL Developer extension
[ ] 13. Ollama + local model + Generative AI Service in APEX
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
[ ] Project schema REST-enabled
[x] 1-page sample test app created manually → app 100 "test"
[x] apex export -exptype apexlang           → Succeeded
[x] Manual edit of page title in .apx file
[x] apex validate                           → Succeeded
[x] apex import                             → Succeeded
[x] ⭐ Modified application opens and works in browser
[ ] Ollama responds to call from APEX
[x] oracle/skills present in .agents/skills/
```

> ⛔ **Gate:** Do not advance to Phase 1 before **all** checklist items are complete.
> ⭐ **Most important completed item:** The `export → edit → validate → import` cycle works manually,
> and the edit rendered in the browser. This is the foundation for everything that follows.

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
| 0 | Laboratory | 3 weeks | 🟢 ~85% |
| 1 | Hands-on APEX 26.1 | 2 | ⬜ |
| 2 | APEXlang in depth | 3 | ⬜ |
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
| Ollama model: Quantized 7B (Q4) | 🟡 Tentative | audit §5.1 — finalize in Step 13 |

---

## Session Log

| Date | Phase | Completed | Next |
|---|---|---|---|
| 2026-08-16 | Phase 0 | Repository setup, Constitution, role contracts | Environment audit |
| 2026-08-17 | Phase 0 | Aligned repository with v2.1 · Audit template | Execute audit |
| 2026-08-18 | Phase 0 | **Audit · JDK 21 · 26ai · ORDS · APEX · SQLcl · ⭐ Pipeline working** | REST-enable then Ollama |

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
