# Environment Audit

> **Phase 0 · Step 1** — Completed.

| | |
|---|---|
| **Date** | 2026-08-17 |
| **Machine** | `DESKTOP-D411ECA` |
| **Operating System** | Windows 11 Pro x64 · Build **22621** (22H2) |
| **User** | `HP` — with Administrator privileges ✅ |
| **Status** | ✅ Completed — **One conflict requiring action** |

---

## 1. Java

| Item | Result | Note |
|---|---|---|
| `java -version` | ❌ **Failed** | Despite java being on PATH — see 1.2 |
| `where java` | `C:\Program Files\Common Files\Oracle\Java\javapath\java.exe` | Oracle symlink directory, not actual JDK |
| `JAVA_HOME` | **Not set** | Must be configured |
| Installed on disk | `C:\Program Files\Java\jdk-26` | **JDK 26** |
| Registry | `JDK 26` | Single entry |

### 1.1 ⚠️ Conflict: JDK 26 is unsupported

**Installed version is 26. Required is 17 or 21 — nothing else.**

> *"Oracle REST Data Services requires Java 17, or 21."*
> — ORDS Installation Checklist §1.1 · Repeated in all Release Notes through 25.4.2

ORDS checks the Java version on startup and explicitly rejects unsupported versions:

```
Error: ORDS requires Java 17 and above to run.
       Found Java version 11.
       Please set JAVA_HOME to appropriate version.
```

The message says "17 and above" but **the official support list restricts it to 17 and 21**. Running ORDS on 26 is unsupported, and even if it functions, it comes without warranty — and you are building a 40-week project on top of it.

**This is precisely why Step 1 exists.** Had we installed ORDS directly, we would have collided with this failure three steps later, after installing an entire database.

### 1.2 Why `java -version` failed

`where java` locates `javapath` but the command fails — meaning the **`javapath` symlinks are broken**. This folder contains symlinks created by Oracle Java installers pointing to the latest installed JRE. Upon installing JDK 26 (or removing a prior JRE), the links were left dangling.

**Harmless right now**, and automatically resolved once `JAVA_HOME` is set and `%JAVA_HOME%\bin` is placed **before** `javapath` in PATH.

### 1.3 Decision

| Item | Decision |
|---|---|
| JDK 26 | ☑ **Retain** — do not delete; may serve other tools |
| JDK 21 LTS | ☑ **Install** — alongside 26, not replacing it |
| `JAVA_HOME` | ☑ **Set** to JDK 21 path |
| PATH | ☑ `%JAVA_HOME%\bin` **before** `javapath` |

See `docs/05-decisions/ADR-001-jdk-21-alongside-26.md`.

---

## 2. Sensitive Environment Variables

| Variable | Value | Used by? | Decision |
|---|---|---|---|
| `JAVA_TOOL_OPTIONS` | **Not set** | — | ☑ No action |
| `_JAVA_OPTIONS` | **Not set** | — | ☑ No action |
| `JDK_JAVA_OPTIONS` | **Not set** | — | ☑ No action |
| `ORACLE_HOME` | **Not set** | — | ☑ No action |
| `ORACLE_BASE` | **Not set** | — | ☑ No action |
| `TNS_ADMIN` | **Not set** | — | ☑ No action |
| `ORACLE_SID` | **Not set** | — | ☑ No action |
| `CLASSPATH` | **Not set** | — | ☑ No action |
| `JAVA_HOME` | **Not set** | — | ☑ **Set** to JDK 21 |

> ✅ **Zero variables set at Machine or User scope.**
> Nothing to delete. The danger warned against in the Constitution — blindly deleting `JAVA_TOOL_OPTIONS` — **does not exist here**.
> Completely clean slate.

**Relevant PATH directories:**

```
C:\Program Files\Common Files\Oracle\Java\javapath    ← Broken symlinks (see 1.2)
C:\Program Files\nodejs\
```

---

## 3. Pre-Existing Oracle / ORDS

| Item | Result |
|---|---|
| Oracle Services | **None** |
| Installation directories | **None** — no `C:\app`, no `C:\oracle`, nor equivalents |
| Existing ORDS | **No** |
| Registered programs | `vs_SQLClickOnceBootstrappermsi [17.14.36015]` |

> **`vs_SQLClickOnceBootstrappermsi` is not Oracle.** It is a Visual Studio component picked up by the filter because it contains "SQL". **False positive — ignore.**

✅ **No prior Oracle installation. No coexistence, no cleanup, no ADR needed.** Clean install.

---

## 4. Ports

| Port | Planned Usage | Status |
|---|---|:---:|
| `1521` | Oracle Listener | ✅ **Free** |
| `8080` | ORDS | ✅ **Free** |
| `8443` | ORDS HTTPS | ✅ **Free** |
| `11434` | Ollama | ✅ **Free** |
| `5500` | EM Express | ✅ **Free** |

✅ **Zero conflicts.** No deferred decisions, no alternate ports needed. All default ports are available.

**Decision:** Use defaults for everything — `1521` for the database, `8080` for ORDS, `11434` for Ollama.

---

## 5. Resources

