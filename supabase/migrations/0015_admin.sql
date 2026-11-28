-- Administrator above all coaches: one account with a password, can open any team (not solo collections)
-- and then works there with coach rights. Personal actions (own votes, posts, access code, ...) stay blocked.
--  * first setup needs a one-time setup code that only the project owner can read (table admin_setup in the dashboard)
--  * password stored as bcrypt hash, 5 wrong tries lock the login for 15 minutes
--  * sessions are random tokens stored hashed, valid 30 days

create table admin_config (
  id int primary key default 1 check (id = 1),
  password_hash text,
  failed int not null default 0,
  locked_until timestamptz,
  updated_at timestamptz not null default now()
);
insert into admin_config (id) values (1) on conflict do nothing;

create table admin_setup (code text primary key, created_at timestamptz not null default now());
insert into admin_setup (code)
select regexp_replace(upper(encode(extensions.gen_random_bytes(6), 'hex')), '(.{4})(.{4})(.{4})', '\1-\2-\3')
where not exists (select 1 from admin_config where password_hash is not null) and not exists (select 1 from admin_setup);

create table admin_session (
  token_hash text primary key,
  team_id uuid references team(id) on delete set null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  last_seen timestamptz not null default now()
);
create table admin_log (id bigserial primary key, at timestamptz not null default now(), event text not null, detail text);
alter table admin_config enable row level security;
alter table admin_setup enable row level security;
alter table admin_session enable row level security;
alter table admin_log enable row level security;
revoke all on admin_config, admin_setup, admin_session, admin_log from anon, authenticated;

create or replace function _admin_require(p_token text) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if p_token is null or not exists (select 1 from public.admin_session s where s.token_hash = public._hash(p_token) and s.expires_at > now()) then
    raise exception 'admin_required';
  end if;
end $$;

create or replace function _guard_not_admin(p_token text) returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if exists (select 1 from public.admin_session s where s.token_hash = public._hash(p_token) and s.expires_at > now()) then
    raise exception 'admin_not_allowed';
  end if;
end $$;

-- every existing function works for the administrator as soon as a team is opened: he acts as that team's (first) coach
create or replace function _me(p_token text) returns public.member
language plpgsql stable security definer set search_path = '' as $$
declare m public.member; a public.admin_session;
begin
  select mb.* into m from public.member_token t join public.member mb on mb.id = t.member_id
   where t.token_hash = public._hash(p_token);
  if m.id is not null then return m; end if;
  select * into a from public.admin_session s where s.token_hash = public._hash(p_token) and s.expires_at > now();
  if a.token_hash is not null and a.team_id is not null then
    select mb.* into m from public.member mb join public.team tm on tm.id = mb.team_id and tm.mode = 'team'
     where mb.team_id = a.team_id and mb.role = 'coach' order by mb.created_at limit 1;
    if m.id is not null then return m; end if;
  end if;
  raise exception 'not_authorized';
end $$;

-- personal actions are not available while acting as a coach: add the guard to each of these functions
do $$
declare r record; def text; nd text;
begin
  for r in select p.oid, p.proname from pg_proc p join pg_language l on l.oid = p.prolang
           where p.pronamespace = 'public'::regnamespace and l.lanname = 'plpgsql'
             and p.proname in ('add_post','leave_team','log_workout','new_login_code','new_share_key','rate_session',
                               'rename_me','set_notify_prefs','toggle_upvote','undo_workout','export_me','register_push')
  loop
    def := pg_get_functiondef(r.oid);
    if def like '%_guard_not_admin%' then continue; end if;
    nd := regexp_replace(def, E'\nbegin\n', E'\nbegin\n  perform public._guard_not_admin(p_token);\n');
    if nd = def then raise exception 'guard not inserted in %', r.proname; end if;
    execute nd;
  end loop;
end $$;

create or replace function _admin_new_session() returns text
language plpgsql volatile security definer set search_path = '' as $$
declare t text := 'adm_' || encode(extensions.gen_random_bytes(24), 'hex');
begin
  delete from public.admin_session where expires_at < now();
  insert into public.admin_session (token_hash, expires_at) values (public._hash(t), now() + interval '30 days');
  return t;
