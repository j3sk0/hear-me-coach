-- v1.20.0: Feedback mit Bildern, Telegram/Discord-Hinweis, Aktivitäts-Badges, Vereinsnamen + "heißeste Videos",
-- Notiz-Abschnitte im Trainingsplan, optionale KI (OpenAI-kompatibel).

-- ---------- Trainingsplan: Notiz-Abschnitte ohne Video ----------
alter table session_item add column if not exists id bigint generated always as identity;
alter table session_item drop constraint if exists session_item_pkey;
alter table session_item add primary key (id);
alter table session_item alter column post_id drop not null;
create unique index if not exists session_item_unique_post on session_item (session_id, post_id) where post_id is not null;
alter table session_item drop constraint if exists session_item_content;
alter table session_item add constraint session_item_content check (post_id is not null or note is not null);

create or replace function save_plan(p_token text, p_id uuid, p_title text, p_starts_at timestamptz, p_duration int,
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
  select sid, nullif(e->>'post_id', '')::uuid, (ord - 1)::int, nullif(e->>'minutes', '')::int, left(nullif(trim(e->>'note'), ''), 300), left(nullif(trim(e->>'section'), ''), 40)
  from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) with ordinality as x(e, ord)
  where (nullif(e->>'post_id', '') is not null and exists (select 1 from public.post p where p.id = (e->>'post_id')::uuid and p.team_id = m.team_id))
     or (nullif(e->>'post_id', '') is null and nullif(trim(e->>'note'), '') is not null);
  return sid;
end $$;

do $$ declare d text; begin
  d := pg_get_functiondef('public.list_sessions(text)'::regprocedure);
  d := replace(d, 'from public.session_item i join public.post p on p.id = i.post_id', 'from public.session_item i left join public.post p on p.id = i.post_id');
  execute d;
end $$;

-- ---------- Feedback: Bilder ----------
create table if not exists feedback_image (
  id bigserial primary key,
  feedback_id bigint not null references feedback(id) on delete cascade,
  data text not null check (data like 'data:image/jpeg;base64,%' and length(data) <= 700000),
  created_at timestamptz not null default now());
create index if not exists feedback_image_fb on feedback_image (feedback_id);
alter table feedback_image enable row level security;
revoke all on feedback_image from anon, authenticated;

drop function if exists send_feedback(text, text, int, text, jsonb);
create or replace function send_feedback(p_token text, p_kind text, p_rating int, p_body text, p_context jsonb, p_images jsonb default null)
returns void language plpgsql security definer set search_path = '' as $$
declare m public.member; ctx jsonb; b text := left(nullif(trim(coalesce(p_body, '')), ''), 2000); fid bigint; img text;
begin
  if p_kind not in ('rating', 'idea', 'bug', 'error') then raise exception 'invalid_feedback'; end if;
  if p_kind = 'rating' and (p_rating is null or p_rating not between 1 and 5) then raise exception 'invalid_feedback'; end if;
  if p_kind in ('idea', 'bug', 'error') and b is null then raise exception 'invalid_feedback'; end if;
  if (select count(*) from public.feedback where last_at > now() - interval '1 hour') > 300 then return; end if;
  begin m := public._me(p_token); exception when others then m := null; end;
  ctx := jsonb_strip_nulls(jsonb_build_object('version', left(p_context->>'version', 20), 'device', left(p_context->>'device', 120),
           'view', left(p_context->>'view', 40), 'where', left(p_context->>'where', 300)));
  if p_kind = 'error' then
    update public.feedback set count = count + 1, last_at = now(), status = 'new'
     where kind = 'error' and body = b and coalesce(context->>'version', '') = coalesce(ctx->>'version', '') and last_at > now() - interval '7 days';
    if found then return; end if;
  end if;
  insert into public.feedback (kind, rating, body, context, member_id, team_id)
  values (p_kind, case when p_kind = 'rating' then p_rating end, b, ctx, m.id, m.team_id) returning id into fid;
  if p_kind <> 'error' and jsonb_typeof(p_images) = 'array' then
    for img in select jsonb_array_elements_text(p_images) limit 3 loop
      if img like 'data:image/jpeg;base64,%' and length(img) <= 700000 then
        insert into public.feedback_image (feedback_id, data) values (fid, img);
      end if;
    end loop;
  end if;
end $$;

do $$ declare d text; begin
  d := pg_get_functiondef('public.admin_list_feedback(text)'::regprocedure);
  d := replace(d, 'f.status, mb.name as member, t.name as team', 'f.status, mb.name as member, t.name as team, (select count(*) from public.feedback_image fi where fi.feedback_id = f.id)::int as images');
  execute d;
end $$;

