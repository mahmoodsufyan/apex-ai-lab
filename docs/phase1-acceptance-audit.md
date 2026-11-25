# Phase 1 Acceptance Audit — App 101 `P1 Lab`

**Date:** 2026-11-25  
**Auditor:** AI Agent (read-only)  
**Scope:** Independent verification of seven Phase 1 components against APEX metadata and practice DB.  
**Method:** Strict read-only queries (no DDL/DML, no import/export, no AI inference, no browser automation).  
**Baseline Commit:** `94df9ad6d773e1fea16ca44615c6c1ba540b9f6b` (main, clean, synced with origin/main)

---

## A. Repo Baseline

| Item | Finding |
|------|---------|
| Branch / HEAD | `main` @ `94df9ad6d773e1fea16ca44615c6c1ba540b9f6b` |
| Working tree | Clean (no uncommitted changes) |
| Remote sync | `main...origin/main` — up to date |
| App 100 pages | 0 (Global), 1 (Home), 9999 (Login) — unchanged since Phase 0 |
| App 101 owner | `APEXLAB` (same workspace as app 100) |
| APEXlang export area | `apex/apexlang/test` only — contains app 100 (`test`) bundle; **no app 101 export** |
| `scripts/env.local.sh` | `APEX_APP_ID="100"` `APEX_WORKSPACE="APEXLAB"` — still pinned to app 100 |
| Export scripts | `export.sh` accepts one target arg; `resolve_app_dir.sh` enforces containment under `apex/apexlang/`; identity verification via `deployments/default.json` `app.id` |
| Import script | Destructive replace; requires clean committed target; `git commit` before every import (Rule 3) |
| DB migration dirs | `db/{tables,indexes,constraints,packages,views,seed}/` — all empty except `.gitkeep` |
| ORDS | Running on `127.0.0.1:8181` (launcher PID 26936, Java PID 23184) with `JAVA_TOOL_OPTIONS=-Duser.language=en -Duser.country=US` process-scoped workaround; stored config at `D:\oracle\ords-config` unchanged |
| AI Lead Studio | Container `ai-lead-studio-app-1` on `127.0.0.1:8080` (PID 20500, healthy) — not touched |

**Conclusion:** Repo baseline is clean. App 101 has **no exported representation in Git**. Export/import tooling is pinned to app 100.

---

## B. Component Inventory (Phase 1 Plan §8)

| # | Component (Plan §8) | Target Page(s) | Description |
|---|---------------------|----------------|-------------|
| 1 | **Interactive Report** | Page 2 | Inline query, 5 columns, search/sort/filter/save enabled |
| 2 | **Form** | Page 4 (Modal Dialog) | `P1 Item Form` on `P1_LAB_ITEMS`, create/edit/delete |
| 3 | **Faceted Search** | Page 5 | `P1 Item Search` with 3 facets (Status, Category, Amount) + results report |
| 4 | **Modal Dialog** | Page 4 | Page mode = Modal Dialog; triggered from page 5 Edit link and Create button |
| 5 | **Validation** | Page 4 | `VALID_AMOUNT` (0 < amount ≤ 5000), `P4_CREATED_AT` timestamp check |
| 6 | **Process** | Page 4 | Form Initialization + Automatic Row Processing (DML) + Close Dialog |
| 7 | **Branch** | Pages 4, 5 | Page 4: Close Dialog on CREATE/SAVE; Page 5: BACK_HOME, Create→p4, Reset→p5 |

---

## C. Database Findings — `P1_LAB_ITEMS`

### Structure
| Col # | Column | Type | Null? | Default |
|-------|--------|------|-------|---------|
| 1 | ITEM_ID | NUMBER(22) | N | `"APEXLAB"."ISEQ$$_101746".nextval` (identity BY DEFAULT, start 1, cache 20) |
| 2 | ITEM_NAME | VARCHAR2(120) | N | (none) |
| 3 | CATEGORY | VARCHAR2(30) | N | (none) |
| 4 | STATUS | VARCHAR2(20) | N | `'NEW'` |
| 5 | NEEDED_BY | DATE | N | (none) |
| 6 | AMOUNT | NUMBER(22) | N | (none) |
| 7 | CREATED_AT | TIMESTAMP(6) | N | `SYSTIMESTAMP` |

