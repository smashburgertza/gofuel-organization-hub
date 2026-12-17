# GOFUEL AI — MASTER PRODUCT AND DEVELOPMENT SPECIFICATION

## 1. Project overview

Build a complete, modern, production-oriented, multi-tenant SaaS and GaaS platform called **GoFuel AI**.

**Tagline:** Every litre. Every shilling. Every station.

**Product positioning:** Africa's intelligent fuel retail operating system.

GoFuel AI is an AI-native petroleum ERP designed for petrol station owners, petroleum retailers, independent fuel station networks and multi-branch fuel businesses.

The platform must combine:

- Petrol station operations management.
- Complete double-entry accounting.
- Fuel inventory and wet-stock management.
- Pump and nozzle management.
- Sales and cash reconciliation.
- Procurement and supplier management.
- Corporate customer and credit management.
- Human resources and payroll.
- Asset and maintenance management.
- Regulatory compliance.
- AI-powered business intelligence.
- Automated financial investigations.
- Goal as a Service (GaaS).
- Managed financial assurance services.
- External hardware and payment integrations.

The initial market is Tanzania Mainland, but the architecture must support expansion throughout Africa.

The system must support customers operating one petrol station, multiple petrol stations or multiple registered companies with hundreds of branches.

The primary objective is to give business owners complete visibility, financial control, operational accountability and intelligent automation.

Do not build a generic ERP template. Build a specialized petroleum retail operating system.

---

## 2. Mandatory development instructions

Act as a senior enterprise software architect, petroleum retail specialist, financial systems engineer, AI engineer, product designer and cybersecurity engineer.

Before implementing the application:

1. Analyze this complete specification.
2. Create a comprehensive implementation roadmap.
3. Design the database architecture and entity relationships.
4. Define the application routes and screen hierarchy.
5. Define user roles and permission boundaries.
6. Design the financial posting and reconciliation engines.
7. Define the AI agent architecture and permissions.
8. Identify technical dependencies and external integrations.
9. Establish automated testing and acceptance criteria.
10. Divide implementation into clearly defined phases.

Maintain the complete specification in project knowledge and create persistent architecture documentation inside the project repository.

Create and maintain:

- PRODUCT_SPEC.md
- ARCHITECTURE.md
- DATABASE_SCHEMA.md
- ACCOUNTING_RULES.md
- RECONCILIATION_RULES.md
- AI_AGENTS.md
- SECURITY.md
- INTEGRATIONS.md
- TEST_PLAN.md
- IMPLEMENTATION_STATUS.md

Every development phase must update the implementation status.

Do not attempt to generate hundreds of superficial screens simultaneously.

Do not create buttons that do nothing.

Do not create simulated integrations and present them as functional.

Do not hardcode dashboard financial results.

Do not use mock data as the permanent data source.

Do not bypass authentication or authorization for development convenience.

Do not allow frontend calculations to serve as the authoritative financial engine.

Do not claim that a module is complete until its database, permissions, functionality, validations and tests are implemented.

Use seeded demonstration data only within an explicitly identified demo organization.

After completing the architecture, implement the system progressively, beginning with the foundation.

---

## 3. Technology architecture

Use the following preferred technology stack:

### Frontend

- React with TypeScript.
- Tailwind CSS.
- shadcn/ui components.
- Lucide icons.
- Responsive application architecture.
- TanStack Query or equivalent query management.
- React Hook Form and Zod validation.
- Recharts or an appropriate charting library.
- Accessible, reusable design components.
- Progressive Web App functionality.

Use the existing Lovable-supported application framework rather than unnecessarily replacing its generated stack.

### Backend

- Supabase.
- PostgreSQL database.
- Supabase Authentication.
- Supabase Storage.
- Row Level Security.
- PostgreSQL functions and transactional RPCs.
- Edge Functions or secure server-side application functions.
- Scheduled jobs and durable background workflows.
- Secure external integration adapters.

### AI infrastructure

- Provider-independent AI service abstraction.
- Multimodal AI for document and meter reading extraction.
- Language models for reasoning and conversational assistance.
- Deterministic financial calculation services.
- Statistical forecasting and anomaly detection.
- Tool-based AI agent architecture.
- AI action approval policies.
- Background job queues.
- Retry handling and idempotency.
- AI usage monitoring and cost controls.

AI provider API keys must never be exposed to frontend applications.

### Architecture approach

Start with a modular monolith rather than unnecessary microservices.

Separate the system into business domains with clearly defined boundaries.

Design the architecture so individual services can be separated later if usage and scale justify it.

---

## 4. Brand identity and visual design

The platform must look like a premium international enterprise SaaS application.

Use the uploaded GoFuel design references as the main visual direction.

### Official brand colours

- Primary Golden Yellow: #FFC107
- Secondary Gold: #F5B400
- Deep Gold: #D99A00
- Primary Black: #101010
- Secondary Black: #1A1A1A
- Pure White: #FFFFFF
- Application Background: #F7F8FA
- Card Borders: #E5E7EB
- Primary Text: #111827
- Secondary Text: #6B7280
- Muted Gold Background: #FFF6D8
- Success: #16A34A
- Warning: #D97706
- Danger: #DC2626
- Information: #2563EB

Golden yellow, black and white must dominate the branding.

Green, red, orange and blue should only be used where necessary for meaningful financial and operational statuses.

Do not use emerald green as a brand colour.

### Design principles

- Modern, minimal and exceptionally neat.
- Professional enterprise application.
- Generous but efficient spacing.
- Clear visual hierarchy.
- Consistent layouts across every module.
- Clean white content areas.
- Black navigation sidebar.
- Golden yellow active navigation states.
- Golden yellow primary buttons with black text.
- Neutral secondary buttons.
- Thin borders and subtle shadows.
- Rounded cards with approximately 10–12px border radius.
- High-quality tables.
- Compact, readable financial information.
- No excessive gradients.
- No unnecessary decorative illustrations.
- No oversized cards wasting screen space.
- No inconsistent typography.
- No excessive use of coloured backgrounds.
- No low-contrast text.

Use Inter or a similar modern sans-serif font.

Use tabular numerals for financial amounts and meter readings.

### Desktop application layout

Create a consistent application shell containing:

**Left sidebar:**

- Approximately 248px expanded width.
- Collapsible icon-only mode.
- GoFuel AI wordmark and fuel icon.
- Grouped navigation sections.
- Expandable submenus.
- Golden yellow active item.
- Role-dependent navigation visibility.

**Top navigation:**

- Organization selector.
- Legal entity selector where applicable.
- Station selector.
- Global search.
- Command palette.
- Notifications.
- Pending approvals indicator.
- AI assistant shortcut.
- User profile.
- Language selection.
- Last synchronization indicator where relevant.

**Main workspace:**

- Breadcrumbs.
- Page title.
- Concise page description.
- Context-specific primary actions.
- Date and station filters.
- Summary metrics.
- Charts and tables.
- Detail panels and drawers.
- Empty, loading and error states.

Use skeleton loaders rather than blank screens.

### Responsive design

Support:

- Large desktop monitors.
- Standard laptops.
- Tablets.
- Mobile browsers.
- Low-end Android devices.

The station manager interface must be particularly mobile-friendly.

On smaller screens, simplify navigation, convert appropriate tables into cards and preserve access to essential daily operational actions.

---

## 5. Application ecosystem

Build the following interconnected application experiences.

### A. GoFuel Super Admin

For the GoFuel platform owner and internal support team.

Manage:

- Customer organizations.
- Subscriptions.
- Subscription plans.
- Station usage.
- AI usage.
- Support tickets.
- System health.
- Platform billing.
- Feature flags.
- Integration configurations.
- Security events.
- Platform audit logs.

### B. Owner and Director Portal

For petrol station business owners.

Provide:

- Consolidated business dashboard.
- Station profitability.
- Financial statements.
- Cash flow.
- Fuel inventory.
- Operational risks.
- AI executive briefings.
- Approvals.
- Business goals.
- Investigation monitoring.

