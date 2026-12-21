"""Super Admin area on a phone screen (390 x 844): each section shows its heading and the page does not scroll sideways."""
import asyncio
from pathlib import Path
from playwright.async_api import async_playwright, expect
from lovable_playwright_defaults import signed_in_context

BASE = "http://localhost:8080"
SHOTS = Path(__file__).parent / "screenshots"; SHOTS.mkdir(parents=True, exist_ok=True)
expect.set_options(timeout=20_000)
TABS = [("organizations", "Organizations"), ("billing", "Invoices to customers"), ("support", "Support requests"), ("usage", "Use of the system by organization"),
        ("compliance", "Published maximum fuel prices"), ("health", "Suspended accounts"), ("team", "Super Admin team")]

async def main():
    async with async_playwright() as pw:
        browser = await pw.chromium.launch(headless=True)
        context = await signed_in_context(browser, viewport={"width": 390, "height": 844})
        page = await context.new_page()
        page.on("pageerror", lambda e: print("PAGEERROR:", str(e)[:300]))
        try:
            for i, (tab, heading) in enumerate(TABS, 1):
                await page.goto(f"{BASE}/platform?tab={tab}", wait_until="domcontentloaded")
                await expect(page.get_by_role("heading", name=heading, exact=True)).to_be_visible()
                wide = await page.evaluate("document.documentElement.scrollWidth - window.innerWidth")
                assert wide <= 1, f"{tab}: page is {wide}px wider than the phone screen"
                await page.screenshot(path=str(SHOTS / f"{i}_{tab}.png"))
                print(f"check {i} ok: {tab} shows its heading and fits the phone screen")
        except Exception:
            print("FAILED at", page.url)
            print((await page.locator("body").aria_snapshot())[:4000])
            await page.screenshot(path=str(SHOTS / "failure.png"))
            raise
        await browser.close()

asyncio.run(main())