end $$;

create or replace function admin_status() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('configured', exists (select 1 from public.admin_config where password_hash is not null)) $$;

-- wrong attempts are returned (not raised) so that the counter is kept
create or replace function admin_setup(p_setup_code text, p_password text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare c public.admin_config; t text;
begin
  select * into c from public.admin_config where id = 1 for update;
  if c.password_hash is not null then return jsonb_build_object('ok', false, 'error', 'already_configured'); end if;
  if c.locked_until is not null and c.locked_until > now() then
    return jsonb_build_object('ok', false, 'error', 'locked', 'minutes', ceil(extract(epoch from (c.locked_until - now())) / 60)); end if;
  if length(coalesce(p_password, '')) < 10 then return jsonb_build_object('ok', false, 'error', 'weak_password'); end if;
  if not exists (select 1 from public.admin_setup s where s.code = upper(trim(coalesce(p_setup_code, '')))) then
    update public.admin_config set failed = case when failed + 1 >= 5 then 0 else failed + 1 end,
      locked_until = case when failed + 1 >= 5 then now() + interval '15 minutes' else locked_until end where id = 1;
    insert into public.admin_log (event) values ('setup_failed');
    return jsonb_build_object('ok', false, 'error', 'bad_setup_code');
  end if;
  update public.admin_config set password_hash = extensions.crypt(p_password, extensions.gen_salt('bf', 10)), failed = 0, locked_until = null, updated_at = now() where id = 1;
  delete from public.admin_setup;
  t := public._admin_new_session();
  insert into public.admin_log (event) values ('setup_done');
  return jsonb_build_object('ok', true, 'token', t);
end $$;

create or replace function admin_login(p_password text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare c public.admin_config; t text;
begin
  select * into c from public.admin_config where id = 1 for update;
  if c.password_hash is null then return jsonb_build_object('ok', false, 'error', 'not_configured'); end if;
  if c.locked_until is not null and c.locked_until > now() then
    return jsonb_build_object('ok', false, 'error', 'locked', 'minutes', ceil(extract(epoch from (c.locked_until - now())) / 60)); end if;
  if c.password_hash = extensions.crypt(coalesce(p_password, ''), c.password_hash) then
    update public.admin_config set failed = 0, locked_until = null where id = 1;
    t := public._admin_new_session();
    insert into public.admin_log (event) values ('login');
    return jsonb_build_object('ok', true, 'token', t);
  end if;
  update public.admin_config set failed = case when failed + 1 >= 5 then 0 else failed + 1 end,
    locked_until = case when failed + 1 >= 5 then now() + interval '15 minutes' else locked_until end where id = 1;
  insert into public.admin_log (event) values ('login_failed');
  return jsonb_build_object('ok', false, 'error', 'bad_password');
end $$;

create or replace function admin_logout(p_admin_token text) returns void
language sql volatile security definer set search_path = '' as $$
  delete from public.admin_session where token_hash = public._hash(p_admin_token) $$;

create or replace function admin_change_password(p_admin_token text, p_old text, p_new text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare c public.admin_config;
begin
  perform public._admin_require(p_admin_token);
  select * into c from public.admin_config where id = 1 for update;
  if c.locked_until is not null and c.locked_until > now() then return jsonb_build_object('ok', false, 'error', 'locked'); end if;
  if length(coalesce(p_new, '')) < 10 then return jsonb_build_object('ok', false, 'error', 'weak_password'); end if;
  if c.password_hash <> extensions.crypt(coalesce(p_old, ''), c.password_hash) then
    update public.admin_config set failed = case when failed + 1 >= 5 then 0 else failed + 1 end,
      locked_until = case when failed + 1 >= 5 then now() + interval '15 minutes' else locked_until end where id = 1;
    return jsonb_build_object('ok', false, 'error', 'bad_password');
  end if;
  update public.admin_config set password_hash = extensions.crypt(p_new, extensions.gen_salt('bf', 10)), failed = 0, updated_at = now() where id = 1;
  delete from public.admin_session where token_hash <> public._hash(p_admin_token);   -- other devices must log in again
  insert into public.admin_log (event) values ('password_changed');
  return jsonb_build_object('ok', true);
end $$;

create or replace function admin_list_teams(p_admin_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._admin_require(p_admin_token);
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', t.id, 'name', t.name, 'sport', t.sport, 'color', t.color, 'logo', t.logo, 'created_at', t.created_at,
      'members', (select count(*) from public.member m where m.team_id = t.id),
      'coaches', coalesce((select jsonb_agg(m.name order by m.created_at) from public.member m where m.team_id = t.id and m.role = 'coach'), '[]'::jsonb),
      'posts', (select count(*) from public.post p where p.team_id = t.id),
      'waiting', (select count(*) from public.post p where p.team_id = t.id and p.status = 'relevant'),
      'sessions', (select count(*) from public.training_session e where e.team_id = t.id),
      'last_activity', (select max(x) from (
          select max(p.created_at) x from public.post p where p.team_id = t.id
          union all select max(u.created_at) from public.upvote u join public.post p on p.id = u.post_id where p.team_id = t.id
          union all select max(e.created_at) from public.training_session e where e.team_id = t.id) q)
    ) order by lower(t.name)) from public.team t where t.mode = 'team'), '[]'::jsonb);