### C. Station Manager Portal

For daily operational management.

Provide:

- Opening shifts.
- Closing shifts.
- Meter readings.
- Tank readings.
- Fuel deliveries.
- Sales summaries.
- Cash collections.
- Expenses.
- Credit transactions.
- Bank deposits.
- Staff attendance.
- Maintenance incidents.
- Daily report submission.

### D. Finance and Accountant Portal

Provide:

- Accounting dashboard.
- General ledger.
- Journal entries.
- Accounts receivable.
- Accounts payable.
- Bank reconciliation.
- Financial statements.
- Budgets.
- Tax configurations.
- Financial period closing.

### E. Auditor and Supervisor Portal

Provide:

- Investigation cases.
- Supporting evidence.
- Stock verification.
- Audit checklists.
- Reconciliation review.
- Station inspections.
- Controlled adjustment approvals.

### F. Corporate Customer Portal

Provide:

- Corporate fuel accounts.
- Vehicle management.
- Driver management.
- Fuel authorizations.
- Transaction history.
- Credit limits.
- Invoices.
- Statements.
- Outstanding balances.

---

## 6. Multi-tenant and organizational architecture

The system must support the following hierarchy:

GoFuel Platform → Customer Organization → Legal Entity → Petrol Station → Tanks → Pumps → Nozzles → Shifts → Transactions.

A customer organization may have:

- One or multiple legal entities.
- One or multiple petrol stations.
- Multiple bank accounts.
- Centralized or station-specific procurement.
- Centralized or station-specific accounting.
- Different managers and supervisors.
- Different approval workflows.

Every tenant-owned record must contain a valid organization identifier.

Relevant records must also reference the legal entity and station.

Implement composite integrity constraints wherever necessary to prevent cross-tenant or cross-entity references.

Never rely exclusively on frontend tenant filters.

Enforce tenant isolation through database policies and server-side authorization.

Support:

- Organization-level reporting.
- Individual legal entity accounting.
- Station-level profitability.
- Consolidated group reporting.
- Interbranch inventory transfers.
- Intercompany transactions.
- Intercompany eliminations.
- Regional management structures.

Distinguish station profit-centre reporting from legally separate accounting entities.

---

## 7. Authentication, roles and permissions

Implement secure authentication with:

- Email and password.
- Password reset.
- Invitation-based employee onboarding.
- Optional phone authentication.
- Multifactor authentication.
- Secure session management.
- Account suspension.
- Session revocation.

### Default roles

1. Platform Super Admin.
2. Organization Owner.
3. Director.
4. Regional Manager.
5. Station Manager.
6. Assistant Station Manager.
7. Finance Manager.
8. Accountant.
9. Procurement Officer.
10. Inventory Officer.
11. Cashier.
12. Pump Attendant.
13. HR Manager.
14. Maintenance Officer.
15. Internal Auditor.
16. External Auditor.
17. Corporate Customer Administrator.
18. Corporate Fleet Manager.
19. Read-only Viewer.
20. Restricted AI Service Account.

Implement configurable role-based access control.

Permissions must support:

- View.
- Create.
- Update drafts.
- Submit.
- Approve.
- Reject.
- Post financial transactions.
- Reverse posted transactions.
- Export.
- Manage users.
- Configure settings.

Permissions must be scoped to authorized organizations, legal entities and stations.

A station manager must never access another station unless explicitly authorized.

Implement segregation of duties and maker-checker approval.

Users must not approve their own restricted financial transactions.

Platform support access to customer records must be explicitly authorized, time-limited and audited.

---

## 8. Complete navigation and screen structure

Create the following sidebar navigation and associated application routes.

### Overview

- Executive Dashboard.
- AI Priority Inbox.
- Pending Approvals.
- Notifications.
- Business Activity.

### Stations

- All Stations.
- Station Overview.
- Station Performance.
- Station Configuration.
- Station Documents.
- Station Comparison.

### Fuel Operations

- Operations Dashboard.
- Daily Operations.
- Open Shift.
- Close Shift.
- Shift History.
- Pump Readings.
- Tank Readings.
- Daily Closing.
- Operational Reports.
- Shift Reconciliation.

### Fuel Inventory

- Inventory Overview.
- Underground Tanks.
- Tank Details.
- Stock Movements.
- Fuel Deliveries.
- Fuel Transfers.
- Tank Calibration Charts.
- Inventory Adjustments.
- Fuel Variance Analysis.
- Stock Forecast.
- Inventory Valuation.

### Pumps and Dispensers

- All Pumps.
- Nozzle Configuration.
- Meter History.
- Pump Performance.
- Meter Replacement.
- Calibration Records.
- Pump Maintenance.

### Sales

- Sales Dashboard.
- Fuel Sales.
- Non-Fuel Sales.
- Payment Breakdown.
- Credit Sales.
- Sales Adjustments.
- Fiscal Records.
- Sales Reports.

### Procurement

- Procurement Dashboard.
- Purchase Requests.
- Supplier Quotations.
- Purchase Orders.
- Pending Deliveries.
- Goods Received Notes.
- Supplier Invoices.
- Purchase History.
- Procurement Approvals.

### Customers

- Customer Overview.
- Corporate Customers.
- Individual Customers.
- Credit Accounts.
- Vehicles.
- Drivers.
- Fuel Authorizations.
- Customer Invoices.
- Customer Statements.
- Collections.
- Receivables Aging.

### Suppliers

- Supplier Directory.
- Supplier Details.
- Supplier Contracts.
- Supplier Pricing.
- Supplier Invoices.
- Payments.
- Supplier Statements.
- Payables Aging.
- Supplier Performance.

### Finance and Accounting

- Finance Dashboard.
- Chart of Accounts.
- General Ledger.
- Journal Entries.
- Accounts Receivable.
- Accounts Payable.
- Trial Balance.
- Profit and Loss.
- Balance Sheet.
- Cash Flow Statement.
- Fixed Assets.
- Depreciation.
- Tax Management.
- Financial Periods.
- Financial Closing.
- Consolidation.
- Accounting Settings.

### Cash and Bank

- Cash Overview.
- Station Cash.
- Petty Cash.
- Cash Transfers.
- Bank Accounts.
- Bank Deposits.
- Bank Transactions.
- Bank Reconciliation.
- Mobile Money Accounts.
- Settlement Reconciliation.
- Cash Flow Forecast.

### Expenses

- Expense Dashboard.
- Record Expense.
- Expense Requests.
- Expense Approvals.
- Recurring Expenses.
- Expense Categories.
- Expense Reports.

### People and Payroll

- Employees.
- Employee Profiles.
- Attendance.
- Shift Scheduling.
- Leave Management.
- Payroll Runs.
- Payslips.
- Salary Advances.
- Employee Loans.
- Employee Performance.

### Assets and Maintenance

- Asset Dashboard.
- Asset Register.
- Maintenance Schedule.
- Work Orders.
- Equipment Inspections.
- Breakdown Reports.
- Maintenance Expenses.
- Equipment History.
- Fixed Asset Register.

### Budget and Planning

- Budgets.
- Budget vs Actual.
- Cash Flow Planning.
- Profitability Simulator.
- Sales Targets.
- Capital Expenditure Planning.

### GoFuel Intelligence

- AI Command Centre.
- Ask GoFuel.
- AI CFO.
- AI Auditor.
- AI Inventory Manager.
- AI Operations Manager.
- AI Collections Manager.
- AI Recommendations.
- AI Activity History.
- AI Settings.

### Goal Centre

- Business Goals.
- Create Goal.
- Goal Details.
- Goal Progress.
- Automated Actions.
- Financial Impact.
- Goal History.

### Audit and Assurance

- Audit Dashboard.
- Investigation Centre.
- Open Cases.
- Evidence Centre.
- Audit Logs.
- Financial Discrepancies.
- Fuel Discrepancies.
- Cash Discrepancies.
- Internal Inspections.
- Risk Analysis.
- Assurance Reports.

### Compliance

