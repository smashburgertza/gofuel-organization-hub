-- Phase 1 database acceptance checks. Run as the database owner; the final RAISE rolls everything back.
-- Expected output: every item starts with "ok". Last run and results are recorded in docs/IMPLEMENTATION_STATUS.md.
do $$
declare
  _ent uuid := 'd0000000-0000-4000-8000-000000000002';
  _cash uuid; _rev uuid; _je uuid; _rv uuid; _r text := ''; _good jsonb;
begin
  select id into _cash from chart_of_accounts where legal_entity_id = _ent and code = '1010';
  select id into _rev from chart_of_accounts where legal_entity_id = _ent and code = '4010';
  _good := jsonb_build_array(jsonb_build_object('account_id', _cash, 'debit', 1000), jsonb_build_object('account_id', _rev, 'credit', 1000));

  begin perform post_journal(_ent, date '2026-12-10', 'T', 'test', 'u1', jsonb_build_array(jsonb_build_object('account_id', _cash, 'debit', 1000), jsonb_build_object('account_id', _rev, 'credit', 999)), null);
    _r := _r || 'FAIL unbalanced accepted; '; exception when others then _r := _r || 'ok unbalanced rejected; '; end;
  begin perform post_journal(_ent, date '2026-07-10', 'T', 'test', 'c1', _good, null);
    _r := _r || 'FAIL closed period accepted; '; exception when others then _r := _r || 'ok closed period rejected; '; end;
  _je := post_journal(_ent, date '2026-12-10', 'Test journal', 'test', 'd1', _good, null);
  begin perform post_journal(_ent, date '2026-12-10', 'Test journal', 'test', 'd1', _good, null);
    _r := _r || 'FAIL duplicate accepted; '; exception when others then _r := _r || 'ok duplicate rejected; '; end;
  begin update journal_entries set description = 'x' where id = _je; _r := _r || 'FAIL entry update accepted; '; exception when others then _r := _r || 'ok entry update rejected; '; end;
  begin update journal_lines set debit = 5 where journal_entry_id = _je and debit > 0; _r := _r || 'FAIL line update accepted; '; exception when others then _r := _r || 'ok line update rejected; '; end;
  begin delete from journal_lines where journal_entry_id = _je; _r := _r || 'FAIL line delete accepted; '; exception when others then _r := _r || 'ok line delete rejected; '; end;
  begin delete from journal_entries where id = _je; _r := _r || 'FAIL entry delete accepted; '; exception when others then _r := _r || 'ok entry delete rejected; '; end;
  _rv := post_journal(_ent, date '2026-12-11', 'Reversal', 'reversal', _je::text, jsonb_build_array(jsonb_build_object('account_id', _cash, 'credit', 1000), jsonb_build_object('account_id', _rev, 'debit', 1000)), null, 'test', _je);
  _r := _r || case when exists (select 1 from journal_entries where id = _je and reversed_by_entry_id = _rv and description = 'Test journal' and total_amount = 1000)
                    and (select count(*) from journal_lines where journal_entry_id = _je) = 2 then 'ok reversal preserves original; ' else 'FAIL reversal; ' end;
  begin update audit_logs set action = 'x' where id = (select id from audit_logs limit 1); _r := _r || 'FAIL audit update accepted; '; exception when others then _r := _r || 'ok audit update rejected; '; end;
  begin delete from audit_logs where id = (select id from audit_logs limit 1); _r := _r || 'FAIL audit delete accepted; '; exception when others then _r := _r || 'ok audit delete rejected; '; end;
  _r := _r || case when has_function_privilege('authenticated', 'public.post_journal(uuid,date,text,text,text,jsonb,uuid,text,uuid)', 'execute') then 'FAIL engine callable by users; ' else 'ok engine not callable by users; ' end;
  _r := _r || case when (select sum(debit) - sum(credit) from journal_lines) = 0
                    and not exists (select 1 from journal_lines group by journal_entry_id having sum(debit) <> sum(credit)) then 'ok every posted journal balances; ' else 'FAIL unbalanced journal exists; ' end;
  raise exception 'ROLLBACK_RESULTS %', _r;
end $$;

-- Tenant isolation: replace :outsider with the id of a confirmed account that belongs to no organization.
-- Expected: all counts 0 and every write/RPC refused.
-- do $$ ... set local role authenticated; set_config('request.jwt.claims', '{"sub":":outsider","role":"authenticated"}', true) ... $$;
