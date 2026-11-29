-- v1.21.0: Verein als Ebene über den Mannschaften, mit Vorstand und Vereinspool.
create table if not exists club (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(name) between 2 and 60),
  board_code text not null unique,
  created_at timestamptz not null default now());
create table if not exists club_board (
  token_hash text primary key,
  club_id uuid not null references club(id) on delete cascade,
  name text not null check (length(name) between 1 and 60),
  created_at timestamptz not null default now());
alter table team add column if not exists club_id uuid references club(id) on delete set null;
alter table team add column if not exists share_club boolean not null default true;
create index if not exists team_club on team (club_id);
alter table club enable row level security; alter table club_board enable row level security;
revoke all on club, club_board from anon, authenticated;

create or replace function _club_me(p_token text) returns public.club_board
language plpgsql stable security definer set search_path = '' as $$
declare b public.club_board;
begin
  select * into b from public.club_board where token_hash = public._hash(coalesce(p_token, ''));
  if b.token_hash is null then raise exception 'not_authorized'; end if;
  return b;
end $$;

create or replace function _club_session(p_club uuid, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare tok text := encode(extensions.gen_random_bytes(24), 'hex'); c public.club;
begin
  insert into public.club_board (token_hash, club_id, name) values (public._hash(tok), p_club, left(trim(p_name), 60));
  select * into c from public.club where id = p_club;
  return jsonb_build_object('token', tok, 'club', jsonb_build_object('id', c.id, 'name', c.name, 'board_code', c.board_code));
end $$;

create or replace function create_club(p_club_name text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.club;
begin
  if length(trim(coalesce(p_club_name, ''))) < 2 or length(trim(coalesce(p_name, ''))) < 1 then raise exception 'invalid_name'; end if;
  insert into public.club (name, board_code) values (left(trim(p_club_name), 60), public._code()) returning * into c;
  return public._club_session(c.id, p_name);
end $$;

create or replace function join_club_board(p_board_code text, p_name text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c public.club;
begin
  select * into c from public.club where board_code = upper(trim(coalesce(p_board_code, '')));
  if c.id is null then raise exception 'invalid_code'; end if;
  if length(trim(coalesce(p_name, ''))) < 1 then raise exception 'invalid_name'; end if;
  return public._club_session(c.id, p_name);
end $$;

create or replace function club_overview(p_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare b public.club_board := public._club_me(p_token); c public.club;
begin
  select * into c from public.club where id = b.club_id;
  return jsonb_build_object('id', c.id, 'name', c.name, 'board_code', c.board_code, 'me', b.name,
    'board', (select count(*) from public.club_board x where x.club_id = c.id),
    'teams', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'sport', t.sport, 'share_club', t.share_club,
        'player_code', t.player_code, 'coach_code', t.coach_code,
        'players', (select count(*) from public.member m where m.team_id = t.id and m.role = 'player'),
        'coaches', coalesce((select jsonb_agg(m.name order by m.name) from public.member m where m.team_id = t.id and m.role = 'coach'), '[]'::jsonb),
        'videos', (select count(*) from public.post p where p.team_id = t.id),
        'trainings', (select count(*) from public.training_session s where s.team_id = t.id and not s.template and s.status = 'published' and s.starts_at > now() - interval '30 days'))
        order by t.sport, t.name) from public.team t where t.club_id = c.id and t.mode = 'team'), '[]'::jsonb));
end $$;

create or replace function club_add_team(p_token text, p_coach_code text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b public.club_board := public._club_me(p_token); t public.team;
begin
  select * into t from public.team where coach_code = upper(trim(coalesce(p_coach_code, ''))) and mode = 'team';
  if t.id is null then raise exception 'invalid_code'; end if;
  if t.club_id is not null and t.club_id <> b.club_id then raise exception 'in_other_club'; end if;
  update public.team set club_id = b.club_id where id = t.id;
  return jsonb_build_object('name', t.name);
end $$;

create or replace function club_remove_team(p_token text, p_team_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare b public.club_board := public._club_me(p_token);
begin
  update public.team set club_id = null where id = p_team_id and club_id = b.club_id;
  if not found then raise exception 'not_found'; end if;
end $$;

create or replace function club_team_members(p_token text, p_team_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare b public.club_board := public._club_me(p_token);
begin
  if not exists (select 1 from public.team where id = p_team_id and club_id = b.club_id) then raise exception 'not_found'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name, 'role', m.role, 'joined', m.created_at,
      'videos', (select count(*) from public.post p where p.submitter_id = m.id)) order by m.role, lower(m.name)) from public.member m where m.team_id = p_team_id), '[]'::jsonb);
end $$;