- EWURA Price Management.
- Fiscal Sales Reconciliation.
- Licences.
- Certificates.
- Calibration Compliance.
- Safety Inspections.
- Environmental Records.
- Expiry Calendar.

### Reports

- Executive Reports.
- Sales Reports.
- Fuel Reports.
- Inventory Reports.
- Financial Reports.
- Procurement Reports.
- Customer Reports.
- Employee Reports.
- Audit Reports.
- Custom Reports.
- Scheduled Reports.

### Settings

- Organization Settings.
- Legal Entities.
- Stations.
- Users.
- Roles and Permissions.
- Approval Workflows.
- Products.
- Payment Methods.
- Tax Settings.
- Accounting Settings.
- Language and Currency.
- Notifications.
- Integrations.
- Subscription and Billing.
- Security.
- Data Import.
- Data Export.

Provide a unified and searchable navigation experience.

Implement the complete route architecture, but clearly identify modules that are not yet implemented. Do not create deceptive placeholder functionality.

---

## 9. Executive dashboard

Create an exceptionally polished owner dashboard.

Display a global date range and station filter.

### Main KPI cards

- Total revenue.
- Gross profit.
- Operating profit.
- Net profit.
- Fuel litres sold.
- Fuel inventory value.
- Cash and bank balance.
- Corporate receivables.
- Supplier payables.
- Unresolved cash shortages.
- Unexplained fuel variances.
- Reports submitted.

Allow each KPI to drill down to its supporting transactions.

### Charts and analytics

- Revenue trend.
- Profitability trend.
- Sales by station.
- Petrol versus diesel sales.
- Operating expenses.
- Fuel margin per litre.
- Payment method distribution.
- Cash flow forecast.
- Station comparison.

### AI executive briefing

Generate a concise daily executive summary containing:

- Overall business performance.
- Significant changes.
- Unresolved discrepancies.
- Approvals requiring attention.
- Inventory replenishment requirements.
- Upcoming supplier payments.
- Overdue customer accounts.
- Recommended actions.

Display data freshness, financial period status and verification status.

Distinguish provisional operational results from finalized accounting results.

Never display estimated results as audited financial statements.

---

## 10. Station management

Each station must have a detailed profile.

Include:

- Station name and code.
- Legal entity.
- Physical address.
- Geographic coordinates.
- Regional assignment.
- Station manager.
- Contact details.
- Operating hours.
- Fuel products.
- Tanks.
- Pumps and nozzles.
- Bank accounts.
- Payment methods.
- Employees.
- Suppliers.
- Licences.
- Opening stock.
- Opening cash.
- Operational settings.
- Approval policies.
- Stock variance tolerances.

Create an individual station dashboard showing:

- Current sales.
- Gross profit.
- Operating profit.
- Cash collected.
- Credit sales.
- Fuel stock.
- Pump status where data is available.
- Recent deliveries.
- Active shifts.
- Staff on duty.
- Unresolved investigations.
- Equipment maintenance.
- Reporting compliance.

---

## 11. Daily operations and manager workflow

This must be the simplest part of the system.

Create a guided daily operational checklist.

### Opening shift

The manager must:

1. Select the station and shift.
2. Confirm employees on duty.
3. Confirm opening pump readings.
4. Confirm opening tank stock.
5. Record opening cash float.
6. Record operational issues.
7. Open the shift.

Opening meter readings must automatically carry forward from the previous approved or accepted closing reading.

Changes must require justification and appropriate authorization.

### During the shift

Allow recording:

- Fuel deliveries.
- Expenses.
- Cash movements.
- Credit transactions.
- Corporate fuel authorizations.
- Bank deposits.
- Mobile money collections.
- Equipment incidents.
- Stock transfers.
- Approved testing quantities.
- Non-sale fuel dispensing.

### Closing shift

Require:

- Closing meter readings per nozzle.
- Physical tank readings.
- Payment method collections.
- Credit sales.
- Fiscal sales totals where available.
- Expense records.
- Deposit records.
- Closing cash count.
- Supporting evidence.
- Manager explanation for variances.

The system must automatically calculate sales, inventory movements, expected cash and discrepancies.

### Daily report

Aggregate completed shifts into a daily station report.

Support 24-hour stations and shifts crossing midnight.

Use configurable business dates and shift boundaries.

Use Africa/Dar_es_Salaam as the default operating timezone while storing timestamps consistently in UTC.

### Workflow statuses

- Draft.
- Open.
- Closing.
- Pending Synchronization.
- Submitted.
- Under Review.
- Correction Requested.
- Approved.
- Posted.
- Locked.

Do not prevent the system from recording genuine discrepancies.

Allow submission with unresolved exceptions when policy permits, automatically creating investigation cases.

Approved reports cannot be silently edited.

Corrections require an auditable reopening, reversal or adjustment workflow.

---

## 12. Pump and nozzle management

Each dispenser may have multiple nozzles.

Each nozzle must reference:

- Station.
- Pump.
- Fuel product.
- Connected tank or tank supply configuration.
- Meter identifier.
- Meter digit capacity.
- Measurement precision.
- Calibration status.
- Assigned attendant where applicable.
- Opening reading.
- Closing reading.
- Effective configuration dates.

### Calculation rules

Gross dispensed litres = Closing meter reading − Opening meter reading.

Implement explicitly configured meter rollover logic.

Meter replacement or reset must require approved events containing previous and new meter readings.

Saleable litres = Gross dispensed litres − Verified non-sale dispensing.

Expected sales = Sum of saleable litres multiplied by applicable effective selling prices.

Handle:

- Multiple fuel products.
- Multiple nozzles.
- Meter rollover.
- Meter replacement.
- Calibration tests.
- Fuel returned to tanks.
- Internal fuel consumption.
- Price changes during shifts.
- Fractional litres.
- Duplicate reading submissions.

Where a selling price changes during a shift, require an intermediate meter reading or verified transaction-level sales data.

Never multiply an entire shift by the latest price if multiple prices applied.

Retain historical prices and meter configurations.

---

## 13. Tank and wet-stock management

Create a detailed tank management module.

Each tank must have:

- Tank code.
- Fuel product.
- Maximum capacity.
- Safe working capacity.
- Minimum operating stock.
- Calibration chart.
- Measurement method.
- Measurement units.
- Water level.
- Temperature where available.
- Physical stock.
- Book stock.
- Connected pumps.
- Last inspection.
- Maintenance history.

Support:

- Manual dip readings.
- Dip height to volume conversion.
- Calibration chart interpolation.
- Automatic tank gauge integration.
- Tank deliveries.
- Stock transfers.
- Fuel in transit.
- Water detection.
- Stock adjustments.
- Historical stock movements.

### Inventory reconciliation formula

Expected closing stock = Opening book stock + Received fuel + Inbound transfers + Verified returns − Gross dispensing − Outbound transfers ± Other approved stock adjustments.

Avoid double-counting non-sale dispensing already included in gross meter movement.

Stock variance = Physical closing stock − Expected closing stock.

Negative variance indicates a shortage.

Positive variance indicates an excess.

Calculate:

- Variance in litres.
- Variance as a percentage of defined throughput.
- Inventory cost of variance.
- Potential retail value of variance.
- Daily cumulative variance.
- Rolling seven-day variance.
- Rolling thirty-day variance.

Use consistent and explicitly documented denominator rules for percentages.

Account for measurement uncertainty, product temperature, calibration and timing differences where data is available.

Do not automatically classify every fuel variance as theft.

Do not automatically overwrite book inventory using the physical reading.

Approved variance adjustments must create traceable inventory movements and corresponding accounting entries.

Suspected leaks must trigger an urgent safety escalation requiring qualified human review.

---

## 14. Multi-source reconciliation engine

Build GoFuel Verify as the central deterministic reconciliation engine.

Cross-check five categories of data:

1. Pump and nozzle readings.
2. Tank inventory movements.
3. Fiscal sales records.
4. Recorded cash, electronic payments and credit sales.
5. Independently verified bank and mobile money settlements.

Every source must have a verification classification:

