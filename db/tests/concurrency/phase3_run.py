"""Phase 3 concurrency check: independent database sessions (parallel requests, each its own connection), released together.
Runs as the temporary owner of the isolated test organization 'Hardening Concurrency Test 20261218-214634'.
Usage: python3 phase3_run.py <fuel_sales event id> <organization id>   (session file: /tmp/sess3/a.json)"""
import json, sys, threading, urllib.error, urllib.request
from pathlib import Path

EVENT, ORG = sys.argv[1], sys.argv[2]

def env(key):
    for line in Path("/dev-server/.env").read_text().splitlines():
        if line.startswith(key + "="):
            return line.split("=", 1)[1].strip().strip('"')
    raise RuntimeError("missing setting")

def token():
    def find(o):
        if isinstance(o, dict):
            if isinstance(o.get("access_token"), str): return o["access_token"]
            o = list(o.values())
        if isinstance(o, list):
            for v in o:
                r = find(v)
                if r: return r
        if isinstance(o, str) and o.startswith("{"):
            try: return find(json.loads(o))
            except Exception: return None
        return None
    return find(json.loads(Path("/tmp/sess3/a.json").read_text()))

URL, KEY, TOK = env("VITE_SUPABASE_URL"), env("VITE_SUPABASE_PUBLISHABLE_KEY"), token()

def call(fn, args):
    req = urllib.request.Request(f"{URL}/rest/v1/rpc/{fn}", data=json.dumps(args).encode(), method="POST",
        headers={"apikey": KEY, "Authorization": "Bearer " + TOK, "Content-Type": "application/json", "User-Agent": "gofuel-phase3-check/1.0"})
    try:
        with urllib.request.urlopen(req) as r:
            return json.loads(r.read() or b"null")
    except urllib.error.HTTPError as e:
        return {"error": json.loads(e.read().decode() or "{}").get("message", "refused")}

def together(n, fn, args):
    barrier, out = threading.Barrier(n), [None] * n
    def run(i):
        barrier.wait(); out[i] = call(fn, args)
    th = [threading.Thread(target=run, args=(i,)) for i in range(n)]
    [t.start() for t in th]; [t.join() for t in th]
    return out

def stock():
    v = call("inventory_valuation", {"_org": ORG})
    return "; ".join(f"{r['station_name']} {r['quantity']} L / {r['value']}" for r in v["rows"])

def journals():
    return call("journal_list", {"_org": ORG, "_limit": 1})["count"]

results, fails = [], 0
def check(name, ok, detail):
    global fails
    fails += 0 if ok else 1
    results.append({"check": name, "ok": ok, "detail": detail}); print(("PASS " if ok else "FAIL ") + name + " -> " + str(detail))

j0, s0 = journals(), stock()
print("start:", j0, "journals;", s0)
r = together(4, "reverse_operational_posting", {"_event": EVENT, "_reason": "Concurrency check"})
done = [x for x in r if "error" not in x]; errs = sorted({x["error"] for x in r if "error" in x})
check("four simultaneous reversals of one posting: exactly one reversal journal", len(done) == 1 and journals() == j0 + 1 and errs == ["Only a posted record can be reversed"],
      {"reversed": len(done), "refused": errs, "journals_added": journals() - j0, "stock": stock()})
j1 = journals()
r = together(6, "post_operational_event", {"_event": EVENT, "_input": {}})
fresh = [x for x in r if x.get("already_posted") is False]; again = [x for x in r if x.get("already_posted") is True]; errs = [x for x in r if "error" in x]
ids = {x.get("journal_entry_id") for x in r if "error" not in x}
check("six simultaneous postings of one record: one journal, the others receive the same journal", len(fresh) == 1 and len(again) == 5 and not errs and len(ids) == 1 and journals() == j1 + 1,
      {"posted": len(fresh), "returned_existing": len(again), "errors": errs, "distinct_journals": len(ids), "journals_added": journals() - j1})
check("stock value after reversal and reposting equals the value before", stock() == s0, {"before": s0, "after": stock()})
tb = call("trial_balance", {"_org": ORG, "_from": "2026-12-01", "_to": "2026-12-31"})
check("trial balance still balances", tb["totals"]["balanced"] is True and tb["totals"]["debit"] == tb["totals"]["credit"], tb["totals"])
print(json.dumps({"passed": len(results) - fails, "failed": fails, "results": results}))
sys.exit(1 if fails else 0)
