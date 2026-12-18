"""Phase 2 hardening: concurrency checks with truly independent database sessions.

Each call below is a separate HTTPS request to the Data API under a real signed-in person's token, so each
runs in its own database session and transaction. Pairs are released at the same instant with a barrier.
Everything is created in an isolated test organization made by this script; no demonstration or customer
record is read for writing. Tokens are read from session files and never printed.

Run:  python3 db/tests/concurrency/run.py   (needs three session files, see docs/TEST_PLAN.md)
"""
import json, os, sys, threading, time, uuid, datetime as dt
import requests

def env(name):
    for line in open(".env"):
        if line.startswith(name + "="):
            return line.split("=", 1)[1].strip().strip('"')
    raise SystemExit(f"{name} missing")

URL = env("VITE_SUPABASE_URL").rstrip("/")
KEY = env("VITE_SUPABASE_PUBLISHABLE_KEY")
SESS = os.environ.get("SESS_DIR", "/tmp/sess")
RESULTS = []

class Person:
    def __init__(self, who):
        d = json.load(open(f"{SESS}/{who}.json"))
        self.who, self.id, self.email = who, d["user_id"], d["email"]
        self._tok = d["access_token"]
    def session(self):
        s = requests.Session()   # a new session = a new connection = an independent database session
        s.headers.update({"apikey": KEY, "Authorization": f"Bearer {self._tok}", "Content-Type": "application/json"})
        return s
    def rpc(self, fn, args, s=None):
        r = (s or self.session()).post(f"{URL}/rest/v1/rpc/{fn}", data=json.dumps(args), timeout=60)
        try: body = r.json()
        except Exception: body = r.text
        if r.status_code >= 300:
            return {"error": body.get("message", str(body)) if isinstance(body, dict) else str(body)}
        return {"ok": body}
    def must(self, fn, args):
        out = self.rpc(fn, args)
        if "error" in out: raise SystemExit(f"SETUP FAILED {fn}: {out['error']}")
        return out["ok"]
    def get(self, path):
        r = self.session().get(f"{URL}/rest/v1/{path}", timeout=60)
        if r.status_code >= 300: raise SystemExit(f"READ FAILED {path}: {r.text[:300]}")
        return r.json()
    def insert(self, table, rows):
        r = self.session().post(f"{URL}/rest/v1/{table}", data=json.dumps(rows), timeout=60)
        if r.status_code >= 300: raise SystemExit(f"INSERT FAILED {table}: {r.text[:300]}")

def race(calls):
    """calls: list of (person, fn, args). Each on its own connection, released together. Returns results in order."""
    barrier = threading.Barrier(len(calls)); out = [None] * len(calls); sessions = [p.session() for p, _, _ in calls]
    for s, (p, _, _) in zip(sessions, calls):   # open the connections first so the requests themselves overlap
        s.get(f"{URL}/rest/v1/fuel_products?select=id&limit=1", timeout=60)
    def run(i, p, fn, args):
        barrier.wait(); t = time.time(); out[i] = p.rpc(fn, args, sessions[i]); out[i]["started"] = round(t % 1000, 3); out[i]["ms"] = round((time.time() - t) * 1000)
    ts = [threading.Thread(target=run, args=(i, *c)) for i, c in enumerate(calls)]
    [t.start() for t in ts]; [t.join() for t in ts]
    return out

def short(r):
    return ("OK " + (str(r["ok"])[:60] if r["ok"] is not None else "")).strip() if "ok" in r else "REFUSED: " + r["error"][:150]

def check(name, ok, detail):
    RESULTS.append({"id": name, "ok": bool(ok), "detail": detail})
    print(("PASS " if ok else "FAIL ") + name + " — " + detail)

def iso(t): return t.astimezone(dt.timezone.utc).isoformat()

