# Phase 1 — APEXlang Compatibility & Preservation Report

**Date:** 2026-11-25
**Baseline commit:** `94df9ad6d773e1fea16ca44615c6c1ba540b9f6b` (main)
**Scope:** Application 101 faithful reference export, read-only diagnosis, one local preservation commit.
**Companion document:** `docs/phase1-acceptance-audit.md` (committed unchanged; clarifications in §7 below).

---

> ## APPLICATION 101 — FAITHFUL REFERENCE EXPORT — NOT IMPORT-READY
>
> **EXPORTED · PRESERVED · NOT VALIDATED · NOT IMPORT-READY · NOT RELEASE-READY**
>
> Preservation in Git is not validation, deployment approval, or release acceptance.
> No APEX application, AI service, database, or script was changed in this session.

---

## 1. Environment and artefact baseline

| Item | Verified value |
|---|---|
| APEX runtime | 26.1.0 (`apex_release.version_no` = 26.1.0) |
| SQLcl | 26.1.2.0 Production, build 26.1.2.132.1334 |
| APEXlang metadata (export) | `26.1.0+3102` (`apex/apexlang/p1lab/.apex/apexlang.json`) |
| APEXlang compiler JAR | `D:\oracle\sqlcl\lib\apexlang-compiler.jar`, `oracle.apexlang:apexlang-compiler:26.1.0.127.1920` (pom dated 2026-05-07) |
| Metadata resource in JAR | `apexlang_meta_data.json`, `buildID = 26.1.0+3102` |
| Workspace / schema | `APEXLAB` / `APEXLAB` |
| App 101 AI binding | `AI_SERVER_ID 9202811924932840`, `AI_SERVER_NAME "ollama local"` |
| App 100 AI binding | none (protected Phase 0 baseline) |

**Key coincidence:** the export declares metadata version `26.1.0+3102` and the compiler's
own metadata declares `buildID 26.1.0+3102`, yet the compiler's provider enumeration does
not contain the provider that the live 26.1.0 runtime stores and documents.

---

## 2. F-APXL-001 — Ollama provider enumeration gap

**Classification: CONFIRMED toolchain limitation. Not a live-service defect.**

| Fact | Evidence |
|---|---|
| Oracle APEX 26.1 supports Ollama at runtime | APEX 26.1 documentation, *About AI Providers* (§18.9.2.1.1), lists Ollama (`/api/chat`, `/api/embed`); also lists Anthropic Claude, Mistral, and Generic OpenAI-compatible |
| Phase 0 native generation succeeded | `APEX_AI.GENERATE` returned 46 characters via `ollama-local` (Gate B5-D, 2026-11-20) |
| Service exists and is consistent | `APEX_WORKSPACE_AI_SERVICES`: `ollama-local`, provider code `OLLAMA`, `http://localhost:11434`, model `mistral:7b`, Builder/default flags `Yes`/`Yes` |
| Export serialises the provider code faithfully | `workspace-components/generative-ai-services/ollama-local.apx` line 3: `provider: OLLAMA`; DB source column is `wwv_remote_servers.ai_provider_type = 'OLLAMA'` |
| Compiler accepts only five provider tokens | Metadata property `89890001` (`name: provider`, group `identification`, type `SELECT LIST`): `ociGenAI`, `openai`, `cohere`, `googleGemini`, `genericOpenaiApiCompatible` |
| Ollama is absent from the compiler enumeration | Case-insensitive scan of the 3.3 MB `apexlang_meta_data.json`: `ollama` = 0 hits, `llama` = 0; likewise `anthropic`, `mistral`, `claude` = 0 |
| Captured validation error | `File: workspace-components/generative-ai-services/ollama-local.apx` · `Line: 3` · `Column: 4` · `Type: LOV_NOT_FOUND` · `Error: Invalid LOV required parameter: identification - provider (string)` · valid list as above |
| SQLcl process exit code | **Reported as 0** during the diagnostic run despite the compiler error. Not re-measured in this session (revalidation prohibited). See F-APXL-003. |
| Validation is client-side | `apex validate` processed a directory under `sql -nolog` **without any connection**; the failure is a static enum check and says nothing about the live service |
| Newer compiler resolves it? | **UNKNOWN** — no other compiler build was inspected, and no upgrade is authorised (REFERENCES.md §5 forbids upgrading SQLcl until verified fixed) |

**Conclusion:** the app/service metadata is valid; the *validator's* provider enum is
incomplete relative to the runtime. No change to the Ollama service is justified by this
finding alone. Rewriting the bundle to `genericOpenaiApiCompatible` would validate but would
change provider semantics and break fidelity with the live application.