create or replace function admin_feedback_images(p_admin_token text, p_id bigint) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._admin_require(p_admin_token);
  return coalesce((select jsonb_agg(data order by id) from public.feedback_image where feedback_id = p_id), '[]'::jsonb);
end $$;

-- ---------- Admin-Einstellungen: Telegram/Discord + KI ----------
alter table admin_config add column if not exists notify_discord text, add column if not exists notify_tg_token text, add column if not exists notify_tg_chat text,
  add column if not exists ai_url text, add column if not exists ai_model text, add column if not exists ai_key text;

create or replace function admin_get_settings(p_admin_token text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare c public.admin_config;
begin
  perform public._admin_require(p_admin_token);
  select * into c from public.admin_config where id = 1;
  return jsonb_build_object('discord', c.notify_discord is not null, 'telegram', c.notify_tg_token is not null and c.notify_tg_chat is not null,
    'ai_url', c.ai_url, 'ai_model', c.ai_model, 'ai_key', c.ai_key is not null);
end $$;

-- leere Zeichenkette löscht, null lässt unverändert
create or replace function admin_set_settings(p_admin_token text, p_discord text, p_tg_token text, p_tg_chat text, p_ai_url text, p_ai_model text, p_ai_key text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._admin_require(p_admin_token);
  if p_discord is not null and p_discord <> '' and p_discord !~ '^https://(discord|discordapp)\.com/api/webhooks/[0-9]+/[A-Za-z0-9_-]+$' then raise exception 'invalid_setting'; end if;
  if p_tg_token is not null and p_tg_token <> '' and p_tg_token !~ '^[0-9]{5,}:[A-Za-z0-9_-]{20,}$' then raise exception 'invalid_setting'; end if;
  if p_tg_chat is not null and p_tg_chat <> '' and p_tg_chat !~ '^-?[0-9]{3,20}$' then raise exception 'invalid_setting'; end if;
  if p_ai_url is not null and p_ai_url <> '' and p_ai_url !~ '^https://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._~/-]*)?$' then raise exception 'invalid_setting'; end if;
  if p_ai_model is not null and length(p_ai_model) > 80 then raise exception 'invalid_setting'; end if;
  update public.admin_config set
    notify_discord = case when p_discord is null then notify_discord else nullif(p_discord, '') end,
    notify_tg_token = case when p_tg_token is null then notify_tg_token else nullif(p_tg_token, '') end,
    notify_tg_chat = case when p_tg_chat is null then notify_tg_chat else nullif(p_tg_chat, '') end,
    ai_url = case when p_ai_url is null then ai_url else nullif(rtrim(p_ai_url, '/'), '') end,
    ai_model = case when p_ai_model is null then ai_model else nullif(trim(p_ai_model), '') end,
    ai_key = case when p_ai_key is null then ai_key else nullif(trim(p_ai_key), '') end
   where id = 1;
end $$;

create or replace function _feedback_notify() returns trigger language plpgsql security definer set search_path = '' as $$
declare c public.admin_config; txt text; who text;
begin
  select * into c from public.admin_config where id = 1;
  if c.notify_discord is null and (c.notify_tg_token is null or c.notify_tg_chat is null) then return new; end if;
  if new.kind = 'error' and (select count(*) from public.feedback where kind = 'error' and created_at > now() - interval '10 minutes') > 3 then return new; end if;
  select coalesce(mb.name, 'anonym') || coalesce(' (' || t.name || ')', '') into who
    from (select 1) x left join public.member mb on mb.id = new.member_id left join public.team t on t.id = new.team_id;
  txt := left(case new.kind when 'rating' then '⭐ Bewertung ' || new.rating || '/5' when 'idea' then '💡 Idee' when 'bug' then '🐞 Fehler' else '⚠️ Automatischer Fehler' end
    || ' von ' || coalesce(who, 'anonym') || coalesce(E'\n' || new.body, '') || E'\n(v' || coalesce(new.context->>'version', '?') || ')', 1800);
  if c.notify_discord is not null then
    perform net.http_post(url := c.notify_discord, body := jsonb_build_object('content', txt), headers := '{"Content-Type":"application/json"}'::jsonb);
  end if;
  if c.notify_tg_token is not null and c.notify_tg_chat is not null then
    perform net.http_post(url := 'https://api.telegram.org/bot' || c.notify_tg_token || '/sendMessage',
      body := jsonb_build_object('chat_id', c.notify_tg_chat, 'text', txt), headers := '{"Content-Type":"application/json"}'::jsonb);
  end if;
  return new;
exception when others then return new;
end $$;
drop trigger if exists feedback_notify on feedback;
create trigger feedback_notify after insert on feedback for each row execute function _feedback_notify();
revoke execute on function _feedback_notify() from public, anon, authenticated;

-- ---------- Aktivitäts-Badges ----------
create or replace function activity(p_token text, p_since jsonb) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare m public.member := public._me(p_token); sp timestamptz; st timestamptz; sm timestamptz;
begin
  sp := coalesce(nullif(p_since->>'pool', '')::timestamptz, now());
  st := coalesce(nullif(p_since->>'training', '')::timestamptz, now());
  sm := coalesce(nullif(p_since->>'team', '')::timestamptz, now());
  return jsonb_build_object(
    'pool', least(99,
      (select count(*) from public.post p where p.team_id = m.team_id and p.submitter_id is distinct from m.id and p.created_at > sp and p.status not in ('rejected', 'adopted'))
      + (select count(*) from public.upvote u join public.post p on p.id = u.post_id where p.team_id = m.team_id and u.member_id <> m.id and u.created_at > sp)),
    'training', least(99, (select count(*) from public.training_session s where s.team_id = m.team_id and not s.template and s.status = 'published'
                           and s.published_at > st and s.created_by is distinct from m.id)),
    'team', least(99, (select count(*) from public.member x where x.team_id = m.team_id and x.id <> m.id and x.created_at > sm)));
end $$;

-- ---------- Vereinsnamen in "Entdecken" (nur freiwillig) und "heißeste Videos" ----------
alter table team add column if not exists share_name boolean not null default false;
create or replace function set_share_name(p_token text, p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare m public.member := public._me(p_token);
begin
  if m.role <> 'coach' then raise exception 'coach_only'; end if;
  update public.team set share_name = coalesce(p_on, false) where id = m.team_id;
end $$;

do $$ declare d text; begin
  d := pg_get_functiondef('public._member_json(public.member)'::regprocedure);
  d := replace(d, '''share_discover'', t.share_discover,', '''share_discover'', t.share_discover, ''share_name'', t.share_name,');
  execute d;
  d := pg_get_functiondef('public.discover(text,text,integer,text)'::regprocedure);
  d := replace(d, 'select p.*, (select count(*) from public.upvote u where u.post_id = p.id) as ups,', 'select p.*, t.name as tname, t.share_name as sname, (select count(*) from public.upvote u where u.post_id = p.id) as ups,');
  d := replace(d, 'count(distinct team_id)::int as teams,', 'count(distinct team_id)::int as teams, coalesce(jsonb_agg(distinct tname) filter (where sname), ''[]''::jsonb) as clubs,');
  d := replace(d, 'case p_sort when ''training''', 'case p_sort when ''hot'' then upvotes when ''training''');
  execute d;
end $$;

-- ---------- KI (optional, OpenAI-kompatibel) ----------
create table if not exists ai_log (id bigserial primary key, team_id uuid not null, created_at timestamptz not null default now());
alter table ai_log enable row level security;
revoke all on ai_log from anon, authenticated;

create or replace function ai_status(p_token text) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare m public.member := public._me(p_token);
begin
  return m.role = 'coach' and exists (select 1 from public.admin_config where id = 1 and ai_url is not null and ai_key is not null and ai_model is not null);
end $$;

-- nur für die Edge Function (service_role): prüft Coach + Limit und liefert die Zugangsdaten
create or replace function _ai_access(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare m public.member := public._me(p_token); c public.admin_config;
begin
  if m.role <> 'coach' then raise exception 'coach_only'; end if;
  select * into c from public.admin_config where id = 1;
  if c.ai_url is null or c.ai_key is null or c.ai_model is null then raise exception 'ai_off'; end if;
  if (select count(*) from public.ai_log where team_id = m.team_id and created_at > now() - interval '1 hour') >= 20 then raise exception 'ai_limit'; end if;
  insert into public.ai_log (team_id) values (m.team_id);
  return jsonb_build_object('url', c.ai_url, 'model', c.ai_model, 'key', c.ai_key);
end $$;
revoke execute on function _ai_access(text) from public, anon, authenticated;
grant execute on function _ai_access(text) to service_role;

revoke execute on function send_feedback(text,text,int,text,jsonb,jsonb), admin_feedback_images(text,bigint), admin_get_settings(text),
  admin_set_settings(text,text,text,text,text,text,text), activity(text,jsonb), set_share_name(text,boolean), ai_status(text) from public;
grant execute on function send_feedback(text,text,int,text,jsonb,jsonb), admin_feedback_images(text,bigint), admin_get_settings(text),
  admin_set_settings(text,text,text,text,text,text,text), activity(text,jsonb), set_share_name(text,boolean), ai_status(text) to anon, authenticated;

-- Aufräumen: ai_log nach 7 Tagen
select cron.schedule('hmc-ailog-cleanup', '23 3 * * *', $c$ delete from public.ai_log where created_at < now() - interval '7 days' $c$);