### Constraints
| Constraint | Type | Condition |
|------------|------|-----------|
| `P1_LAB_ITEMS_AMOUNT_CK` | Check | `amount > 0` |
| `P1_LAB_ITEMS_CATEGORY_CK` | Check | `category IN ('PERIPHERALS','EQUIPMENT','ACCESSORIES')` |
| `P1_LAB_ITEMS_STATUS_CK` | Check | `status IN ('NEW','PENDING','APPROVED')` |
| `SYS_C0014713`–`SYS_C0014719` | Check (NOT NULL) | Each column IS NOT NULL |
| `SYS_C0014723` | Primary Key | `ITEM_ID` |

**No foreign keys, no triggers, no additional indexes.**

### Data (8 rows)
| ITEM_ID | ITEM_NAME | CATEGORY | STATUS | NEEDED_BY | AMOUNT | CREATED_AT |
|---------|-----------|----------|--------|-----------|--------|------------|
| 1 | Keyboard | PERIPHERALS | NEW | 2026-12-03 | 75.00 | 2026-11-24 |
| 2 | Monitor | EQUIPMENT | PENDING | 2026-12-05 | 250.00 | 2026-11-24 |
| 3 | Mouse | PERIPHERALS | APPROVED | 2026-12-07 | 30.00 | 2026-11-24 |
| 4 | Headset | PERIPHERALS | NEW | 2026-12-10 | 90.00 | 2026-11-24 |
| 5 | Laptop Stand | ACCESSORIES | PENDING | 2026-12-12 | 55.00 | 2026-11-24 |
| 6 | Docking Station | ACCESSORIES | APPROVED | 2026-12-15 | 180.00 | 2026-11-24 |
| 21 | Webcam | PERIPHERALS | NEW | 2026-12-20 | 150.00 | 2026-11-25 |
| 41 | test | EQUIPMENT | NEW | 2026-11-30 | 300.00 | 2026-11-25 |

### Distributions
- **Status:** NEW=4, PENDING=2, APPROVED=2
- **Category:** PERIPHERALS=4, EQUIPMENT=2, ACCESSORIES=2
- **Amount range:** 30 – 300
- **Max ITEM_ID:** 41 (identity sequence cache 20, last_number not directly visible)

**Note:** Rows 1–6 match the inline query in Page 2 IR. Rows 21 and 41 appear to be **post-creation test entries** (owner-attested manual testing).

---

## D. Seven-Component Verification Matrix

