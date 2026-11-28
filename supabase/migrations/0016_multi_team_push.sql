-- Apply AFTER 0015_admin (needs _guard_not_admin).
-- One person can be in several teams on the same phone (one profile per team).
-- A device (push token) may therefore be registered for several members at once.
alter table push_device drop constraint push_device_pkey;
alter table push_device add primary key (push_token, member_id);

create or replace function register_push(p_token text, p_push_token text, p_platform text)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare m public.member := public._me(p_token);
begin
  perform public._guard_not_admin(p_token);
  insert into public.push_device (push_token, member_id, platform) values (p_push_token, m.id, p_platform)
  on conflict (push_token, member_id) do update set platform = excluded.platform, last_seen = now();
  insert into public.notify_pref (member_id) values (m.id) on conflict do nothing;
end $$;

-- with p_token only that member's registration is removed (logging out of one team), without it all of the device's
drop function unregister_push(text);
create or replace function unregister_push(p_push_token text, p_token text default null)
returns void language plpgsql volatile security definer set search_path = '' as $$
declare m public.member;
begin
  if p_token is null then delete from public.push_device where push_token = p_push_token;
  else m := public._me(p_token); delete from public.push_device where push_token = p_push_token and member_id = m.id; end if;
end $$;
revoke execute on function unregister_push(text, text) from public;
grant execute on function unregister_push(text, text) to anon, authenticated;

-- merging two profiles that are registered on the same device must not collide on the new key
create or replace function _merge_members(p_keep uuid, p_drop uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare k public.member; d public.member;
begin
  select * into k from public.member where id = p_keep;
  select * into d from public.member where id = p_drop;
  if k.id is null or d.id is null or k.team_id <> d.team_id or k.id = d.id then raise exception 'not_found'; end if;
  update public.member_token set member_id = k.id where member_id = d.id;
  delete from public.push_device x where x.member_id = d.id
    and exists (select 1 from public.push_device y where y.member_id = k.id and y.push_token = x.push_token);
  update public.push_device set member_id = k.id where member_id = d.id;
  update public.post set submitter_id = k.id where submitter_id = d.id;
  insert into public.upvote (post_id, member_id, created_at)
    select u.post_id, k.id, u.created_at from public.upvote u join public.post p on p.id = u.post_id
    where u.member_id = d.id and p.submitter_id is distinct from k.id
    on conflict do nothing;
  delete from public.upvote where member_id = d.id;
  delete from public.upvote u using public.post p where u.post_id = p.id and u.member_id = k.id and p.submitter_id = k.id;
  update public.coach_review set coach_id = k.id where coach_id = d.id;
  update public.training_session set created_by = k.id where created_by = d.id;
  update public.workout_log set member_id = k.id where member_id = d.id;
  insert into public.session_rating (session_id, member_id, stars, comment, created_at)
    select session_id, k.id, stars, comment, created_at from public.session_rating where member_id = d.id
    on conflict do nothing;
  delete from public.session_rating where member_id = d.id;
  delete from public.member where id = d.id;
  update public.member set
    role = case when d.role = 'coach' then 'coach' else k.role end,
    login_code_hash = coalesce(k.login_code_hash, d.login_code_hash),
    share_key_hash = coalesce(k.share_key_hash, d.share_key_hash)
  where id = k.id;
end $$;
