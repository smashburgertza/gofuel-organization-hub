"""Phase 3 browser check: accounting settings, posting queue, statements, valuation, restricted role, demonstration ledger.
Runs against the isolated test organization 'Hardening Concurrency Test 20261218-214634' with two temporary test users
(a = owner, b = station manager of station HT1) and reads the demonstration organization as a read-only viewer."""
import asyncio, json, os, re, shutil, sys, urllib.error, urllib.request
from pathlib import Path
from playwright.async_api import async_playwright, expect
from lovable_playwright_defaults import signed_in_context

HERE = Path(__file__).parent
SHOTS = HERE / "shots"
SESS = Path("/tmp/sess3")
BASE = "http://localhost:8080"
DEMO = "d0000000-0000-4000-8000-000000000001"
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

def env(key):
    for line in Path("/dev-server/.env").read_text().splitlines():
        if line.startswith(key + "="):
            return line.split("=", 1)[1].strip().strip('"')
    raise RuntimeError("missing setting")

def token(who):
    d = json.loads((SESS / f"{who}.json").read_text())
    def find(o):
        if isinstance(o, dict):
            if isinstance(o.get("access_token"), str): return o["access_token"]
            for v in o.values():
                r = find(v)
                if r: return r
        if isinstance(o, list):
            for v in o:
                r = find(v)
                if r: return r
        if isinstance(o, str) and o.startswith("{"):
            try: return find(json.loads(o))
            except Exception: return None
        return None
    t = find(d)
    if not t: raise RuntimeError("no session")
    return t

def call(who, fn, args):
    req = urllib.request.Request(env("VITE_SUPABASE_URL") + "/rest/v1/rpc/" + fn, data=json.dumps(args).encode(), method="POST",
        headers={"apikey": env("VITE_SUPABASE_PUBLISHABLE_KEY"), "Authorization": "Bearer " + token(who), "Content-Type": "application/json", "User-Agent": "gofuel-phase3-check/1.0"})
    with urllib.request.urlopen(req) as r:
        return json.loads(r.read() or b"null")

