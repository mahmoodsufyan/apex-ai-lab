# ADR-001 — Installing JDK 21 Alongside JDK 26 Instead of Replacing It

| | |
|---|---|
| **Status** | ✅ Accepted |
| **Date** | 2026-08-17 |
| **Phase** | Phase 0 · Step 2 |
| **Decision based on** | `docs/00-input/environment-audit.md` §1 |

---

## Context

The environment audit revealed that the machine had only **JDK 26** installed:

```
C:\Program Files\Java\jdk-26        (installed on disk)
JDK 26                              (registered in registry)
JAVA_HOME                           (not set)
java -version                       (fails — javapath broken)
```

ORDS — a mandatory component in the pipeline — **does not support Java 26**:

> *"Oracle REST Data Services requires Java 17, or 21. The supported Java Runtime Environments are: Oracle Java 17, Oracle Java 21, Oracle GraalVM EE for Java 17, Oracle GraalVM EE for Java 21."*
> — [ORDS Installation Checklist §1.1](https://docs.oracle.com/en/database/oracle/oracle-rest-data-services/26.1/ordig/installing-REST-data-services.html)

This list is **exclusive** and repeated unchanged in all Release Notes through 25.4.2. ORDS checks the version at startup and explicitly rejects unsupported versions.

The project plan specifies **JDK 21 LTS** from the start (`REFERENCES.md` §1) — so the requirement is to close this gap, not revisit the choice.

---

## Options Considered

### A · Remove JDK 26 and install 21 in its place

- ✅ Single Java environment, no ambiguity
- ❌ Violates the "verify before deleting" rule — unknown what depends on 26
- ❌ Removal may silently break other tools (build tools, IDEs, Java applications)
- ❌ **Risk without reward**: nothing in the plan benefits from the absence of 26

### B · Keep 26 and install 21 alongside it ✅ **Selected**

- ✅ Does not break anything existing
- ✅ `JAVA_HOME` determines which version is used — and ORDS reads it
- ✅ Coexistence of JDK versions is standard practice on Windows
- ✅ Fully reversible: changing `JAVA_HOME` reverts the decision in seconds
- ⚠️ Requires discipline in PATH ordering

### C · Attempt running ORDS on 26

- ❌ Outside the official support matrix
- ❌ ORDS may explicitly refuse to launch
- ❌ Even if it runs, any subsequent glitch would be attributed to Java version — time wasted on phantom troubleshooting
- ❌ **A 40-week project is not built on an unsupported configuration**

---

## Decision

**Install JDK 21 LTS alongside JDK 26. Delete nothing.**

`JAVA_HOME` points to 21, and `%JAVA_HOME%\bin` precedes all other Java paths in PATH.

---

## Implementation

**1 · Install JDK 21 LTS**

From Oracle or Eclipse Temurin. Expected path:
`C:\Program Files\Java\jdk-21` or `C:\Program Files\Eclipse Adoptium\jdk-21...`

**2 · Set `JAVA_HOME` at Machine scope**

```powershell
# PowerShell as Administrator — adjust path to actual install location
[Environment]::SetEnvironmentVariable('JAVA_HOME', 'C:\Program Files\Java\jdk-21', 'Machine')
```

**3 · Prepend `%JAVA_HOME%\bin` to PATH**

```powershell
$p = [Environment]::GetEnvironmentVariable('Path','Machine')
[Environment]::SetEnvironmentVariable('Path', "%JAVA_HOME%\bin;$p", 'Machine')
```

> This also resolves the broken `javapath` symlinks (Environment Audit §1.2) by bypassing them.

**4 · Close terminal, open a new one, and verify**

```powershell
java -version          # Expected: 21.x.x
echo $env:JAVA_HOME    # Expected: path to jdk-21
where java             # Expected: jdk-21\bin\java.exe first
```

---

## Acceptance Criteria

```
[ ] java -version displays 21.x.x
[ ] JAVA_HOME is set at Machine scope and points to JDK 21
[ ] where java shows jdk-21\bin\java.exe at the top
[ ] C:\Program Files\Java\jdk-26 is still present — not deleted
[ ] ORDS boots later without complaining about Java version
```

---

## Consequences

### Positive

- ORDS runs on an officially supported configuration
- Nothing that previously functioned was broken
- Reversal requires changing `JAVA_HOME` alone

### Negative

- Two JDK versions on the machine — potential confusion during troubleshooting
- Any tool that ignores `JAVA_HOME` and inspects PATH directly may pick up an unexpected version
- **Mitigation:** On any Java-related error, start with `java -version` and `echo $env:JAVA_HOME`

### Review

This decision will be revisited if Oracle announces Java 26 support in ORDS. Until then: **21 is the baseline.**

---

## References

- [ORDS Installation Checklist §1.1 — System Requirements](https://docs.oracle.com/en/database/oracle/oracle-rest-data-services/26.1/ordig/installing-REST-data-services.html)
- [ORDS Release Notes 25.4.2 — Supported Java Versions](https://www.oracle.com/tools/ords/ords-relnotes-25.4.2.html)
- `REFERENCES.md` §1 — Reference Stack
- `docs/00-input/environment-audit.md` §1 — Audit findings
