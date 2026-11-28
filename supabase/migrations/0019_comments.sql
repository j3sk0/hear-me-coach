-- Comments on videos ("starke Passübung", "haben wir letzte Woche schon gemacht") with upvotes on comments.
create table if not exists post_comment (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references post(id) on delete cascade,
  member_id uuid not null references member(id) on delete cascade,
  body text not null check (length(trim(body)) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists post_comment_post on post_comment(post_id, created_at);
create table if not exists comment_vote (
  comment_id uuid not null references post_comment(id) on delete cascade,
  member_id uuid not null references member(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (comment_id, member_id)
);
alter table post_comment enable row level security;
alter table comment_vote enable row level security;
revoke all on post_comment, comment_vote from anon, authenticated;

create or replace function list_comments(p_token text, p_post_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m public.member := public._me(p_token);
begin
  if not exists (select 1 from public.post p where p.id = p_post_id and p.team_id = m.team_id) then raise exception 'not_found'; end if;
  return coalesce((select jsonb_agg(x order by x.votes desc, x.created_at) from (
    select c.id, c.body, c.created_at, a.name as author, (c.member_id = m.id) as mine,
           (select count(*) from public.comment_vote v where v.comment_id = c.id)::int as votes,
           exists (select 1 from public.comment_vote v where v.comment_id = c.id and v.member_id = m.id) as voted
      from public.post_comment c join public.member a on a.id = c.member_id where c.post_id = p_post_id) x), '[]'::jsonb);
end $$;

create or replace function add_comment(p_token text, p_post_id uuid, p_body text) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare m public.member;
begin
  perform public._guard_not_admin(p_token);
  m := public._me(p_token);
  if not exists (select 1 from public.post p join public.team t on t.id = p.team_id
                  where p.id = p_post_id and p.team_id = m.team_id and t.mode = 'team') then raise exception 'not_found'; end if;
  if length(trim(coalesce(p_body, ''))) = 0 then raise exception 'invalid_comment'; end if;
  insert into public.post_comment (post_id, member_id, body) values (p_post_id, m.id, left(trim(p_body), 500));
end $$;

create or replace function toggle_comment_vote(p_token text, p_comment_id uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare m public.member; c public.post_comment;
begin
  perform public._guard_not_admin(p_token);
  m := public._me(p_token);
  select pc.* into c from public.post_comment pc join public.post p on p.id = pc.post_id where pc.id = p_comment_id and p.team_id = m.team_id;
  if c.id is null then raise exception 'not_found'; end if;
  if c.member_id = m.id then raise exception 'own_post'; end if;
  if exists (select 1 from public.comment_vote v where v.comment_id = c.id and v.member_id = m.id) then
    delete from public.comment_vote where comment_id = c.id and member_id = m.id;
  else
    insert into public.comment_vote (comment_id, member_id) values (c.id, m.id);
  end if;
end $$;

create or replace function delete_comment(p_token text, p_comment_id uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare m public.member := public._me(p_token); c public.post_comment;
begin
  select pc.* into c from public.post_comment pc join public.post p on p.id = pc.post_id where pc.id = p_comment_id and p.team_id = m.team_id;
  if c.id is null then raise exception 'not_found'; end if;
  if c.member_id <> m.id and m.role <> 'coach' then raise exception 'not_allowed'; end if;
  delete from public.post_comment where id = c.id;
end $$;

revoke execute on function list_comments(text,uuid), add_comment(text,uuid,text), toggle_comment_vote(text,uuid), delete_comment(text,uuid) from public;
grant execute on function list_comments(text,uuid), add_comment(text,uuid,text), toggle_comment_vote(text,uuid), delete_comment(text,uuid) to anon, authenticated;

-- comment count in the list, comments in exports, comments survive merging duplicate members
do $$
declare d text; n text;
begin
  d := pg_get_functiondef('public.list_posts(text)'::regprocedure);
  if d not like '%as comments%' then
    n := replace(d, '(select count(*) from public.upvote u where u.post_id = p.id)::int as upvotes,',
      '(select count(*) from public.upvote u where u.post_id = p.id)::int as upvotes,
             (select count(*) from public.post_comment c where c.post_id = p.id)::int as comments,');
    if n = d then raise exception 'list_posts not patched'; end if; execute n;
  end if;
  d := pg_get_functiondef('public.export_me(text)'::regprocedure);
  if d not like '%my_comments%' then
    n := replace(d, '''my_log'', coalesce(', '''my_comments'', coalesce((select jsonb_agg(jsonb_build_object(''url'', p.url, ''title'', p.title, ''text'', c.body, ''created_at'', c.created_at) order by c.created_at)
      from public.post_comment c join public.post p on p.id = c.post_id where c.member_id = m.id), ''[]''::jsonb),
    ''my_log'', coalesce(');
    if n = d then raise exception 'export_me not patched'; end if; execute n;
  end if;
  d := pg_get_functiondef('public.export_team(text)'::regprocedure);
  if d not like '%discussion%' then
    n := replace(d, '''done_count'', (select count(*) from public.workout_log l where l.post_id = p.id),',
      '''done_count'', (select count(*) from public.workout_log l where l.post_id = p.id),
        ''discussion'', coalesce((select jsonb_agg(jsonb_build_object(''by'', a.name, ''text'', c.body, ''created_at'', c.created_at,
            ''votes'', (select count(*) from public.comment_vote cv where cv.comment_id = c.id)) order by c.created_at)
          from public.post_comment c left join public.member a on a.id = c.member_id where c.post_id = p.id), ''[]''::jsonb),');
    if n = d then raise exception 'export_team not patched'; end if; execute n;
  end if;
  d := pg_get_functiondef('public._merge_members(uuid,uuid)'::regprocedure);
  if d not like '%post_comment%' then
    n := replace(d, '  delete from public.member where id = d.id;',
      '  update public.post_comment set member_id = k.id where member_id = d.id;
  insert into public.comment_vote (comment_id, member_id, created_at)
    select v.comment_id, k.id, v.created_at from public.comment_vote v join public.post_comment c on c.id = v.comment_id
    where v.member_id = d.id and c.member_id <> k.id on conflict do nothing;
  delete from public.comment_vote where member_id = d.id;
  delete from public.comment_vote v using public.post_comment c where v.comment_id = c.id and v.member_id = k.id and c.member_id = k.id;
  delete from public.member where id = d.id;');
    if n = d then raise exception '_merge_members not patched'; end if; execute n;
  end if;
end $$;