end $$;

create or replace function admin_team_members(p_admin_token text, p_team_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._admin_require(p_admin_token);
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name, 'role', m.role, 'joined', m.created_at,
      'videos', (select count(*) from public.post p where p.submitter_id = m.id)) order by (m.role = 'coach') desc, lower(m.name))
    from public.member m join public.team t on t.id = m.team_id and t.mode = 'team' where m.team_id = p_team_id), '[]'::jsonb);
end $$;

create or replace function admin_enter(p_admin_token text, p_team_id uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform public._admin_require(p_admin_token);
  if not exists (select 1 from public.team t where t.id = p_team_id and t.mode = 'team') then raise exception 'not_found'; end if;
  if not exists (select 1 from public.member m where m.team_id = p_team_id and m.role = 'coach') then raise exception 'no_coach'; end if;
  update public.admin_session set team_id = p_team_id, last_seen = now() where token_hash = public._hash(p_admin_token);
  insert into public.admin_log (event, detail) values ('enter_team', p_team_id::text);
end $$;

create or replace function admin_leave(p_admin_token text) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform public._admin_require(p_admin_token);
  update public.admin_session set team_id = null where token_hash = public._hash(p_admin_token);
end $$;

create or replace function admin_set_role(p_admin_token text, p_member_id uuid, p_role text) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare m public.member;
begin
  perform public._admin_require(p_admin_token);
  if p_role not in ('coach', 'player') then raise exception 'invalid_role'; end if;
  select mb.* into m from public.member mb join public.team t on t.id = mb.team_id and t.mode = 'team' where mb.id = p_member_id;
  if m.id is null then raise exception 'not_found'; end if;
  if p_role = 'player' and m.role = 'coach' and (select count(*) from public.member x where x.team_id = m.team_id and x.role = 'coach') <= 1 then
    raise exception 'last_coach'; end if;
  update public.member set role = p_role where id = m.id;
  insert into public.admin_log (event, detail) values ('set_role', m.id::text || ' -> ' || p_role);
end $$;

revoke execute on function admin_status(), admin_setup(text,text), admin_login(text), admin_logout(text), admin_change_password(text,text,text),
  admin_list_teams(text), admin_team_members(text,uuid), admin_enter(text,uuid), admin_leave(text), admin_set_role(text,uuid,text) from public;
grant execute on function admin_status(), admin_setup(text,text), admin_login(text), admin_logout(text), admin_change_password(text,text,text),
  admin_list_teams(text), admin_team_members(text,uuid), admin_enter(text,uuid), admin_leave(text), admin_set_role(text,uuid,text) to anon, authenticated;
-- internal helpers are not callable from outside
revoke execute on function _admin_require(text), _guard_not_admin(text), _admin_new_session() from public, anon, authenticated;
