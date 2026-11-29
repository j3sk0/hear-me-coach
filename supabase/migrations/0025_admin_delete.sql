-- v1.22.0: Administrator kann Mannschaften und Vereine löschen.
create or replace function admin_delete_team(p_admin_token text, p_team_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare n text;
begin
  perform public._admin_require(p_admin_token);
  select name into n from public.team where id = p_team_id;
  if n is null then raise exception 'not_found'; end if;
  delete from public.team where id = p_team_id;
  insert into public.admin_log (event, detail) values ('delete_team', n);
end $$;

create or replace function admin_list_clubs(p_admin_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._admin_require(p_admin_token);
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'created_at', c.created_at,
      'teams', (select coalesce(jsonb_agg(t.name order by t.name), '[]'::jsonb) from public.team t where t.club_id = c.id),
      'board', (select count(*) from public.club_board b where b.club_id = c.id)) order by c.name) from public.club c), '[]'::jsonb);
end $$;

create or replace function admin_delete_club(p_admin_token text, p_club_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare n text;
begin
  perform public._admin_require(p_admin_token);
  select name into n from public.club where id = p_club_id;
  if n is null then raise exception 'not_found'; end if;
  delete from public.club where id = p_club_id;
  insert into public.admin_log (event, detail) values ('delete_club', n);
end $$;

revoke execute on function admin_delete_team(text,uuid), admin_list_clubs(text), admin_delete_club(text,uuid) from public;
grant execute on function admin_delete_team(text,uuid), admin_list_clubs(text), admin_delete_club(text,uuid) to anon, authenticated;
