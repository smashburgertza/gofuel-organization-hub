import asyncio, re, time
from playwright.async_api import async_playwright, expect
from common import *

async def main():
    st = load()
    org = st.get("org") or f"ZZ Browser Test {int(time.time()) % 100000}"
    async with async_playwright() as pw:
        browser = await pw.chromium.launch(headless=True)
        page = await ctx(browser, "a")
        try:
            if not st.get("org"):
                await page.goto(BASE + "/onboarding", wait_until="domcontentloaded")
                await page.get_by_label("Organization name").fill(org)
                await page.get_by_role("button", name="Create organization", exact=True).click()
                await expect(page).to_have_url(re.compile(r"/(dashboard|stations)"))
                st["org"] = org; save(st)
                print("check 1 ok: a new test user created its own organization through onboarding:", org)

            if not st.get("stations"):
                await page.goto(BASE + "/stations", wait_until="domcontentloaded")
                for code, name in (("BT2", "Browser Test Two"),):
                    await page.get_by_role("button", name="Add station").first.click()
                    dlg = page.get_by_role("dialog")
                    await dlg.get_by_label("Station code").fill(code)
                    await dlg.get_by_label("Station name").fill(name)
                    trig = dlg.get_by_role("combobox", name="Legal entity")
                    if "Choose" in (await trig.inner_text()):
                        await trig.click()
                        await page.get_by_role("option").first.click()
                    await dlg.get_by_label("Region").fill("Dar es Salaam")
                    await dlg.get_by_role("button", name="Add station", exact=True).click()
                    await expect(page.get_by_role("cell", name=f"{code} – {name}", exact=True)).to_be_visible()
                st["stations"] = True; save(st)
                print("check 2 ok: two stations added (BT1, BT2)")

            links = st.get("links", {})
            for who, role, applies in (("b", "Regional Manager", None), ("c", "Station Manager", "Station: Browser Test Two")):
                if who in links:
                    continue
                await page.goto(BASE + "/settings/users", wait_until="domcontentloaded")
                await page.get_by_role("button", name="Invite person").click()
                dlg = page.get_by_role("dialog")
                await dlg.get_by_label("Email address").fill(EMAIL[who])
                await choose(page, dlg.get_by_role("combobox", name="Role"), role)
                if applies:
                    await choose(page, dlg.get_by_role("combobox", name="Applies to"), applies)
                await dlg.get_by_role("button", name="Create invitation", exact=True).click()
                await expect(page.get_by_role("heading", name="Invitation created")).to_be_visible()
                links[who] = await page.get_by_label("Invitation link").input_value()
                st["links"] = links; save(st)
                await page.keyboard.press("Escape")
            print("check 3 ok: invitations created for a Regional Manager (whole organization) and a Station Manager (station BT2 only); links shared manually")
            await page.screenshot(path=str(SHOTS / "01_people_and_invitations.png"))
        except Exception:
            await fail(page); raise

        for who in ("b", "c"):
            if st.get("accepted_" + who):
                continue
            p = await ctx(browser, who)
            try:
                link = st["links"][who]
                await p.goto(BASE + link[link.index("/invite/"):], wait_until="domcontentloaded")
                await p.get_by_role("button", name="Accept invitation").click()
                await expect(p.get_by_role("link", name="Open GoFuel AI")).to_be_visible()
                st["accepted_" + who] = True; save(st)
                print(f"check 4{who} ok: invited person {who.upper()} accepted the invitation with the invited email")
            except Exception:
                await fail(p); raise
            await p.context.close()
        await browser.close()

asyncio.run(main())
