// Optional KI-Hilfe für Trainingspläne (OpenAI-kompatible API, vom Administrator eingetragen).
// Nur Coaches; geprüft über die Datenbank (_ai_access: Coach-Rolle, Limit 20/Stunde und Mannschaft).
// An die KI gehen nur Titel, Kategorien und Abschnittsnamen der gewählten Videos, keine Namen und keine Links.
import { createClient } from "npm:@supabase/supabase-js@2";

const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const CORS = { "access-control-allow-origin": "*", "access-control-allow-headers": "content-type, authorization, apikey", "access-control-allow-methods": "POST, OPTIONS" };
const out = (o: unknown, s = 200) => new Response(JSON.stringify(o), { status: s, headers: { ...CORS, "content-type": "application/json" } });
const clean = (s: unknown, n: number) => String(s ?? "").replace(/[\u0000-\u001f]/g, " ").slice(0, n);

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  try {
    const b = await req.json();
    const items = (Array.isArray(b.items) ? b.items : []).slice(0, 30).map((i: any) => ({ id: clean(i.id, 60), title: clean(i.title, 120), category: clean(i.category, 40), section: clean(i.section, 40) }));
    if (!items.length) return out({ error: "no_items" }, 400);
    const { data: cfg, error } = await sb.rpc("_ai_access", { p_token: String(b.token || "") });
    if (error) return out({ error: error.message }, error.message.includes("limit") ? 429 : 403);
    const total = Math.min(Math.max(parseInt(b.duration) || 90, 20), 300);
    const sys = "Du bist Assistent für Trainer im Amateursport. Ordne die Übungen zu einem sinnvollen Trainingsablauf (Aufwärmen, Technik, Hauptteil, Spiel, Abschluss, Cool-down) und verteile die Gesamtzeit. "
      + "Antworte NUR mit JSON: {\"items\":[{\"id\":\"...\",\"section\":\"...\",\"minutes\":10}],\"tip\":\"ein kurzer Satz\"}. Nutze alle IDs genau einmal, erfinde keine neuen.";
    const user = `Einheit: ${clean(b.title, 80)}, Gesamtdauer ${total} Minuten.\nÜbungen:\n` + items.map((i: any) => `- ${i.id}: ${i.title}${i.category ? ` [${i.category}]` : ""}${i.section ? ` (Abschnitt: ${i.section})` : ""}`).join("\n");
    const r = await fetch(`${cfg.url}/chat/completions`, {
      method: "POST", headers: { "content-type": "application/json", authorization: `Bearer ${cfg.key}` },
      body: JSON.stringify({ model: cfg.model, temperature: 0.3, messages: [{ role: "system", content: sys }, { role: "user", content: user }], response_format: { type: "json_object" } }),
      signal: AbortSignal.timeout(40000),
    });
    if (!r.ok) return out({ error: "ai_failed", status: r.status }, 502);
    const j = await r.json();
    let parsed: any = {};
    try { parsed = JSON.parse(String(j.choices?.[0]?.message?.content || "{}").replace(/^```json\s*|```$/g, "")); } catch { return out({ error: "ai_bad_answer" }, 502); }
    const ids = new Set(items.map((i: any) => i.id)), seen = new Set<string>();
    const res = (Array.isArray(parsed.items) ? parsed.items : []).filter((i: any) => ids.has(i.id) && !seen.has(i.id) && seen.add(i.id))
      .map((i: any) => ({ id: i.id, section: clean(i.section, 40) || null, minutes: Math.min(Math.max(parseInt(i.minutes) || 0, 0), 240) || null }));
    for (const i of items) if (!seen.has(i.id)) res.push({ id: i.id, section: i.section || null, minutes: null });
    return out({ items: res, tip: clean(parsed.tip, 300) });
  } catch (e) { return out({ error: "server" }, 500); }
});
