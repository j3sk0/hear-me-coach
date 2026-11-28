-- Team overview visible to every member: who is in the team and simple stats.
-- Anonymous posts never count towards a person's visible numbers (would de-anonymise),
-- except for the coach, who sees submitters anyway.
create or replace function team_overview(p_token text)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare m public.member := public._me(p_token); th int; is_coach boolean := m.role = 'coach';
begin
  select upvote_threshold into th from public.team where id = m.team_id;
  return jsonb_build_object(
    'threshold', th,
    'totals', (select jsonb_build_object(
        'members', (select count(*) from public.member x where x.team_id = m.team_id),
        'videos', count(*),
        'upvotes', coalesce(sum(v.n), 0),
        'reached', count(*) filter (where v.n >= th or p.status = 'adopted'),
        'adopted', count(*) filter (where p.status = 'adopted'),
        'done', (select count(*) from public.workout_log l join public.post q on q.id = l.post_id where q.team_id = m.team_id))
      from public.post p
      left join lateral (select count(*) n from public.upvote u where u.post_id = p.id) v on true
      where p.team_id = m.team_id),
    'members', coalesce((select jsonb_agg(r order by (r->>'score')::int desc, lower(r->>'name')) from (
      select jsonb_build_object(
        'name', x.name, 'role', x.role, 'joined', x.created_at, 'me', x.id = m.id,
        'videos', count(p.id),
        'upvotes_received', coalesce(sum(v.n), 0),
        'reached', count(p.id) filter (where v.n >= th or p.status = 'adopted'),
        'adopted', count(p.id) filter (where p.status = 'adopted'),
        'upvotes_given', (select count(*) from public.upvote u join public.post q on q.id = u.post_id
                          where u.member_id = x.id and q.team_id = m.team_id),
        'done', (select count(*) from public.workout_log l join public.post q on q.id = l.post_id
                 where l.member_id = x.id and q.team_id = m.team_id),
        'score', coalesce(sum(v.n), 0) + 3 * count(p.id) filter (where p.status = 'adopted') + count(p.id)) r
      from public.member x
      left join public.post p on p.submitter_id = x.id and p.team_id = m.team_id
                              and (not p.anonymous or is_coach or x.id = m.id)
      left join lateral (select count(*) n from public.upvote u where u.post_id = p.id) v on true
      where x.team_id = m.team_id
      group by x.id) s), '[]'::jsonb));
end $$;
revoke execute on function team_overview(text) from public;
grant execute on function team_overview(text) to anon, authenticated;