| # | Component | Classification | Evidence Basis (metadata-only) | Missing Runtime Evidence (requires owner confirmation) |
|---|-----------|----------------|--------------------------------|--------------------------------------------------------|
| 1 | **Interactive Report** (P2) | **VERIFIED** | Region `20007351555952578`: template `Interactive Report`, source `Interactive Report`, SQL Query inline (6-row UNION ALL). `apex_application_page_ir`: 5 cols, filter=Yes, sort=Yes, save=Yes, searchbar=Yes, actions=Yes. `apex_application_page_ir_col`: all 5 cols allow sorting & filtering. 0 items/buttons/processes/validations/branches/DA on page 2. | None — metadata fully describes IR behavior. |
| 2 | **Form** (P4) | **VERIFIED** | Region `20202433418241582`: source_type=`Form` (`NATIVE_FORM`), table=`P1_LAB_ITEMS`, `is_editable=Yes`. 7 items mapped to table columns (P4_ITEM_ID PK hidden, P4_ITEM_NAME req text, P4_CATEGORY/P4_STATUS select lists with LOVs, P4_NEEDED_BY date picker, P4_AMOUNT number, P4_CREATED_AT date picker default `SYSTIMESTAMP`). Buttons: CREATE (INSERT, cond P4_ITEM_ID IS NULL), SAVE (UPDATE, cond P4_ITEM_ID NOT NULL), CANCEL (DA). Processes: Initialize Form (seq 10), Automatic Row Processing DML (seq 10), Close Dialog (seq 50, cond Request IN CREATE,SAVE). | **Runtime:** Form opens in modal, loads existing row on edit, saves new/updated row, closes dialog, refreshes parent page 5. |
| 3 | **Faceted Search** (P5) | **VERIFIED** | Region `20401738217547289`: source_type=`Faceted Search` (`NATIVE_FACETED_SEARCH`), `filtered_region_id=20401681214547289` (Search Results). `apex_appl_page_filters`: 3 facets — P5_STATUS (Checkbox Group, LOV=STATUS), P5_CATEGORY (Checkbox Group, LOV=CATEGORY), P5_AMOUNT (Range, NUMBER). All `compute_counts=Yes`, `show_counts=Yes`. Results region `20401681214547289`: source_type=`Report` (`SQL_QUERY`), table=`P1_LAB_ITEMS`, report template `Standard`. Report columns: 7 data cols (display as text) + 1 derived Edit link (`f?p=&APP_ID.:4:&SESSION.::&DEBUG.:CR,:P4_ITEM_ID:#ITEM_ID#` with edit icon). Buttons: RESET (redirect p5 RR), create (redirect p4), BACK_HOME (submit p1). | **Runtime:** Facets filter results in real time; checkbox multi-select works; range slider works; counts update; Edit link opens page 4 modal with correct row; Create opens blank page 4 modal; Reset clears facets; BACK_HOME returns to page 1. |
| 4 | **Modal Dialog** (P4) | **VERIFIED** | `apex_application_pages`: page_id=4, `page_mode=Modal Dialog`. `dialog_chained=Y`, dimensions not set (defaults). Page 5 Edit link targets page 4 with `CR` (clear cache) and `P4_ITEM_ID` set. Page 5 Create button targets page 4 with `RR` (reset). Page 4 Close Dialog process fires on REQUEST IN (CREATE,SAVE). | **Runtime:** Dialog opens centered, overlays page 5, ESC/close cancels, Save/Create closes and triggers page 5 DA refresh. |
| 5 | **Validation** (P4) | **VERIFIED** | `apex_application_page_val` page 4: (1) `VALID_AMOUNT` type `Expression`, item `P4_AMOUNT`, expression `(:P4_AMOUNT >0 AND :P4_AMOUNT <= 5000)`, PLSQL, no condition. (2) `P4_CREATED_AT must be timestamp` type `Item\Column specified is a valid timestamp`, item `P4_CREATED_AT`. Both fire on submit. | **Runtime:** Submit with amount ≤0 or >5000 shows inline error; invalid timestamp format shows error; valid input passes. |
| 6 | **Process** (P4) | **VERIFIED** | `apex_application_page_proc` page 4: (1) `Initialize form P1 Item Form` type `Form - Initialization`, region `P1 Item Form`, seq 10. (2) `Process form P1 Item Form` type `Form - Automatic Row Processing (DML)`, region `P1 Item Form`, seq 10. (3) `Close Dialog` type `Close popup window`, seq 50, cond Request IN CREATE,SAVE. No explicit success message. | **Runtime:** On Create — INSERT executes, new ITEM_ID assigned via identity; on Save — UPDATE executes; on Cancel — no DML; dialog closes; page 5 refreshes via DA. |
| 7 | **Branch** (P4, P5) | **VERIFIED** | Page 4: **no branches** (Close Dialog process handles navigation). Page 5: one branch `BACK_HOME_to` → `f?p=&APP_ID.:1:&SESSION.::&DEBUG.:::` after processing, button `BACK_HOME`. Page 5 Create/Reset buttons use `Redirect to Page` action (not branches). | **Runtime:** BACK_HOME returns to page 1; Create/Reset redirects work without full submit; dialog close returns to page 5 with refreshed facets/results. |

**Classification Rules Applied:**
- **VERIFIED** = All structural metadata (regions, items, buttons, processes, validations, branches, facets, LOVs, table mapping, constraints) matches the component definition and is internally consistent.
- **ATTESTED** = Owner reports built and tested, but not independently verifiable from metadata alone (e.g., exact runtime behavior, visual layout, JavaScript interactions).
- **NOT VERIFIED** = Metadata exists but incomplete or inconsistent.
- **MISSING** = No metadata evidence at all.

**Result:** All seven components are **VERIFIED** at the metadata level. Zero components are ATTESTED/NOT VERIFIED/MISSING in the structural sense.

---

## E. Missing Evidence (Runtime Behaviors Requiring Owner Confirmation)

The following **cannot be verified from metadata alone** and require minimal owner confirmation (no agent write tests):