- Manager reported.
- Evidence attached.
- Independently verified.
- Hardware sourced.
- Awaiting verification.
- Inconsistent.
- Unavailable.

### Sales reconciliation

Compare expected fuel sales with:

- Recorded fuel revenue.
- Fiscal sales totals.
- Cash payments.
- Electronic payments.
- Credit transactions.
- Approved discounts and adjustments.

### Cash reconciliation

Expected closing cash = Opening cash + Cash sales + Cash collections from debtors + Cash transfers received − Approved cash expenses − Cash deposits − Cash transfers sent − Approved cash refunds.

Cash variance = Actual closing cash − Expected closing cash.

Separate:

- Fuel sales.
- Debt repayments.
- Customer prepayments.
- Internal cash transfers.
- Bank deposits.
- Cash expenses.

Do not recognize debt collections or bank deposits as additional sales revenue.

### Electronic payment reconciliation

Match payment transactions to:

- Provider transaction references.
- Payment dates.
- Gross collections.
- Processing fees.
- Net settlements.
- Settlement dates.
- Reversals.
- Refunds.

Support settlement delays and partial settlements.

### Reconciliation outputs

- Reconciled.
- Reconciled with approved adjustments.
- Awaiting independent verification.
- Unresolved discrepancy.
- Critical exception.

Generate investigation cases for unresolved exceptions according to configurable policies.

Use unique source identifiers and idempotency controls to prevent duplicate posting.

---

## 15. Fuel procurement and delivery management

Implement complete purchase-to-pay operations.

### Workflow

Purchase Request → Approval → Supplier Quotation → Purchase Order → Dispatch → Fuel Delivery → Goods Received Note → Supplier Invoice → Matching → Payment Approval → Payment → Reconciliation.

### Purchase requests

Include:

- Station.
- Fuel product.
- Requested quantity.
- Available stock.
- Projected stockout date.
- Suggested supplier.
- Estimated unit cost.
- Estimated total cost.
- Request justification.

### Purchase orders

Include:

- Supplier.
- Ordered products.
- Quantities.
- Unit prices.
- Taxes.
- Transport costs.
- Payment terms.
- Expected delivery date.
- Delivery location.
- Approval history.

### Fuel delivery verification

Record:

- Supplier.
- Purchase order.
- Delivery note.
- Tanker registration.
- Compartment details where available.
- Ordered quantity.
- Supplier declared quantity.
- Before-delivery tank reading.
- After-delivery tank reading.
- Fuel dispensed during delivery.
- Net measured quantity received.
- Delivery variance.
- Supporting documents.
- Receiving officer.
- Independent verifier.

The system must calculate expected and measured delivery quantities using the configured measurement method.

Support three-way matching between:

- Purchase order.
- Goods received note.
- Supplier invoice.

Prevent duplicate invoices and duplicate goods receipts.

Support partial deliveries, short deliveries, supplier claims, supplier credits and approved purchase price adjustments.

Inventory recognition and supplier liability recognition must follow validated accounting policies.

Where appropriate, use goods received not invoiced clearing accounts.

---

## 16. Complete petroleum accounting engine

GoFuel Finance is a core product, not a disconnected module.

Implement a proper accrual-based double-entry accounting engine with separate legal entity books and station profit-centre dimensions.

All authoritative accounting entries must be generated and validated on the server.

### Accounting modules

- Chart of accounts.
- General ledger.
- Journal entries.
- Journal lines.
- Accounts receivable.
- Accounts payable.
- Cash accounts.
- Bank accounts.
- Mobile money clearing accounts.
- Inventory accounting.
- Cost of goods sold.
- Fixed assets.
- Depreciation.
- Payroll liabilities.
- Loans and financing facilities.
- Tax accounts.
- Budgets.
- Financial periods.
- Financial closing.
- Consolidated reporting.

### Accounting principles

Every posted journal must balance.

Total debits must equal total credits.

Use PostgreSQL NUMERIC or equivalent fixed-precision decimal types for monetary amounts and quantities.

Never use floating-point arithmetic as the authoritative accounting calculation method.

Store currency codes and configurable currency precision.

Support TZS as the default currency.

Support foreign currency transactions and approved exchange rates for businesses purchasing in USD or other currencies.

Implement functional and transaction currency handling where applicable.

### Default chart of accounts

Assets:

- Cash at station.
- Petty cash.
- Bank accounts.
- Mobile money clearing.
- Accounts receivable.
- Petrol inventory.
- Diesel inventory.
- Kerosene inventory.
- Lubricant inventory.
- Convenience store inventory.
- Fuel in transit.
- Supplier advances.
- Property and buildings.
- Pumps and equipment.
- Accumulated depreciation.

Liabilities:

- Supplier payables.
- Goods received not invoiced.
- Other creditors.
- Taxes payable.
- Payroll liabilities.
- Customer prepayments.
- Bank facilities.
- Approved accrued expenses.

Equity:

- Owner capital.
- Retained earnings.
- Current year earnings.
- Owner drawings or distributions where appropriate.

Revenue:

- Petrol sales.
- Diesel sales.
- Kerosene sales.
- Lubricant sales.
- Convenience store sales.
- Other service income.

Cost of sales:

- Petrol cost of sales.
- Diesel cost of sales.
- Kerosene cost of sales.
- Lubricant cost of sales.
- Convenience store cost of sales.

Expenses:

- Salaries.
- Security.
- Rent.
- Electricity.
- Generator fuel.
- Repairs.
- Maintenance.
- Insurance.
- Licences.
- Transport.
- Bank charges.
- Payment processing charges.
- Depreciation.
- Approved stock losses.
- Approved cash losses.
- Financing expenses.
- Administrative expenses.

### Automated journal posting rules

Implement validated posting templates for:

**Cash fuel sale:**

Debit station cash.

Credit fuel sales revenue.

Recognize applicable tax separately according to the configured tax policy.

Debit cost of goods sold.

Credit fuel inventory.

**Credit fuel sale:**

Debit customer receivable.

Credit fuel sales revenue.

Debit cost of goods sold.

Credit fuel inventory.

**Fuel purchase on credit:**

Debit inventory or applicable goods receipt clearing account.

Credit supplier payable or relevant clearing account.

**Customer debt payment:**

Debit cash or bank.

Credit customer receivable.

**Supplier payment:**

Debit supplier payable.

Credit bank or cash.

**Cash bank deposit:**

Debit bank or deposits-in-transit account.

Credit station cash.

**Approved expense:**

Debit relevant expense or asset account.

Credit cash, bank or supplier payable.

**Approved inventory shortage:**

Debit appropriate inventory loss account.

Credit inventory.

**Depreciation:**

Debit depreciation expense.

Credit accumulated depreciation.

**Internal fuel consumption:**

Debit appropriate expense or asset cost account.

Credit fuel inventory.

**Branch stock transfer:**

Transfer inventory between station dimensions without recognizing external revenue.

For separate legal entities, apply appropriate intercompany accounting rules.

### Financial posting requirements

- Posting must be atomic.
- Every source event must have a unique posting reference.
- Prevent duplicate posting.
- Enforce balanced journals.
- Enforce legal entity boundaries.
- Prevent unauthorized posting.
- Prevent posting into closed periods.
- Require reason and authorization for manual journals.
- Use reversals and adjustments for corrections.
- Preserve the original posted records.
- Link journal entries to source transactions.

### Fuel costing

Use moving weighted-average inventory costing as the default, subject to accountant validation.

New weighted cost = Existing inventory value plus new acquisition value divided by total available inventory quantity.

Include eligible landed costs according to the accounting policy.

Track inventory quantity and value together.

Handle:

- Multiple purchase batches.
- Purchase price adjustments.
- Returns.
- Supplier credits.
- Stock transfers.
- Approved variances.
- Internal fuel consumption.
- Negative stock prevention.
- Backdated transaction restrictions.

Calculate both accounting gross margin and indicative replacement-cost margin separately.

### Financial statements

Generate:

