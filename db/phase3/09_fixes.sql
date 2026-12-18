-- Phase 3 stage 2 fixes found by the browser check.
--   * party_statement: the running balance is worked out before the rows are collected (it failed on every call).
--   * parties: one of two identical indexes removed.
create or replace function public.party_statement(_org uuid, _party uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare p public.parties; sc record;
begin
  select * into p from public.parties where id = _party and organization_id = _org;
  if not found then raise exception 'Record not found'; end if;
  select * into sc from public.finance_scope(_org, public.party_module(p.kind) || '.view', p.legal_entity_id, null);
  if not (p.legal_entity_id = any(sc.entity_ids)) then raise exception 'You do not have access to this information'; end if;
  return jsonb_build_object('id', p.id, 'name', p.name, 'kind', p.kind,
    'balance', public.dec2(coalesce((select sum(case when d.doc_type = 'invoice' then d.amount else -d.amount end) from public.party_documents d where d.party_id = p.id and d.status = 'posted'), 0)),
    'rows', (select coalesce(jsonb_agg(q.j order by q.doc_date desc, q.created_at desc), '[]'::jsonb) from (
        select d.doc_date, d.created_at, jsonb_build_object('id', d.id, 'doc_type', d.doc_type, 'doc_date', d.doc_date, 'due_date', d.due_date, 'number', d.number, 'description', d.description,
          'amount', public.dec2(d.amount), 'tax_amount', public.dec2(d.tax_amount), 'open', public.dec2(case when d.status = 'posted' then public.party_open(d.id) else 0 end), 'status', d.status,
          'entry_number', je.entry_number, 'journal_entry_id', d.journal_entry_id, 'created_by', pr.full_name, 'is_mine', d.created_by = auth.uid(),
          'approvals', (select count(*) from public.finance_approvals fa where fa.subject = 'supplier_payment' and fa.subject_id = d.id and fa.action = 'approved'),
          'approvals_needed', public.fin_required_approvals(d.legal_entity_id, 'supplier_payment', d.amount),
          'from_expense', d.source_expense_id is not null, 'reversal_reason', coalesce(d.reversal_reason, case when d.status = 'rejected' then d.decided_reason end),
          'balance', public.dec2(sum(case when d.status <> 'posted' then 0 when d.doc_type = 'invoice' then d.amount else -d.amount end) over (order by d.doc_date, d.created_at))) as j
        from public.party_documents d left join public.journal_entries je on je.id = d.journal_entry_id left join public.profiles pr on pr.id = d.created_by where d.party_id = p.id) q));
end $$;
drop index if exists public.parties_org_idx;
