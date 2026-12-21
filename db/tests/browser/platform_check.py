"""Super Admin on-screen check: organizations, stations, suspension, subscription, invoices and payments, support both ways,
people lookup, published prices, usage, system figures, team and audit log, and a phone layout.
Runs as one temporary test user who is given Super Admin access for the run and also accepts the owner invitation it creates."""
import asyncio, re, sys
from datetime import datetime, timedelta, timezone
from pathlib import Path
from playwright.async_api import async_playwright, expect
from lovable_playwright_defaults import signed_in_context

EMAIL = sys.argv[1]
RESUME = sys.argv[2] if len(sys.argv) > 2 else None
BASE = "http://localhost:8080"
SHOTS = Path(__file__).parent / "screenshots"; SHOTS.mkdir(parents=True, exist_ok=True)
NOW = datetime.now(timezone.utc) + timedelta(hours=3)
TODAY = NOW.strftime("%Y-%m-%d")
ORG = "ZZ Screen Check " + NOW.strftime("%m%d-%H%M%S")
expect.set_options(timeout=20_000)
n = 0

def ok(msg):
    global n
    n += 1
    print(f"check {n} ok: {msg}")

async def main():
    async with async_playwright() as pw:
        browser = await pw.chromium.launch(headless=True)
        context = await signed_in_context(browser, viewport={"width": 1280, "height": 1800})
        page = await context.new_page()
        page.on("pageerror", lambda e: print("PAGEERROR:", str(e)[:300]))
        page.on("console", lambda m: m.type == "error" and print("CONSOLE ERROR:", m.text[:300]))
        dlg = page.get_by_role("dialog")
        nav = page.get_by_role("navigation", name="Platform sections")

        async def tab(name):
            await nav.get_by_role("link", name=name, exact=True).click()

        async def toast(text):
            await expect(page.get_by_text(text).first).to_be_visible()

        async def pick(field, option):
            await dlg.locator(f"#f-{field}").click()
            await page.get_by_role("option", name=option, exact=True).click()

        try:
            await page.goto(BASE + "/platform", wait_until="domcontentloaded")
            await expect(page.get_by_role("heading", name="Platform administration", exact=True, level=1)).to_be_visible()
            await expect(page.get_by_text("Customer organizations", exact=True)).to_be_visible()
            await expect(page.get_by_text("Recurring revenue per month", exact=True)).to_be_visible()
            ok("Super Admin area opens with its figures")

            global ORG
            if RESUME:
                manage = page.get_by_role("button", name=re.compile("^Manage ZZ Screen Check "))
                await expect(manage).to_have_count(1)
                ORG = (await manage.get_attribute("aria-label")).removeprefix("Manage ")
                invite_path = RESUME
                await manage.click()
            else:
                await page.get_by_role("button", name="New organization", exact=True).click()
                await dlg.locator("#f-name").fill(ORG)
                await dlg.locator("#f-entity").fill(ORG + " Ltd")
                await dlg.locator("#f-station_limit").fill("2")
                await dlg.locator("#f-owner_email").fill(EMAIL)
                await dlg.get_by_role("button", name="Create organization", exact=True).click()
                await toast("Organization created")
                link = page.get_by_role("textbox", name="Invitation link")
                await expect(link).to_have_value(re.compile(r"/invite/[0-9a-f]{64}$"))
                invite_path = "/invite/" + (await link.input_value()).rsplit("/", 1)[1]
                await page.screenshot(path=str(SHOTS / "1_invite_link.png"))
                await page.keyboard.press("Escape")
                await expect(dlg).to_be_hidden()
            panel = page.locator("section").filter(has=page.get_by_role("heading", name=ORG, exact=True))
            await expect(panel.get_by_text("Invitations waiting (1)")).to_be_visible()
            await expect(panel.get_by_text("limit 2 stations")).to_be_visible()
            ok("organization created with owner invitation link, trial plan and station limit")

            await panel.get_by_role("button", name="Add station", exact=True).click()
            await dlg.locator("#f-code").fill("zz1")
            await dlg.locator("#f-name").fill("Screen Check Station")
            await dlg.locator("#f-region").fill("Dar es Salaam")
            await dlg.get_by_role("button", name="Add station", exact=True).click()
            await toast("Station added")
            await expect(panel.get_by_text("Stations (1)")).to_be_visible()
            await expect(panel.get_by_text("ZZ1", exact=True)).to_be_visible()
            ok("station added to the organization")

            await panel.get_by_role("button", name="Suspend", exact=True).click()
            await dlg.locator("#f-reason").fill("On-screen check")
            await dlg.get_by_role("button", name="Suspend", exact=True).click()
            await toast("Organization suspended")
            await expect(panel.get_by_text("Suspended: On-screen check")).to_be_visible()
            await page.screenshot(path=str(SHOTS / "2_suspended.png"))
            await panel.get_by_role("button", name="Reactivate", exact=True).click()
            await toast("Organization reactivated")
            await expect(panel.get_by_role("button", name="Suspend", exact=True)).to_be_visible()
            ok("organization suspended with a reason and reactivated")

            await panel.get_by_role("button", name="Change plan or subscription", exact=True).click()
            await pick("status", "Active")
            await dlg.get_by_role("button", name="Save", exact=True).click()
            await toast("Subscription updated")
            await expect(panel.get_by_text(re.compile(r"GoFuel Core · Active"))).to_be_visible()
            ok("subscription changed to active")

            await tab("Billing")
            await page.get_by_role("combobox", name="Organization to invoice").click()
            await page.get_by_role("option", name=ORG, exact=True).click()
            await page.get_by_role("button", name="New invoice", exact=True).click()
            await expect(dlg.locator("#f-station_count")).to_have_value("1")
            await expect(dlg.locator("#f-unit_price")).to_have_value("50000.00")
            await dlg.locator("#f-period_start").fill("2027-01-01")
            await dlg.locator("#f-period_end").fill("2027-01-31")
            await dlg.locator("#f-due_date").fill("2027-01-10")
            await dlg.get_by_role("button", name="Issue invoice", exact=True).click()
            await toast("Invoice issued")
            row = page.get_by_role("row").filter(has_text=ORG)
            await expect(row).to_contain_text("TZS 50,000")
            await expect(row).to_contain_text("Issued")
            ok("invoice issued: stations and plan price filled in, amount 50,000")
            await row.get_by_role("button", name=re.compile("^Record payment")).click()
            await expect(dlg.locator("#f-amount")).to_have_value("50000.00")
            await dlg.locator("#f-amount").fill("20000")
            await dlg.locator("#f-reference").fill("ZZ-CHECK-1")
            await dlg.get_by_role("button", name="Record payment", exact=True).click()
            await toast("Payment recorded")
            await expect(row).to_contain_text("TZS 30,000")
            await expect(row).to_contain_text("ZZ-CHECK-1")
            await expect(row.get_by_role("button", name=re.compile("^Cancel"))).to_have_count(0)
            await page.screenshot(path=str(SHOTS / "3_billing.png"))
            ok("part payment recorded: 30,000 still owed, invoice can no longer be cancelled")

            await page.goto(BASE + invite_path, wait_until="domcontentloaded")
            await expect(page.get_by_role("heading", name=f"Join {ORG}", exact=True)).to_be_visible()
            await page.get_by_role("button", name="Accept invitation", exact=True).click()
            await expect(page.get_by_role("button", name="Account menu")).to_be_visible()
            await page.get_by_role("button", name="Account menu").click()
            await expect(page.get_by_role("menuitem", name="Platform administration")).to_be_visible()
            await page.get_by_role("menuitem", name="Contact support").click()
            await dlg.get_by_label("Subject").fill("On-screen check request")
            await dlg.get_by_label("What do you need help with?").fill("Please ignore, this is a check.")
            await dlg.get_by_role("button", name="Send request", exact=True).click()
            await toast(re.compile(r"Request ST-\d+ sent"))
            await expect(dlg.get_by_text("On-screen check request")).to_be_visible()
            ok("invited owner joins, sees the Platform administration link, and sends a support request")

            await page.goto(BASE + "/platform?tab=support", wait_until="domcontentloaded")
            trow = page.get_by_role("row").filter(has_text="On-screen check request")
            await expect(trow).to_contain_text("sent from the app")
            await expect(trow).to_contain_text(ORG)
            await trow.get_by_role("button", name=re.compile("^Open ST-")).click()
            await dlg.get_by_label("Add a note").fill("Thanks, fixed.")
            await dlg.get_by_role("checkbox").click()
            await dlg.get_by_role("button", name="Add note", exact=True).click()
            await toast("Note added")
            await expect(dlg.get_by_text("shown to the customer")).to_be_visible()
            await dlg.locator("#t-status").click()
            await page.get_by_role("option", name="Resolved", exact=True).click()
            await dlg.get_by_role("button", name="Save and take it", exact=True).click()
            await toast("Request updated")
            await page.screenshot(path=str(SHOTS / "4_ticket.png"))
            await page.keyboard.press("Escape")
            await expect(trow).to_contain_text("Resolved")
            await expect(trow).to_contain_text(EMAIL)
            ok("request answered with a reply for the customer, resolved and taken")

            await page.get_by_label("Search people").fill(EMAIL.split("@")[0])
            await page.get_by_role("button", name="Search", exact=True).click()
            prow = page.get_by_role("row").filter(has_text="Organization Owner")
            await expect(prow).to_contain_text(EMAIL)
            await expect(prow).to_contain_text(ORG)
            await expect(prow).to_contain_text("Super Admin")
            ok("person found with organization, role and account state")

            await page.goto(BASE + "/dashboard", wait_until="domcontentloaded")
            await page.get_by_role("button", name="Account menu").click()
            await page.get_by_role("menuitem", name="Contact support").click()
            await expect(dlg.get_by_text("Thanks, fixed.")).to_be_visible()
            await expect(dlg.get_by_text("Resolved", exact=True)).to_be_visible()
            ok("customer sees the reply and the resolved status")

            await page.goto(BASE + "/platform?tab=compliance", wait_until="domcontentloaded")
            await expect(page.get_by_text("Not connected", exact=True).first).to_be_visible()
            await page.get_by_role("button", name="Add price", exact=True).click()
            await dlg.locator("#f-region").fill("ZZ Check Region")
            await dlg.locator("#f-price").fill("3100")
            await dlg.locator("#f-from").fill(TODAY)
            await dlg.locator("#f-source").fill("On-screen check notice")
            await dlg.get_by_role("button", name="Save price", exact=True).click()
            await toast("Price saved")
            crow = page.get_by_role("row").filter(has_text="ZZ Check Region")
            await expect(crow).to_contain_text("TZS 3,100")
            await expect(crow).to_contain_text("In force")
            await crow.get_by_role("button", name=re.compile("^Withdraw")).click()
            await dlg.locator("#f-reason").fill("On-screen check")
            await dlg.get_by_role("button", name="Withdraw", exact=True).click()
            await toast("Price withdrawn")
            await expect(crow).to_contain_text("Withdrawn")
            ok("published price added, shown in force, then withdrawn; connections shown as not connected")

            await tab("Usage")
            await expect(page.get_by_text("AI CFO, AI Auditor, Smart Scan and Ask GoFuel are not built yet")).to_be_visible()
            await expect(page.get_by_role("row").filter(has_text=ORG)).to_be_visible()
            await tab("System")
            await expect(page.get_by_text("Database size", exact=True)).to_be_visible()
            await expect(page.get_by_role("heading", name="Records waiting for accounting")).to_be_visible()
            await page.screenshot(path=str(SHOTS / "5_system.png"))
            ok("usage table and system figures load")

            await tab("Team")
            me = page.get_by_role("row").filter(has_text=EMAIL)
            await expect(me).to_contain_text("you")
            await expect(me.get_by_role("button")).to_have_count(0)
            await expect(page.get_by_role("row").filter(has_text="ag@gofuel.africa")).to_be_visible()
            await page.get_by_role("button", name="Add a person", exact=True).click()
            await dlg.locator("#f-email").fill("zz.screen.check@example.com")
            await dlg.get_by_role("button", name="Add to the team", exact=True).click()
            await toast("Added to the team")
            other = page.get_by_role("row").filter(has_text="zz.screen.check@example.com")
            await expect(other).to_contain_text("Waiting for a confirmed sign-in")
            await other.get_by_role("button", name=re.compile("^Remove")).click()
            await dlg.locator("#f-reason").fill("On-screen check")
            await dlg.get_by_role("button", name="Remove", exact=True).click()
            await toast("Removed from the team")
            await expect(other).to_have_count(0)
            ok("team list shows me without a remove button; a person is added and removed")

            await tab("Audit log")
            await expect(page.get_by_text(re.compile("platform invoices")).first).to_be_visible()
            await expect(page.get_by_text(re.compile("platform admin grants")).first).to_be_visible()
            ok("audit log lists the invoice and team changes")

            await tab("Organizations")
            await page.get_by_role("button", name=f"Manage {ORG}", exact=True).click()
            await panel.get_by_role("button", name="Suspend", exact=True).click()
            await dlg.locator("#f-reason").fill("Test organization created by the on-screen check")
            await dlg.get_by_role("button", name="Suspend", exact=True).click()
            await toast("Organization suspended")
            await page.screenshot(path=str(SHOTS / "6_organizations.png"))
            ok("test organization left suspended and labelled")

            phone = await signed_in_context(browser, viewport={"width": 390, "height": 844})
            p2 = await phone.new_page()
            await p2.goto(BASE + "/platform?tab=billing", wait_until="domcontentloaded")
            await expect(p2.get_by_role("heading", name="Invoices to customers")).to_be_visible()
            wide = await p2.evaluate("document.documentElement.scrollWidth - window.innerWidth")
            assert wide <= 1, f"page is {wide}px wider than the phone screen"
            await p2.screenshot(path=str(SHOTS / "7_phone.png"))
            ok("billing fits a phone screen without sideways scrolling of the page")
        except Exception:
            print("FAILED at", page.url)
            print((await page.locator("body").aria_snapshot())[:6000])
            await page.screenshot(path=str(SHOTS / "failure.png"))
            raise
        await browser.close()
        print("ORG", ORG)

asyncio.run(main())
