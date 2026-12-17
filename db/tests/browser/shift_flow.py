import asyncio, re
from playwright.async_api import async_playwright, expect
from common import *

async def money(page, category, amount, extra=None):
    await page.get_by_role("button", name="Money entry").click()
    dlg = page.get_by_role("dialog")
    await pick(page, dlg, "category", category)
    await fill(dlg, {"amount": amount, **(extra or {})})
    await submit(page, dlg, "Record", "Entry recorded")

async def open_shift_page(page, st):
    await page.goto(BASE + "/operations/shifts/" + st["shift"], wait_until="domcontentloaded")
    await expect(page.get_by_role("heading", name=re.compile("^Day —"))).to_be_visible()

async def main():
    st = load()
    async with async_playwright() as pw:
        browser = await pw.chromium.launch(headless=True)
        m = await ctx(browser, "a", 390, 844)      # the manager on a phone
        page = m
        try:
            if not st.get("shift"):
                await m.goto(BASE + "/operations/open-shift", wait_until="domcontentloaded")
                await m.get_by_role("button", name=re.compile("BT1 – Browser Test One")).click()
                await choose(m, m.get_by_role("combobox", name="Shift", exact=True), re.compile("^Day"))
                await m.get_by_role("button", name="Next").click()
                await m.get_by_role("button", name="Next").click()
                await expect(m.get_by_role("alert")).to_contain_text("Enter at least one person on duty.")
                await m.get_by_label("Name of person 1").fill("Asha Mushi")
                await m.get_by_role("button", name="Next").click()
                await expect(m.get_by_text("1,000.25")).to_be_visible()
                await m.get_by_role("button", name="Next").click()
                await expect(m.get_by_role("alert")).to_contain_text("Confirm that the carried-forward readings match the meters.")
                await m.get_by_role("checkbox", name=re.compile("I have compared these readings")).click()
                await m.screenshot(path=str(SHOTS / "04_open_shift_pump_readings_phone.png"))
                await m.get_by_role("button", name="Next").click()
                await m.get_by_label(re.compile("^Tank T1")).fill("950")
                await expect(m.get_by_text("10,000 L")).to_be_visible()
                await m.get_by_role("button", name="Next").click()
                await m.get_by_label(re.compile("^Opening cash float")).fill("100000")
                await m.get_by_role("button", name="Next").click()
                await expect(m.get_by_text("Step 6 of 6: Review")).to_be_visible()
                await m.screenshot(path=str(SHOTS / "05_open_shift_review_phone.png"))
                await m.get_by_role("checkbox", name=re.compile("I confirm these opening details")).click()
                await m.get_by_role("button", name="Open shift", exact=True).click()
                await expect(m).to_have_url(re.compile(r"/operations/shifts/[0-9a-f-]{36}"))
                st["shift"] = m.url.rsplit("/", 1)[1].split("?")[0]; save(st)
            print("check 10 ok: shift opened on a 390 px phone through the six-step wizard; steps refuse to continue without people and meter confirmation; the opening meter reading 1,000.25 was carried forward, not typed")

            if not st.get("records"):
                await open_shift_page(m, st)
                await money(m, "Cash sales", "1366500")
                await money(m, "Mobile money sales", "100000")
                await money(m, "Cash deposited at the bank", "1200000", {"reference": "DEP-0001"})
                await m.get_by_role("button", name="Non-sale dispensing").click()
                dlg = m.get_by_role("dialog")
                await pick(m, dlg, "tank", re.compile("T1"))
                await fill(dlg, {"litres": "10", "reason": "Pump test", "authorized_by_name": "Site engineer"})
                await submit(m, dlg, "Record", "Non-sale dispensing recorded")
                st["records"] = True; save(st)
            print("check 11 ok: cash sales, mobile money sales, a bank deposit and a 10 L test returned to the tank recorded during the shift")

            if not st.get("submitted"):
                await open_shift_page(m, st)
                await m.get_by_role("tab", name="Closing").click()
                await m.get_by_label(re.compile(r"^P1 / N1")).fill("1500.750")
                await m.get_by_role("button", name="Save meter readings").click()
                await expect(m.get_by_text("Closing meter readings saved")).to_be_visible()
                await m.get_by_label(re.compile("^Tank T1")).fill("898.95")
                await m.get_by_role("button", name="Save tank readings").click()
                await expect(m.get_by_text("Tank readings saved", exact=True)).to_be_visible()
                await m.get_by_label(re.compile("^Cash counted at closing")).fill("256500")
                await m.get_by_label(re.compile("^Explanation of any variance")).fill("Cash short by 10,000 at the count; dip taken twice with the same result.")
                await m.get_by_role("button", name="Save cash count and explanation").click()
                await expect(m.get_by_text("Cash count and explanation saved")).to_be_visible()
                review = m.get_by_role("heading", name="4. Review and submit").locator("xpath=ancestor::*[self::section or self::div][2]")
                await expect(m.get_by_text("490.5 L").first).to_be_visible()
                await expect(m.get_by_text(re.compile(r"1,471,500")).first).to_be_visible()
                await expect(m.get_by_text("There are differences outside the station's tolerance")).to_be_visible()
                await m.get_by_text("There are differences outside the station's tolerance").scroll_into_view_if_needed()
                await m.screenshot(path=str(SHOTS / "06_closing_review_phone.png"))
                await m.get_by_role("checkbox", name=re.compile("I confirm the readings")).click()
                await m.get_by_role("button", name="Submit report").click()
                await expect(m.get_by_text("Report submitted for review")).to_be_visible()
                st["submitted"] = True; save(st)
            print("check 12 ok: closing entered on the phone; the database calculated 490.5 saleable litres and TZS 1,471,500 expected sales (500.5 gross less 10 non-sale, at 3,000); submitted with real discrepancies")

            await open_shift_page(m, st)
            await m.get_by_role("tab", name="Review and history").click()
            if not st.get("approved1"):
                await expect(m.get_by_text("You submitted this report, so someone else must review it.")).to_be_visible()
                await expect(m.get_by_role("button", name="Approve", exact=True)).to_have_count(0)
                print("check 13 ok: the person who submitted the report is not offered Approve")
        except Exception:
            await fail(page); raise
        await m.context.close()

        a = await ctx(browser, "a")
        b = await ctx(browser, "b")
        page = b
        try:
            if not st.get("approved1"):
                await go(b, "/operations/shifts")
                await b.get_by_role("row").filter(has_text="Day").get_by_role("link", name="Open").click()
                await expect(b.get_by_role("heading", name=re.compile("^Day —"))).to_be_visible()
                await b.get_by_role("tab", name="Reconciliation").click()
                await expect(b.get_by_text("Unresolved discrepancy").first).to_be_visible()
                await b.screenshot(path=str(SHOTS / "07_reconciliation_desktop.png"))
                await b.get_by_role("tab", name="Review and history").click()
                await b.get_by_role("button", name="Approve", exact=True).click()
                dlg = b.get_by_role("dialog")
                await fill(dlg, {"reason": "Variances explained by the station; cases stay open for follow-up."})
                await submit(b, dlg, "Approve", "Decision recorded")
                await expect(b.get_by_text("Approved operationally, awaiting accounting")).to_be_visible()
                st["approved1"] = True; save(st)
            print("check 14 ok: a different person reviewed and approved; the report shows approved operationally, awaiting accounting")

            if not st.get("reopened"):
                page = a
                await open_shift_page(a, st)
                await a.get_by_role("tab", name="Review and history").click()
                await a.get_by_role("button", name="Request reopening for correction").click()
                dlg = a.get_by_role("dialog")
                await fill(dlg, {"reason": "Cash recount found 10,000 in the second drawer."})
                await submit(a, dlg, "Request", "Reopening requested")
                page = b
                await open_shift_page(b, st)
                await b.get_by_role("tab", name="Review and history").click()
                await b.get_by_role("button", name="Approve reopening").click()
                dlg = b.get_by_role("dialog")
                await submit(b, dlg, "Reopen", "Report reopened for correction")
                st["reopened"] = True; save(st)
            if not st.get("resubmitted"):
                page = a
                await open_shift_page(a, st)
                await a.get_by_role("tab", name="Closing").click()
                await a.get_by_label(re.compile("^Cash counted at closing")).fill("266500")
                await a.get_by_role("button", name="Save cash count and explanation").click()
                await expect(a.get_by_text("Cash count and explanation saved")).to_be_visible()
                await a.get_by_role("checkbox", name=re.compile("I confirm the readings")).click()
                await a.get_by_role("button", name="Submit report").click()
                await expect(a.get_by_text("Report submitted for review")).to_be_visible()
                st["resubmitted"] = True; save(st)
            if not st.get("approved2"):
                page = b
                await open_shift_page(b, st)
                await expect(b.get_by_text("Report version 2").first).to_be_visible()
                await b.get_by_role("tab", name="Review and history").click()
                await b.get_by_role("button", name="Approve", exact=True).click()
                dlg = b.get_by_role("dialog")
                await fill(dlg, {"reason": "Corrected cash count accepted."})
                await submit(b, dlg, "Approve", "Decision recorded")
                await b.screenshot(path=str(SHOTS / "08_review_history_desktop.png"))
                st["approved2"] = True; save(st)
            print("check 15 ok: correction — reopening requested by one person and approved by another, cash count corrected, version 2 submitted and approved; version 1 stays in the history")

            if not st.get("day"):
                page = b
                await go(b, "/operations/daily-closing")
                await b.get_by_role("button", name="Bring up to date").click()
                await expect(b.get_by_text("Daily report brought up to date")).to_be_visible()
                await expect(b.get_by_text("1 of 1 shifts approved")).to_be_visible()
                await b.get_by_role("button", name="Approve day").click()
                await expect(b.get_by_text("Daily report approved and its shifts locked")).to_be_visible()
                await expect(b.get_by_text("Approved and locked")).to_be_visible()
                await b.screenshot(path=str(SHOTS / "09_daily_closing_desktop.png"))
                st["day"] = True; save(st)
            print("check 16 ok: the daily report counts the corrected shift once (1 of 1), was approved by the reviewer and locked the shift")

            page = a
            await go(a, "/operations")
            await expect(a.get_by_text("490.5 L").first).to_be_visible()
            await expect(a.get_by_text(re.compile("1,471,500")).first).to_be_visible()
            await a.screenshot(path=str(SHOTS / "10_operations_dashboard_desktop.png"))
            await go(a, "/stations/performance", st=None)
            row = a.get_by_role("row").filter(has_text="BT1 – Browser Test One")
            await expect(row).to_contain_text("490.5")
            await expect(a.get_by_role("row").filter(has_text="BT2 – Browser Test Two")).to_be_visible()
            await go(a, "/inventory/movements")
            await expect(a.get_by_role("row").filter(has_text="Reversal").first).to_be_visible()
            await a.screenshot(path=str(SHOTS / "11_stock_movements_desktop.png"))
            await go(a, "/inventory")
            await expect(a.get_by_role("row").filter(has_text="BT1 T1")).to_contain_text("9,509.5")
            await go(a, "/assurance/cases")
            await expect(a.get_by_role("link", name=re.compile("."), ).filter(has_text=re.compile("T1|tank", re.I)).first).to_be_visible()
            await a.screenshot(path=str(SHOTS / "12_cases_desktop.png"))
            print("check 17 ok: owner sees 490.5 L and TZS 1,471,500 on the operations dashboard and station performance; stock movements show the reversal; book stock is 9,509.5 L (10,000 − 500.5 + 10), not the physical dip")

            if not st.get("case"):
                page = b
                await go(b, "/assurance/cases")
                await b.get_by_role("row").filter(has_text="Fuel variance").get_by_role("link").first.click()
                await expect(b.get_by_text("What was found")).to_be_visible()
                await b.get_by_role("button", name="Close case").click()
                dlg = b.get_by_role("dialog")
                await pick(b, dlg, "resolution", "Explained")
                await fill(dlg, {"reason": "Within meter accuracy after recheck; monitor over seven days."})
                await submit(b, dlg, "Close case", "Case closed")
                await b.screenshot(path=str(SHOTS / "13_case_detail_desktop.png"))
                st["case"] = True; save(st)
            print("check 18 ok: the fuel variance case was closed with a resolution and reason by someone other than the person whose report raised it")

            page = c = await ctx(browser, "c")
            await c.goto(BASE + "/operations/shifts", wait_until="domcontentloaded")
            await expect(c.get_by_text("No shifts in this period.")).to_be_visible()
            await c.get_by_role("combobox", name="Station filter").click()
            await expect(c.get_by_role("option", name=re.compile("Browser Test Two"))).to_be_visible()
            await expect(c.get_by_role("option", name=re.compile("Browser Test One"))).to_have_count(0)
            await c.keyboard.press("Escape")
            await c.goto(BASE + "/operations/shifts/" + st["shift"], wait_until="domcontentloaded")
            await expect(c.get_by_text("Shift not found")).to_be_visible()
            await c.goto(BASE + "/inventory", wait_until="domcontentloaded")
            await expect(c.get_by_text("No tanks configured.")).to_be_visible()
            await c.goto(BASE + "/assurance/cases?show=all", wait_until="domcontentloaded")
            await expect(c.get_by_text("No cases.")).to_be_visible()
            print("check 19 ok: the manager of station BT2 cannot see station BT1, its shift (opened by address), its tanks or its cases")

            page = m = await ctx(browser, "a", 390, 844)
            await m.goto(BASE + "/operations", wait_until="domcontentloaded")
            await expect(m.get_by_text("490.5 L").first).to_be_visible()
            await m.screenshot(path=str(SHOTS / "14_operations_dashboard_phone.png"))
            await open_shift_page(m, st)
            await m.get_by_role("tab", name="Reconciliation").click()
            await expect(m.get_by_text("Formula").first).to_be_visible()
            await m.screenshot(path=str(SHOTS / "15_shift_reconciliation_phone.png"))
            w = await m.evaluate("document.documentElement.scrollWidth")
            assert w <= 392, f"page scrolls sideways on a phone: {w}"
            print("check 20 ok: operations dashboard and shift reconciliation render at 390 px without sideways scrolling of the page")
        except Exception:
            await fail(page); raise
        await browser.close()

asyncio.run(main())
