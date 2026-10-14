# PLAN — Oracle APEX AI Engineering Plan

> **Status:** Approved · **Date:** 2026-08-17
> Based on v2.1 FINAL with corrections documented in §0.
>
> **Relationship to other files:**
> - `CONSTITUTION.md` — Binding rules. In case of conflict, **the Constitution takes precedence**.
> - `REFERENCES.md` — Version numbers and installation prerequisites. **Not duplicated here.**
> - `STATE.md` — Where we are now.
> - This file — **Why** and **in what order**.

---

## 0. Corrections to v2.1

| # | What v2.1 stated | Correction | Source |
|---|---|---|---|
| 1 | "SGA/PGA figures are not a general Oracle rule, but a lab configuration" | **Official installation requirement.** SGA ≥ 1200 MB · PGA ≥ 300 MB | Installation Guide §2.1.1 |
| 2 | No mention of `WORKAREA_SIZE_POLICY` | **Official requirement** = `AUTO`. In CDB at system level | §2.1.2 |
| 3 | "We will not treat the patch as mandatory until verified" | **Mandatory.** Fixes 7 bugs in APEXlang import/export | Known Issues 26.1 |
| 4 | ORDS before APEX (correct, but unexplained) | **Oracle's new recommendation in 26.1** — established as reasoned rule | §2.3 |
| 5 | No mention of `wwv_flow_imp` | **Explicitly prohibited** in the Constitution | — |
| 6 | "SQLcl 26.1.2" without reason | Reason: **26.2 corrupts static files** | `REFERENCES.md` §5 |
| 7 | Tables without separators (`|` = zero) | All fixed | — |

---

## 1. Objective

Reach **Advanced Oracle APEX AI Engineering** proficiency: build a real Oracle APEX application using a disciplined AI engineering pipeline where AI is a governed tool — not a source of truth.

**What this is not:** This is not a course in prompt engineering, nor an attempt to automate everything.

---

## 2. Philosophy

```
Human decides  →  AI executes  →  Git records  →  Gate governs
```

Five principles:

1. **Nothing enters the repository without actual human review.** `git diff` is read, not skimmed.
2. **AI does not invent metadata.** It modifies what was actually exported.
3. **Every deliverable traces to `REQ-nnn`.** Untraced work = scope creep.
4. **Complexity is earned through pain, not anticipated.**
5. **Knowing when not to use AI is part of the skill.**

---

## 3. The Six Rules

Detailed in `CONSTITUTION.md`. Summary:

| # | Rule | Core Essence |
|---|---|---|
| 1 | **Export First** | AI never generates `.apx` from scratch — modifies exported files. Never touches `wwv_flow_imp` |
| 2 | **No Self Review** | Whoever writes code does not judge it. Adversary writes no code |
| 3 | **Git Is the Truth** | Not AI memory, nor database state |
| 4 | **Full Application Awareness** | Import replaces everything — and `db/` has a completely separate lifecycle |
| 5 | **Contract-Based Access** | Each role reads and writes designated paths only |
| 6 | **No Premature Complexity** | Smallest structure that works |

---

## 4. Reference Stack

→ **`REFERENCES.md` §1.** Numbers are not duplicated here to prevent divergence.

---

## 5. The Team

**4 LLM Roles + 2 Gate Scripts** (among 6 operational scripts in `scripts/`).

```
                    HUMAN
                      │
                      ▼
                ┌───────────┐
                │  ANALYST  │   → docs/01-business, docs/02-requirements
                └─────┬─────┘
                      │
                   🚦 GATE 1        Are these truly my requirements?
                      │
                      ▼
                ┌────────────┐
                │ ARCHITECT  │   → docs/03-data-model, 04-architecture, 05-decisions
                └──────┬─────┘
                      │
                   🚦 GATE 2        Approval of ERD and page map
                      │
                      ▼
                ┌──────────┐
                │ BUILDER  │     → db/, apex/apexlang/, tests/
                └────┬─────┘
                      │
                   🤖 validate.sh   apex validate + utPLSQL
                      │
                      ▼
                ┌────────────┐
                │ ADVERSARY  │   → reviews/
                └──────┬─────┘
                      │
                   🚦 GATE 3        PASS / FAIL / BLOCKED
                      │
                      ▼
                   🤖 release.sh    GO / NO-GO
```