---

## 3. F-APXL-002 — Windows export path compatibility

**Classification: CONFIRMED tooling defect + recorded authorisation deviation.**

- `scripts/export.sh` allocates staging with `mktemp -d "$ROOT/tmp/export/<target>.run_XXXXXX"`.
  Under Git Bash the result is a POSIX path (`/d/my project/...`), which is passed to the
  Windows `sql.exe`. SQLcl then fails with:
  `java.lang.IllegalArgumentException: 'other' has different root` (`WindowsPath.relativize`).
- The earlier direct SQLcl fallback exported application 101 successfully using a
  forward-slash Windows path (`D:/my project/apex-ai-lab/...`).
- **Deviation:** the published `apex/apexlang/p1lab/` bundle was produced by direct SQLcl
  export into `tmp/export/p1lab-export/p1-lab/` and then published manually. It bypassed the
  hardened `export.sh` pipeline (lock, staging promotion, identity gate).
- The preserved bundle is therefore **not** evidence that the hardened export pipeline works
  on this host. `scripts/export.sh` was not modified.
- The acceptance audit's §H procedure (`./scripts/export.sh p1lab`) is not executable on this
  Windows/Git Bash configuration until the path handling is corrected (a separate, unauthorised change).

---

## 4. F-APXL-003 — Validation result detection

**Classification: CONFIRMED risk in the existing runner (source inspection).**

`scripts/validate.sh` (Phase C) runs:

```bash
sql -nolog > /dev/null 2>&1 <<SQLEOF || sql_rc=$?
...
apex validate -input "$APP_DIR"
...
SQLEOF
...
if [ "$sql_rc" -eq 0 ]; then
  echo "✅ Validation succeeded."
```

Consequences:
- Compiler diagnostics are discarded, so `LOV_NOT_FOUND` is invisible in normal use.
- Pass/fail is derived **only** from the SQLcl process exit code. If SQLcl returns `0` while
  printing compile errors (as reported for the diagnostic run), the runner would print
  "Validation succeeded" for a bundle that does not compile.
- **No successful validation is claimed anywhere in this repository for app 101.**
- Fixing the runner (surface diagnostics securely, key on compiler result rather than process
  status) is a separate change and was not authorised here.

---

## 5. F-APXL-004 — Credential artefact tracking

**Classification: CONFIRMED `.gitignore` defect; corrected narrowly; security review PASS.**

- Original rule `.gitignore:30` `credentials*` matched both the directory
  `apex/apexlang/p1lab/workspace-components/credentials/` and its file, so the export was
  silently incomplete. `git add -n` proposed 25 of 26 files.
- Security review of `credentials-for-ollama-local.apx`: **metadata only** —
  `name`, `type: httpHeader`, `credentialName: Authorization`. No password, header value,
  API key, bearer token, private key, or connection secret. APEX does not export credential secrets.
- Whole-bundle scan: the only "secret-like" matches are identifiers and attributes
  (`P9999_PASSWORD` item/parameter names, `autocomplete="current-password"`, the word
  "authorization" in a component name, `credentialName: Authorization`), plus one standard
  64-hex `sessionStateProtection.checksumSalt` (a per-app checksum salt, not an authentication
  secret). No literal credentials were found.
- Scoped exception added (the literal two-line snippet would have un-ignored *every* file in
  that directory, because a file cannot be re-included while its parent directory is excluded):

```gitignore
# APEXlang exported credential metadata — no secret values
!apex/apexlang/p1lab/workspace-components/credentials/
apex/apexlang/p1lab/workspace-components/credentials/*
!apex/apexlang/p1lab/workspace-components/credentials/credentials-for-ollama-local.apx
```

- Effective behaviour verified: the single artefact is eligible; a hypothetical unrelated
  file in the same directory remains ignored; `scripts/env.local.sh`, `wallet/`, `*.pem`,
  `*.key`, `.env`, and every other `credentials*` path remain ignored; no ignored files remain
  inside the bundle.
- The actual credential value stays in the APEX credential store. An import would create the
  credential **empty**; it must be populated manually before AI calls work.

---

## 6. F-APXL-005 — Workspace component side effects

**Classification: CONFIRMED risk; import not authorised.**

The preserved bundle contains workspace-level components referenced by app 101:

- `genAIService ollama-local` — `provider: OLLAMA`, `endpointUrl.url: http://localhost:11434`,
  `modelName: mistral:7b`, `credentials: @credentials-for-ollama-local`,
  **`usedByAppBuilder: true`**, **`defaultForNewApps: true`**
