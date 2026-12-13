// daily-data: collects each artist's real listening numbers once a day and works out
// how much the artist's value should move at the next market open.
//
// Sources
//   Spotify monthly listeners  kworb.net/spotify/listeners.html (top 2,500 artists only)
//   Deezer fans                api.deezer.com/artist/{id}
//   Last.fm listeners, plays   ws.audioscrobbler.com (needs LASTFM_API_KEY)
//   YouTube views, subscribers youtube/v3/channels (needs YOUTUBE_API_KEY)
//   Instagram followers        Graph API Business Discovery (needs META_ACCESS_TOKEN, IG_USER_ID)
//
// Each source that has numbers for both today and an earlier day gives a signal; the
// signals are blended with fixed weights, so if one source is missing or fails the
// others still move the price.
import { artists, authorised, db, json, londonDate, safely } from "../_shared/common.ts";
import { dataReturn, deezerFans, instagramProfile, kworbListeners, lastfm, type Row, youtubeStats } from "../_shared/sources.ts";

Deno.serve(safely(async (req) => {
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

  const ytKey = Deno.env.get("YOUTUBE_API_KEY");
  let youtube = new Map<string, { views: number; subs: number | null }>();
  const ytIds = list.map((a) => a.youtube_channel_id).filter((x): x is string => !!x);
  if (!ytKey) errors.push("YOUTUBE_API_KEY is not set: skipping YouTube");
  else if (ytIds.length) {
    try {
      youtube = await youtubeStats(ytIds, ytKey);
    } catch (e) {
      errors.push(`youtube: ${e}`);
    }
  }
  const igOn = !!(Deno.env.get("META_ACCESS_TOKEN") && Deno.env.get("IG_USER_ID"));
  if (!igOn) errors.push("META_ACCESS_TOKEN or IG_USER_ID is not set: skipping Instagram");

  const results = [];
  for (const a of list) {
    const row: Row = {
      ticker: a.ticker,
      day,
      spotify_listeners: a.spotify_id ? spotify.get(a.spotify_id) ?? null : null,
      deezer_fans: null,
      lastfm_listeners: null,
      lastfm_plays: null,
      youtube_views: a.youtube_channel_id ? youtube.get(a.youtube_channel_id)?.views ?? null : null,
      youtube_subs: a.youtube_channel_id ? youtube.get(a.youtube_channel_id)?.subs ?? null : null,
      instagram_followers: null,
    };
    if (igOn && a.instagram_username) {
      try {
        row.instagram_followers = (await instagramProfile(a.instagram_username)).followers_count;
      } catch (e) {
        errors.push(`${e}`);
      }
    }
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
      .select("ticker,day,spotify_listeners,deezer_fans,lastfm_listeners,lastfm_plays,youtube_views,youtube_subs,instagram_followers,applied_at")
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
}));