Full role contracts in `roles/1-analyst/` … `roles/4-adversary/` — each role has `ROLE.md`, `INPUT.md`, and `OUTPUT.md`.

**The three gates are human. They are never bypassed.** A bypassed gate means building on an unapproved foundation.

---

## 6. Permissions Matrix

→ `CONSTITUTION.md`. `W` = write · `R` = read · `—` = no access.

Writing outside authorized paths is a **violation**. If a role needs to modify a file outside its scope: **report, do not act**.

---

## 7. Phase 0 — Laboratory (3 weeks)

**14 steps.** The live list is in `STATE.md`. Governing principle:

> **Step 1 is the environment audit — install nothing before knowing what is present.**
> Do not delete an environment variable before knowing what uses it. `JAVA_TOOL_OPTIONS` may serve an existing ORDS installation.

Binding installation order:

```
Audit → JDK 21 → 26ai → SGA/PGA + WORKAREA → ORDS → APEX → Patch → SQLcl
                         └── Before APEX ─────────┘
```

**The true definition of done** is not "import succeeded", but:

> ⭐ **The modified application actually opens and functions in the browser.**

If the `export → edit → validate → import` pipeline does not work **manually**, no AI can fix it. This is the single most critical gate in the entire plan.

---

## 8. Phase 1 — Hands-On APEX 26.1 (2 weeks)

Build pages manually: Interactive Report · Form · Faceted Search · Modal · Validation · Process · Branch. No AI yet.

**Objective:** Know what correctness looks like before judging AI deliverables.

---

## 9. Phase 2 — APEXlang in Depth (3 weeks)

Read exported bundle structure, trace a page from `.apx` to UI, progressive manual edits, understand what breaks import and why.

**Deliverable:** Ability to read and evaluate a `git diff` for an APEXlang file — a prerequisite for everything that follows.

---

## 10. Phase 3 — Essential Oracle 26ai (4 weeks)

Structured PL/SQL · API layer · utPLSQL · Indexes and execution plans · Security.

> **First milestone pause:** After this phase you are technically proficient in APEX, APEXlang, 26ai, and PL/SQL — even if you stop here.

---

## 11. Phase 4 — First Role: ANALYST (2 weeks)

A single role only. Written contract, bounded inputs, bounded outputs, human gate.

Every inference tagged `[ASSUMPTION]`. Every ambiguity goes to `open-questions.md` — **the role never resolves it unilaterally.**

---

## 12. Phase 5 — Remaining Roles (5 weeks)

Architect, then Builder, then Adversary — one by one, not all at once.

---

## 13. Prompt Evaluation

**Never modify prompts on intuition.**

```
Prompt v1  →  Golden Dataset  →  Evaluation
                                     ↓
Prompt v2  →  Same Dataset   →  Evaluation
                                     ↓
                                 Comparison
                                     ↓
                        v2 < v1?  →  Revert
```

The dataset is in `evals/golden/`. Results in `evals/results/`.

**Without this, "prompt tuning" is expensive guesswork.** This is the most important methodological addition in the plan.

---

## 14. Phase 6 — The Real Project (12 weeks)

**Purchase Requisition & Approval** — not an unbounded ERP.

### Entities

```
DEPARTMENT · EMPLOYEE · PR_REQUEST · PR_LINE · PR_APPROVAL
```

### Actors

`Requester` · `Manager` · `Procurement`

### Workflow

```
Create → Add Lines → Submit → Manager Approval → Procurement Review → Approve / Reject
```

### Pages — Eight

| # | Page | # | Page |
|---|---|---|---|
| 1 | Login | 5 | Approval Inbox |
| 2 | Dashboard | 6 | Request Details |
| 3 | My Requests | 7 | Reports |
| 4 | Request Form | 8 | Administration |

### In-App AI Agent

**Procurement Assistant** — Single tool, three functions, **read-only**:

```
get_my_requests()
get_request_status()
summarize_pending_approvals()
```

⛔ **Forbidden in Version 1:** `Approve` · `Reject` · `Create` · `Delete`

Built **after** the application itself has stabilized — never before.

### Sprint Plan

| Sprint | Duration | Deliverable |
|:---:|---|---|
| 1 | 1 week | Analyst — Approved requirements |
| 2 | 2 weeks | Architect — ERD + page map |
| 3 | 2 weeks | DB + APIs + Tests |
| 4 | 1 week | APEX skeleton + first export |
| 5 | 3 weeks | APEXlang implementation |
| 6 | 1 week | Adversary review |
| 7 | 1 week | Fixes |
| 8 | 1 week | In-app AI Agent |

