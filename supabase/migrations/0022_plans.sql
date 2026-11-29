-- Training plans with sections (e.g. Aufwärmen, Spiel, Abschluss) and saved templates ("Vorlagen") with their own name.
-- Templates belong to the coach, are never published and can be planned for any day as a new session.
alter table session_item add column if not exists section text check (length(section) <= 40);
alter table training_session add column if not exists template boolean not null default false;

create or replace function save_plan(p_token text, p_id uuid, p_title text, p_starts_at timestamptz, p_duration integer,
                                     p_place text, p_note text, p_items jsonb, p_template boolean) returns uuid
language plpgsql security definer set search_path = '' as $$
declare m public.member := public._me(p_token); sid uuid := p_id; tpl boolean := coalesce(p_template, false);
begin
  if m.role <> 'coach' then raise exception 'coach_only'; end if;
  if length(trim(coalesce(p_title, ''))) = 0 then raise exception 'invalid_title'; end if;
  if sid is null then
    insert into public.training_session (team_id, title, starts_at, duration_min, place, note, created_by, template)
    values (m.team_id, left(trim(p_title), 80), coalesce(p_starts_at, now()), coalesce(p_duration, 90), nullif(trim(p_place), ''), nullif(trim(p_note), ''), m.id, tpl)
    returning id into sid;
  else
    update public.training_session set title = left(trim(p_title), 80), starts_at = coalesce(p_starts_at, starts_at), duration_min = coalesce(p_duration, 90),
      place = nullif(trim(p_place), ''), note = nullif(trim(p_note), ''), template = tpl,
      status = case when tpl then 'draft' else status end
    where id = sid and team_id = m.team_id;
    if not found then raise exception 'not_found'; end if;
    delete from public.session_item where session_id = sid;
  end if;
  insert into public.session_item (session_id, post_id, position, minutes, note, section)
  select sid, (e->>'post_id')::uuid, (ord - 1)::int, nullif(e->>'minutes', '')::int, nullif(trim(e->>'note'), ''), left(nullif(trim(e->>'section'), ''), 40)
  from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) with ordinality as x(e, ord)
  where exists (select 1 from public.post p where p.id = (e->>'post_id')::uuid and p.team_id = m.team_id);
  return sid;
end $$;
revoke execute on function save_plan(text,uuid,text,timestamptz,integer,text,text,jsonb,boolean) from public;
grant execute on function save_plan(text,uuid,text,timestamptz,integer,text,text,jsonb,boolean) to anon, authenticated;

do $$
declare d text; n text;
begin
  -- sections and template flag in the list
  d := pg_get_functiondef('public.list_sessions(text)'::regprocedure);
  if d not like '%''section''%' then
    n := replace(replace(d, '''minutes'', i.minutes, ''note'', i.note)', '''minutes'', i.minutes, ''note'', i.note, ''section'', i.section)'),
                 '''place'', s.place, ''note'', s.note, ''status'', s.status,', '''place'', s.place, ''note'', s.note, ''status'', s.status, ''template'', s.template,');
    if n = d then raise exception 'list_sessions not patched'; end if; execute n;
  end if;
  -- templates are never published
  d := pg_get_functiondef('public.publish_session(text,uuid)'::regprocedure);
  if d not like '%not template%' then
    n := replace(d, 'and status = ''draft'';', 'and status = ''draft'' and not template;');
    if n <> d then execute n; end if;
  end if;
end $$;

-- publishing is the coach's choice: visible to the team or kept private, with or without a notification
alter table training_session add column if not exists notify boolean not null default true;
do $$
declare d text; n text;
begin
  d := pg_get_functiondef('public._on_session_publish()'::regprocedure);
  if d not like '%new.notify%' then
    n := replace(d, 'if new.status = ''published'' and (tg_op', 'if new.status = ''published'' and new.notify and (tg_op');
    if n = d then raise exception '_on_session_publish not patched'; end if; execute n;
  end if;
end $$;

create or replace function publish_plan(p_token text, p_id uuid, p_notify boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.member := public._me(p_token);
begin
  if m.role <> 'coach' then raise exception 'coach_only'; end if;
  update public.training_session set notify = coalesce(p_notify, true) where id = p_id and team_id = m.team_id and not template and status = 'draft';
  if not found then raise exception 'not_found'; end if;
  update public.training_session set status = 'published', published_at = now() where id = p_id;
end $$;

create or replace function unpublish_plan(p_token text, p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.member := public._me(p_token);
begin
  if m.role <> 'coach' then raise exception 'coach_only'; end if;
  update public.training_session set status = 'draft' where id = p_id and team_id = m.team_id and status = 'published';
  if not found then raise exception 'not_found'; end if;
end $$;
revoke execute on function publish_plan(text,uuid,boolean), unpublish_plan(text,uuid) from public;
grant execute on function publish_plan(text,uuid,boolean), unpublish_plan(text,uuid) to anon, authenticated;
