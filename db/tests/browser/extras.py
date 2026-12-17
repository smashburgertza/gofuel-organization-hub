import asyncio, re, uuid
from playwright.async_api import async_playwright, expect
from common import *

SUPA = "https://pvbmqttfshavgpoadzva.supabase.co"
ANON = "sb_publishable_snt0XQ4o078qNG3kUsoSAQ_RGWMbfLX"
RACE = """async ([supa, anon, key]) => {
  const k = Object.keys(localStorage).find((x) => x.endsWith('-auth-token'));
  const token = JSON.parse(localStorage.getItem(k)).access_token;
  const h = { apikey: anon, Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' };
  const tanks = await (await fetch(supa + '/rest/v1/tanks?select=id&code=eq.T1', { headers: h })).json();
  const body = JSON.stringify({ _tank: tanks[0].id, _type: 'correction', _quantity: 1, _reason: 'Two-session duplicate test', _occurred_at: new Date().toISOString(), _idempotency_key: key });
  const res = await Promise.all(Array.from({ length: 8 }, () => fetch(supa + '/rest/v1/rpc/request_stock_adjustment', { method: 'POST', headers: h, body }).then(async (r) => ({ status: r.status, text: (await r.text()).slice(0, 120) }))));
  const rows = await (await fetch(supa + '/rest/v1/stock_adjustments?select=id&idempotency_key=eq.' + key, { headers: h })).json();
  return { ok: res.filter((r) => r.status === 200).length, ids: [...new Set(res.filter((r) => r.status === 200).map((r) => r.text))].length, failed: res.filter((r) => r.status !== 200).map((r) => r.text), rows: rows.length };
}"""

ROUTES = [("/operations/daily", "Daily Operations"), ("/operations/close-shift", "Close Shift"), ("/operations/pump-readings", "Pump Readings"), ("/operations/tank-readings", "Tank Readings"),
          ("/operations/reconciliation", "Shift Reconciliation"), ("/inventory/tanks", "Underground Tanks"), ("/inventory/transfers", "Stock Transfers"), ("/inventory/variance", "Variance Analysis"),
          ("/pumps", "All Pumps"), ("/pumps/nozzles", "Nozzle Configuration"), ("/pumps/meter-history", "Meter History"), ("/sales", "Sales Dashboard"), ("/sales/payments", "Payment Breakdown"),
          ("/sales/prices", "Fuel Prices"), ("/settings/products", "Products"), ("/stations/configuration", "Station Configuration"), ("/planned/procurement/purchase-orders", None)]

async def main():
    st = load()
    async with async_playwright() as pw:
        browser = await pw.chromium.launch(headless=True)
        a = await ctx(browser, "a"); b = await ctx(browser, "b")
        errors = []
        a.on("pageerror", lambda e: errors.append(str(e)[:200]))
        page = a
        try:
            if not st.get("delivery"):
                await go(a, "/inventory/deliveries")
                await a.get_by_role("button", name="Record delivery").click()
                dlg = a.get_by_role("dialog")
                await fill(dlg, {"note": "DN-BT-0001", "supplier": "Test Supplier Ltd", "declared": "500", "before": "898.95", "after": "950"})
                await submit(a, dlg, "Record delivery", "Delivery recorded")
                row = a.get_by_role("row").filter(has_text="DN-BT-0001")
                await expect(row).to_contain_text("510.5")
                await expect(row).to_contain_text("10.5")
                await expect(row.get_by_role("button", name="Approve")).to_have_count(0)
                await a.get_by_role("button", name="Record delivery").click()
                await fill(dlg, {"note": "dn-bt-0001", "supplier": "Test Supplier Ltd", "declared": "500", "before": "898.95", "after": "950"})
                await dlg.get_by_role("button", name="Record delivery", exact=True).click()
                await expect(a.get_by_text("A delivery with this delivery note number is already recorded").first).to_be_visible()
                await a.keyboard.press("Escape")
                page = b
                await go(b, "/inventory/deliveries")
                await approve(b, "DN-BT-0001")
                await b.screenshot(path=str(SHOTS / "16_deliveries_desktop.png"))
                await go(b, "/inventory")
                await expect(b.get_by_role("row").filter(has_text="BT1 T1")).to_contain_text("10,020")
                st["delivery"] = True; save(st)
            print("check 21 ok: delivery measured from dips 898.95 mm to 950 mm = 510.5 L against 500 L declared (+10.5 L); the same delivery note is refused a second time; book stock rose to 10,020 L only after a second person approved")

            page = a
            if not st.get("race"):
                await go(a, "/inventory/adjustments")
                key = "race-" + uuid.uuid4().hex
                r = await a.evaluate(RACE, [SUPA, ANON, key])
                print("   eight simultaneous requests with one request key:", r)
                assert r["rows"] == 1, r
                assert r["ids"] <= 1, r
                page = b
                await go(b, "/inventory/adjustments")
                row = b.get_by_role("row").filter(has_text="Two-session duplicate test")
                await expect(row).to_have_count(1)
                await row.get_by_role("button", name="Reject").click()
                dlg = b.get_by_role("dialog")
                await fill(dlg, {"reason": "Test entry"})
                await submit(b, dlg, "Reject", "Decision recorded")
                st["race"] = True; save(st)
            print("check 22 ok: eight simultaneous submissions of one stock adjustment over separate connections left exactly one record; it was then rejected so book stock is unchanged")

            page = a
            for path, heading in ROUTES:
                await a.goto(BASE + path, wait_until="domcontentloaded")
                if heading:
                    await expect(a.get_by_role("heading", name=heading, level=1)).to_be_visible()
                else:
                    await expect(a.get_by_text(re.compile("Phase 4", re.I)).first).to_be_visible()
            assert not errors, errors
            print(f"check 23 ok: {len(ROUTES) - 1} further Phase 2 screens open without a page error; Purchase Orders still shows the planned page for Phase 4")
            await go(a, "/inventory/variance")
            await expect(a.get_by_role("row").filter(has_text="BT1 T1")).to_contain_text("-20")
            await a.screenshot(path=str(SHOTS / "17_variance_desktop.png"))
            await go(a, "/sales/payments")
            await expect(a.get_by_text(re.compile("Unavailable: none of the 1 report"))).to_be_visible()
            await a.screenshot(path=str(SHOTS / "18_payment_breakdown_desktop.png"))
            print("check 24 ok: variance analysis shows the −20 L gap; the fiscal comparison is shown as unavailable, not reconciled")
        except Exception:
            await fail(page); raise
        await browser.close()

asyncio.run(main())