def main():
    A, B, C = Person("a"), Person("b"), Person("c")
    now = dt.datetime.now(dt.timezone.utc); stamp = now.strftime("%Y%m%d-%H%M%S")
    print(f"Run {stamp} UTC. People: A owner, B director (independent approver), C pump attendant. Test organization only.")
    org = A.must("create_organization", {"_name": f"Hardening Concurrency Test {stamp}", "_legal_entity_name": "Hardening Test Ltd"})
    ent = A.get(f"legal_entities?organization_id=eq.{org}&select=id")[0]["id"]
    pms = A.get(f"fuel_products?organization_id=eq.{org}&code=eq.PMS&select=id")[0]["id"]
    roles = {r["key"]: r["id"] for r in A.get("roles?organization_id=is.null&select=id,key")}
    A.insert("stations", [{"organization_id": org, "legal_entity_id": ent, "code": "HT1", "name": "Hardening Test One"},
                           {"organization_id": org, "legal_entity_id": ent, "code": "HT2", "name": "Hardening Test Two"}])
    st = A.get(f"stations?organization_id=eq.{org}&select=id,code")
    s1 = next(x["id"] for x in st if x["code"] == "HT1"); s2 = next(x["id"] for x in st if x["code"] == "HT2")
    B.must("accept_invitation", {"_token": A.must("create_invitation", {"_org": org, "_email": B.email, "_role": roles["director"]})})
    C.must("accept_invitation", {"_token": A.must("create_invitation", {"_org": org, "_email": C.email, "_role": roles["pump_attendant"], "_station": s1})})
    t40, t30 = iso(now - dt.timedelta(hours=40)), iso(now - dt.timedelta(hours=30))
    pump = A.must("save_pump", {"_station": s1, "_id": None, "_code": "P1", "_name": "Pump 1"})
    T1 = A.must("save_tank", {"_station": s1, "_id": None, "_product": pms, "_code": "T1", "_name": "Tank 1", "_capacity": 20000, "_safe_capacity": 18000, "_min_reserve": 0, "_method": "volume_entry"})
    T2 = A.must("save_tank", {"_station": s1, "_id": None, "_product": pms, "_code": "T2", "_name": "Tank 2", "_capacity": 20000, "_safe_capacity": 18000, "_min_reserve": 0, "_method": "volume_entry"})
    U1 = A.must("save_tank", {"_station": s2, "_id": None, "_product": pms, "_code": "U1", "_name": "Tank U1", "_capacity": 20000, "_safe_capacity": 18000, "_min_reserve": 0, "_method": "volume_entry"})
    N = {}
    for code in ("N1", "N2", "N3"):
        N[code] = A.must("save_nozzle", {"_station": s1, "_id": None, "_pump": pump, "_product": pms, "_code": code})
        A.must("set_nozzle_tanks", {"_nozzle": N[code], "_allocations": [{"tank_id": T1}], "_effective_from": t40})
        ev = A.must("record_meter_event", {"_nozzle": N[code], "_type": "opening", "_occurred_at": t30, "_previous": None, "_new": 0, "_reason": "Reading at go-live", "_idempotency_key": f"mo-{code}"})
        B.must("decide_meter_event", {"_event": ev, "_approve": True})
    A.must("set_fuel_price", {"_station": s1, "_product": pms, "_price": 3000, "_effective_from": t40, "_reason": "Test price"})
    for tank, qty in ((T1, 10000), (T2, 5000), (U1, 1000)):
        adj = A.must("request_stock_adjustment", {"_tank": tank, "_type": "opening_balance", "_quantity": qty, "_reason": "Opening stock count", "_occurred_at": t30, "_idempotency_key": f"ob-{tank}"})
        B.must("decide_stock_adjustment", {"_adjustment": adj, "_approve": True})
    day = A.must("station_business_day", {"_station": s1})["business_date"]
    print(f"Setup complete: organization, 2 stations, 3 tanks, 3 nozzles. Business day {day}.")
    staff = [{"person_name": "Test Person"}]
    def open_args(name, nozzle, tank, reading, key):
        return {"_station": s1, "_business_date": day, "_name": name, "_template": None, "_nozzles": [{"nozzle_id": nozzle}],
                "_tanks": [{"tank_id": tank, "volume_litres": reading}], "_float": 0, "_float_note": None, "_staff": staff, "_notes": None, "_idempotency_key": key}

    # ---- 1. shift opening against a change of tank supply (finding 3), twice
    for trial, nz in ((1, "N1"), (2, "N2")):
        ra, rb = race([(A, "open_shift", open_args(f"Race {trial}", N[nz], T1, 10000, f"race-{trial}")),
                       (A, "set_nozzle_tanks", {"_nozzle": N[nz], "_allocations": [{"tank_id": T2}], "_effective_from": iso(dt.datetime.now(dt.timezone.utc))})])
        opened = "ok" in ra; changed = "ok" in rb
        snap = A.get(f"shift_nozzle_tanks?shift_id=eq.{ra['ok']}&select=tank_id") if opened else []
        cur = A.get(f"nozzle_tank_assignments?nozzle_id=eq.{N[nz]}&effective_to=is.null&select=tank_id")
        # consistent outcomes: the shift opened on the supply it recorded and the change was refused, or the change won and the opening was refused
        consistent = (opened and not changed and [x["tank_id"] for x in snap] == [T1] and [x["tank_id"] for x in cur] == [T1]) or (changed and not opened and [x["tank_id"] for x in cur] == [T2])
        check(f"race.open_shift_vs_tank_supply_change.trial_{trial}", consistent, f"open_shift: {short(ra)} | set_nozzle_tanks: {short(rb)} | snapshot tanks {len(snap)}, current supply is {'T1' if cur and cur[0]['tank_id'] == T1 else 'T2'}")
        if opened and trial == 1: shift = ra["ok"]
        if changed and not opened:   # put the supply back so the following checks have a nozzle on T1
            A.rpc("set_nozzle_tanks", {"_nozzle": N[nz], "_allocations": [{"tank_id": T1}], "_effective_from": iso(dt.datetime.now(dt.timezone.utc))})
    open_now = A.get(f"shifts?station_id=eq.{s1}&status=in.(open,closing)&select=id,name")
    if not open_now:
        shift = A.must("open_shift", open_args("Day", N["N3"], T1, 10000, "seq-day")); nz_of = {shift: "N3"}
    else:
        nz_of = {}
        for sh in open_now:
            nz_of[sh["id"]] = next(k for k, v in N.items() if v == A.get(f"shift_nozzles?shift_id=eq.{sh['id']}&select=nozzle_id")[0]["nozzle_id"])
        shift = open_now[0]["id"]
    shifts = list(nz_of.keys())

    # ---- 2. concurrent transfer receipt
    tr = A.must("dispatch_transfer", {"_from_tank": T1, "_to_tank": U1, "_litres": 500, "_dispatched_at": iso(dt.datetime.now(dt.timezone.utc) - dt.timedelta(minutes=2)), "_reference": "TR-CONC-1", "_idempotency_key": "tr-1"})
    rcv = lambda litres, key: {"_transfer": tr, "_litres": litres, "_received_at": iso(dt.datetime.now(dt.timezone.utc)), "_final": False, "_idempotency_key": key}
    r1, r2 = race([(A, "receive_transfer", rcv(300, "rc-a")), (B, "receive_transfer", rcv(300, "rc-b"))])
    row = A.get(f"stock_transfers?id=eq.{tr}&select=dispatched_litres,received_litres,status")[0]
    check("race.transfer_receipt_two_people_300_plus_300_of_500", (("ok" in r1) != ("ok" in r2)) and float(row["received_litres"]) == 300.0,
          f"A: {short(r1)} | B: {short(r2)} | received {row['received_litres']} of {row['dispatched_litres']}, status {row['status']}")
    r1, r2 = race([(A, "receive_transfer", rcv(100, "rc-same")), (A, "receive_transfer", rcv(100, "rc-same"))])
    row = A.get(f"stock_transfers?id=eq.{tr}&select=received_litres")[0]
    n = len(A.get(f"stock_transfer_receipts?transfer_id=eq.{tr}&select=id"))
    check("race.transfer_receipt_same_request_twice_is_one_receipt", float(row["received_litres"]) == 400.0 and n == 2, f"1st: {short(r1)} | 2nd: {short(r2)} | received {row['received_litres']}, receipts {n}")
    bal = float(A.get(f"tank_book_balances?tank_id=eq.{U1}&select=quantity")[0]["quantity"])
    check("race.transfer_receipt_book_stock_exact", bal == 1400.0, f"receiving tank book stock {bal} (1000 opening + 300 + 100)")

    # ---- 3. duplicate submission of the same shift report
    t1_book = float(A.get(f"tank_book_balances?tank_id=eq.{T1}&select=quantity")[0]["quantity"])
    disp = 0
    for i, sh in enumerate(shifts):
        litres = 100 * (i + 1); disp += litres
        A.must("record_pump_reading", {"_shift": sh, "_nozzle": N[nz_of[sh]], "_kind": "closing", "_reading": litres})
    for i, sh in enumerate(shifts):
        A.must("record_shift_tank_reading", {"_shift": sh, "_tank": T1, "_reading": {"volume_litres": t1_book - disp}})
        A.must("record_shift_money", {"_shift": sh, "_category": "sale_cash", "_amount": 300000 * (i + 1), "_details": {}, "_idempotency_key": "m-1"})
        A.must("set_shift_closing", {"_shift": sh, "_counted_cash": 300000 * (i + 1), "_fiscal_total": None, "_fiscal_reference": None, "_variance_explanation": "Shared tank: two shifts drew from tank T1"})
    r1, r2, r3 = race([(A, "shift_submit", {"_shift": shift}), (A, "shift_submit", {"_shift": shift}), (B, "shift_submit", {"_shift": shift})])
    runs = A.rpc("shift_view", {"_shift": shift})["ok"]["runs"]
    mv = A.get(f"stock_movements?source_type=eq.shift&source_id=eq.{shift}&movement_type=eq.dispensing&select=id,quantity")
    ids = {r["ok"] for r in (r1, r2, r3) if "ok" in r}
    check("race.duplicate_shift_submission_three_requests", len(runs) == 1 and len(mv) == 1 and len(ids) == 1,
          f"1: {short(r1)} | 2: {short(r2)} | 3: {short(r3)} | reconciliation runs {len(runs)}, dispensing movements {len(mv)}")
    for sh in shifts[1:]:
        A.must("shift_submit", {"_shift": sh})
    if len(shifts) > 1:
        cmp = [t.get("comparison") for sh in shifts for r in A.rpc("shift_view", {"_shift": sh})["ok"]["runs"] if r["is_current"] for t in r["result"]["tanks"]]
        check("shared_tank.overlapping_shifts_marked_not_comparable", "overlapping_shift" in cmp, f"tank comparison of the overlapping shifts: {cmp}")

    # ---- 4. concurrent approval: accounting events queued exactly once
    r1, r2 = race([(B, "shift_review", {"_shift": shift, "_decision": "approve", "_reason": "Concurrency test"}), (B, "shift_review", {"_shift": shift, "_decision": "approve", "_reason": "Concurrency test"})])
    evs = B.get(f"pending_posting_events?source_id=eq.{shift}&select=event_type,source_ref,status")
    refs = [e["source_ref"] for e in evs]
    check("race.double_approval_queues_each_event_once", (("ok" in r1) != ("ok" in r2)) and len(refs) == len(set(refs)) == 2 and all(e["status"] == "awaiting_accounting" for e in evs),
          f"1: {short(r1)} | 2: {short(r2)} | events {sorted(e['event_type'] for e in evs)}")
    cases_before = len(B.get(f"discrepancy_cases?station_id=eq.{s1}&select=id"))
    for sh in shifts[1:]:
        r1, r2 = race([(B, "shift_rereconcile", {"_shift": sh}), (B, "shift_rereconcile", {"_shift": sh})])
        runs = A.rpc("shift_view", {"_shift": sh})["ok"]["runs"]
        cur = [r for r in runs if r["is_current"]]
        keys = [c["source_key"] + c["case_type"] for c in B.get(f"discrepancy_cases?station_id=eq.{s1}&select=source_key,case_type")]
        check("race.concurrent_rereconcile_one_current_run_no_duplicate_case", len(cur) == 1 and len(keys) == len(set(keys)),
              f"1: {short(r1)} | 2: {short(r2)} | runs {len(runs)}, current {len(cur)}, cases {len(keys)} (before {cases_before})")
        B.must("shift_review", {"_shift": sh, "_decision": "approve", "_reason": "Concurrency test: shared tank noted"})

    # ---- 5. ledger posting: same request twice, and two different requests
    acc = A.get(f"chart_of_accounts?legal_entity_id=eq.{ent}&select=id,code,account_type&is_active=eq.true&order=code")
    asset = next(a["id"] for a in acc if a["account_type"] == "asset"); equity = next(a["id"] for a in acc if a["account_type"] == "equity")
    lines = [{"account_id": asset, "debit": 1000}, {"account_id": equity, "credit": 1000}]
    j = lambda key: {"_entity": ent, "_date": day, "_description": "Concurrency test journal", "_lines": lines, "_reason": "Concurrency test in the test organization", "_idempotency_key": key}
    r1, r2 = race([(A, "post_manual_journal", j("j-same")), (A, "post_manual_journal", j("j-same"))])
    je = A.get(f"journal_entries?legal_entity_id=eq.{ent}&select=id")
    check("race.ledger_same_request_twice_posts_one_journal", len(je) == 1, f"1: {short(r1)} | 2: {short(r2)} | journals in the test entity {len(je)}")
    r1, r2 = race([(A, "post_manual_journal", j("j-x")), (A, "post_manual_journal", j("j-y"))])
    je = A.get(f"journal_entries?legal_entity_id=eq.{ent}&select=id,entry_number")
    jl = A.get(f"journal_lines?legal_entity_id=eq.{ent}&select=journal_entry_id,debit,credit")
    tot = {}
    for l in jl: tot[l["journal_entry_id"]] = tot.get(l["journal_entry_id"], 0) + float(l["debit"] or 0) - float(l["credit"] or 0)
    nums = [x.get("entry_number") for x in je]
    check("race.ledger_two_requests_post_two_balanced_journals", "ok" in r1 and "ok" in r2 and len(je) == 3 and all(abs(v) < 1e-9 for v in tot.values()) and len(set(nums)) == len(nums),
          f"1: {short(r1)} | 2: {short(r2)} | journals {len(je)}, all balanced {all(abs(v) < 1e-9 for v in tot.values())}, numbers unique {len(set(nums)) == len(nums)}")

    # ---- 6. approval of the day against a late shift opening (finding 5)
    B.must("daily_report_refresh", {"_station": s1, "_date": day})
    free = next(k for k in N if N[k] not in [N[v] for v in nz_of.values()])
    cur_tank = A.get(f"nozzle_tank_assignments?nozzle_id=eq.{N[free]}&effective_to=is.null&select=tank_id")[0]["tank_id"]
    reading = float(A.get(f"tank_book_balances?tank_id=eq.{cur_tank}&select=quantity")[0]["quantity"])
    ra, rb = race([(B, "daily_report_approve", {"_station": s1, "_date": day}), (A, "open_shift", open_args("Late", N[free], cur_tank, reading, "late-open"))])
    rep = B.rpc("daily_report_list", {"_station": s1, "_date": day, "_limit": 1})["ok"][0]
    sh = A.get(f"shifts?station_id=eq.{s1}&business_date=eq.{day}&select=name,status")
    unlocked = [x for x in sh if x["status"] != "locked"]
    consistent = (rep["status"] == "approved" and not unlocked and "error" in rb) or (rep["status"] != "approved" and "ok" in rb and "error" in ra)
    check("race.day_approval_vs_late_shift_opening", consistent, f"daily_report_approve: {short(ra)} | open_shift: {short(rb)} | day is {rep['status']}, shifts {[(x['name'], x['status']) for x in sh]}")
    if rep["status"] == "approved":
        r = A.rpc("open_shift", open_args("After lock", N[free], cur_tank, reading, "after-lock"))
        check("lock.open_after_day_approval_refused", "error" in r and "approved and locked" in r["error"], short(r))
        r = B.rpc("daily_report_approve", {"_station": s1, "_date": day})
        check("lock.duplicate_day_approval_changes_nothing", "ok" in r, short(r))

    # ---- 7. least privilege under a real attendant session (finding 1)
    money = C.get(f"shift_money_records?shift_id=eq.{shift}&select=id")
    r = C.session().get(f"{URL}/rest/v1/shifts?id=eq.{shift}&select=counted_cash", timeout=60)
    r2 = C.session().get(f"{URL}/rest/v1/reconciliation_runs?shift_id=eq.{shift}&select=result", timeout=60)
    v = C.rpc("shift_view", {"_shift": shift})["ok"]
    ev = C.get("pending_posting_events?select=id")
    srcs = sorted({x["source"] for x in C.get("reconciliation_results?select=source")})
    check("attendant.real_session_sees_no_money", money == [] and r.status_code in (401, 403) and r2.status_code in (401, 403) and v["can"] == {"cash": False, "sales": False} and v["money"] == {} and ev == [] and srcs == ["fuel_stock"]
          and all("money" not in x["result"] or x["result"]["money"] == {} for x in v["runs"]),
          f"money rows {len(money)}, cash column HTTP {r.status_code}, run figures HTTP {r2.status_code}, shift view can={v['can']}, accounting events {len(ev)}, result sources {srcs}")
    r = C.rpc("record_shift_money", {"_shift": shift, "_category": "sale_cash", "_amount": 1, "_details": {}, "_idempotency_key": "c-1"})
    check("attendant.real_session_cannot_record_money", "error" in r, short(r))
    anon = requests.get(f"{URL}/rest/v1/shifts?select=id&limit=1", headers={"apikey": KEY}, timeout=60)
    anon2 = requests.post(f"{URL}/rest/v1/rpc/ops_dashboard", headers={"apikey": KEY, "Content-Type": "application/json"}, data=json.dumps({"_org": org, "_from": day, "_to": day}), timeout=60)
    check("anon.no_table_or_function_access", anon.status_code in (401, 403) and anon2.status_code in (401, 403, 404), f"table HTTP {anon.status_code}, function HTTP {anon2.status_code}")

    passed = sum(1 for x in RESULTS if x["ok"]); failed = len(RESULTS) - passed
    print(f"RESULT passed={passed} failed={failed} skipped=0 organization={org}")
    json.dump({"run_utc": stamp, "organization_id": org, "passed": passed, "failed": failed, "skipped": 0, "checks": RESULTS}, open("docs/test-results/phase2_hardening_concurrency.json", "w"), indent=1)
    sys.exit(1 if failed else 0)

main()
