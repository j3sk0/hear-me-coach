-- Feedback for the administrator: app ratings, ideas, bug reports from users, and automatic error reports from the app.
create table if not exists feedback (
  id bigserial primary key,
  created_at timestamptz not null default now(),
  last_at timestamptz not null default now(),
  kind text not null check (kind in ('rating', 'idea', 'bug', 'error')),
  rating int check (rating between 1 and 5),
  body text check (length(body) <= 2000),
  context jsonb not null default '{}'::jsonb,
  count int not null default 1,
  member_id uuid references member(id) on delete set null,
  team_id uuid references team(id) on delete set null,
  status text not null default 'new' check (status in ('new', 'done'))
);
create index if not exists feedback_new on feedback(status, last_at desc);
alter table feedback enable row level security;
revoke all on feedback from anon, authenticated;

create or replace function send_feedback(p_token text, p_kind text, p_rating int, p_body text, p_context jsonb) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare m public.member; ctx jsonb; b text := left(nullif(trim(coalesce(p_body, '')), ''), 2000);
begin
  if p_kind not in ('rating', 'idea', 'bug', 'error') then raise exception 'invalid_feedback'; end if;
  if p_kind = 'rating' and (p_rating is null or p_rating not between 1 and 5) then raise exception 'invalid_feedback'; end if;
  if p_kind in ('idea', 'bug', 'error') and b is null then raise exception 'invalid_feedback'; end if;
  if (select count(*) from public.feedback where last_at > now() - interval '1 hour') > 300 then return; end if;   -- flood guard
  begin m := public._me(p_token); exception when others then m := null; end;
  -- keep only harmless technical context
  ctx := jsonb_strip_nulls(jsonb_build_object('version', left(p_context->>'version', 20), 'device', left(p_context->>'device', 120),
           'view', left(p_context->>'view', 40), 'where', left(p_context->>'where', 300)));
  if p_kind = 'error' then
    update public.feedback set count = count + 1, last_at = now(), status = 'new'
     where kind = 'error' and body = b and coalesce(context->>'version', '') = coalesce(ctx->>'version', '') and last_at > now() - interval '7 days';
    if found then return; end if;
  end if;
  insert into public.feedback (kind, rating, body, context, member_id, team_id)
  values (p_kind, case when p_kind = 'rating' then p_rating end, b, ctx, m.id, m.team_id);
end $$;

create or replace function admin_list_feedback(p_admin_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._admin_require(p_admin_token);
  return jsonb_build_object(
    'new', (select count(*) from public.feedback where status = 'new'),
    'rating_avg', (select round(avg(rating)::numeric, 1) from public.feedback where kind = 'rating'),
    'rating_count', (select count(*) from public.feedback where kind = 'rating'),
    'items', coalesce((select jsonb_agg(x order by (x.status = 'new') desc, x.last_at desc) from (
       select f.id, f.created_at, f.last_at, f.kind, f.rating, f.body, f.context, f.count, f.status, mb.name as member, t.name as team
         from public.feedback f left join public.member mb on mb.id = f.member_id left join public.team t on t.id = f.team_id
        order by (f.status = 'new') desc, f.last_at desc limit 200) x), '[]'::jsonb));
end $$;

create or replace function admin_set_feedback(p_admin_token text, p_id bigint, p_status text) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform public._admin_require(p_admin_token);
  if p_status = 'delete' then delete from public.feedback where id = p_id; return; end if;
  if p_status not in ('new', 'done') then raise exception 'invalid_feedback'; end if;
  update public.feedback set status = p_status where id = p_id;
end $$;

revoke execute on function send_feedback(text,text,int,text,jsonb), admin_list_feedback(text), admin_set_feedback(text,bigint,text) from public;
grant execute on function send_feedback(text,text,int,text,jsonb), admin_list_feedback(text), admin_set_feedback(text,bigint,text) to anon, authenticated;

-- old feedback is not kept forever
select cron.schedule('hmc-feedback-cleanup', '41 3 * * *', $c$ delete from public.feedback where status = 'done' and last_at < now() - interval '180 days' $c$);
