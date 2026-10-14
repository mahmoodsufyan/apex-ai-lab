# Applying Audit Results to `D:\apex-ai-lab`

Three files, then a single commit.

---

## 1 · Copy the Two Files

| Download from here | Place in |
|---|---|
| `environment-audit.md` | `D:\apex-ai-lab\docs\00-input\environment-audit.md` (replace template) |
| `ADR-001-jdk-21-alongside-26.md` | `D:\apex-ai-lab\docs\05-decisions\ADR-001-jdk-21-alongside-26.md` (new) |

---

## 2 · Update `STATE.md`

**a ·** In the "Now" table:

```diff
- | **Step** | 1 of 14 — Environment Audit |
- | **Last Updated** | 2026-08-17 |
- | **Status** | 🟡 Not started |
+ | **Step** | 2 of 14 — Install JDK 21 LTS |
+ | **Last Updated** | 2026-08-17 |
+ | **Status** | 🟢 In progress |
```

**b ·** In the installation checklist:

```diff
- [ ]  1. Environment audit — install nothing before knowing what is present
- [ ]  2. JDK 21 LTS
+ [x]  1. Environment audit — install nothing before knowing what is present
+ [ ]  2. JDK 21 LTS  ← Alongside JDK 26, not replacing it (ADR-001)
```

**c ·** Under "Pending Decisions", replace `_(none)_` with:

```markdown
| Decision | Status | Reference |
|---|---|---|
| JDK 21 alongside 26, not replacing it | ✅ Resolved | ADR-001 |
| Ollama model: Quantized 7B (Q4) | 🟡 Tentative — review in Step 13 | audit §5.1 |
```

**d ·** Add a row in "Session Log":

```markdown
| 2026-08-17 | Phase 0 | Environment audit complete — JDK 26 conflict with ORDS discovered | Install JDK 21 |
```

---

## 3 · Remove Temporary Files

```powershell
cd D:\apex-ai-lab
Remove-Item audit-output.txt, collect-audit.ps1
```

> `audit-output.txt` contains machine name and local paths — do not commit.
> `collect-audit.ps1` served its purpose.

If you wish to retain the script for future audits, add this instead of deleting:

```powershell
Add-Content .gitignore "`naudit-output.txt"
```

---

## 4 · Commit and Push

```powershell
git add docs/00-input/environment-audit.md docs/05-decisions/ADR-001-jdk-21-alongside-26.md STATE.md
git status
git commit -m "docs: complete Phase 0 environment audit

Machine is unusually clean: no prior Oracle install, no conflicting
services, all default ports free, and not a single relevant environment
variable set at Machine or User scope. Nothing needs deleting.

One blocking conflict found: JDK 26 is installed but ORDS supports only
Java 17 or 21. Installing 21 alongside rather than replacing 26, since
nothing is known to depend on 26 and removal carries risk without
benefit. Recorded as ADR-001.

Also noted: javapath symlinks are broken (java -version fails despite
java being on PATH), resolved by putting %JAVA_HOME%\bin ahead of it."
git push
```

---

## 5 · Verify

```powershell
git --no-pager log --oneline -3
git status
```

Expected: commit at the top, clean tree, and `up to date with origin/main`.

---

## Then — Step 2

Read **ADR-001** completely before execution. Summary:

```
1. Install JDK 21 LTS (do not delete JDK 26)
2. JAVA_HOME  →  path to jdk-21 at Machine scope
3. %JAVA_HOME%\bin  at the front of PATH
4. Close terminal and open a new one
5. java -version  →  must display 21.x.x
```

Paste the verification output when finished.
