// Shared helpers for the scheduled functions.
import { createClient } from "jsr:@supabase/supabase-js@2";

export const db = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
  { auth: { persistSession: false } },
);

export type Artist = {
  ticker: string;
  name: string;
  deezer_id: number | null;
  spotify_id: string | null;
  lastfm_name: string | null;
  news_query: string;
  gdelt_phrase: string | null;
  youtube_channel_id: string | null;
  instagram_username: string | null;
  listeners: number;
};

// Only pg_cron (which knows the secret stored in Vault) may run these functions.
export async function authorised(req: Request): Promise<boolean> {
  const given = req.headers.get("x-cron-secret");
  if (!given) return false;
  const { data, error } = await db.rpc("cron_secret");
  return !error && typeof data === "string" && data.length > 0 && data === given;
}

export async function artists(): Promise<Artist[]> {
  const { data, error } = await db
    .from("artists")
    .select("ticker,name,deezer_id,spotify_id,lastfm_name,news_query,gdelt_phrase,youtube_channel_id,instagram_username,listeners")
    .order("ticker");
  if (error) throw error;
  return data as Artist[];
}

export const UA = "artist-exchange-game/1.0 (fan-made game; github.com/carlos98-1/artist-exchange)";

export async function getText(url: string, ms = 20000): Promise<string> {
  const r = await fetch(url, { headers: { "User-Agent": UA }, signal: AbortSignal.timeout(ms) });
  if (!r.ok) throw new Error(`${r.status} from ${new URL(url).host}`);
  return await r.text();
}

export const londonDate = (d = new Date()) =>
  new Intl.DateTimeFormat("en-CA", { timeZone: "Europe/London" }).format(d); // YYYY-MM-DD

export const clamp = (v: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, v));

export const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body, null, 2), { status, headers: { "Content-Type": "application/json" } });

// Wraps a function so any crash comes back as a readable JSON error (pg_net keeps the
// response, so failed scheduled runs can be inspected in net._http_response).
export const safely = (fn: (req: Request) => Promise<Response>) => async (req: Request) => {
  try {
    return await fn(req);
  } catch (e) {
    console.error(e);
    const err = e instanceof Error ? `${e.name}: ${e.message}` : JSON.stringify(e);
    return json({ error: err }, 500);
  }
};