- Profit and loss statement.
- Balance sheet.
- Cash flow statement.
- Trial balance.
- General ledger report.
- Account transaction report.
- Receivables aging.
- Payables aging.
- Inventory valuation.
- Fixed asset register.
- Budget variance report.
- Consolidated financial statements.

Every financial statement must support drill-down to the ledger and source documents.

Provide PDF, Excel and CSV export where appropriate.

Do not claim statutory compliance or audit certification without professional validation.

---

## 17. Cash, banking and mobile money

Support multiple financial accounts per organization and legal entity.

Include:

- Station cash accounts.
- Petty cash.
- Bank accounts.
- Mobile money wallets.
- Card settlement accounts.
- Payment clearing accounts.
- Cash-in-transit accounts.

Support Tanzania-specific payment method configurations including:

- Cash.
- M-Pesa.
- Mixx by Yas.
- Airtel Money.
- HaloPesa.
- Bank transfers.
- Card payments.
- Corporate credit.
- Customer prepayments.
- Other configurable methods.

### Bank reconciliation

Initially support:

- Bank statement CSV import.
- Statement Excel import.
- Manual transaction confirmation.
- Reference-based matching.
- Amount and date matching.
- Partial matching.
- One-to-many matching.
- Many-to-one matching.
- Unmatched transaction queues.
- Accountant review.

Later support authorized bank APIs and payment provider feeds.

Do not invent banking APIs or assume commercial access is available.

Mark unconnected integrations clearly.

---

## 18. Corporate fuel customers

Build a comprehensive corporate fuel management system.

Each customer account includes:

- Company details.
- Contact persons.
- Tax identification information.
- Billing address.
- Payment terms.
- Credit limit.
- Current balance.
- Available credit.
- Overdue balance.
- Authorized stations.
- Authorized products.
- Vehicles.
- Drivers.
- Account status.

### Vehicle management

Record:

- Vehicle registration.
- Vehicle type.
- Fuel type.
- Tank capacity.
- Daily fuel limit.
- Weekly fuel limit.
- Monthly fuel limit.
- Odometer readings.
- Driver assignments.

### Fuel authorizations

Generate secure single-use QR codes or PIN authorizations.

Each authorization must define:

- Customer.
- Vehicle.
- Driver where applicable.
- Station.
- Product.
- Maximum litres or monetary value.
- Expiry time.
- Authorization status.

Reserve available credit atomically.

Prevent duplicate redemption.

Release expired reservations.

Reconcile actual dispensing against the reserved amount.

Require authorized approval for credit-limit exceptions.

Do not permit unrestricted offline credit authorization where current credit availability cannot be established.

Support explicitly controlled offline authorization policies if required later.

### Collections

Implement:

- Customer invoices.
- Account statements.
- Receivables aging.
- Payment allocation.
- Partial payments.
- Credit notes.
- Payment reminders.
- Collection promises.
- Overdue account escalation.

---

## 19. Expense and approval management

Allow station managers to record expenses easily.

Required fields:

- Expense category.
- Station.
- Date.
- Description.
- Amount.
- Payment method.
- Supplier or payee.
- Supporting receipt.
- Tax treatment where applicable.

Implement:

- Spending limits by role.
- Expense approval thresholds.
- Budget validation.
- Receipt requirements.
- Duplicate expense detection.
- Multi-level approval.
- Expense rejection and correction.
- Automatic accounting posting.

The AI can detect anomalies and request explanations but cannot independently approve restricted expenditure.

---

## 20. Human resources and payroll

Build an integrated people management module.

Include:

- Employee records.
- Employment contracts.
- Station assignments.
- Role assignments.
- Attendance.
- Shift schedules.
- Overtime.
- Leave.
- Salary structures.
- Allowances.
- Salary advances.
- Employee loans.
- Deductions.
- Payroll runs.
- Payslips.
- Payroll approvals.
- Payroll accounting entries.

Support configurable statutory payroll rules.

Do not hardcode unverified Tanzanian payroll rates.

Provide effective-dated tax and contribution configurations reviewed by qualified personnel.

Employee performance must distinguish operational discrepancies from proven misconduct.

No AI agent should automatically impose penalties, dismiss employees or deduct salaries.

---

## 21. Asset and maintenance management

Register all station assets, including:

- Underground tanks.
- Fuel pumps.
- Nozzles.
- Generators.
- Air compressors.
- Electrical systems.
- CCTV equipment.
- Fire extinguishers.
- Buildings.
- Computers.
- Other machinery.

Each asset includes:

- Asset identifier.
- Acquisition date.
- Acquisition cost.
- Station.
- Supplier.
- Warranty.
- Useful life.
- Depreciation method.
- Maintenance schedule.
- Inspection history.
- Current condition.
- Disposal status.

Implement:

- Preventive maintenance.
- Corrective maintenance.
- Work orders.
- Technician assignments.
- Equipment downtime.
- Maintenance costs.
- Recurring fault analysis.
- Service reminders.
- Asset disposal.
- Accounting integration.

Only produce live equipment status when compatible equipment telemetry is actually available.

---

## 22. AI-powered data capture

Build GoFuel Smart Scan.

Allow authorized users to upload or capture:

- Pump meter readings.
- Tank gauge reports.
- Supplier invoices.
- Delivery notes.
- Expense receipts.
- Bank deposit receipts.
- Fiscal summaries.

### Processing workflow

Upload → Secure storage → AI extraction → Structured fields → Validation → Confidence assessment → Human confirmation → Transaction creation.

The AI must never silently convert uncertain extracted data into posted accounting records.

Display:

- Original document.
- Extracted fields.
- Confidence indicators.
- Validation errors.
- Duplicate document warnings.
- Confirmation controls.

Store document hashes and source references.

Preserve the original evidence.

Provide manual entry as a fallback.

Camera use near fuel dispensers must comply with hazardous-area safety requirements. Do not encourage the use of ordinary phones in restricted areas.

### Voice reporting

Support English and Swahili voice-to-structured-data entry.

For example:

“Nimelipa shilingi elfu hamsini kwa fundi wa generator.”

Extract the amount, category and description.

Require the manager to confirm the transaction and attach evidence where necessary.

---

## 23. AI agent architecture

Build an intelligent agent framework within GoFuel.

Agents must operate through restricted, authenticated business tools.

Do not give language models unrestricted SQL access or direct database modification capabilities.

Every agent action must be:

- Authorized.
- Tenant-scoped.
- Validated.
- Logged.
- Traceable.
- Subject to approval where required.

### Agent 1: GoFuel AI CFO

Responsibilities:

- Analyze revenue and expenses.
- Monitor station profitability.
- Detect unusual spending.
- Forecast liquidity.
- Monitor supplier liabilities.
- Analyze margins.
- Generate financial summaries.
- Identify cash flow risks.
- Recommend financial actions.

### Agent 2: AI Auditor

Responsibilities:

- Review fuel discrepancies.
- Review cash discrepancies.
- Detect duplicate invoices.
- Compare historical patterns.
- Create investigation cases.
- Request supporting evidence.
- Escalate unresolved issues.

The AI must distinguish observations, possible explanations and verified findings.

### Agent 3: AI Inventory Manager

Responsibilities:

- Monitor inventory.
- Forecast consumption.
- Estimate stockout risk.
- Recommend reorder timing.
- Recommend purchase quantities.
- Review inventory turnover.
- Identify unusual stock movements.

### Agent 4: AI Operations Manager

Responsibilities:

- Monitor reporting deadlines.
- Identify incomplete reports.
- Remind station managers.
- Monitor operational checklists.
- Track unresolved incidents.
- Prepare executive briefings.

### Agent 5: AI Collections Manager

Responsibilities:

- Monitor receivables.
- Identify overdue accounts.
- Generate statements.
- Prepare authorized payment reminders.
- Track collection promises.
- Escalate overdue balances.

### Agent 6: AI Procurement Assistant

Responsibilities:

- Compare supplier quotations.
- Monitor delivery schedules.
- Analyze purchase cost trends.
- Identify delivery discrepancies.
- Prepare purchase recommendations.

