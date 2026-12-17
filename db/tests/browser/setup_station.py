import asyncio, re
from playwright.async_api import async_playwright, expect
from common import *

async def main():
    st = load()
    async with async_playwright() as pw:
        browser = await pw.chromium.launch(headless=True)
        a = await ctx(browser, "a")
        b = await ctx(browser, "b")
        page = a
        try:
            if not st.get("cfg"):
                await go(a, "/stations/configuration")
                await a.get_by_role("button", name="Edit", exact=True).click()
                dlg = a.get_by_role("dialog")
                await fill(dlg, {"standard_float": "100000", "fuel_variance_abs_litres": "10", "cash_variance_abs": "1000", "sales_gap_abs": "1000", "delivery_variance_abs_litres": "20"})
                await submit(a, dlg, "Save", "Configuration saved")
                await a.get_by_role("button", name="Add shift pattern").click()
                await fill(dlg, {"name": "Day", "start": "06:00", "end": "18:00"})
                await submit(a, dlg, "Save", "Shift pattern saved")
                await expect(a.get_by_role("cell", name="Day", exact=True)).to_be_visible()
                st["cfg"] = True; save(st)
            print("check 5 ok: tolerances, standard float and a Day shift pattern saved for BT1")

            if not st.get("tank"):
                await go(a, "/inventory/tanks")
                await a.get_by_role("button", name="Add tank").click()
                dlg = a.get_by_role("dialog")
                await fill(dlg, {"code": "T1", "capacity": "30000", "safe": "28500", "reserve": "2000"})
                await pick(a, dlg, "product", re.compile("^PMS"))
                await submit(a, dlg, "Save", "Tank saved")
                st["tank"] = True; save(st)
            if not st.get("chart"):
                await go(a, "/inventory/calibration")
                await choose(a, a.get_by_role("combobox", name="Tank"), re.compile("T1"))
                await a.get_by_role("button", name="New chart version").click()
                dlg = a.get_by_role("dialog")
                await dlg.get_by_label("Points").fill("0, 0\n100, 1000\n200, 2500\n950, 10000\n3000, 30000")
                await dlg.get_by_label("Source: certificate or document reference").fill("CERT-BT-001")
                await dlg.get_by_role("button", name="Save draft").click()
                await expect(a.get_by_text("Chart saved as a draft for approval")).to_be_visible()
                row = a.get_by_role("row").filter(has_text="Version 1")
                await expect(row.get_by_role("button", name="Approve")).to_have_count(0)
                st["chart"] = True; save(st)
            print("check 6 ok: tank T1 added and a calibration chart saved as a draft; the person who entered it is not offered Approve")

            page = b
            if not st.get("chart_ok"):
                await go(b, "/inventory/calibration")
                await choose(b, b.get_by_role("combobox", name="Tank"), re.compile("T1"))
                if not st.get("chart_approved"):
                    await approve(b, "Version 1")
                await b.get_by_label("Check a height (mm)").fill("150")
                await expect(b.get_by_text("1,750")).to_be_visible()
                await b.get_by_label("Check a height (mm)").fill("3500")
                await expect(b.get_by_text(re.compile("outside|beyond|range", re.I)).first).to_be_visible()
                await b.screenshot(path=str(SHOTS / "02_calibration_desktop.png"))
                st["chart_ok"] = True; save(st)
            print("check 7 ok: a second person approved the chart; 150 mm converts to 1,750 L by interpolation and 3,500 mm is refused")

            page = a
            if not st.get("stock"):
                await go(a, "/inventory/adjustments")
                await a.get_by_role("button", name="Request adjustment").click()
                dlg = a.get_by_role("dialog")
                await pick(a, dlg, "tank", re.compile("T1"))
                await fill(dlg, {"quantity": "10000", "reason": "Opening stock at go-live, dip 950 mm"})
                await submit(a, dlg, "Request", "Adjustment requested")
                st["stock"] = True; save(st)
            if not st.get("pump"):
                await go(a, "/pumps")
                await a.get_by_role("button", name="Add pump").click()
                dlg = a.get_by_role("dialog")
                await fill(dlg, {"code": "P1"})
                await submit(a, dlg, "Save", "Pump saved")
                st["pump"] = True; save(st)
            if not st.get("nozzle"):
                await go(a, "/pumps/nozzles")
                await a.get_by_role("button", name="Add nozzle").click()
                dlg = a.get_by_role("dialog")
                await pick(a, dlg, "pump", "P1")
                await pick(a, dlg, "product", re.compile("^PMS"))
                await fill(dlg, {"code": "N1", "meter": "MTR-001", "rollover": "100000"})
                await submit(a, dlg, "Save", "Nozzle saved")
                st["nozzle"] = True; save(st)
            if not st.get("link"):
                await go(a, "/pumps/nozzles")
                await a.get_by_role("button", name="Set the tank of nozzle N1").click()
                dlg = a.get_by_role("dialog")
                await pick(a, dlg, "tank1", re.compile("T1"))
                await submit(a, dlg, "Save", "Supplying tank saved")
                st["link"] = True; save(st)
            if not st.get("meter"):
                await go(a, "/pumps/meter-history")
                await a.get_by_role("button", name="Record meter event").click()
                dlg = a.get_by_role("dialog")
                await pick(a, dlg, "nozzle", re.compile("N1"))
                await fill(dlg, {"new": "1000.250", "reason": "First reading at go-live"})
                await submit(a, dlg, "Record", "Meter event recorded for approval")
                st["meter"] = True; save(st)
            if not st.get("price"):
                await go(a, "/sales/prices")
                await a.get_by_role("button", name="New price").click()
                dlg = a.get_by_role("dialog")
                await pick(a, dlg, "product", re.compile("^PMS"))
                await fill(dlg, {"price": "3000", "reason": "Opening price"})
                await submit(a, dlg, "Record price", "Price recorded")
                await expect(a.get_by_role("row").filter(has_text="3,000").get_by_text("Not verified")).to_be_visible()
                st["price"] = True; save(st)
            print("check 8 ok: pump, nozzle with its tank, opening stock request, opening meter reading and a price entered; the price is shown as compliance not verified")

            page = b
            if not st.get("approved"):
                await go(b, "/inventory/adjustments")
                await approve(b, "Opening stock")
                await go(b, "/pumps/meter-history")
                await approve(b, "First reading at go-live")
                st["approved"] = True; save(st)
            page = a
            await go(a, "/stations/overview")
            card = a.get_by_text("Setup items outstanding").locator("..")
            await expect(card).to_contain_text("0")
            await expect(a.get_by_role("row").filter(has_text="P1 / N1")).to_contain_text("1,000.25")
            await expect(a.get_by_role("row").filter(has_text="T1").first).to_contain_text("10,000")
            await a.screenshot(path=str(SHOTS / "03_station_overview_desktop.png"))
            print("check 9 ok: after second-person approval the station overview shows book stock 10,000 L, meter 1,000.250 and nothing left to set up")
        except Exception:
            await fail(page); raise
        await browser.close()

asyncio.run(main())