create or replace function club_set_role(p_token text, p_member_id uuid, p_role text) returns void
language plpgsql security definer set search_path = '' as $$
declare b public.club_board := public._club_me(p_token); m public.member;
begin
  if p_role not in ('coach', 'player') then raise exception 'invalid_role'; end if;
  select mb.* into m from public.member mb join public.team t on t.id = mb.team_id where mb.id = p_member_id and t.club_id = b.club_id and t.mode = 'team';
  if m.id is null then raise exception 'not_found'; end if;
  if p_role = 'player' and m.role = 'coach' and (select count(*) from public.member x where x.team_id = m.team_id and x.role = 'coach') <= 1 then raise exception 'last_coach'; end if;
  update public.member set role = p_role where id = m.id;
end $$;

create or replace function club_rename(p_token text, p_name text) returns void
language plpgsql security definer set search_path = '' as $$
declare b public.club_board := public._club_me(p_token);
begin
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'invalid_name'; end if;
  update public.club set name = left(trim(p_name), 60) where id = b.club_id;
end $$;

create or replace function _club_trends(p_club uuid, p_my uuid, p_days int, p_sort text) returns jsonb
language sql stable security definer set search_path = '' as $$
  with ps as (
    select p.url_key, p.url, p.platform, p.title, p.thumbnail_url, p.embed_id, p.category, p.team_id, p.created_at, p.status, t.name as tname,
      (select count(*) from public.upvote u where u.post_id = p.id) as ups, (select count(*) from public.workout_log l where l.post_id = p.id) as dones
    from public.post p join public.team t on t.id = p.team_id
    where t.club_id = p_club and (t.share_club or t.id = p_my) and p.status <> 'rejected'
      and (p_days is null or p.created_at >= now() - make_interval(days => p_days))),
  agg as (
    select url_key, (array_agg(url order by created_at))[1] as url, (array_agg(platform order by created_at))[1] as platform,
      (array_agg(title order by (title is null), created_at))[1] as title,
      (array_agg(thumbnail_url order by (thumbnail_url is null), created_at desc))[1] as thumbnail_url,
      (array_agg(embed_id order by (embed_id is null), created_at desc))[1] as embed_id,
      mode() within group (order by category) as category,
      count(distinct team_id)::int as teams, coalesce(sum(ups), 0)::int as upvotes,
      count(distinct team_id) filter (where status = 'adopted')::int as adopted_teams, coalesce(sum(dones), 0)::int as done,
      max(created_at) as last_shared, jsonb_agg(distinct tname) as clubs, coalesce(bool_or(team_id = p_my), false) as in_my_team
    from ps group by url_key)
  select coalesce(jsonb_agg(to_jsonb(r) - 'url_key' - 'score' order by r.score desc, r.last_shared desc), '[]'::jsonb)
  from (select *, case p_sort when 'hot' then upvotes when 'training' then adopted_teams * 10 + done when 'new' then extract(epoch from last_shared)
                              else upvotes + adopted_teams * 3 end as score
        from agg where upvotes > 0 or adopted_teams > 0 or p_sort = 'new' order by score desc, last_shared desc limit 100) r
$$;
revoke execute on function _club_trends(uuid, uuid, int, text), _club_me(text), _club_session(uuid, text) from public, anon, authenticated;

create or replace function club_trends(p_token text, p_days int, p_sort text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare b public.club_board := public._club_me(p_token);
begin return public._club_trends(b.club_id, null, p_days, p_sort); end $$;

create or replace function club_pool(p_token text, p_days int, p_sort text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m public.member := public._me(p_token); cid uuid;
begin
  select club_id into cid from public.team where id = m.team_id;
  if cid is null then raise exception 'no_club'; end if;
  return public._club_trends(cid, m.team_id, p_days, p_sort);
end $$;

create or replace function set_share_club(p_token text, p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.member := public._me(p_token);
begin
  if m.role <> 'coach' then raise exception 'coach_only'; end if;
  update public.team set share_club = coalesce(p_on, true) where id = m.team_id;
end $$;

do $$ declare d text; begin
  d := pg_get_functiondef('public._member_json(public.member)'::regprocedure);
  d := replace(d, '''share_name'', t.share_name,', '''share_name'', t.share_name, ''share_club'', t.share_club, ''club'', (select c.name from public.club c where c.id = t.club_id),');
  execute d;
end $$;

revoke execute on function create_club(text,text), join_club_board(text,text), club_overview(text), club_add_team(text,text), club_remove_team(text,uuid),
  club_team_members(text,uuid), club_set_role(text,uuid,text), club_rename(text,text), club_trends(text,int,text), club_pool(text,int,text), set_share_club(text,boolean) from public;
grant execute on function create_club(text,text), join_club_board(text,text), club_overview(text), club_add_team(text,text), club_remove_team(text,uuid),
  club_team_members(text,uuid), club_set_role(text,uuid,text), club_rename(text,text), club_trends(text,int,text), club_pool(text,int,text), set_share_club(text,boolean) to anon, authenticated;
