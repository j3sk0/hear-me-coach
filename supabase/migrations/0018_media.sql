-- Preview images and in-app player:
--  * after a post is created, the Edge Function "media" fetches title, preview image and player id on the server
--    and copies the image into Storage (bucket "thumbs", Frankfurt). The app shows only these copies.
--  * list_posts and discover also return embed_id, used by the in-app player.
alter table post add column if not exists embed_id text check (length(embed_id) <= 100);
alter table post add column if not exists media_checked_at timestamptz;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('thumbs', 'thumbs', true, 3000000, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = true, file_size_limit = 3000000, allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp'];

create or replace function _post_media_hook() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform net.http_post(url := 'https://ikmuivznwysbxlwxzxrd.supabase.co/functions/v1/media',
                        body := jsonb_build_object('post_id', new.id),
                        headers := '{"Content-Type": "application/json"}'::jsonb, timeout_milliseconds := 30000);
  return new;
exception when others then return new;   -- sharing must never fail because of previews
end $$;
revoke execute on function _post_media_hook() from public, anon, authenticated;
create or replace trigger post_media after insert on post for each row execute function _post_media_hook();

do $$
declare d text; n text;
begin
  d := pg_get_functiondef('public.list_posts(text)'::regprocedure);
  if d not like '%p.embed_id%' then
    n := replace(d, 'p.thumbnail_url, p.comment', 'p.thumbnail_url, p.embed_id, p.comment');
    if n = d then raise exception 'list_posts not patched'; end if;
    execute n;
  end if;
  d := pg_get_functiondef('public.discover(text,text,integer,text)'::regprocedure);
  if d not like '%as embed_id%' then
    n := replace(d, 'as thumbnail_url,', 'as thumbnail_url,
             (array_agg(embed_id order by (embed_id is null), created_at desc))[1] as embed_id,');
    if n = d then raise exception 'discover not patched'; end if;
    execute n;
  end if;
end $$;

-- once a day: remove preview images of deleted posts
select cron.schedule('hmc-thumb-cleanup', '23 3 * * *',
  $c$ select net.http_post(url := 'https://ikmuivznwysbxlwxzxrd.supabase.co/functions/v1/media', body := '{"cleanup": true}'::jsonb,
       headers := '{"Content-Type": "application/json"}'::jsonb, timeout_milliseconds := 60000) $c$);