> **Second milestone pause:** Completing this phase achieves the primary target — a complete pipeline and a real working application.

---

## 15. Phase 7 — Hardening (4 weeks)

Comprehensive utPLSQL · Acceptance Tests · Security review · Performance review · GitHub Actions · Documentation.

---

## 16. Phase 8 — Conditional Exploration (5 weeks)

OCI · Vector · RAG · Select AI · MCP.

> ⚠️ **Prerequisite:** These workloads **do not fit** in the ~548 MB remaining after APEX allocates its memory from 2 GB.
> Plan a separate environment — OCI Always Free or another machine. Do not attempt to squeeze them locally.

---

## 17. Timeline

| Phase | Description | Duration (wks) | Cumulative |
|:---:|---|:---:|:---:|
| 0 | Laboratory | 3 | 3 |
| 1 | APEX 26.1 | 2 | 5 |
| 2 | APEXlang | 3 | 8 |
| 3 | Oracle 26ai | 4 | 12 |
| 4 | Analyst | 2 | 14 |
| 5 | Remaining roles | 5 | 19 |
| 6 | Purchase Requisition | 12 | 31 |
| 7 | Hardening | 4 | 35 |
| 8 | Advanced AI | 5 | 40 |

**40 weeks** at 10–15 hours/week ≈ **9–10 months**.

---

## 18. Milestone Pause Points

**You do not need to finish all 40 weeks to gain immense value.**

| Milestone | What you possess |
|---|---|
| **After Phase 3** | Technical strength in APEX 26.1 · APEXlang · Oracle 26ai · PL/SQL |
| **After Phase 6** | ⭐ **Target proficiency** — full pipeline + real application |
| **After Phase 7** | Production readiness |
| **After Phase 8** | Specialization in Advanced Enterprise AI |

---

## 19. Graduation Criteria

You are not advanced because you "finished the plan". You are advanced when you can:

```
[ ] Convert a vague concept into structured Requirements
[ ] Construct verifiable Acceptance Criteria
[ ] Design an implementable ERD
[ ] Design an APEX application architecture
[ ] Read and evaluate APEXlang
[ ] Modify APEXlang safely
[ ] Execute the export → validate → import pipeline
[ ] Utilize AI Agents safely
[ ] Author a binding Role Contract
[ ] Design safe Agent tools
[ ] Review AI-generated code rigorously
[ ] Detect and mitigate hallucinations
[ ] Conduct a security review
[ ] Conduct a performance review
[ ] Use Git as the single source of truth
[ ] Build an evaluation dataset for prompts
[ ] Know when NOT to use Multi-Agent architectures
[ ] Know when NOT to use AI at all
```

**Most importantly:**

> ### Being able to say "NO" to AI when its usage is worse than a conventional solution.
> ### That is an Engineering skill, not Prompt Engineering.

---

## 20. Risk Register

| # | Risk | Likelihood | Impact | Mitigation |
|---|---|:---:|:---:|---|
| 1 | Import wipes uncommitted work | High | Critical | `git commit` before every import — no exceptions |
| 2 | AI invents internal IDs in `.apx` | High | Critical | Export-First + `validate.sh` before import |
| 3 | Concurrent imports into same app | Medium | Critical | Working Copy for each workstream |
| 4 | Memory exhaustion on 26ai Free | Medium | High | Respect ~548 MB ceiling · Defer Vector to another environment |
| 5 | Skipping patch → silent APEXlang corruption | Medium | High | Mandatory in Phase 0 + verify with `apex_release` |
| 6 | Upgrading SQLcl to 26.2 | Medium | Medium | Locked in `REFERENCES.md` with rationale |
| 7 | Bypassing human gate "to save time" | High | High | `release.sh` rejects without PASS report |
| 8 | Scope creep in Phase 6 | High | Medium | Every deliverable traces to `REQ-nnn` or is rejected |
| 9 | Loss of momentum in 40-week plan | High | High | `STATE.md` + Milestone pause points in §18 |
| 10 | Superficial `git diff` reviews | High | High | Small batches · Independent Adversary |

---

## 21. Next Step

```
Open STATE.md  →  Step 1: Environment Audit
Record results in docs/00-input/environment-audit.md
Install nothing before that
```
