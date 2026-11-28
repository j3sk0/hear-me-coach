// Fetches title, preview image and player id for newly shared video links, on the server.
// Called by a database trigger after a post is created (and once a day for cleanup).
// The preview image is copied into Supabase Storage (Frankfurt), so the app never loads images
// from TikTok, Instagram or YouTube and users' IP addresses are not passed to them.
// No auth needed: it only works on posts that have not been processed yet, and cleanup only removes orphaned images.
import { createClient } from "npm:@supabase/supabase-js@2";

const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const UA = "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130 Mobile Safari/537.36";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

const BOT = "facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)";   // platforms serve og:image tags to link-preview bots
async function get(url: string, ms = 8000, ua = UA) {
  const c = new AbortController(); const t = setTimeout(() => c.abort(), ms);
  try { return await fetch(url, { headers: { "user-agent": ua, "accept-language": "de-DE,de;q=0.9" }, redirect: "follow", signal: c.signal }); }
  finally { clearTimeout(t); }
}
async function json(url: string) { try { const r = await get(url); return r.ok ? await r.json() : null; } catch { return null; } }
async function og(url: string) {
  try { const r = await get(url, 8000, BOT); if (!r.ok) return {}; const h = (await r.text()).slice(0, 400000); return { image: meta(h, "og:image"), title: meta(h, "og:title") }; }
  catch { return {}; }
}
function meta(html: string, prop: string) {
  const m = html.match(new RegExp(`<meta[^>]+(?:property|name)=["']${prop}["'][^>]*content=["']([^"']+)`, "i"))
        || html.match(new RegExp(`<meta[^>]+content=["']([^"']+)["'][^>]*(?:property|name)=["']${prop}["']`, "i"));
  return m ? m[1].replace(/&amp;/g, "&").replace(/&quot;/g, '"').replace(/&#39;/g, "'") : null;
}
const ytId = (u: string) => (u.match(/(?:youtube\.com\/(?:watch\?(?:.*&)?v=|shorts\/|embed\/|live\/)|youtu\.be\/)([A-Za-z0-9_-]{11})/) || [])[1] || null;
const igId = (u: string) => { const m = u.match(/instagram\.com\/(?:[^/]+\/)?(reels?|p|tv)\/([A-Za-z0-9_-]+)/); return m ? `${m[1] === "reels" ? "reel" : m[1]}/${m[2]}` : null; };
const ttId = (u: string) => (u.match(/\/(?:video|photo)\/(\d+)/) || [])[1] || null;

async function handle(id: string) {
  const { data: p } = await sb.from("post").select("id,url,platform,title,media_checked_at").eq("id", id).maybeSingle();
  if (!p || p.media_checked_at) return { id, skip: true };
  await sb.from("post").update({ media_checked_at: new Date().toISOString() }).eq("id", id);
  let url = p.url as string, title: string | null = null, thumb: string | null = null, embed: string | null = null;
  try {
    if (p.platform === "tiktok") {
      if (!ttId(url)) { try { const r = await get(url); url = r.url; await r.body?.cancel(); } catch { /* keep */ } }
      url = url.split('?')[0];
      const o = await json(`https://www.tiktok.com/oembed?url=${encodeURIComponent(url)}`);
      embed = ttId(url) || o?.embed_product_id || null; title = o?.title || null; thumb = o?.thumbnail_url || null;
      if (!thumb) { const g = await og(url); thumb = g.image || null; title = title || g.title || null; }
    } else if (p.platform === "youtube") {
      embed = ytId(url);
      const o = await json(`https://www.youtube.com/oembed?format=json&url=${encodeURIComponent(url)}`);
      title = o?.title || null; thumb = embed ? `https://i.ytimg.com/vi/${embed}/hqdefault.jpg` : (o?.thumbnail_url || null);
    } else {
      if (p.platform === "instagram") {
        if (!igId(url)) { try { const r = await get(url); url = r.url; await r.body?.cancel(); } catch { /* keep */ } }
        embed = igId(url);
      }
      const g = await og(url); thumb = g.image || null; title = g.title || null;
    }
  } catch { /* best effort */ }

  let stored: string | null = null;
  if (thumb && /^https:\/\//.test(thumb)) {
    try {
      const r = await get(thumb);
      const type = (r.headers.get("content-type") || "").split(";")[0];
      const buf = new Uint8Array(await r.arrayBuffer());
      if (r.ok && /^image\/(jpeg|png|webp)$/.test(type) && buf.length > 500 && buf.length < 3_000_000) {
        const path = `${id}.${type === "image/png" ? "png" : type === "image/webp" ? "webp" : "jpg"}`;
        const up = await sb.storage.from("thumbs").upload(path, buf, { contentType: type, upsert: true, cacheControl: "31536000" });
        if (!up.error) stored = sb.storage.from("thumbs").getPublicUrl(path).data.publicUrl;
      }
    } catch { /* ignore */ }
  }
  const upd: Record<string, unknown> = { thumbnail_url: stored, embed_id: embed };
  if (!p.title && title) upd.title = title.replace(/\s+/g, " ").trim().slice(0, 200);
  await sb.from("post").update(upd).eq("id", id);
  return { id, embed, thumb: !!stored, title: !!upd.title };
}

async function cleanup() {
  let removed = 0;
  for (let off = 0; off < 20000; off += 1000) {
    const { data: files } = await sb.storage.from("thumbs").list("", { limit: 1000, offset: off });
    if (!files || !files.length) break;
    const ids = files.map(f => f.name.split(".")[0]).filter(x => UUID.test(x));
    const { data: alive } = await sb.from("post").select("id").in("id", ids);
    const keep = new Set((alive || []).map(a => a.id));
    const gone = files.filter(f => !keep.has(f.name.split(".")[0])).map(f => f.name);
    if (gone.length) { await sb.storage.from("thumbs").remove(gone); removed += gone.length; off -= gone.length; }
    if (files.length < 1000) break;
  }
  return { removed };
}

Deno.serve(async (req) => {
  let body: any = {};
  try { body = await req.json(); } catch { /* empty */ }
  if (body.cleanup) return Response.json(await cleanup());
  const ids = (Array.isArray(body.post_ids) ? body.post_ids : [body.post_id]).filter((x: unknown) => typeof x === "string" && UUID.test(x)).slice(0, 25);
  const out = [];
  for (const id of ids) out.push(await handle(id).catch(e => ({ id, error: String(e) })));
  return Response.json(out);
});
