-- Own videos: the person who shares a video upvotes it automatically and can take the upvote back
-- (e.g. after finding a better video). Self-upvotes never send a notification (see _on_upvote_insert).
do $$
declare d text; n text;
begin
  d := pg_get_functiondef('public.toggle_upvote(text,uuid)'::regprocedure);
  n := replace(d, E'  if p.submitter_id = m.id then raise exception ''own_post''; end if;\n', '');
  if n <> d then execute n; end if;
  d := pg_get_functiondef('public._merge_members(uuid,uuid)'::regprocedure);
  n := replace(replace(d, ' and p.submitter_id is distinct from k.id', ''),
       E'  delete from public.upvote u using public.post p where u.post_id = p.id and u.member_id = k.id and p.submitter_id = k.id;\n', '');
  if n <> d then execute n; end if;
end $$;

create or replace function _post_self_upvote() returns trigger
language plpgsql security definer set search_path = '' as $$
declare th int; md text;
begin
  if new.submitter_id is null then return new; end if;
  select upvote_threshold, mode into th, md from public.team where id = new.team_id;
  if md <> 'team' then return new; end if;
  insert into public.upvote (post_id, member_id) values (new.id, new.submitter_id) on conflict do nothing;
  if new.status = 'new' and th <= 1 then update public.post set status = 'relevant' where id = new.id; end if;
  return new;
end $$;
revoke execute on function _post_self_upvote() from public, anon, authenticated;
create or replace trigger post_self_upvote after insert on post for each row execute function _post_self_upvote();
