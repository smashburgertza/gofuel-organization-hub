-- Read-only catalogue checks. Expected values are in the right-hand comments.
select 'tables_without_row_level_security' k, count(*)::text v                                        -- 0
  from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity
union all
select 'definer_functions_without_fixed_search_path', count(*)::text                                  -- 0
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public', 'app_tests') and p.prosecdef
    and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%')
union all
select 'functions_anonymous_visitors_can_call', coalesce(string_agg(p.proname, ','), 'none')          -- get_invitation
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
union all
select 'internal_functions_users_can_call', count(*)::text                                            -- 0
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname in ('post_journal', 'sync_profile', 'assert_scope', 'finance_lines', 'finance_scope', 'scope_currency')
    and has_function_privilege('authenticated', p.oid, 'execute')
union all
select 'table_wide_write_or_anonymous_read: ' || c.relname || ':' || r.rolname,                       -- only station_assignments:authenticated I,D
       concat_ws(',', case when has_table_privilege(r.rolname, c.oid, 'insert') then 'I' end, case when has_table_privilege(r.rolname, c.oid, 'update') then 'U' end,
                      case when has_table_privilege(r.rolname, c.oid, 'delete') then 'D' end, case when has_table_privilege(r.rolname, c.oid, 'truncate') then 'T' end)
  from pg_class c join pg_namespace n on n.oid = c.relnamespace cross join (select rolname from pg_roles where rolname in ('anon', 'authenticated')) r
  where n.nspname = 'public' and c.relkind in ('r', 'v')
    and (has_table_privilege(r.rolname, c.oid, 'insert') or has_table_privilege(r.rolname, c.oid, 'update') or has_table_privilege(r.rolname, c.oid, 'delete')
         or has_table_privilege(r.rolname, c.oid, 'truncate') or (r.rolname = 'anon' and has_table_privilege(r.rolname, c.oid, 'select')));