| # | Behavior | Why Metadata Cannot Prove It |
|---|----------|------------------------------|
| 1 | Page 2 IR renders 6 rows, search/sort/filter/save UI works, saved reports persist | Metadata confirms config; actual JS rendering, AJAX callbacks, session state for saved reports require browser |
| 2 | Page 4 modal opens at correct size, centers, ESC/close cancels, title shows "P1 Item Form" | `dialog_chained=Y` but dimensions/title not in metadata; `page_title` is null |
| 3 | Page 4 form loads existing row on edit (P4_ITEM_ID passed), blank on create | Process config exists; actual session state population and PK lookup require runtime |
| 4 | Page 4 validation messages appear inline at correct positions, block submit | Validation metadata exists; display location/error styling require browser |
| 5 | Page 4 DML executes correctly: INSERT assigns identity, UPDATE modifies row, no orphan rows | Process type `Automatic Row Processing` implies this; but no `RETURN_KEY_INTO_ITEM` visible, no success message |
| 6 | Page 4 Close Dialog fires only on CREATE/SAVE, not CANCEL; page 5 refreshes via DA | Process condition and page 5 DA (`Dialog Closed`/`Dialog Closed or Canceled` → Refresh) exist; actual event flow requires browser |
| 7 | Page 5 facets filter in real time (checkbox multi-select, range slider), counts update, URL reflects state | Facet metadata complete; AJAX/partial page refresh, URL sync, checkbox group rendering require browser |
| 8 | Page 5 Edit link opens page 4 modal with correct row; Create opens blank modal | Link target and button actions defined; modal navigation and context passing require browser |
| 9 | Page 5 Reset clears all facets and restores full result set | Button action `Redirect` with `RR,5`; actual facet state clearing requires browser |
| 10 | Navigation menu entries (Home, P1 Interactive Report, P1 Item Search) work correctly | List entries defined; actual menu rendering and target resolution require browser |

**Owner Action:** Confirm each of the 10 items above with **YES/NO** (or "PARTIAL — detail"). No screenshots or logs required — verbal/written confirmation sufficient.

---

## F. Severity Findings

| Severity | ID | Finding | Impact | Remediation |
|----------|----|---------|--------|-------------|
| **HIGH** | F1 | **App 101 not exported to Git** | Violates Constitution Rule 1 (Export-First) and Rule 3 (Git Is Truth). No version control, no diff review, no import pipeline validation. Phase 2 blocked. | Export app 101 to isolated `apex/apexlang/p1lab/` (see §H). |
| **HIGH** | F2 | **Export/import tooling pinned to app 100** (`APEX_APP_ID=100` in `env.local.sh`, `deployments/default.json` app.id=100) | Accidental import would overwrite app 100 `test`. Constitution Rule 4: import replaces entire application. | Create isolated export target for app 101; update `env.local.sh` or use target override. |
| **MEDIUM** | F3 | **Two test rows (ITEM_ID 21, 41) in `P1_LAB_ITEMS`** | Data pollution from manual testing; not part of the 6-row inline IR dataset. May confuse facet counts and IR display. | Owner decision: `DELETE WHERE item_id NOT IN (1..6)` or keep as test evidence. |
| **MEDIUM** | F4 | **No `RETURN_KEY_INTO_ITEM` on Automatic Row Processing** | After INSERT, new `ITEM_ID` not returned to page item; may break Close Dialog logic if it relies on `P4_ITEM_ID` being set. | Verify at runtime; if broken, add `RETURN_KEY_INTO_ITEM_1 = P4_ITEM_ID` on process. |
| **LOW** | F5 | **Page 4 `page_title` is null** | Modal dialog title bar empty; UX issue. | Set Page 4 `Title` property in App Builder. |
| **LOW** | F6 | **Page 5 facet region `region_source` is null** (expected for faceted search) | Normal for `NATIVE_FACETED_SEARCH`; confirmed by `filtered_region_id` linkage. | No action — metadata consistent. |
| **LOW** | F7 | **Navigation Menu list entry for Page 2 shows "P1 ? Interactive Report"** (special char) | Encoding artifact in `apex_application_list_entries`; displays correctly in builder. | Cosmetic; fix list entry text if desired. |
| **INFO** | F8 | **Identity sequence `ISEQ$$_101746` cache 20, max 999...** | Standard identity config; max far exceeds any realistic volume. | No action. |

---

## G. Closure Recommendation

### Verdict: **CONDITIONALLY READY** for owner acceptance

**Conditions (must be resolved before Phase 1 closure):**
1. **Export app 101 to Git** (isolated target, §H) — Constitution Rule 1 & 3.
2. **Owner confirms all 10 runtime behaviors** in §E — minimal verbal/written confirmation.
3. **Decide on test rows 21 & 41** (keep or purge) — data hygiene.
4. **Verify `RETURN_KEY_INTO_ITEM` behavior** at runtime (F4) — if broken, fix before closure.

**If conditions met:** Phase 1 can be recorded as **CLOSED** with commit updating `STATE.md` and `PLAN.md` §8 status.  
**If conditions not met:** Phase 1 remains **NOT YET READY**; document gaps in `STATE.md`.

---

## H. Export / Git Plan (Isolated Target for App 101)

### Current State
- `apex/apexlang/test/` → app 100 (`test`), `deployments/default.json` `{ "app": { "id": 100 } }`
- `scripts/env.local.sh` → `APEX_APP_ID="100"`
- No `p1lab/` directory exists.