### Agent 7: AI Maintenance Assistant

Responsibilities:

- Monitor service deadlines.
- Analyze equipment faults.
- Identify recurring breakdowns.
- Recommend maintenance.
- Prioritize safety-related incidents.

### Agent 8: AI Business Analyst

Responsibilities:

- Compare stations.
- Analyze growth.
- Evaluate expense efficiency.
- Identify profit improvement opportunities.
- Explain trends.
- Produce management reports.

### Agent action permissions

Agents may:

- Retrieve permitted records.
- Analyze verified information.
- Generate summaries.
- Create investigation cases.
- Prepare recommendations.
- Request supporting evidence.
- Create draft purchase requests.
- Send pre-authorized reminders.
- Escalate operational issues.

Agents may not independently:

- Transfer money.
- Approve payments.
- Modify posted accounting entries.
- Change regulated fuel prices.
- Approve their own recommendations.
- Authorize restricted credit.
- Commit to supplier contracts.
- Impose employee penalties.
- Delete audit evidence.
- Access unauthorized tenant data.

---

## 24. Conversational AI assistant

Create an application-wide assistant called **Ask GoFuel**.

Allow owners to ask questions in English or Swahili.

Examples:

- How much profit did we make yesterday?
- Which station has the highest operating expenses?
- How much diesel is remaining at Station 03?
- Which customers owe us money?
- Why did profitability decrease this month?
- Can we afford the next fuel delivery?
- Which discrepancies are unresolved?
- Nimeuza mafuta kiasi gani leo?
- Kituo gani kina faida kubwa zaidi?

All factual business answers must be based on authorized records.

Use deterministic tools to calculate financial values.

Responses must display:

- Reporting period.
- Station or organization scope.
- Data freshness.
- Supporting records.
- Relevant assumptions.
- Verification status where necessary.

When there is insufficient data, explicitly say so.

Never fabricate business figures.

Provide hyperlinks to relevant internal transactions and reports.

Treat user-uploaded documents and external data as untrusted content, not agent instructions.

Protect the AI against prompt injection and unauthorized tool execution.

---

## 25. Autonomous investigation centre

Every significant discrepancy should generate an investigation case.

### Case fields

- Case reference.
- Organization.
- Station.
- Investigation type.
- Related transaction.
- Estimated amount.
- Variance quantity.
- Severity.
- Source evidence.
- Preliminary findings.
- Assigned reviewer.
- Response deadline.
- Current status.
- Resolution.
- Approved adjustment references.

### Investigation workflow

Detected → Triaged → Evidence Requested → Under Investigation → Reviewer Assessment → Resolution Proposed → Approved Resolution → Closed.

The AI should:

1. Identify the discrepancy.
2. Retrieve related records.
3. Check previous operational history.
4. Identify possible explanations.
5. Request missing evidence.
6. Monitor response deadlines.
7. Escalate overdue cases.
8. Prepare a resolution recommendation.

A qualified human must approve restricted financial resolutions.

Keep all communications, evidence and actions in the case timeline.

Prevent duplicate cases for the same unresolved source event.

---

## 26. Goal as a Service — GoFuel Goal Centre

This module transforms GoFuel from traditional SaaS into GaaS.

Allow owners to define measurable operational and financial objectives.

### Example goals

- Reduce unexplained fuel losses by 50%.
- Reduce cash shortages by 80%.
- Collect TZS 40 million in overdue receivables.
- Maintain 100% daily reporting compliance.
- Prevent fuel stockouts.
- Improve gross margin.
- Reduce unnecessary operating expenses.
- Improve supplier delivery accuracy.

Each goal must define:

- Baseline.
- Target.
- Start date.
- Deadline.
- Measurement methodology.
- Stations included.
- Responsible AI agent.
- Responsible human.
- Permitted actions.
- Review frequency.
- Escalation rules.

### Goal engine

The goal engine must:

- Monitor performance continuously through scheduled workflows.
- Calculate progress using validated data.
- Identify deviations.
- Generate appropriate recommendations.
- Coordinate authorized actions.
- Track completion.
- Provide evidence of results.
- Report limitations.

Provide configurable autonomy levels:

1. Monitor only.
2. Monitor and recommend.
3. Investigate and send approved reminders.
4. Coordinate explicitly authorized workflows.

Allow owners to pause or disable goals and automated actions.

### Financial impact tracker

Distinguish:

- Verified cash recovered.
- Confirmed supplier credits.
- Verified expense reductions.
- Estimated loss prevention.
- Projected savings.
- Time saved.
- Subscription costs.

Do not double-count benefits.

Do not present estimated or hypothetical savings as recovered money.

---

## 27. Forecasting and business intelligence

Implement forecasting for:

- Daily fuel demand.
- Tank stock levels.
- Estimated stockout dates.
- Supplier replenishment requirements.
- Sales trends.
- Cash flow.
- Customer collections.
- Supplier obligations.
- Operating profitability.

Start with reliable statistical methods rather than unnecessary complex machine learning.

Consider:

- Historical sales.
- Day-of-week patterns.
- Seasonal demand.
- Holidays.
- Station location.
- Supplier lead times.
- Existing inventory.
- Outstanding purchase orders.
- Safe tank capacity.
- Available capital.

Display prediction ranges and data limitations where possible.

Forecasts must not be represented as guaranteed outcomes.

Backtest forecasting models against historical data before claiming accuracy.

---

## 28. Regulatory and country localization

Initial country: Tanzania Mainland.

Default currency: TZS.

Default timezone: Africa/Dar_es_Salaam.

Languages: English and Swahili.

Implement country-specific configuration for:

- Fuel products.
- Currency.
- Tax treatment.
- Fiscal receipt requirements.
- Regulatory pricing.
- Licence requirements.
- Accounting configurations.
- Payroll configurations.
- Payment methods.
- Date and number formatting.

### EWURA fuel prices

Implement:

- Regional pricing schedules.
- Product-specific pricing.
- Effective dates.
- Price history.
- Official document references.
- Manual import and approval.
- Price validation.

Allow authorized administrators to upload official EWURA price publications.

Do not automatically activate AI-extracted prices without confirmation.

Apply relevant regulatory limits to station pricing.

### Fiscal integration

Support:

- Fiscal sales imports.
- Fiscal document references.
- Fiscal pump printer reconciliation.
- Sales reconciliation reports.
- Integration adapters for approved providers.

Do not claim direct TRA or EFPP connectivity until authorized integration is implemented and tested.

Design Zanzibar, Kenya, Uganda and other countries as separate regulatory configurations rather than assuming Tanzania Mainland rules apply everywhere.

### Compliance management

Track:

- Petroleum retail licences.
- Pump calibration certificates.
- Fire and safety inspections.
- Environmental documents.
- Insurance.
- Regulatory inspections.
- Expiry dates.
- Renewal reminders.

---

## 29. Offline-first functionality

Station managers must be able to continue essential operations during internet interruptions.

Implement local storage using an appropriate offline database such as IndexedDB.

Support offline drafts and authorized operational records.

Queue changes securely for synchronization.

Implement:

- Client-generated unique operation IDs.
- Idempotent server processing.
- Synchronization status.
- Retry handling.
- Record versioning.
- Conflict detection.
- Server-side validation.
- Duplicate prevention.
- Evidence upload queues.
- Failed synchronization review.

Clearly display:

- Online.
- Offline.
- Pending synchronization.
- Last synchronized.
- Conflict requires review.

Do not allow silent last-write-wins updates for financial records.

Only the server may authoritatively post accounting entries.

Do not falsely mark pending offline records as verified or posted.

Protect cached information on shared devices.

Require appropriate authentication and access controls for offline access.

---

## 30. Notifications and communication

Create a centralized notification engine.

Channels:

- In-app.
- Email.
- Push notifications.
- WhatsApp Business.
- SMS where configured.

Notification types:

- Late shift closing.
- Missing daily reports.
- Cash shortages.
- Fuel variances.
- Low stock.
- Expected stockouts.
- Pending approvals.
- Overdue customer invoices.
- Supplier payments.
- Equipment maintenance.
- Licence expiration.
- Security incidents.
- AI recommendations.

