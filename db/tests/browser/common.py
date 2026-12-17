import json, os, re, shutil
from pathlib import Path
from playwright.async_api import expect
from lovable_playwright_defaults import signed_in_context

HERE = Path(__file__).parent
SHOTS = HERE / "screenshots"
SHOTS.mkdir(parents=True, exist_ok=True)
STATE = HERE / "state.json"
BASE = "http://localhost:8080"
EMAIL = {"a": "agent-test+3475a22d@example.com", "b": "agent-test+eaee1dbb@example.com", "c": "agent-test+34656283@example.com"}
expect.set_options(timeout=20_000)

def load():
    return json.loads(STATE.read_text()) if STATE.exists() else {}

def save(d):
    STATE.write_text(json.dumps(d))

async def ctx(browser, who, width=1280, height=1800):
    shutil.copyfile(HERE / "s" / f"{who}.json", os.path.expanduser("~/.cache/lovable-auth/session.json"))
    c = await signed_in_context(browser, viewport={"width": width, "height": height})
    p = await c.new_page()
    p.on("pageerror", lambda e: print(f"PAGEERROR[{who}]:", str(e)[:300]))
    p.on("console", lambda m: m.type == "error" and print(f"CONSOLE ERROR[{who}]:", m.text[:300]))
    return p

async def fail(page):
    print("FAILED at", page.url)
    print((await page.locator("body").aria_snapshot())[:7000])
    await page.screenshot(path=str(SHOTS / "failure.png"))

async def choose(page, trigger, option):
    """Pick an option of a select; trigger is a locator of its combobox."""
    await trigger.click()
    await page.get_by_role("option", name=option, exact=isinstance(option, str)).click()

async def station(page, pattern):
    await page.get_by_role("combobox", name="Station filter").click()
    await page.get_by_role("option", name=re.compile(pattern)).click()

async def go(page, path, st="Browser Test One"):
    await page.goto(BASE + path, wait_until="domcontentloaded")
    if st:
        trig = page.get_by_role("combobox", name="Station filter")
        await expect(trig).to_be_visible()
        await expect(trig).to_contain_text(re.compile("stations|Browser"))
        if st not in (await trig.inner_text()):
            await trig.click()
            await page.get_by_role("option", name=re.compile(st)).click()
            await expect(trig).to_contain_text(st)

async def fill(dlg, values):
    for k, v in values.items():
        await dlg.locator(f"#f-{k}").fill(v)

async def pick(page, dlg, name, option):
    await dlg.locator(f"#f-{name}").click()
    await page.get_by_role("option", name=option, exact=isinstance(option, str)).click()

async def submit(page, dlg, label, toast):
    await dlg.get_by_role("button", name=label, exact=True).click()
    await expect(page.get_by_text(toast, exact=True).first).to_be_visible()
    await expect(dlg).to_be_hidden()

async def approve(page, row_text, toast="Decision recorded"):
    row = page.get_by_role("row").filter(has_text=row_text)
    await row.get_by_role("button", name="Approve", exact=True).click()
    await expect(page.get_by_text(toast, exact=True).first).to_be_visible()
