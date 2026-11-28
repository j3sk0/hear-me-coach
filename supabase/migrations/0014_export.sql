-- Backups the app itself can hand out (the free Supabase tier has no automatic backups).
-- export_team: coach only, whole team incl. names (the coach sees them anyway). No codes or tokens.
-- export_me: any member, only their own data.
create or replace function export_team(p_token text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare m public.member := public._me(p_token); t public.team;
begin
  if m.role <> 'coach' then raise exception 'coach_only'; end if;
  select * into t from public.team where id = m.team_id;
  return jsonb_build_object(
    'format', 'hear-me-coach-backup', 'version', 1, 'exported_at', now(),
    'team', jsonb_build_object('name', t.name, 'sport', t.sport, 'mode', t.mode, 'threshold', t.upvote_threshold,
      'categories', coalesce((select jsonb_agg(c.name order by c.created_at, c.name) from public.category c where c.team_id = t.id), '[]'::jsonb)),
    'members', coalesce((select jsonb_agg(jsonb_build_object('name', x.name, 'role', x.role, 'joined', x.created_at) order by x.created_at)
                         from public.member x where x.team_id = t.id), '[]'::jsonb),
    'posts', coalesce((select jsonb_agg(jsonb_build_object(
        'url', p.url, 'platform', p.platform, 'title', p.title, 'category', p.category, 'status', p.status,
        'submitter', s.name, 'anonymous', p.anonymous, 'comment', p.comment, 'created_at', p.created_at,
        'upvotes', (select count(*) from public.upvote u where u.post_id = p.id),
        'voters', coalesce((select jsonb_agg(v.name order by v.name) from public.upvote u join public.member v on v.id = u.member_id where u.post_id = p.id), '[]'::jsonb),
        'done_count', (select count(*) from public.workout_log l where l.post_id = p.id),
        'review', (select jsonb_build_object('stars', r.stars, 'note', r.note, 'note_public', r.note_public, 'reason', r.reason)
                   from public.coach_review r where r.post_id = p.id)
      ) order by p.created_at) from public.post p left join public.member s on s.id = p.submitter_id where p.team_id = t.id), '[]'::jsonb),
    'sessions', coalesce((select jsonb_agg(jsonb_build_object(
        'title', e.title, 'starts_at', e.starts_at, 'duration_min', e.duration_min, 'place', e.place, 'note', e.note, 'status', e.status,
        'items', coalesce((select jsonb_agg(jsonb_build_object('url', q.url, 'title', q.title, 'minutes', i.minutes, 'note', i.note) order by i.position)
                           from public.session_item i join public.post q on q.id = i.post_id where i.session_id = e.id), '[]'::jsonb),
        'rating_avg', (select round(avg(r.stars)::numeric, 1) from public.session_rating r where r.session_id = e.id),
        'rating_count', (select count(*) from public.session_rating r where r.session_id = e.id),
        'comments', coalesce((select jsonb_agg(jsonb_build_object('stars', r.stars, 'comment', r.comment)) from public.session_rating r
                              where r.session_id = e.id and r.comment is not null), '[]'::jsonb)
      ) order by e.starts_at) from public.training_session e where e.team_id = t.id), '[]'::jsonb));
end $$;

create or replace function export_me(p_token text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare m public.member := public._me(p_token); t public.team;
begin
  select * into t from public.team where id = m.team_id;
  return jsonb_build_object(
    'format', 'hear-me-coach-personal', 'version', 1, 'exported_at', now(),
    'name', m.name, 'role', m.role, 'team', t.name, 'sport', t.sport,
    'my_posts', coalesce((select jsonb_agg(jsonb_build_object('url', p.url, 'title', p.title, 'category', p.category, 'status', p.status,
        'created_at', p.created_at, 'upvotes', (select count(*) from public.upvote u where u.post_id = p.id)) order by p.created_at)
      from public.post p where p.submitter_id = m.id), '[]'::jsonb),
    'my_upvotes', coalesce((select jsonb_agg(jsonb_build_object('url', p.url, 'title', p.title) order by u.created_at)
      from public.upvote u join public.post p on p.id = u.post_id where u.member_id = m.id), '[]'::jsonb),
    'my_log', coalesce((select jsonb_agg(jsonb_build_object('url', p.url, 'title', p.title, 'category', p.category, 'done_at', l.done_at, 'note', l.note) order by l.done_at)
      from public.workout_log l join public.post p on p.id = l.post_id where l.member_id = m.id), '[]'::jsonb));
end $$;
revoke execute on function export_team(text), export_me(text) from public;
grant execute on function export_team(text), export_me(text) to anon, authenticated;