| Resource | Available | Required | Assessment |
|---|---|---|:---:|
| Total RAM | **15.91 GB** | 26ai Free caps itself at 2 GB | ✅ Ample |
| Free RAM at audit | 7.04 GB | — | ⚠️ See 5.1 |
| CPU | Intel i7-7820HQ @ 2.90GHz | — | ✅ Sufficient |
| Cores | **4 physical / 8 logical** | 26ai Free uses 2 CPU | ✅ Ample |
| `C:` Free | **102.7 GB** | ≥ 15 GB | ✅ Ample |
| `D:` Free | **80.8 GB** | — | ✅ (Repository located here) |

### 5.1 ⚠️ Note on Memory — Not a blocker, but an operational constraint

The 26ai Free ceiling (2 GB) is not an issue on a 16 GB machine. **The potential bottleneck is concurrent execution:**

```
Oracle 26ai            ~2.0 GB
ORDS (JVM)             ~0.5 GB
Ollama + local model    4–8 GB   ← By far the heaviest
VS Code + browser      ~2.0 GB
Windows                ~3.0 GB
────────────────────────────────
Total             11.5 – 15.5 GB  out of 15.91
```

**Recommendation:** Start with a **quantized 7B model (Q4)** — requires ~4–5 GB. Avoid 13B models and above on this machine. Close Ollama when not needed.

> This **does not block** any step in Phase 0. Merely an operational guideline.

---

## 6. Tools

| Tool | Installed | Version | Action |
|---|:---:|---|---|
| Git | ✅ | 2.50.1.windows.1 | None |
| VS Code | ✅ | 1.133.0 | ☑ Add Oracle SQL Developer extension |
| Node.js | ✅ | v22.19.0 | None |
| npx | ✅ | 10.9.3 | Ready for `npx skills add` |
| Python | ✅ | 3.13.7 | None |
| **SQLcl** | ❌ | — | ☑ **Install 26.1.2** — not 26.2 |
| **Ollama** | ❌ | — | ☑ **Install** |
| **JDK 21** | ❌ | (26 installed) | ☑ **Install** — see §1 |
| **Oracle 26ai** | ❌ | — | ☑ **Install** |
| **ORDS** | ❌ | — | ☑ **Install 26.1.1+** |
| **APEX** | ❌ | — | ☑ **Install 26.1** |

---

## 7. Summary and Decisions

### ✅ Existing and Retained As-Is

```
Windows 11 Pro x64 Build 22621 · Administrator access
Git 2.50.1 · VS Code 1.133.0 · Node 22.19 · npx 10.9.3 · Python 3.13.7
JDK 26  (Retained — not deleted)
16 GB RAM · 4/8 cores · 102 GB free on C: · 80 GB on D:
Windows Defender
```

### ☑ Requires Installation — In This Order

```
1. JDK 21 LTS          ← Alongside 26, configure JAVA_HOME
2. Oracle 26ai Free    ← SID=FREE, PDB=FREEPDB1
3. SGA=1200M PGA=300M + WORKAREA_SIZE_POLICY=AUTO
4. ORDS 26.1.1+        ← Before APEX
5. APEX 26.1
6. Latest Patch Set Bundle
7. SQLcl 26.1.2        ← Not 26.2
8. Ollama + quantized 7B model
9. VS Code: Oracle SQL Developer extension
10. npx skills add oracle/skills/apex && oracle/skills/db
```

### ⚠️ Requires Modification

| # | What | Why |
|---|---|---|
| 1 | Set `JAVA_HOME` to JDK 21 | Currently unset; ORDS depends on it |
| 2 | `%JAVA_HOME%\bin` before `javapath` in PATH | `javapath` symlinks are broken (see 1.2) |

### 🔴 Risks and Conflicts

| # | Finding | Severity | Resolution |
|---|---|:---:|---|
| 1 | **JDK 26 is unsupported by ORDS** (17 or 21 only) | 🔴 Critical | Install 21 alongside — ADR-001 |
| 2 | `java -version` fails — broken `javapath` | 🟡 Medium | Resolved by configuring JAVA_HOME + PATH ordering |
| 3 | Memory contention when running all services concurrently | 🟡 Medium | Quantized 7B model · Close Ollama when idle |

---

## 8. Gate

```
[✓] All sections completed — zero empty fields
[✓] Every environment variable has a reasoned decision — result: zero deletions
[✓] Port conflicts resolved — zero conflicts, all default ports free
[✓] Resources are ample
[✓] Critical conflict (JDK 26) documented in ADR-001
[ ] This file committed to Git
```

> ✅ **Gate open** — proceed to Step 2: Install JDK 21 LTS.
> Read `ADR-001` first: **Do not delete JDK 26.**

---

## Verdict

**An exceptionally clean environment.** No prior Oracle footprint, no conflicting background services, no occupied ports, and not a single custom environment variable configured. Resources are ample and base development tools are ready.

The audit achieved its objective: **detecting the JDK 26 incompatibility prior to installation rather than after.** Without it, the collision would have occurred at Step 7, after installing an entire database, under the false assumption that "Java was already installed."
