"""Phase 3 stage 2 browser check: bank accounts, movements of money with approval by a second person, bank statement import
and matching, expenses, supplier invoice and approved payment, cash flow, tax codes, closing checklist, combined statements,
approval rules and phone layouts. Runs in the isolated test organization 'Hardening Concurrency Test 20261218-214634' with two
temporary test users (a = owner, b = finance manager of its legal entity)."""
import asyncio, os, re, shutil
from datetime import datetime, timedelta, timezone
from pathlib import Path
from playwright.async_api import async_playwright, expect
from lovable_playwright_defaults import signed_in_context

HERE = Path(__file__).parent
SHOTS = HERE / "shots"; SHOTS.mkdir(exist_ok=True)
SESS = Path("/tmp/sess4")
BASE = "http://localhost:8080"
TODAY = (datetime.now(timezone.utc) + timedelta(hours=3)).strftime("%Y-%m-%d")
expect.set_options(timeout=20_000)
n = 0

def ok(msg):
    global n
    n += 1
    print(f"check {n} ok: {msg}")

async def ctx(browser, who, width=1280, height=1800):
    shutil.copyfile(SESS / f"{who}.json", os.path.expanduser("~/.cache/lovable-auth/session.json"))
    c = await signed_in_context(browser, viewport={"width": width, "height": height})
    p = await c.new_page()
    p.on("pageerror", lambda e: print(f"PAGEERROR[{who}]:", str(e)[:300]))
    return p

async def go(page, path, heading):
    await page.goto(BASE + path, wait_until="domcontentloaded")
    await expect(page.get_by_role("heading", name=heading, exact=True, level=1)).to_be_visible()

async def toast(page, text):
    await expect(page.get_by_text(text).first).to_be_visible()

async def choose(page, dlg, field, option):
    await dlg.locator(f"#f-{field}").click()
    await page.get_by_role("option", name=option).click()