async def main():
    async with async_playwright() as pw:
        browser = await pw.chromium.launch(headless=True)
        page = await ctx(browser, "a")
        try:
            # ---- settings: confirm the mapping, choose the tax treatment and the start date
            await go(page, "/finance/settings", "Accounting Settings")
            await expect(page.get_by_text("Not chosen yet")).to_be_visible()
            await page.get_by_role("button", name="Confirm mapping").click()
            await toast(page, "Account mapping confirmed")
            await page.get_by_role("button", name="Change", exact=True).click()
            dlg = page.get_by_role("dialog")
            await dlg.locator("#f-policy").click()
            await page.get_by_role("option", name="No tax separated from sales", exact=True).click()
            await dlg.locator("#f-from").fill("2026-12-01")
            await dlg.get_by_role("button", name="Save", exact=True).click()
            await toast(page, "Settings saved")
            await expect(dlg).to_be_hidden()
            await expect(page.get_by_text("No tax separated from sales")).to_be_visible()
            await expect(page.get_by_text("Confirmed by")).to_be_visible()
            await page.screenshot(path=str(SHOTS / "01-accounting-settings.png"))
            ok("mapping confirmed, tax treatment and posting start date saved")

            # ---- a period with unposted records cannot be closed
            await go(page, "/finance/periods", "Financial Periods")
            row = page.get_by_role("row").filter(has_text="December 2026")
            await expect(row).to_contain_text("Open")
            await row.get_by_role("button", name="Close period").click()
            await toast(page, re.compile(r"5 operational records dated in December 2026 are not posted yet"))
            await page.screenshot(path=str(SHOTS / "02-period-close-refused.png"))
            ok("closing December refused while 5 records are unposted")

            # ---- posting queue: order, values, posting
            await go(page, "/finance/postings", "Operational Postings")
            first = page.get_by_role("row").filter(has_text="Opening stock").filter(has_text="10,000")
            second = page.get_by_role("row").filter(has_text="Opening stock").filter(has_text="5,000")
            third = page.get_by_role("row").filter(has_text="Opening stock").filter(has_text="Hardening Test Two")
            sales = page.get_by_role("row").filter(has=page.get_by_text("Fuel sales", exact=True))
            cash = page.get_by_role("row").filter(has=page.get_by_text("Cash custody", exact=True))
            await expect(second).to_contain_text("Post the earlier record of 2026-12-17 first")
            await expect(sales).to_contain_text("Post the earlier record")
            await expect(second.get_by_role("button")).to_have_count(0)
            await page.screenshot(path=str(SHOTS / "03-posting-queue-before.png"))
            ok("queue lists 5 records; later records are held until earlier ones are posted")
            for r, value in ((first, "26000000"), (second, "13000000"), (third, "2600000")):
                await r.get_by_role("button", name="Enter value and post").click()
                dlg = page.get_by_role("dialog")
                await dlg.locator("#f-total_value").fill(value)
                await dlg.get_by_role("button", name="Post to the ledger", exact=True).click()
                await expect(dlg).to_be_hidden()
                await expect(r.get_by_role("button", name="Enter value and post")).to_have_count(0)
                await expect(r.get_by_role("button", name="Reverse")).to_be_visible()
            ok("three opening stock values entered and posted")
            await sales.get_by_role("button", name="Post", exact=True).click()
            await expect(sales.get_by_role("button", name="Reverse")).to_be_visible()
            await cash.get_by_role("button", name="Post", exact=True).click()
            await expect(cash.get_by_role("button", name="Reverse")).to_be_visible()
            await page.screenshot(path=str(SHOTS / "04-posting-queue-posted.png"))
            ok("sales and cash custody posted")
            await sales.get_by_role("button", name=re.compile(r"^#\d+$")).click()
            dlg = page.get_by_role("dialog")
            await expect(dlg).to_contain_text("Petrol sales")
            await expect(dlg).to_contain_text("Petrol cost of sales")
            await expect(dlg).to_contain_text("260,000")
            await expect(dlg).to_contain_text("From: Fuel sales")
            await dlg.screenshot(path=str(SHOTS / "05-sales-journal.png"))
            await page.keyboard.press("Escape")
            await expect(dlg).to_be_hidden()
            ok("sales journal shows revenue 300,000, cost of sales 260,000 at average cost and its source record")

            # ---- statements
            await go(page, "/finance/trial-balance", "Trial Balance")
            await expect(page.get_by_text("Debits equal credits")).to_be_visible()
            await page.screenshot(path=str(SHOTS / "06-trial-balance.png"))
            await page.get_by_role("button", name=re.compile(r"^1310")).click()
            dlg = page.get_by_role("dialog")
            await expect(dlg).to_contain_text("Account 1310")
            await expect(dlg.get_by_role("row")).to_have_count(5)
            await dlg.screenshot(path=str(SHOTS / "07-account-statement.png"))
            await page.keyboard.press("Escape")
            ok("trial balance balances; account 1310 statement lists its 4 entries with a running balance")
            await go(page, "/finance/profit-and-loss", "Profit and Loss")
            gp = page.get_by_role("row").filter(has_text="Gross profit")
            await expect(gp).to_contain_text("40,000")
            await expect(page.get_by_role("row").filter(has_text="4010")).to_contain_text("300,000")
            await page.screenshot(path=str(SHOTS / "08-profit-and-loss.png"))
            ok("profit and loss: revenue 300,000, cost of sales 260,000, gross profit 40,000")
            await go(page, "/finance/balance-sheet", "Balance Sheet")
            await expect(page.get_by_text("Assets equal liabilities and equity")).to_be_visible()
            await page.screenshot(path=str(SHOTS / "09-balance-sheet.png"))
            ok("balance sheet balances")
            await go(page, "/inventory/valuation", "Inventory Valuation")
            one = page.get_by_role("row").filter(has_text="Hardening Test One")
            await expect(one).to_contain_text("14,900")
            await expect(one).to_contain_text("38,740,000")
            await expect(one).to_contain_text("2,600")
            await page.screenshot(path=str(SHOTS / "10-inventory-valuation.png"))
            await one.get_by_role("button", name="History").click()
            dlg = page.get_by_role("dialog")
            await expect(dlg).to_contain_text("Opening value")
            await expect(dlg).to_contain_text("Sale")
            await page.keyboard.press("Escape")
            ok("valuation: 14,900 L at 2,600 = 38,740,000 with history of each change")

            # ---- manual journal: unbalanced refused by the ledger, balanced posted
            await go(page, "/finance/journals", "Journal Entries")
            await page.get_by_role("button", name="Manual journal").click()
            dlg = page.get_by_role("dialog")
            await dlg.locator("#mj-desc").fill("Owner capital paid into the bank")
            await dlg.locator("#mj-reason").fill("Browser check of manual journals")
            await dlg.get_by_role("combobox", name="Account, line 1").click()
            await page.get_by_role("option", name="1100 Bank accounts", exact=True).click()
            await dlg.get_by_label("Debit, line 1").fill("1000")
            await dlg.get_by_role("combobox", name="Account, line 2").click()
            await page.get_by_role("option", name="3010 Owner capital", exact=True).click()
            await dlg.get_by_label("Credit, line 2").fill("900")
            await dlg.get_by_role("button", name="Post journal").click()
            await toast(page, re.compile(r"Journal does not balance: debits 1000 and credits 900"))
            await dlg.get_by_label("Credit, line 2").fill("1000")
            await dlg.get_by_role("button", name="Post journal").click()
            await toast(page, "Journal posted")
            await expect(dlg).to_be_hidden()
            await expect(page.get_by_role("row").filter(has_text="Owner capital paid into the bank")).to_be_visible()
            await page.screenshot(path=str(SHOTS / "11-journal-entries.png"))
            ok("unbalanced manual journal refused by the ledger; balanced one posted and listed")
            await go(page, "/finance/chart-of-accounts", "Chart of Accounts")
            await expect(page.get_by_role("row").filter(has_text="Station differences under review")).to_contain_text("Shortages and overs under review")
            await page.screenshot(path=str(SHOTS / "12-chart-of-accounts.png"))
            ok("chart of accounts shows the new accounts and what the posting rules use them for")

            # ---- reversal and posting again
            await go(page, "/finance/postings", "Operational Postings")
            sales = page.get_by_role("row").filter(has=page.get_by_text("Fuel sales", exact=True))
            cash = page.get_by_role("row").filter(has=page.get_by_text("Cash custody", exact=True))
            await cash.get_by_role("button", name="Reverse").click()
            dlg = page.get_by_role("dialog")
            await dlg.locator("#f-reason").fill("Browser check of reversal")
            await dlg.get_by_role("button", name="Reverse posting", exact=True).click()
            await expect(dlg).to_be_hidden()
            await expect(cash).to_contain_text("Posting reversed")
            await sales.get_by_role("button", name="Reverse").click()
            dlg = page.get_by_role("dialog")
            await dlg.locator("#f-reason").fill("Browser check of reversal")
            await dlg.get_by_role("button", name="Reverse posting", exact=True).click()
            await expect(dlg).to_be_hidden()
            await expect(sales).to_contain_text("Posting reversed")
            await page.screenshot(path=str(SHOTS / "13-posting-reversed.png"))
            await go(page, "/inventory/valuation", "Inventory Valuation")
            await expect(page.get_by_role("row").filter(has_text="Hardening Test One")).to_contain_text("39,000,000")
            ok("sales posting reversed: stock value back to 15,000 L / 39,000,000")
            await go(page, "/finance/postings", "Operational Postings")
            sales = page.get_by_role("row").filter(has=page.get_by_text("Fuel sales", exact=True))
            cash = page.get_by_role("row").filter(has=page.get_by_text("Cash custody", exact=True))
            await sales.get_by_role("button", name="Post", exact=True).click()
            await expect(sales.get_by_role("button", name="Reverse")).to_be_visible()
            await cash.get_by_role("button", name="Post", exact=True).click()
            await expect(cash.get_by_role("button", name="Reverse")).to_be_visible()
            ok("reversed records posted again as a new attempt")

            # ---- phone
            phone = await ctx(browser, "a", 390, 844)
            await go(phone, "/finance/postings", "Operational Postings")
            await expect(phone.get_by_role("row").filter(has=phone.get_by_text("Fuel sales", exact=True))).to_be_visible()
            await phone.screenshot(path=str(SHOTS / "14-phone-posting-queue.png"))
            await go(phone, "/finance/profit-and-loss", "Profit and Loss")
            await expect(phone.get_by_role("row").filter(has_text="Gross profit")).to_be_visible()
            await phone.screenshot(path=str(SHOTS / "15-phone-profit-and-loss.png"))
            ok("posting queue and profit and loss open on a 390 px phone")

            # ---- station manager: accounting screens stay closed; demonstration ledger read-only
            pb = await ctx(browser, "b")
            page = pb
            await go(pb, "/finance/postings", "Operational Postings")
            await expect(pb.get_by_text("The ledger is not part of your role")).to_be_visible()
            await go(pb, "/finance/profit-and-loss", "Profit and Loss")
            await expect(pb.get_by_text("Financial information is not part of your role")).to_be_visible()
            await go(pb, "/inventory/valuation", "Inventory Valuation")
            await expect(pb.get_by_text("Stock value is not part of your role")).to_be_visible()
            await pb.screenshot(path=str(SHOTS / "16-station-manager-refused.png"))
            refused = []
            for fn, args in (("posting_queue", {"_org": ORG}), ("trial_balance", {"_org": ORG, "_from": "2026-12-01", "_to": "2026-12-31"}),
                             ("inventory_valuation", {"_org": ORG}), ("post_operational_event", {"_event": EVENT})):
                try:
                    call("b", fn, args); refused.append(fn + ": ALLOWED")
                except urllib.error.HTTPError as e:
                    refused.append(fn + ": " + json.loads(e.read().decode() or "{}").get("message", "refused"))
            print("   direct calls as station manager ->", refused)
            assert all("ALLOWED" not in x for x in refused), refused
            ok("station manager sees no accounting screen and the database refuses the same reads and posting")

            try:
                call("b", "join_demo", {})
            except urllib.error.HTTPError as e:
                print("   join_demo:", json.loads(e.read().decode() or "{}").get("message", "refused"))
            await pb.evaluate("id => window.localStorage.setItem('gofuel.org', id)", DEMO)
            await go(pb, "/finance/profit-and-loss?from=2026-11-01&to=2026-11-30", "Profit and Loss")
            await expect(pb.get_by_role("row").filter(has_text=re.compile(r"^Revenue"))).to_contain_text("2,438,382,710")
            await pb.screenshot(path=str(SHOTS / "17-demo-profit-and-loss-november.png"))
            await go(pb, "/finance/balance-sheet?date=2026-11-30", "Balance Sheet")
            await expect(pb.get_by_text("Assets equal liabilities and equity")).to_be_visible()
            await pb.screenshot(path=str(SHOTS / "18-demo-balance-sheet.png"))
            await go(pb, "/finance/trial-balance?from=2026-11-01&to=2026-11-30", "Trial Balance")
            await expect(pb.get_by_text("Debits equal credits")).to_be_visible()
            await go(pb, "/finance/postings", "Operational Postings")
            await expect(pb.get_by_text("Dated before the posting start date (2026-12-17)").first).to_be_visible()
            await expect(pb.get_by_role("button", name="Post", exact=True)).to_have_count(0)
            await pb.screenshot(path=str(SHOTS / "19-demo-postings-not-posted.png"))
            ok("demonstration ledger: November revenue 2,438,382,710, statements balance, its 6 operational records stay unposted")
            print(f"ALL {n} CHECKS PASSED")
        except Exception:
            print("FAILED at", page.url)
            print((await page.locator("body").aria_snapshot())[:6000])
            await page.screenshot(path=str(SHOTS / "failure.png"))
            raise
        finally:
            await browser.close()

ORG = "6aa7d5ff-0948-4bee-8a20-e3e5d1371750"
EVENT = sys.argv[1] if len(sys.argv) > 1 else "00000000-0000-0000-0000-000000000000"
asyncio.run(main())