### Proposed Isolated Export Target
```
apex/apexlang/p1lab/
├── application.apx              (name: "P1 Lab", alias: "P1-LAB")
├── deployments/
│   └── default.json             { "app": { "id": 101 } }
├── pages/
│   ├── p00000-global-page.apx
│   ├── p00001-home.apx
│   ├── p00002-p1-interactive-report.apx
│   ├── p00004-p1-item-form.apx
│   ├── p00005-p1-item-search.apx
│   └── p09999-login.apx
├── shared-components/
│   ├── authentications.apx
│   ├── authorizations.apx
│   ├── breadcrumbs.apx
│   ├── build-options.apx
│   ├── component-settings.apx
│   ├── lists.apx                (Navigation Menu, Navigation Bar)
│   ├── lovs.apx                 (BOOLEAN, CATEGORY, STATUS)
│   ├── static-files.apx
│   └── themes/
│       └── universal-theme/
│           └── theme.apx
└── .apex/
    └── apexlang.json
```

### Export Procedure (read-only, no execution by agent)
```bash
# 1. Create isolated target directory (owner runs)
mkdir -p apex/apexlang/p1lab

# 2. Export app 101 using target override (owner runs)
#    This bypasses env.local.sh APEX_APP_ID=100
APEX_APP_DIR=p1lab ./scripts/export.sh p1lab
#    or: APEX_APP_ID=101 APEX_APP_DIR=p1lab ./scripts/export.sh

# 3. Verify export identity (export.sh does this automatically)
#    deployments/default.json app.id must equal 101

# 4. Review git diff (owner reads)
git diff apex/apexlang/p1lab/

# 5. Commit (owner commits)
git add apex/apexlang/p1lab/
git commit -m "feat(phase1): export app 101 P1 Lab to isolated target"

# 6. Validate (owner runs)
./scripts/validate.sh p1lab

# 7. Import test (owner runs, optional — requires clean committed target)
#    ./scripts/import.sh p1lab
```

### Safety Guarantees
- `resolve_app_dir.sh` enforces `apex/apexlang/p1lab/` containment — cannot escape.
- `verify_apex_app_identity` checks `deployments/default.json` `app.id == 101` — mismatch fails closed.
- `import.sh` requires clean Git status — no uncommitted changes in `p1lab/`.
- App 100 (`test`) **untouched** throughout.

---

## I. Next Owner Decision

| Decision Point | Options | Recommendation |
|----------------|---------|----------------|
| **1. Accept Phase 1 as CLOSED?** | YES / NO (with gaps listed) | YES if §G conditions met |
| **2. Export app 101 now?** | YES (run export per §H) / DEFER | YES — unblocks Phase 2 |
| **3. Purge test rows (21, 41)?** | `DELETE FROM p1_lab_items WHERE item_id NOT IN (1,2,3,4,5,6);` / KEEP | PURGE — restores clean 6-row dataset matching IR inline query |
| **4. Fix `RETURN_KEY_INTO_ITEM` if needed?** | Add to Automatic Row Processing / Leave as-is | ADD if runtime test shows gap |
| **5. Set Page 4 title?** | Set in App Builder / Defer | SET — trivial UX fix |
| **6. Proceed to Phase 2?** | After export commit / Wait | After export commit + validation PASS |

---

### Appendix: Key Metadata Queries Used (read-only)

All queries executed via `sqlcl` with `JAVA_TOOL_OPTIONS=-Duser.language=en -Duser.country=US` against `APEXLAB` workspace. No DDL/DML. Queries targeted:
- `apex_applications`, `apex_application_pages`, `apex_application_page_regions`
- `apex_application_page_items`, `apex_application_page_buttons`
- `apex_application_page_proc`, `apex_application_page_val`
- `apex_application_page_branches`, `apex_application_page_da`, `apex_application_page_da_acts`
- `apex_application_page_ir`, `apex_application_page_ir_col`
- `apex_appl_page_filters`, `apex_application_lovs`, `apex_application_lov_entries`
- `apex_application_lists`, `apex_application_list_entries`
- `user_tables`, `user_tab_columns`, `user_constraints`, `user_cons_columns`
- `user_indexes`, `user_ind_columns`, `user_tab_identity_cols`
- `user_sequences`, `user_triggers`, `user_tab_privs`
- `apex_release` (version check)

---

**End of Report**  
**Prepared by:** AI Agent (read-only audit)  
**Date:** 2026-11-25  
**Next Action:** Owner review → decisions → export → Phase 1 closure commit