Support configurable:

- Recipients.
- Severity thresholds.
- Quiet hours.
- Escalation rules.
- Notification frequency.
- Delivery status.
- Retry limits.
- Deduplication.

Create a daily owner executive briefing, configurable by time and language.

Implement WhatsApp using authorized business messaging infrastructure and approved templates when required.

Do not simulate successful WhatsApp delivery when no provider is connected.

---

## 31. Hardware and external integrations

Build a modular integration hub called GoFuel Connect.

Potential integrations include:

- Fuel dispensers.
- Forecourt controllers.
- Automatic tank gauges.
- Fiscal pump printers.
- Bank APIs.
- Mobile money providers.
- Payment gateways.
- Accounting software.
- CCTV systems.
- Corporate fleet management systems.
- Go Trans in the future.

Each integration must have:

- Vendor or provider.
- Connection status.
- Authorized credentials.
- Last synchronization.
- Sync history.
- Error logs.
- Retry controls.
- Data mapping.
- Webhook verification.
- Idempotency policies.

Support manual, semi-automated and fully automated stations.

Do not require hardware for the initial operational SaaS.

Use vendor-approved read-only hardware integration adapters initially.

Do not implement remote safety-critical equipment control without proper authorization, engineering review and vendor support.

---

## 32. SaaS subscription and billing management

Implement configurable subscription plans.

Seed the following proposed plans:

### GoFuel Core — TZS 50,000 per station per month

- Station operations.
- Pump readings.
- Inventory.
- Sales.
- Expenses.
- Credit customers.
- Core double-entry accounting.
- Standard reports.
- Multi-station dashboard.

### GoFuel Pro — TZS 120,000 per station per month

Everything in Core, plus:

- AI assistant.
- AI CFO.
- AI investigations.
- Smart Scan.
- Forecasting.
- Advanced reporting.
- WhatsApp automation.
- Goal Centre.

### GoFuel Assurance — Starting at TZS 250,000 per station per month

Everything in Pro, plus:

- Human-reviewed investigations.
- Managed financial assurance.
- Enhanced reporting.
- Monthly performance reviews.
- Priority support.

### Enterprise

- Custom pricing.
- Hardware integrations.
- Custom workflows.
- Dedicated support.
- Advanced API access.

All plans and prices must be configurable from Super Admin.

Implement:

- Free trials.
- Subscription billing.
- Monthly and annual plans.
- Station-based pricing.
- Plan upgrades.
- Discounts.
- Coupons.
- Onboarding fees.
- Subscription invoices.
- Payment records.
- Grace periods.
- Entitlements.
- AI usage quotas.
- Usage reports.

Subscription restrictions must be enforced on the backend.

Expired subscriptions must not immediately destroy or make historical financial data inaccessible. Provide appropriate read-only access and export according to customer agreements.

---

## 33. Platform Super Admin dashboard

Create a separate platform administration interface.

Dashboard metrics:

- Total customer organizations.
- Active subscriptions.
- Total stations.
- Monthly recurring revenue.
- Annual recurring revenue.
- Subscription churn.
- Trial conversions.
- Outstanding subscription invoices.
- AI usage.
- AI operating costs.
- Integration health.
- Support cases.
- Failed background jobs.

Create customer management screens with:

- Organization profile.
- Subscription.
- Stations.
- User counts.
- Usage history.
- Billing history.
- Support history.
- Security events.

Do not expose customer-sensitive business data to ordinary platform support personnel without explicit authorization.

---

## 34. Reports and exports

Create a searchable report library.

Reports must support:

- Date ranges.
- Station filters.
- Legal entity filters.
- Product filters.
- Shift filters.
- User filters where permitted.
- Comparison periods.
- Grouped summaries.
- Detailed transaction views.

Support:

- PDF.
- Excel.
- CSV.
- Print-friendly reports.
- Scheduled report delivery.
- Saved report configurations.

All reports must respect user permissions.

Financial reports must reconcile to the authoritative general ledger.

Large exports should be generated through controlled background jobs.

---

## 35. Database architecture

Design normalized database tables grouped by domain.

### Identity and tenancy

- organizations
- legal_entities
- stations
- profiles
- organization_members
- station_assignments
- roles
- permissions
- role_permissions
- member_roles
- invitations
- approval_policies

### Fuel infrastructure

- fuel_products
- tanks
- tank_calibration_charts
- tank_calibration_points
- pumps
- nozzles
- nozzle_tank_assignments
- meter_events
- fuel_prices
- regulatory_price_schedules

### Operations

- shifts
- shift_assignments
- pump_readings
- tank_readings
- shift_reports
- daily_station_reports
- operational_checklists
- operational_incidents
- shift_status_history

### Sales and payments

- sales_records
- sale_lines
- sale_payments
- fiscal_records
- payment_methods
- payment_transactions
- payment_settlements
- payment_reconciliations
- refunds

### Inventory

- inventory_items
- inventory_locations
- inventory_balances
- inventory_movements
- inventory_cost_records
- stock_adjustments
- stock_transfers
- stock_transfer_lines
- fuel_deliveries
- fuel_delivery_lines
- delivery_measurements

### Procurement

- suppliers
- supplier_contacts
- supplier_contracts
- supplier_quotations
- purchase_requests
- purchase_request_lines
- purchase_orders
- purchase_order_lines
- goods_receipts
- goods_receipt_lines
- supplier_invoices
- supplier_invoice_lines
- supplier_payments
- supplier_payment_allocations
- supplier_credit_notes

### Customers

- customers
- customer_contacts
- customer_accounts
- customer_vehicles
- customer_drivers
- credit_limits
- credit_reservations
- fuel_authorizations
- authorization_redemptions
- customer_invoices
- customer_invoice_lines
- customer_payments
- customer_payment_allocations
- customer_credit_notes
- collection_promises

### Accounting

- chart_of_accounts
- accounting_periods
- journal_entries
- journal_lines
- posting_templates
- posting_events
- accounting_dimensions
- tax_codes
- exchange_rates
- opening_balances
- intercompany_transactions
- consolidation_entries
- financial_close_tasks
- fixed_assets
- depreciation_schedules
- depreciation_entries
- financing_facilities

### Cash and banking

- financial_accounts
- cash_sessions
- cash_counts
- cash_movements
- bank_deposits
- bank_statements
- bank_statement_lines
- bank_reconciliations
- bank_reconciliation_matches
- mobile_money_settlements

### Expenses and budgets

- expense_categories
- expenses
- expense_lines
- expense_requests
- budgets
- budget_lines
- budget_revisions

### Human resources

- employees
- employment_contracts
- attendance_records
- employee_schedules
- leave_requests
- salary_structures
- payroll_runs
- payroll_items
- payroll_deductions
- employee_advances
- employee_loans

### Maintenance

- operational_assets
- maintenance_schedules
- maintenance_work_orders
- equipment_inspections
- equipment_faults
- maintenance_records

### AI and assurance

- ai_agents
- ai_agent_configurations
- ai_conversations
- ai_messages
- ai_agent_runs
- ai_tool_calls
- ai_recommendations
- ai_extraction_jobs
- ai_usage_records
- anomaly_events
- reconciliation_runs
- reconciliation_results
- investigation_cases
- investigation_events
- investigation_comments
- investigation_evidence
- investigation_resolutions
- business_goals
- goal_metrics
- goal_progress
- goal_actions
- financial_impact_records
- forecasting_runs
- forecast_results

### Administration

- subscription_plans
- subscriptions
- subscription_entitlements
- subscription_invoices
- subscription_payments
- support_tickets
- notifications
- notification_preferences
- notification_deliveries
- approval_requests
- approval_actions
- documents
- audit_logs
- integration_connections
- integration_events
- webhook_events
- background_jobs
- synchronization_operations
- feature_flags

This is the proposed domain model. Refine it during architecture planning to eliminate duplication and establish appropriate relationships.