async def main():
    async with async_playwright() as pw:
        browser = await pw.chromium.launch(headless=True)
        a = await ctx(browser, "a")
        b = await ctx(browser, "b")
        page = a
        try:
            # ---- nothing posts until the new accounts are confirmed
            await go(a, "/cash/transfers", "Cash Transfers")
            await expect(a.get_by_text("Nothing can be posted for this legal entity yet")).to_be_visible()
            await go(a, "/finance/settings", "Accounting Settings")
            await expect(a.get_by_text("Supplier debts")).to_be_visible()
            await a.get_by_role("button", name="Confirm mapping").click()
            await toast(a, "Account mapping confirmed")
            ok("new posting accounts listed; mapping confirmed again by the owner")

            # ---- bank account and petty cash box
            await go(a, "/cash/accounts", "Bank Accounts")
            await a.get_by_role("button", name="Add account").click()
            dlg = a.get_by_role("dialog")
            await dlg.locator("#f-name").fill("CRDB Test Main")
            await dlg.locator("#f-bank_name").fill("CRDB")
            await dlg.locator("#f-account_number").fill("0150-TEST")
            await dlg.get_by_role("button", name="Save", exact=True).click()
            await toast(a, "Account saved")
            await expect(a.get_by_role("row").filter(has_text="CRDB Test Main")).to_contain_text("Ledger account 1101")
            await a.get_by_role("button", name="Add account").click()
            dlg = a.get_by_role("dialog")
            await choose(a, dlg, "kind", "Petty cash box")
            await dlg.locator("#f-name").fill("Office petty cash")
            await dlg.get_by_role("button", name="Save", exact=True).click()
            await expect(a.get_by_role("row").filter(has_text="Office petty cash")).to_contain_text("Ledger account 1021")
            await a.screenshot(path=str(SHOTS / "01-bank-accounts.png"))
            ok("bank account and petty cash box added, each with its own ledger account")

            # ---- a deposit recorded by one person, approved by another
            await go(a, "/cash/transfers", "Cash Transfers")
            await a.get_by_role("button", name="Record movement").click()
            dlg = a.get_by_role("dialog")
            await expect(dlg.locator("#f-date")).to_have_value(TODAY)
            await dlg.locator("#f-amount").fill("200000")
            await choose(a, dlg, "from", "Cash held at the station")
            await choose(a, dlg, "to", "CRDB Test Main")
            await choose(a, dlg, "station", "Hardening Test One")
            await dlg.locator("#f-reference").fill("DEP-77")
            await dlg.get_by_role("button", name="Record", exact=True).click()
            await toast(a, "Movement recorded. It waits for another person's approval")
            row = a.get_by_role("row").filter(has_text="DEP-77")
            await expect(row).to_contain_text("Waiting for approval")
            await expect(row).to_contain_text("you recorded this, so another person must approve it")
            await expect(row.get_by_role("button", name="Approve")).to_have_count(0)
            await a.screenshot(path=str(SHOTS / "02-transfer-waiting.png"))
            ok("deposit recorded; the person who recorded it is offered no approval")

            page = b
            await go(b, "/cash/transfers", "Cash Transfers")
            row = b.get_by_role("row").filter(has_text="DEP-77")
            await row.get_by_role("button", name="Approve").click()
            await toast(b, "Decision recorded")
            await expect(row).to_contain_text("Posted")
            await row.get_by_role("button", name=re.compile(r"^Journal #\d+$")).click()
            dlg = b.get_by_role("dialog")
            await expect(dlg).to_contain_text("CRDB Test Main")
            await expect(dlg).to_contain_text("Cash at station")
            await expect(dlg).to_contain_text("200,000")
            await dlg.screenshot(path=str(SHOTS / "03-deposit-journal.png"))
            await b.keyboard.press("Escape")
            ok("second person approved; the deposit journal debits the bank and credits station cash by 200,000")

            await go(b, "/cash", "Cash Overview")
            await expect(b.get_by_role("row").filter(has_text="CRDB Test Main")).to_contain_text("200,000")
            await expect(b.get_by_role("row").filter(has_text="Hardening Test One")).to_contain_text("100,000")
            await b.screenshot(path=str(SHOTS / "04-cash-overview.png"))
            ok("cash overview: bank 200,000, station cash down from 300,000 to 100,000")

            # ---- bank statement: import, repeat import, match
            csv = HERE / "statement.csv"
            csv.write_text(f"date,description,reference,amount\n{TODAY},Cash deposit HT1,DEP-77,200000\n{TODAY},Bank charges,,-1500\n")
            await go(b, "/cash/reconciliation", "Bank Reconciliation")
            await expect(b.get_by_text("No statement imported for this account.")).to_be_visible()
            await b.get_by_label("Statement file").set_input_files(str(csv))
            await toast(b, "2 lines imported, 0 already loaded and skipped")
            srow = b.get_by_role("row").filter(has_text="Cash deposit HT1")
            await expect(srow).to_be_visible()
            await b.get_by_label("Statement file").set_input_files(str(csv))
            await toast(b, "0 lines imported, 2 already loaded and skipped")
            await srow.get_by_role("button", name="Choose").click()
            await b.get_by_role("checkbox").first.check()
            await b.get_by_role("button", name="Match 1 line").click()
            await toast(b, "Matched")
            await expect(srow).to_contain_text(re.compile(r"Matched #\d+"))
            await expect(b.get_by_text("Every ledger line of this account is matched.")).to_be_visible()
            stat = b.locator("div.rounded-xl").filter(has_text="Balance the bank should show")
            await expect(stat.first).to_contain_text("198,500")
            await b.screenshot(path=str(SHOTS / "05-bank-reconciliation.png"))
            ok("statement imported once, repeat import skipped, deposit matched; the bank should show 198,500")

            # ---- expense: category, record, send, approve by another person
            await go(b, "/expenses/setup", "Expense Categories")
            await b.get_by_role("button", name="Add category").click()
            dlg = b.get_by_role("dialog")
            await dlg.locator("#f-name").fill("Electricity")
            await choose(b, dlg, "account", "6040 Electricity")
            await dlg.get_by_role("button", name="Save", exact=True).click()
            await toast(b, "Category saved")
            page = a
            await go(a, "/expenses/requests", "Expense Requests")
            await a.get_by_role("button", name="Record expense").click()
            dlg = a.get_by_role("dialog")
            await choose(a, dlg, "category", "Electricity")
            await dlg.locator("#f-amount").fill("50000")
            await dlg.locator("#f-payee").fill("TANESCO")
            await dlg.locator("#f-description").fill("Power bill")
            await dlg.get_by_role("button", name="Save draft", exact=True).click()
            await toast(a, "Saved as a draft")
            row = a.get_by_role("row").filter(has_text="TANESCO")
            await expect(row).to_contain_text("Draft")
            await row.get_by_role("button", name="Send for approval").click()
            await a.get_by_role("dialog").get_by_role("button", name="Send", exact=True).click()
            await toast(a, "Sent for approval")
            await expect(row).to_contain_text("Waiting for approval")
            await expect(row.get_by_role("button", name="Approve")).to_have_count(0)
            ok("expense recorded as a draft and sent; its author is offered no approval")
            page = b
            await go(b, "/finance/approvals", "Pending Approvals")
            row = b.get_by_role("row").filter(has_text="TANESCO")
            await expect(row).to_contain_text("50,000")
            await b.screenshot(path=str(SHOTS / "06-pending-approvals.png"))
            await row.get_by_role("button", name="Approve").click()
            await toast(b, "Decision recorded")
            await expect(b.get_by_text("Nothing is waiting for a decision.")).to_be_visible()
            await go(b, "/expenses/requests", "Expense Requests")
            row = b.get_by_role("row").filter(has_text="TANESCO")
            await expect(row).to_contain_text("Posted")
            await expect(row).to_contain_text(re.compile(r"Journal #\d+"))
            await b.screenshot(path=str(SHOTS / "07-expense-posted.png"))
            await go(b, "/expenses", "Expense Dashboard")
            await expect(b.locator("div.rounded-xl").filter(has_text="Posted expenses").first).to_contain_text("50,000")
            await expect(b.get_by_role("row").filter(has_text="Electricity")).to_contain_text("100.0%")
            await b.screenshot(path=str(SHOTS / "08-expense-dashboard.png"))
            ok("expense approved from Pending Approvals, posted, and shown on the dashboard as 50,000 in Electricity")

            # ---- supplier: invoice, payment that waits, approval by the other person, aging
            await go(b, "/finance/payables", "Accounts Payable")
            await b.get_by_role("button", name="Add supplier").click()
            dlg = b.get_by_role("dialog")
            await dlg.locator("#f-name").fill("Dar Maintenance Test")
            await dlg.locator("#f-terms").fill("14")
            await dlg.get_by_role("button", name="Save", exact=True).click()
            await toast(b, "Saved")
            await b.get_by_role("row").filter(has_text="Dar Maintenance Test").get_by_role("button", name="Open").click()
            st = b.get_by_role("dialog").filter(has_text="Documents newest first")
            await st.get_by_role("button", name="Invoice", exact=True).click()
            dlg = b.get_by_role("dialog").filter(has_text="Posted to the ledger when you save")
            await dlg.locator("#f-number").fill("SI-9")
            await dlg.locator("#f-amount").fill("80000")
            await choose(b, dlg, "account", "6070 Maintenance")
            await dlg.locator("#f-description").fill("Pump repair")
            await dlg.get_by_role("button", name="Post", exact=True).click()
            await toast(b, "Posted to the ledger")
            await expect(st.get_by_role("row").filter(has_text="Invoice SI-9")).to_contain_text("80,000")
            await st.get_by_role("button", name="Payment to supplier").click()
            dlg = b.get_by_role("dialog").filter(has_text="Another person must approve this payment")
            await dlg.locator("#f-amount").fill("30000")
            await choose(b, dlg, "account", "CRDB Test Main")
            await choose(b, dlg, "invoice", re.compile(r"^SI-9"))
            await dlg.get_by_role("button", name="Record", exact=True).click()
            await toast(b, "Payment recorded. It waits for another person's approval")
            prow = st.get_by_role("row").filter(has_text="Payment from CRDB Test Main")
            await expect(prow).to_contain_text("Waiting for approval")
            await expect(prow.get_by_role("button", name="Approve")).to_have_count(0)
            ok("supplier invoice posted; the payment waits and its author is offered no approval")
            page = a
            await go(a, "/finance/payables", "Accounts Payable")
            await a.get_by_role("row").filter(has_text="Dar Maintenance Test").get_by_role("button", name="Open").click()
            st = a.get_by_role("dialog").filter(has_text="Documents newest first")
            prow = st.get_by_role("row").filter(has_text="Payment from CRDB Test Main")
            await prow.get_by_role("button", name="Approve").click()
            await toast(a, "Decision recorded")
            await expect(prow).to_contain_text("Posted")
            await expect(st.get_by_role("row").filter(has_text="Invoice SI-9")).to_contain_text("50,000")
            await st.screenshot(path=str(SHOTS / "09-supplier-statement.png"))
            await a.keyboard.press("Escape")
            await expect(a.get_by_role("row").filter(has_text="Dar Maintenance Test").first).to_contain_text("50,000")
            await expect(a.locator("div.rounded-xl").filter(has_text="In the ledger").first).to_contain_text("50,000")
            await a.screenshot(path=str(SHOTS / "10-payables-aging.png"))
            ok("payment approved by the other person; 50,000 stays open and equals the supplier debts account")
            await go(a, "/finance/receivables", "Accounts Receivable")
            await expect(a.get_by_text("No customer yet.")).to_be_visible()
            ok("accounts receivable opens with no customer")

            # ---- statements and settings
            page = b
            await go(b, "/finance/cash-flow", "Cash Flow Statement")
            await expect(b.get_by_text("Agrees with the cash and bank balances of the ledger")).to_be_visible()
            await expect(b.get_by_role("row").filter(has_text="Stock and suppliers")).to_contain_text("-30,000")
            await b.screenshot(path=str(SHOTS / "11-cash-flow.png"))
            ok("cash flow statement agrees with the ledger and shows the supplier payment")
            await go(b, "/finance/tax", "Tax Management")
            await b.get_by_role("button", name="Add tax code").click()
            dlg = b.get_by_role("dialog")
            await dlg.locator("#f-code").fill("vat18")
            await dlg.locator("#f-name").fill("Value added tax")
            await dlg.locator("#f-rate").fill("18")
            await dlg.get_by_role("button", name="Save", exact=True).click()
            await toast(b, "Tax code saved")
            await expect(b.get_by_role("row").filter(has_text="VAT18")).to_contain_text("18.0000%")
            await b.screenshot(path=str(SHOTS / "12-tax.png"))
            ok("tax code saved with the rate the business entered")
            await go(b, "/finance/closing", "Financial Closing")
            await expect(b.get_by_role("heading", name=re.compile(r"^Closing checklist: "))).to_be_visible()
            await expect(b.get_by_text("Bank accounts are reconciled")).to_be_visible()
            await expect(b.get_by_text("The trial balance balances")).to_be_visible()
            await expect(b.get_by_text("Year not ended")).to_be_visible()
            await expect(b.get_by_text("Shortages and overs under review").first).to_be_visible()
            await b.screenshot(path=str(SHOTS / "13-closing.png"))
            ok("closing checklist, year end and write-off panel shown")
            await go(b, "/finance/consolidation", "Consolidation")
            await expect(b.get_by_role("columnheader", name="Hardening Test Ltd")).to_be_visible()
            await expect(b.get_by_role("columnheader", name="Total")).to_be_visible()
            await b.screenshot(path=str(SHOTS / "14-consolidation.png"))
            ok("combined statements list the legal entity and the total")
            await go(b, "/finance/approvals", "Pending Approvals")
            rule = b.get_by_role("row").filter(has_text="Expenses")
            await rule.get_by_role("button", name="Change").click()
            dlg = b.get_by_role("dialog")
            await dlg.locator("#f-amount").fill("100000")
            await dlg.get_by_role("button", name="Save", exact=True).click()
            await toast(b, "Approval rule saved")
            await expect(rule).to_contain_text("two from that amount")
            await b.screenshot(path=str(SHOTS / "15-approval-rules.png"))
            ok("approval rule: a second approval for expenses from 100,000")

            # ---- phone layout
            m = await ctx(browser, "b", 390, 844)
            page = m
            await go(m, "/cash", "Cash Overview")
            await expect(m.get_by_text("CRDB Test Main").first).to_be_visible()
            await m.screenshot(path=str(SHOTS / "16-phone-cash.png"))
            await go(m, "/expenses/requests", "Expense Requests")
            await expect(m.get_by_text("TANESCO").first).to_be_visible()
            await m.screenshot(path=str(SHOTS / "17-phone-expenses.png"))
            ok("cash overview and expense list open on a 390 px phone screen")
        except Exception:
            print("URL:", page.url)
            try: print((await page.locator("body").aria_snapshot())[:6000])
            except Exception as e: print("no snapshot:", e)
            await page.screenshot(path=str(HERE / "failure.png"))
            raise
        finally:
            await browser.close()
    print(f"ALL {n} CHECKS PASSED")

asyncio.run(main())
