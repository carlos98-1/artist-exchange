// daily-data: collects each artist's real listening numbers once a day and works out
// how much the artist's value should move at the next market open.
//
// Sources
//   Spotify monthly listeners  kworb.net/spotify/listeners.html (top 2,500 artists only)
//   Deezer fans                api.deezer.com/artist/{id}
//   Last.fm listeners, plays   ws.audioscrobbler.com (needs LASTFM_API_KEY)
//
// Each source that has numbers for both today and an earlier day gives a signal; the
// signals are blended with fixed weights, so if one source is missing or fails the
// others still move the price.
import { artists, authorised, db, json, londonDate } from "../_shared/common.ts";
import { dataReturn, deezerFans, kworbListeners, lastfm, type Row } from "../_shared/sources.ts";

Deno.serve(async (req) => {
  if (!(await authorised(req))) return json({ error: "Not allowed" }, 401);

  const day = londonDate();
  const list = await artists();
  const errors: string[] = [];
  const lfKey = Deno.env.get("LASTFM_API_KEY");
  if (!lfKey) errors.push("LASTFM_API_KEY is not set: skipping Last.fm");

  let spotify = new Map<string, number>();
  try {
    spotify = await kworbListeners();
  } catch (e) {
    errors.push(`kworb: ${e}`);
  }

  const results = [];
  for (const a of list) {
    const row: Row = {
      ticker: a.ticker,
      day,
      spotify_listeners: a.spotify_id ? spotify.get(a.spotify_id) ?? null : null,
      deezer_fans: null,
      lastfm_listeners: null,
      lastfm_plays: null,
    };
    if (a.deezer_id) {
      try {
        row.deezer_fans = await deezerFans(a.deezer_id);
      } catch (e) {
        errors.push(`deezer ${a.ticker}: ${e}`);
      }
    }
    if (lfKey && a.lastfm_name) {
      try {
        const l = await lastfm(a.lastfm_name, lfKey);
        if (l) {
          row.lastfm_listeners = l.listeners;
          row.lastfm_plays = l.plays;
        }
      } catch (e) {
        errors.push(`lastfm ${a.ticker}: ${e}`);
      }
    }

    const { data: hist } = await db
      .from("artist_metrics")
      .select("ticker,day,spotify_listeners,deezer_fans,lastfm_listeners,lastfm_plays,applied_at")
      .eq("ticker", a.ticker)
      .lte("day", day)
      .order("day", { ascending: false })
      .limit(3);
    const today = hist?.find((h) => h.day === day);
    if (today?.applied_at) {
      results.push({ ticker: a.ticker, skipped: "already applied at today's open" });
      continue;
    }
    const older = (hist ?? []).filter((h) => h.day < day) as Row[];
    const { r, signals } = dataReturn(row, older[0], older[1]);

    const { error } = await db.from("artist_metrics").upsert({
      ...row,
      data_return: r,
      detail: { signals, compared_with: older[0]?.day ?? null },
    });
    if (error) errors.push(`save ${a.ticker}: ${error.message}`);
    if (row.spotify_listeners) await db.from("artists").update({ listeners: row.spotify_listeners }).eq("ticker", a.ticker);
    results.push({ ticker: a.ticker, move: `${(r * 100).toFixed(2)}%`, signals });
    await new Promise((res) => setTimeout(res, 150)); // stay well inside Deezer and Last.fm rate limits
  }

  return json({ day, errors, results });
});