- `webCredential credentials-for-ollama-local` — HTTP header credential named `Authorization`

If imported, APEX may apply these workspace-wide settings (Builder service availability and
the default AI service for new applications), not just an app-level binding. The export also
assumes the workspace already has (or will recreate) the credential. **No import is authorised
until these implications are reviewed and explicitly accepted.**

---

## 7. Export fidelity and review of the acceptance audit

**Bundle:** 26 files, identity `app 101` / parsing schema `APEXLAB`; pages 0, 1, 2, 4, 5, 9999;
SHA-256 recorded for every file before staging (see commit report). The bundle is
byte-identical to the staging output produced by the direct SQLcl export.

**AI surface of app 101:** only `application.apx` → `genAI { service: @ollama-local }`.
Live metadata shows zero AI-enabled components (`APEX_APPL_AI_CONFIGS` = 0, AI-enabled
dynamic actions = 0, AI-enabled interactive reports = 0).

`docs/phase1-acceptance-audit.md` was reviewed but **not rewritten**. It contains no
credentials. Its runtime items are explicitly marked unverified. The following discrepancies
are recorded here for transparency:

| # | Audit statement | Verified position |
|---|---|---|
| 1 | §B row 7 lists **Branch** as "Page 4: Close Dialog on CREATE/SAVE" | Page 4 has **no branch**. `Close Dialog` is a process (`type: closeDialog`, condition `requestIsContainedInValue: CREATE,SAVE`). The audit's own §D row 7 states "Page 4: no branches" — §B is a simplified mapping to Plan §8, not a branch claim. |
| 2 | §C note: rows 21 and 41 are "post-creation test entries (owner-attested manual testing)" | The row values/timestamps are consistent with manual testing, but no owner attestation is on record in this session. Treat as **inference, not attestation**. |
| 3 | §F F5 and §E #2: page 4 title is null / dialog title bar empty | **Incorrect.** `APEX_APPLICATION_PAGES.page_title` = `P1 Item Form`, and the export contains `title: P1 Item Form`. Dialog dimensions remain a runtime question; the title is not. |
| 4 | §F F4: no `RETURN_KEY_INTO_ITEM`, "may break Close Dialog logic if it relies on `P4_ITEM_ID`" | `Close Dialog` depends only on the request value, not on `P4_ITEM_ID`. The real exposure is post-insert page-item state (and any page-5 display of the new key), not the close action. Still unverified at runtime. |
| 5 | §E #6: page 5 refresh on dialog close | Confirmed: two refresh DAs exist — `apexafterclosedialog` (scoped to `button-bar`) and `apexafterclosecanceldialog` (scoped to `search-results`). Whether both fire for one close is a runtime question and was **not** asserted as a defect. |
| 6 | §A: "working tree clean", "no app 101 export exists" | True when the audit was written (2026-11-25, before export); superseded by this preservation commit. |

The audit remains suitable as a historical Phase 1 record when read together with this section.

---

## 8. Preservation classification and conditions

The commit preserves the export as a **reference artefact for Phase 2 study**. It does not
assert, and must not be read as, any of the following:

- validation success (validation was attempted and produced `LOV_NOT_FOUND`);
- import readiness (compiler rejects the bundle; workspace side effects unreviewed);
- release acceptance (Phase 1 remains open and conditionally ready).

Import prerequisites, none of which is satisfied here:

1. A compiler build whose metadata accepts the `ollama` provider token (or an owner-approved
   alternative representation), followed by a successful validation.
2. Explicit review/acceptance of the workspace-wide `usedByAppBuilder` / `defaultForNewApps`
   side effects.
3. Credential secret re-entry plan after import.

---

## 9. Unresolved questions

- Does any available SQLcl/APEXlang compiler build contain an `ollama` provider token, and what
  is its exact spelling? (No upgrade or JAR inspection beyond the installed build was performed.)
- Would APEX import accept a corrected token for a provider it supports at runtime?
- Is the reported SQLcl exit code of 0 while printing compiler errors reproducible? (Revalidation
  was prohibited; the runner's logic makes the answer consequential.)
- Do the two page-5 dialog-close dynamic actions both fire for a single close?
- What is the correct long-term representation of a local Ollama service in an APEXlang bundle
  (provider token vs. generic OpenAI-compatible registration)?

---

## 10. Non-actions

No APEX application change, no AI service change, no provider conversion, no import, no
re-export, no revalidation, no SQLcl install/upgrade, no compiler JAR modification, no
DDL/DML, no test-row deletion, no script modification, no staging cleanup, no ADR/Master
Plan/STATE change, no push, no Phase 1 closure, no Phase 2 work.
