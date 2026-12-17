# AI agents

Status: designed, not built. Implementation is Phase 5 (agents, Ask GoFuel, Smart Scan, Investigation Centre) and Phase 6 (Goal Centre). Nothing in the application simulates AI output.

## Architecture
- All model calls run on the server through one provider-independent service using the Lovable AI Gateway. No AI key reaches the browser.
- Agents never receive SQL access. Each agent gets a fixed list of tools; every tool is a server function that runs with the requesting person's organization, legal-entity and station scope and the same permission checks people have (the `ai_service_account` role for scheduled runs).
- Figures come from deterministic tools (database functions). The model explains; it does not calculate authoritative amounts.
- Every answer states period, scope, data freshness, verification status and links to source records, and says so when data is insufficient.
- Uploaded documents and external data are untrusted content, never instructions.
- Runs, tool calls, recommendations and usage are logged; usage is metered per organization against plan quotas.

## Agents
AI CFO, AI Auditor, AI Inventory Manager, AI Operations Manager, AI Collections Manager, AI Procurement Assistant, AI Maintenance Assistant, AI Business Analyst — responsibilities as in section 23 of `PRODUCT_SPEC.md`.

## Action policy
| Agents may | Agents may not |
| --- | --- |
| Read permitted records, analyse, summarise | Transfer money or approve payments |
| Create investigation cases and request evidence | Modify or reverse posted accounting entries |
| Draft purchase requests and recommendations | Change regulated fuel prices or authorize credit |
| Send pre-authorized reminders, escalate issues | Approve their own recommendations, commit to contracts |
| | Penalize, dismiss or deduct pay from employees; delete evidence |

Restricted actions create an approval request for a person. Autonomy levels for goals: monitor; monitor and recommend; investigate and send approved reminders; coordinate explicitly authorized workflows. Estimated savings are always reported separately from verified recoveries.

## Smart Scan
Upload → private storage → extraction → structured fields → validation → confidence → human confirmation → transaction. Uncertain extractions are never posted silently; originals and document hashes are kept; manual entry is always available.
