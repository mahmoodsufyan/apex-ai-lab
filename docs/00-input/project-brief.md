# Project Brief — Purchase Requisition & Approval

> This is the raw input for the **ANALYST**. Adjust it to reflect your reality, then launch the role.
> The scope is deliberately narrow: a finished project is better than an impressive unfinished one.

---

## The Concept

Internal purchase requisition system with an approval workflow.

An employee submits a purchase requisition containing line items. Their direct manager approves or rejects. Upon approval, the requisition proceeds to the procurement department for final review and approval.

---

## Why This Specific Scope

Contains everything needed to learn and reach completion:

- Master-detail relationship (Requisition → Lines)
- Multi-state lifecycle
- Distinct role-based permissions
- Reporting and aggregations
- Natural domain for an AI Agent

---

## Roles

| Role | Responsibilities |
|---|---|
| Requestor | Creates, edits, and submits requisitions · Views own requisitions only |
| Direct Manager | Approves or rejects requisitions of direct reports · Views department requisitions |
| Procurement Officer | Reviews approved requisitions · Views all requisitions · Gives final approval |

---

## Workflow

```
Draft  →  Submitted  →  Manager Approval  →  Procurement Review  →  Approved
                              │                         │
                              ↓                         ↓
                          Rejected                  Rejected
```

Initial rules:
- Only Draft requisitions are editable
- No one may approve their own requisition
- Rejection requires a written reason
- A requisition without line items cannot be submitted

---

## Expected Entities (Five)

```
DEPARTMENT · EMPLOYEE · PR_REQUEST · PR_LINE · PR_APPROVAL
```

> This is a hint for the ANALYST, not a design. The ARCHITECT determines the final structure.

---

## Expected Pages (Eight)

```
Login · Dashboard · My Requests · Request Form (IG for lines)
Approvals Inbox · Request Details · Reports · Administration
```

---

## In-App AI Agent

**Procurement Assistant** — **Read-only** tools in Version 1:

```
get_my_requests()
get_request_status(request_id)
summarize_pending_approvals()
```

No creation or approval tools in Phase 1. Added later with guardrails and user confirmation.

---

## Non-Functional Constraints

```
Platform    : 2 CPU · 2 GB RAM · 12 GB data — effective headroom ~500 MB
Users       : ~50 employees · ~200 requisitions/month
Interface   : Arabic RTL + English
Security    : No employee sees another's request · Rejection recorded with rationale
Performance : Every report is paginated
```

---

## Open Questions (To be answered by ANALYST or Product Owner)

```
Q: Is there a financial threshold requiring additional approval?
Q: Can a requisition be recalled after submission?
Q: Is the vendor list managed internally or externally?
Q: Is attaching a quotation mandatory?
Q: What if the direct manager is on leave — delegation?
```

---

## Explicitly Out of Scope

```
❌ Purchase orders and receiving
❌ Inventory management
❌ Invoicing and payments
❌ General ledger accounting integration
❌ Multi-currency support
❌ Mobile application
```

Any request to add one of these is **scope creep**. Reject it or defer to Version 2.
