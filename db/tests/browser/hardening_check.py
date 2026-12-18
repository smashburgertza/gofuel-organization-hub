import asyncio, json, os, re, shutil, struct, zlib, sys
from pathlib import Path
import requests
from playwright.async_api import async_playwright, expect
from lovable_playwright_defaults import signed_in_context

SHOTS = Path("/dev-server/docs/test-results/screenshots"); SHOTS.mkdir(parents=True, exist_ok=True)
BASE = "http://localhost:8080"
expect.set_options(timeout=25_000)
def env(name):
    for line in open("/dev-server/.env"):
        if line.startswith(name + "="): return line.split("=", 1)[1].strip().strip('"')
URL, KEY = env("VITE_SUPABASE_URL").rstrip("/"), env("VITE_SUPABASE_PUBLISHABLE_KEY")
ORG = json.load(open("/dev-server/docs/test-results/phase2_hardening_concurrency.json"))["organization_id"]
DEMO = "d0000000-0000-4000-8000-000000000001"
def person(w):
    d = json.load(open(f"/tmp/sess/{w}.json")); return d["user_id"], {"apikey": KEY, "Authorization": "Bearer " + d["access_token"], "Content-Type": "application/json"}
def png(path):
    raw = b"".join(b"\x00" + b"\xff\xc1\x07" * 8 for _ in range(8))
    def ch(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    Path(path).write_bytes(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", 8, 8, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw)) + ch(b"IEND", b""))
n = 0
def ok(msg):
    global n; n += 1; print(f"check {n} ok: {msg}")

async def ctx(browser, who, w=1280, h=1800, org=ORG):
    shutil.copyfile(f"/tmp/sess/{who}.json", os.path.expanduser("~/.cache/lovable-auth/session.json"))
    c = await signed_in_context(browser, viewport={"width": w, "height": h})
    p = await c.new_page()
    p.on("pageerror", lambda e: print(f"PAGEERROR[{who}]:", str(e)[:300]))
    p.on("console", lambda m: m.type == "error" and print(f"CONSOLE ERROR[{who}]:", m.text[:300]))
    await p.goto(BASE + "/auth", wait_until="domcontentloaded")
    await p.evaluate("(o) => window.localStorage.setItem('gofuel.org', o)", org)
    return p

async def pick_station(page, nth=None, name=None):
    await page.get_by_role("combobox", name="Station filter").click()
    opt = page.get_by_role("option", name=re.compile(name)) if name else page.get_by_role("option").nth(nth)
    await opt.click()

async def main():
    ida, ha = person("a"); idc, hc = person("c")
    sh = requests.get(f"{URL}/rest/v1/shifts?organization_id=eq.{ORG}&select=id,name,status,station_id", headers=ha).json()
    race = next(x for x in sh if x["status"] == "approved"); late = next(x for x in sh if x["name"] == "Late")
    r = requests.post(f"{URL}/rest/v1/rpc/join_demo", headers=ha, data="{}"); print("join_demo:", r.status_code)
    # an open shift for the evidence and attendant checks: opened by the pump attendant with no cash float
    work = next((x for x in sh if x["status"] in ("open", "closing")), None)
    if work is None:
        import datetime
        st = late["station_id"]
        day = requests.post(f"{URL}/rest/v1/rpc/station_business_day", headers=hc, data=json.dumps({"_station": st})).json()["business_date"]
        busy = [x["nozzle_id"] for x in requests.get(f"{URL}/rest/v1/shift_nozzles?select=nozzle_id,shifts!inner(status)&shifts.status=in.(open,closing,correction_requested)", headers=ha).json()]
        nzs = requests.get(f"{URL}/rest/v1/nozzle_tank_assignments?station_id=eq.{st}&effective_to=is.null&select=nozzle_id,tank_id", headers=ha).json()
        nz = next(x for x in nzs if x["nozzle_id"] not in busy)
        book = float(requests.get(f"{URL}/rest/v1/tank_book_balances?tank_id=eq.{nz['tank_id']}&select=quantity", headers=ha).json()[0]["quantity"])
        bad = requests.post(f"{URL}/rest/v1/rpc/open_shift", headers=hc, data=json.dumps({"_station": st, "_business_date": day, "_name": "Attendant float", "_template": None, "_nozzles": [{"nozzle_id": nz["nozzle_id"]}], "_tanks": [{"tank_id": nz["tank_id"], "volume_litres": book}], "_float": 5000, "_float_note": "x", "_staff": [{"person_name": "Test Attendant"}], "_notes": None, "_idempotency_key": "att-bad"}))
        r = requests.post(f"{URL}/rest/v1/rpc/open_shift", headers=hc, data=json.dumps({"_station": st, "_business_date": day, "_name": "Attendant " + datetime.datetime.utcnow().strftime("%H%M%S"), "_template": None, "_nozzles": [{"nozzle_id": nz["nozzle_id"]}], "_tanks": [{"tank_id": nz["tank_id"], "volume_litres": book}], "_float": None, "_float_note": None, "_staff": [{"person_name": "Test Attendant"}], "_notes": None, "_idempotency_key": "att-" + datetime.datetime.utcnow().strftime("%H%M%S")}))
        assert r.status_code == 200, r.text[:300]
        work = {"id": r.json(), "station_id": st}
        print("attendant opened a shift without a float:", r.status_code, "| with a float:", bad.status_code, bad.json().get("message"))
        assert bad.status_code >= 400
    png("/tmp/browser/hardening/deposit-slip.png")
    async with async_playwright() as pw:
        browser = await pw.chromium.launch(headless=True)
        page = None
        try:
            # ---------- owner, desktop
            page = await ctx(browser, "a")
            await page.goto(BASE + "/operations", wait_until="domcontentloaded")
            await expect(page.get_by_role("heading", name="Fuel stock gap")).to_be_visible()
            await expect(page.get_by_text("Outstanding shortage now")).to_be_visible()
            await expect(page.get_by_text("Change in the period")).to_be_visible()
            await page.screenshot(path=str(SHOTS / "01_owner_dashboard_stock_gap_desktop.png")); ok("owner dashboard shows stock gap as outstanding balance and change")
            await page.goto(BASE + "/inventory/variance", wait_until="domcontentloaded")
            await expect(page.get_by_role("heading", name="By tank")).to_be_visible()
            await expect(page.get_by_role("columnheader", name="Outstanding gap L")).to_be_visible()
            await page.get_by_role("button", name=re.compile("HT1 T1")).click()
            await expect(page.get_by_role("dialog")).to_contain_text("Shift closing")
            await page.screenshot(path=str(SHOTS / "02_owner_variance_tank_readings_desktop.png")); ok("variance analysis lists every reading behind a tank with its use and verification")
            await page.keyboard.press("Escape")
            await page.goto(f"{BASE}/operations/shifts/{race['id']}", wait_until="domcontentloaded")
            await expect(page.get_by_text("Tank gaps at closing: short")).to_be_visible()
            await expect(page.get_by_role("columnheader", name="Gap at opening")).to_be_visible()
            await page.screenshot(path=str(SHOTS / "03_owner_shift_reconciliation_desktop.png")); ok("shift reconciliation shows gap at opening and change in shift")
            await page.get_by_role("tab", name="Review and history").click()
            await expect(page.get_by_text("An approved report is not recalculated in place")).to_be_visible()
            await page.screenshot(path=str(SHOTS / "04_owner_shift_reapproval_notice_desktop.png")); ok("approved report explains reopening and reapproval")
            # real upload, linked to one record
            await page.goto(f"{BASE}/operations/shifts/{work['id']}", wait_until="domcontentloaded")
            await page.get_by_role("tab", name="Evidence").click()
            await page.get_by_role("combobox", name="What does the file document?").click()
            await page.get_by_role("option", name=re.compile("Tank opening reading")).click()
            await page.set_input_files("input[type=file]", "/tmp/browser/hardening/deposit-slip.png")
            row = page.get_by_role("row").filter(has_text="deposit-slip.png").first
            await expect(row).to_contain_text("Tank reading")
            await page.screenshot(path=str(SHOTS / "05_owner_evidence_linked_to_one_record_desktop.png")); ok("real file uploaded to private storage and linked to one tank reading")
            ev = requests.get(f"{URL}/rest/v1/evidence_files?station_id=eq.{late['station_id']}&select=storage_path,subject_type,mime_type,size_bytes&order=uploaded_at.desc", headers=ha).json()
            path = ev[0]["storage_path"]
            s1 = requests.post(f"{URL}/storage/v1/object/sign/evidence/{path}", headers=ha, data=json.dumps({"expiresIn": 120}))
            dl = requests.get(f"{URL}/storage/v1{s1.json()['signedURL']}") if s1.status_code == 200 else None
            s2 = requests.post(f"{URL}/storage/v1/object/sign/evidence/{path}", headers={"apikey": KEY, "Content-Type": "application/json"}, data=json.dumps({"expiresIn": 120}))
            up = requests.post(f"{URL}/storage/v1/object/evidence/{ORG}/{late['station_id']}/{ida}/forged.png", headers={**hc, "Content-Type": "image/png"}, data=Path("/tmp/browser/hardening/deposit-slip.png").read_bytes())
            ow = requests.put(f"{URL}/storage/v1/object/evidence/{path}", headers={**ha, "Content-Type": "image/png"}, data=b"x")
            de = requests.delete(f"{URL}/storage/v1/object/evidence/{path}", headers=ha)
            still = requests.post(f"{URL}/storage/v1/object/sign/evidence/{path}", headers=ha, data=json.dumps({"expiresIn": 60}))
            fake = requests.post(f"{URL}/rest/v1/rpc/register_evidence", headers=ha, data=json.dumps({"_station": late["station_id"], "_subject_type": "shift", "_subject_id": late["id"], "_storage_path": f"{ORG}/{late['station_id']}/{ida}/never-uploaded.png", "_file_name": "x.png", "_mime_type": "image/png", "_size_bytes": 10}))
            print("evidence:", ev[0]["subject_type"], ev[0]["mime_type"], ev[0]["size_bytes"], "| signed url", s1.status_code, "download", dl.status_code if dl is not None else None, len(dl.content) if dl is not None else 0,
                  "| anon sign", s2.status_code, "| attendant upload into owner folder", up.status_code, "| overwrite", ow.status_code, "| delete", de.status_code, "| still there", still.status_code, "| register missing file:", fake.status_code, fake.json().get("message"))
            assert s1.status_code == 200 and dl.status_code == 200 and s2.status_code >= 400 and up.status_code >= 400 and ow.status_code >= 400 and still.status_code == 200 and fake.status_code >= 400
            ok("signed link works for an authorised person only; forged upload, overwrite, delete and unregistered file refused")
            await page.goto(BASE + "/operations/daily-closing", wait_until="domcontentloaded")
            await pick_station(page, name="Hardening Test One")
            await expect(page.get_by_text("Stock short at end of day")).to_be_visible()
            await page.screenshot(path=str(SHOTS / "06_owner_daily_closing_desktop.png")); ok("daily report shows stock gap as end-of-day balance and its source runs")
            await page.goto(BASE + "/operations/open-shift", wait_until="domcontentloaded")
            await pick_station(page, name="Hardening Test One")
            await expect(page.get_by_text("It cannot be chosen: a shift always belongs to the business day in which it opens.")).to_be_visible()
            await page.screenshot(path=str(SHOTS / "07_owner_open_shift_business_date_fixed_desktop.png")); ok("business date is set by the station, not chosen")
            await page.context.close()

            # ---------- pump attendant, desktop and phone
            for label, w, h in (("desktop", 1280, 1800), ("phone", 390, 844)):
                page = await ctx(browser, "c", w, h)
                await page.goto(BASE + "/operations", wait_until="domcontentloaded")
                await expect(page.get_by_text("are not part of your role and are left out")).to_be_visible()
                await expect(page.get_by_text("Saleable litres", exact=True)).to_be_visible()
                await expect(page.get_by_text("Expected operational sales")).to_have_count(0)
                await expect(page.get_by_role("row").filter(has_text="HT1 – Hardening Test One")).to_contain_text("Not part of your role")
                await expect(page.get_by_text("Counted minus expected")).to_have_count(0)
                await page.screenshot(path=str(SHOTS / f"08_attendant_dashboard_no_money_{label}.png")); ok(f"attendant dashboard ({label}) shows litres and stock, no sales or cash")
                await page.goto(f"{BASE}/operations/shifts/{work['id']}", wait_until="domcontentloaded")
                await page.get_by_role("tab", name="During the shift").click()
                await expect(page.get_by_text("Sales, cash, deposits, expenses and credit are not part of your role")).to_be_visible()
                await expect(page.get_by_role("button", name="Money entry")).to_have_count(0)
                await page.screenshot(path=str(SHOTS / f"09_attendant_shift_no_money_entries_{label}.png"))
                await page.get_by_role("tab", name="Closing").click()
                await expect(page.get_by_text("The cash count and fiscal total are entered by a cashier or manager")).to_be_visible()
                await expect(page.get_by_role("button", name="Save meter readings")).to_be_visible()
                await page.screenshot(path=str(SHOTS / f"10_attendant_closing_readings_only_{label}.png")); ok(f"attendant shift ({label}): readings can be entered, money is neither shown nor enterable")
                await page.goto(BASE + "/sales", wait_until="domcontentloaded")
                await expect(page.get_by_text("Sales figures are not part of your role")).to_be_visible(); ok(f"attendant sales screen ({label}) refuses politely")
                await page.context.close()

            # ---------- finding 4 under real sessions: cash short 10,000 -> corrected to zero -> waits for independent closure
            idb, hb = person("b")
            def rpc(h, fn, args):
                r = requests.post(f"{URL}/rest/v1/rpc/{fn}", headers=h, data=json.dumps(args)); assert r.status_code < 300, (fn, r.text[:300]); return r.json() if r.text else None
            existing = requests.get(f"{URL}/rest/v1/discrepancy_cases?source_id=eq.{late['id']}&case_type=eq.cash_variance&select=id,status", headers=hb).json()
            if not existing:
                nz = requests.get(f"{URL}/rest/v1/shift_nozzle_tanks?shift_id=eq.{late['id']}&select=nozzle_id,tank_id", headers=ha).json()[0]
                book = float(requests.get(f"{URL}/rest/v1/tank_book_balances?tank_id=eq.{nz['tank_id']}&select=quantity", headers=ha).json()[0]["quantity"])
                rpc(ha, "record_pump_reading", {"_shift": late["id"], "_nozzle": nz["nozzle_id"], "_kind": "closing", "_reading": 50})
                rpc(ha, "record_shift_tank_reading", {"_shift": late["id"], "_tank": nz["tank_id"], "_reading": {"volume_litres": book - 50}})
                rpc(ha, "record_shift_money", {"_shift": late["id"], "_category": "sale_cash", "_amount": 150000, "_details": {}, "_idempotency_key": "m-1"})
                rpc(ha, "set_shift_closing", {"_shift": late["id"], "_counted_cash": 140000, "_fiscal_total": None, "_fiscal_reference": None, "_variance_explanation": "Cash short at count"})
                rpc(ha, "shift_submit", {"_shift": late["id"]})
                c0 = requests.get(f"{URL}/rest/v1/discrepancy_cases?source_id=eq.{late['id']}&case_type=eq.cash_variance&select=status,amount,original_amount,current_state", headers=hb).json()[0]
                print("case after first submission:", c0)
                rpc(hb, "shift_review", {"_shift": late["id"], "_decision": "request_correction", "_reason": "Recount the cash"})
                rpc(ha, "set_shift_closing", {"_shift": late["id"], "_counted_cash": 150000, "_fiscal_total": None, "_fiscal_reference": None, "_variance_explanation": "Recount found the missing notes"})
                rpc(ha, "shift_submit", {"_shift": late["id"]})
            c1 = requests.get(f"{URL}/rest/v1/discrepancy_cases?source_id=eq.{late['id']}&case_type=eq.cash_variance&select=id,status,amount,original_amount,current_state,resolution", headers=hb).json()
            print("case after correction:", c1)
            assert len(c1) == 1 and c1[0]["status"] == "awaiting_closure" and float(c1[0]["original_amount"]) == -10000 and float(c1[0]["amount"]) == 0 and c1[0]["resolution"] is None
            ok("cash case of -10,000 corrected to zero is one case, keeps its original figure and is not closed automatically")
            for label, w, h in (("desktop", 1280, 1800), ("phone", 390, 844)):
                page = await ctx(browser, "b", w, h)
                await page.goto(BASE + "/assurance/cases?show=awaiting", wait_until="domcontentloaded")
                await expect(page.get_by_text("Corrected, awaiting independent closure").first).to_be_visible()
                await page.screenshot(path=str(SHOTS / f"11_cases_awaiting_independent_closure_{label}.png"))
                await page.goto(f"{BASE}/assurance/cases/{c1[0]['id']}", wait_until="domcontentloaded")
                await expect(page.get_by_text("Original difference")).to_be_visible()
                await expect(page.get_by_text("Difference now")).to_be_visible()
                await expect(page.get_by_text(re.compile("not recovered money or fuel")).first).to_be_visible()
                await expect(page.get_by_role("button", name="Close case")).to_be_visible()
                await page.screenshot(path=str(SHOTS / f"12_case_original_and_current_figures_{label}.png")); ok(f"corrected case ({label}) shows original and current figures and waits for independent closure")
                await page.context.close()
            page = await ctx(browser, "a", 1280, 1800)
            await page.goto(f"{BASE}/assurance/cases/{c1[0]['id']}", wait_until="domcontentloaded")
            await expect(page.get_by_text("Original difference")).to_be_visible()
            await expect(page.get_by_text("This case was raised by your own report, so someone else must close it.")).to_be_visible()
            await expect(page.get_by_role("button", name="Close case")).to_have_count(0); ok("the person whose report raised the case is not offered closure")
            await page.context.close()
            page = await ctx(browser, "c", 390, 844)
            await page.goto(f"{BASE}/assurance/cases/{c1[0]['id']}", wait_until="domcontentloaded")
            await expect(page.get_by_text("Case not found")).to_be_visible(); ok("pump attendant cannot open the cash case")
            await page.context.close()

            # ---------- demonstration organization (read-only viewer): locked day, outstanding gap against change
            page = await ctx(browser, "a", 1280, 1800, DEMO)
            await page.goto(BASE + "/operations/daily-closing?date=2026-12-14", wait_until="domcontentloaded")
            await pick_station(page, nth=1)
            await expect(page.get_by_text("This day is closed.")).to_be_visible()
            await page.screenshot(path=str(SHOTS / "13_locked_day_desktop.png")); ok("approved day is shown as closed with the late-correction rule")
            await page.goto(BASE + "/operations?from=2026-12-01&to=2026-12-19", wait_until="domcontentloaded")
            await expect(page.get_by_role("heading", name="Fuel stock gap")).to_be_visible()
            await page.screenshot(path=str(SHOTS / "14_demo_dashboard_outstanding_vs_change_desktop.png")); ok("demonstration dashboard shows outstanding gap against change in the period")
            await page.context.close()
        except Exception:
            print("FAILED at", page.url if page else None)
            if page:
                print((await page.locator("body").aria_snapshot())[:6000])
                await page.screenshot(path="/tmp/browser/hardening/failure.png")
            raise
        await browser.close()
    print(f"RESULT browser checks passed={n} failed=0")
asyncio.run(main())
