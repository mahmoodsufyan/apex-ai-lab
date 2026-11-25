# Phase 1 Closure Record - Hands-On APEX 26.1

**Closure date:** 2026-11-25
**Baseline commit:** `8b947645fbd7b8870e43db450c4b6fdbe25f3596`
**Owner:** explicitly accepted Phase 1 completion (runtime acceptance and evidence below)
**Method:** manual APEX 26.1 exercises by the owner; independent metadata audit; read-only diagnostics.
**No automated browser or runtime test suite was executed for the acceptance checks.**

---

## A. Original educational objective

PLAN §8: *"Build pages manually: Interactive Report, Form, Faceted Search, Modal, Validation,
Process, Branch. No AI yet. Objective: Know what correctness looks like before judging AI
deliverables."*

**Result: achieved.** Application 101 (`P1 Lab`) contains all seven components, built manually
in App Builder, and the owner has confirmed the runtime behaviour.

---

## B. Completed components

| # | Component | Page | Verified basis |
|---|---|---|---|
| 1 | Interactive Report | 2 | APEX metadata: region type, 5 columns, sort/filter/save enabled |
| 2 | Form | 4 | APEX metadata: native form on `P1_LAB_ITEMS`, 7 items, create/save buttons |
| 3 | Faceted Search | 5 | APEX metadata: 3 facets (status, category, amount range) + results report |
| 4 | Modal Dialog | 4 | APEX metadata: `pageMode: modalDialog`, opened from page 5 edit/create |
| 5 | Validation | 4 | APEX metadata: amount range validation and timestamp validation |
| 6 | Process | 4 | APEX metadata: form initialization, automatic row processing, close dialog |
| 7 | Branch | 5 | APEX metadata: `BACK_HOME` branch on page 5 |

**Note:** page 4 has no branch. Navigation away from the page-4 modal is performed by the
`Close Dialog` process (condition: request in `CREATE,SAVE`). The Branch component is
demonstrated on page 5. This corrects the simplified mapping in the acceptance audit's §B.

All seven components are **metadata-verified (7/7)**. Runtime behaviour is **owner-attested**,
not independently executed by an automated test.

---

## C. Acceptance evidence

- Seven components verified through APEX metadata inspection (7/7).
- Ten runtime checks passed according to explicit owner confirmation (10/10, owner-attested).
  The owner manually completed the Phase 1 exercises and has approximately eight years of
  professional Oracle APEX experience.
- Application 101 is preserved in Git as a **26-file faithful reference export** at
  `apex/apexlang/p1lab/`.
- Its credential metadata artifact is tracked without any actual credential secret, per the
  preservation security review (`docs/phase1-apexlang-compatibility.md`, F-APXL-004).
- Application 100 (`apex/apexlang/test/`) is unchanged and remains the protected Phase 0 baseline.
- The practice table definition and seed records are preserved under `db/` (see §D).
- Test rows 21 and 41 are retained with explicit owner approval and are recorded separately
  from the six-row synthetic seed.
- The owner accepted the export-intrinsic whitespace exception recorded for the historical
  preservation commit. That exception does not extend to new files.

### Owner-attested runtime checks

The ten checks from `docs/phase1-acceptance-audit.md` §E were confirmed as passing:

1. Page 2 interactive report renders, searches, sorts, filters, and saves.
2. Page 4 modal opens and closes correctly and shows its title.
3. Page 4 form loads an existing row for edit and a blank form for create.
4. Page 4 validation messages block invalid submissions.
5. Page 4 inserts and updates rows correctly.
6. Page 4 closes only on CREATE/SAVE and page 5 refreshes afterwards.
7. Page 5 facets filter in real time and counts update.
8. Page 5 edit/create links open page 4 with the correct context.
9. Page 5 reset clears the facets.
10. Navigation menu entries work.

---

## D. Practice database definition

Live `APEXLAB.P1_LAB_ITEMS` was inspected read-only on 2026-11-25 and preserved logically:

| Artifact | Contents |
|---|---|
| `db/tables/p1_lab_items.sql` | Columns, identity primary key, defaults, nullability, named check constraints |
| `db/seed/p1_lab_items_seed.sql` | The original six synthetic records (ITEM_ID 1-6) |
| `db/seed/p1_lab_items_runtime_test_records.sql` | Retained runtime test records (ITEM_ID 21, 41) |

Key verified properties: `ITEM_ID NUMBER(22)` identity `BY DEFAULT` (start 1, increment 1,
cache 20, no cycle/order); `ITEM_NAME VARCHAR2(120)`, `CATEGORY VARCHAR2(30)`,
`STATUS VARCHAR2(20) DEFAULT 'NEW'`, `NEEDED_BY DATE`, `AMOUNT NUMBER(22,2)`,
`CREATED_AT TIMESTAMP(6) DEFAULT SYSTIMESTAMP`; all columns `NOT NULL`; PK on `ITEM_ID`;
checks `amount > 0`, category and status enumerations. No foreign keys, triggers, or
non-primary indexes.

The scripts are preservation records only. They were **not executed**, and the database was
not modified. Environment-specific object names (system-generated constraint/index names and
the identity sequence name) are documented in the table script but deliberately not reproduced.

---

## E. Known limitations carried forward

See `docs/phase1-apexlang-compatibility.md` for evidence and detail.

| Finding | Status | Effect on Phase 1 closure |
|---|---|---|
| F-APXL-001: Ollama provider enumeration gap in the installed APEXlang compiler | **OPEN** | None. Runtime support and manual competency are unaffected. |
| F-APXL-002: Windows export path incompatibility in the hardened pipeline | **OPEN** | None for manual competency; blocks reproducible hardened export on this host. |
| F-APXL-003: Validation false-PASS risk (exit code vs compiler diagnostics) | **OPEN** | None for closure; the app 101 bundle is not validated. |
| F-APXL-004: Credential artifact tracking | **RESOLVED** | Scoped `.gitignore` exception; metadata only, no secret committed. |
| F-APXL-005: Workspace-wide import side effects of the exported AI service | **OPEN** | None for closure; import remains unauthorised. |

**Preserved process record:** the hardened `scripts/export.sh` pipeline failed on this
Windows/Git Bash host, so application 101 was exported with direct SQLcl and published
manually. That bypass of the hardened pipeline (lock, staging promotion, identity gate) is
recorded as an authorisation deviation. The preserved bundle is therefore not evidence that
the hardened export pipeline works.

---

## F. Classification of the preserved bundle

Application 101 is **EXPORTED - PRESERVED - NOT VALIDATED - NOT IMPORT-READY -
NOT RELEASE-READY**.

- It is not described here, and must not be treated, as validated.
- It is not import-ready: the installed compiler rejects `provider: OLLAMA`, and the
  workspace-component side effects have not been accepted.
- It is not deployment-ready or release-ready.
- Preservation in Git is not validation, deployment approval, or release acceptance.

---

## G. Closure decision

**Phase 1 - Hands-On APEX 26.1: CLOSED.**

The original educational objective - knowing what correctness looks like before judging AI
deliverables - has been achieved through manual construction of all seven components and the
owner's confirmed runtime acceptance.

The remaining compiler and toolchain findings are separate engineering issues. They do not
invalidate the owner's demonstrated manual APEX competency and do not block Phase 2
*educational* readiness. They do block **import readiness** for application 101.

**Phase 2 - APEXlang in Depth: NEXT (not started).**