Use migrations for schema changes.

Implement foreign keys, unique constraints, indexes, check constraints and transactional integrity.

Use archival and status transitions where records must be retained.

Never allow arbitrary deletion of posted financial records.

---

## 36. Security and data protection

Implement security as a fundamental architectural requirement.

Mandatory controls:

- Row Level Security.
- Server-side authorization.
- Tenant isolation.
- Least privilege.
- Secure authentication.
- Multifactor authentication.
- Private storage buckets.
- Signed document URLs.
- Input validation.
- File type and file size validation.
- Rate limiting.
- Secure secret management.
- Webhook signature verification.
- Replay protection.
- Secure error handling.
- Audit logs.
- Database backups.
- Recovery testing.
- Security monitoring.

For privileged database functions, explicitly validate caller permissions and tenant scope.

Never expose the Supabase service role key to the browser.

Do not rely on hidden interface buttons to enforce permissions.

Test for insecure direct object references and unauthorized cross-tenant access.

Protect personal and financial data.

Support appropriate retention, export and deletion policies, subject to accounting and regulatory record retention obligations.

Maintain an append-only audit trail for sensitive actions with actor, timestamp, record reference, old value, new value, reason and source.

Prevent ordinary users from modifying audit logs.

---

## 37. Demo organization and sample data

Create a dedicated demo tenant.

Organization: GoFuel Tanzania Demo Ltd.

Currency: TZS.

Stations:

- Mikocheni.
- Ubungo.
- Kigamboni.
- Tegeta.
- Mbagala.

Seed fictional data for:

- Petrol and diesel.
- Tanks.
- Pumps.
- Nozzles.
- Managers.
- Pump attendants.
- Shift reports.
- Daily sales.
- Fuel deliveries.
- Suppliers.
- Corporate customers.
- Vehicles.
- Expenses.
- Bank deposits.
- Journal entries.
- Stock discrepancies.
- Cash discrepancies.
- AI recommendations.
- Investigation cases.
- Business goals.

Demo accounting records must be internally consistent.

Generate dashboard metrics from actual seeded transactions.

Do not independently hardcode totals that disagree with the ledger.

Provide realistic scenarios showing normal operations and unresolved exceptions.

Clearly label the organization as demonstration data.

Keep demo data isolated from real customer organizations.

---

## 38. Quality assurance and acceptance tests

Create automated tests for critical business operations.

### Financial tests

- Every posted journal balances.
- Duplicate source events cannot post twice.
- Sales generate correct revenue and inventory entries.
- Customer payments reduce receivables without recognizing new sales.
- Bank deposits do not increase revenue.
- Supplier payments reduce payables.
- Stock transfers do not create external revenue.
- Inventory costing produces correct values.
- Closed periods reject unauthorized posting.
- Reversals preserve original transactions.

### Fuel operation tests

- Correct meter difference calculations.
- Meter rollover.
- Meter replacement.
- Fuel price changes during shifts.
- Calibration tests.
- Returned fuel.
- Partial deliveries.
- Delivery during active dispensing.
- Short deliveries.
- Physical inventory reconciliation.
- Cumulative stock variance.

### Security tests

- Cross-tenant access is rejected.
- Unauthorized station access is rejected.
- Unauthorized financial posting is rejected.
- Managers cannot approve their own restricted transactions.
- Private evidence cannot be accessed without authorization.
- Expired invitations cannot be reused.
- AI agents cannot execute unauthorized actions.

### Offline tests

- Duplicate synchronization events.
- Interrupted uploads.
- Conflicting updates.
- Invalid local records.
- Reconnection after extended downtime.
- Accurate pending synchronization indicators.

### AI tests

- AI cannot invent financial figures.
- AI answers cite supporting business records.
- Missing information is acknowledged.
- Unauthorized actions are rejected.
- Duplicate reminders are prevented.
- Prompt injection does not bypass permissions.
- Estimated savings are distinguished from verified recoveries.

### Interface tests

- All implemented navigation routes work.
- Forms validate required information.
- Tables support appropriate sorting and filtering.
- Loading and error states work.
- Desktop and mobile layouts are usable.
- Accessibility and keyboard navigation work.
- Empty states provide useful next actions.

Financial acceptance tests must use independently calculated expected results.

---

## 39. Implementation roadmap

Implement the project in the following sequence.

### Phase 1 — Foundation and design system

- Architecture documentation.
- Database foundation.
- Authentication.
- Organization onboarding.
- Legal entities.
- Multi-station configuration.
- Roles and permissions.
- Row Level Security.
- Golden yellow, black and white design system.
- Application shell.
- Executive dashboard.
- Platform administration foundation.
- Demo organization.

### Phase 2 — Fuel operations

- Products.
- Tanks.
- Pumps.
- Nozzles.
- Shift opening and closing.
- Meter readings.
- Tank readings.
- Daily operational reports.
- Sales summaries.
- Stock movements.
- Reconciliation engine.
- Manager mobile interface.

### Phase 3 — Accounting and financial control

- Chart of accounts.
- Journal architecture.
- Automated posting rules.
- Inventory costing.
- General ledger.
- Expenses.
- Accounts receivable.
- Accounts payable.
- Cash and banking.
- Financial statements.
- Financial period controls.

Design the ledger architecture in Phase 1 even though full financial functionality is implemented in Phase 3.

### Phase 4 — Procurement and corporate accounts

- Suppliers.
- Purchase requests.
- Purchase orders.
- Fuel deliveries.
- Goods receipt.
- Supplier invoices.
- Corporate customers.
- Vehicle and driver management.
- Credit controls.
- Fuel authorizations.
- Corporate customer portal.

### Phase 5 — AI Intelligence

- AI service architecture.
- AI CFO.
- AI Auditor.
- Smart Scan.
- Ask GoFuel.
- Investigation Centre.
- Manager follow-ups.
- Executive briefings.
- AI action approvals.

### Phase 6 — GaaS and forecasting

- Goal Centre.
- Goal monitoring.
- Automated workflows.
- Inventory forecasting.
- Cash flow forecasting.
- Receivables monitoring.
- Financial impact tracking.
- Managed assurance workflows.

### Phase 7 — People, assets and compliance

- Human resources.
- Payroll.
- Assets.
- Maintenance.
- Budgets.
- Regulatory compliance.
- Licence management.
- Advanced reports.

### Phase 8 — Integrations and offline functionality

- Production-grade offline synchronization.
- Payment provider adapters.
- WhatsApp.
- Bank imports and authorized integrations.
- Fiscal integration adapters.
- Hardware connectivity.

Design offline-compatible identifiers and synchronization principles from the beginning.

### Phase 9 — Commercial launch readiness

- Subscription management.
- Billing.
- Customer onboarding.
- Migration tools.
- Support operations.
- Security audit.
- Accounting validation.
- Performance testing.
- Backup and restoration testing.
- Pilot deployment.
- Production deployment procedures.

---

## 40. Final product standards

The completed GoFuel AI application must feel like one unified, exceptionally professional product.

It must not look like a collection of disconnected AI-generated pages.

Every module must use the same design system.

Every financial transaction must connect to its source.

Every station must connect to the organization.

Every operational report must be traceable.

Every AI recommendation must be based on authorized information.

Every automated action must be logged.

Every critical financial decision must respect approval policies.

Build GoFuel AI as a commercially scalable platform capable of serving African petrol station businesses while meeting appropriate international software engineering, financial integrity and cybersecurity standards.

## First execution instruction

Begin in planning mode.

Produce the complete architecture, database relationship plan, screen inventory, security model, financial architecture and phased implementation roadmap.

Identify assumptions and dependencies before generating production functionality.

Once the architecture has been reviewed and approved, implement Phase 1 completely.

Do not proceed automatically into later phases until the preceding phase passes its acceptance criteria and its implementation status has been documented.

The ultimate goal is to create one of Africa's most reliable, intelligent and user-friendly petroleum retail management platforms.

**GOFUEL AI — Every litre. Every shilling. Every station.**