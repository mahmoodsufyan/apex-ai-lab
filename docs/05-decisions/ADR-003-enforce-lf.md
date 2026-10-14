# ADR-003 — Enforcing LF Line Endings on APEXlang Files

| | |
|---|---|
| **Status** | ✅ Accepted |
| **Date** | 2026-08-18 |
| **Phase** | Phase 0 · Step 10 |
| **Supports** | Rule 1 (Export-First) · Rule 3 (Git Is the Truth) |

---

## Context

On the first `git add` of an exported APEXlang bundle, Git emitted **16 warnings**:

```
warning: in the working copy of 'apex/apexlang/test/application.apx',
         LF will be replaced by CRLF the next time Git touches it
```

The root cause is a three-link chain:

1. **SQLcl writes with LF** — Java tool, platform-consistent
2. **Git on Windows** enables `core.autocrlf=true` by default, converting to CRLF upon checkout
3. **Subsequent export** writes LF again

### Impact

```
Export (LF) → Git stores → Checkout (CRLF) → New export (LF)
                                                  ↓
                            git diff shows every line in every file changed
```

**Result:** `git diff` on 16 files shows thousands of modified lines when the genuine edit was a single line.

This invalidates two pillars:

- **Rule 1 (Export-First)** presumes the AI modifies exported files and **humans review the diff**
- **Rule 3 (Git Is the Truth)** explicitly mandates: `git diff → actual human reading → commit`

A review that cannot be read is no review at all. Within a week, a developer stops reading the diff — collapsing the only human safety gate between the AI and the repository.

> **Note:** This vulnerability was absent in both v2.0 and v2.1 planning. Actual execution surfaced it.

---

## Options

### A · `git config core.autocrlf false` alone
- ✅ Halts conversion
- ❌ **Local configuration** — does not travel with repository
- ❌ Any new machine or contributor recreates the problem
- ❌ Not committed, therefore unversioned and undocumented

### B · `.gitattributes` enforces LF ✅ **Selected**
- ✅ **Committed to repository** — applies automatically to every clone
- ✅ Explicit and reviewable
- ✅ Standard industry practice for cross-platform repositories
- ✅ Distinguishes text from binary, preventing image corruption

### C · Ignore the problem
- ❌ `git diff` collapses from round one
- ❌ Empties Rules 1 and 3 of all practical meaning

---

## Decision

**A `.gitattributes` file in repository root enforces LF on all text files**, with binaries explicitly designated.

```gitattributes
* text=auto eol=lf

*.apx    text eol=lf
*.sql    text eol=lf
*.json   text eol=lf
*.md     text eol=lf
*.sh     text eol=lf
*.yml    text eol=lf

*.png    binary
*.jpg    binary
*.gif    binary
*.zip    binary
*.woff   binary
*.woff2  binary
```

Supplemented with a local safeguard:

```powershell
git config core.autocrlf false
```

---

## Acceptance Criteria

```
[ ] .gitattributes exists in root and is committed
[ ] git add on an APEXlang bundle emits zero LF/CRLF warnings
[ ] Single-line modification in .apx produces a single-line git diff
[ ] Re-export without edits yields a clean git status
```

**The decisive test — Criterion 4:**

```
apex export → git status → must be "nothing to commit"
```

If it shows modified files without user edits, the configuration was not applied.

---

## Consequences

### Positive
- `git diff` shows **only your actual modification** — making human review feasible
- Repository is consistent across any platform
- `validate.sh` can inspect diffs reliably

### Negative
- Files committed prior to this decision may require normalization:
  ```
  git add --renormalize .
  ```
- Legacy Windows editors (classic Notepad) may render LF as a single continuous line.
  VS Code — the project-standard editor — handles LF natively.

### Review
Will not be revisited. LF is the de facto standard across multi-platform Oracle tools, and this decision underpins two core constitutional rules.

---

## References

- `CONSTITUTION.md` — Rule 1 (Export-First) · Rule 3 (Git Is the Truth)
- [Git — gitattributes documentation](https://git-scm.com/docs/gitattributes)
