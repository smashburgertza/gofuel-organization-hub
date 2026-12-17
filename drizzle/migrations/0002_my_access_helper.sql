
create function public.my_access(_org uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'member_id', m.id,
    'grants', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', mr.id, 'role_key', r.key, 'role_name', r.name,
        'legal_entity_id', mr.legal_entity_id, 'station_id', mr.station_id,
        'permissions', (select coalesce(jsonb_agg(rp.permission_key), '[]'::jsonb) from public.role_permissions rp where rp.role_id = r.id)))
      from public.member_roles mr join public.roles r on r.id = mr.role_id
      where mr.member_id = m.id), '[]'::jsonb))
  from public.organization_members m
  join public.profiles p on p.id = m.user_id
  where m.organization_id = _org and m.user_id = auth.uid() and m.status = 'active' and not p.is_suspended
$$;
revoke execute on function public.my_access(uuid) from public, anon;
grant execute on function public.my_access(uuid) to authenticated, service_role;
