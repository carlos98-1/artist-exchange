// news: finds new real headlines about each artist, rates them, and stores the price move
// each one causes. The market applies the moves straight away while it's open, or at the
// next open if it's closed.
//
// Sources: GDELT first (one combined search for every artist with a distinctive name),
// then Google News for artists GDELT found nothing on this run.
// Rating: Gemini (GEMINI_API_KEY, free tier) judges whether each headline is really about
// the musician and how good or bad it is for them; keyword rules take over if Gemini fails.
import { artists, authorised, db, json, safely } from "../_shared/common.ts";
import { gdelt, gemini, googleNews, instagramPosts, type Item, keywords, PER_ARTIST, type Rating, WINDOW_H } from "../_shared/sources.ts";

// ---------- main ----------

Deno.serve(safely(async (req) => {
  if (!(await authorised(req))) return json({ error: "Not allowed" }, 401);
  const started = Date.now();
  const list = await artists();
  const byTicker = new Map(list.map((a) => [a.ticker, a]));
  const errors: string[] = [];

  let found: Item[] = [];
  try {
    found = await gdelt(list);
  } catch (e) {
    errors.push(`gdelt: ${e}`);
  }
  // Google News for artists GDELT had nothing on: four at a time, and no new requests after
  // 90 seconds, so the whole run stays well inside the 150-second limit on Edge Functions.
  const covered = new Set(found.map((i) => i.ticker));
  // Shuffled, so if the time budget runs out it's different artists that wait for the next hour.
  const queue = list.filter((x) => !covered.has(x.ticker)).sort(() => Math.random() - 0.5);
  const stopAt = started + 90_000;
  const worker = async () => {
    for (let a = queue.shift(); a; a = queue.shift()) {
      if (Date.now() > stopAt) {
        errors.push(`google: out of time, skipped ${queue.length + 1} artists`);
        queue.length = 0;
        return;
      }
      try {
        found.push(...(await googleNews(a)));
      } catch (e) {
        errors.push(`google ${a.ticker}: ${e}`);
      }
      await new Promise((r) => setTimeout(r, 250));
    }
  };
  await Promise.all(Array.from({ length: 4 }, worker));

  // Instagram music news pages (skipped until the Meta token is set)
  if (Deno.env.get("META_ACCESS_TOKEN") && Deno.env.get("IG_USER_ID")) {
    const { data: pages } = await db.from("social_sources").select("username").eq("platform", "instagram").eq("enabled", true);
    const ig = await instagramPosts((pages ?? []).map((p) => p.username), list);
    found.push(...ig.items);
    const now = new Date().toISOString();
    for (const u of ig.ok) await db.from("social_sources").update({ last_ok: now, last_error: null }).eq("username", u);
    for (const f of ig.failed) {
      await db.from("social_sources").update({ last_error: f.error }).eq("username", f.page);
      errors.push(f.error);
    }
  }

  // keep new, recent headlines only
  const since = Date.now() - WINDOW_H * 3600e3;
  const { data: seen } = await db.from("news").select("url").in("url", found.map((i) => i.url));
  const seenUrls = new Set((seen ?? []).map((r) => r.url));
  const fresh: Item[] = [];
  const perArtist = new Map<string, number>();
  for (const i of found.sort((a, b) => (b.published_at ?? "").localeCompare(a.published_at ?? ""))) {
    if (!i.url || !i.headline || seenUrls.has(i.url)) continue;
    if (i.published_at && Date.parse(i.published_at) < since) continue;
    const n = perArtist.get(i.ticker) ?? 0;
    if (n >= PER_ARTIST) continue;
    perArtist.set(i.ticker, n + 1);
    seenUrls.add(i.url);
    fresh.push({ ...i, id: fresh.length + 1 });
  }
  if (!fresh.length) return json({ new: 0, errors });

  let ratings: Rating[];
  let ratedBy = "gemini";
  try {
    ratings = await gemini(fresh, byTicker);
  } catch (e) {
    errors.push(`${e}`);
    ratings = keywords(fresh, byTicker);
    ratedBy = "keywords";
  }
  const rating = new Map(ratings.map((r) => [r.id, r]));

  // Price move per artist for this batch. Several good headlines add up, but with
  // diminishing effect (tanh), and smaller artists move more than big ones.
  const rows = [];
  for (const [ticker, items] of Map.groupBy(fresh, (i) => i.ticker)) {
    const a = byTicker.get(ticker)!;
    const rated = items.map((i) => ({ i, r: rating.get(i.id) ?? { id: i.id, relevant: false, score: 0 } }));
    // Instagram posts count half as much as news headlines, so one viral post can't dominate.
    const weight = (i: Item) => (i.feed === "instagram" ? 0.5 : 1);
    const total = rated.reduce((m, x) => m + (x.r.relevant ? x.r.score * weight(x.i) : 0), 0);
    const size = Math.min(3, Math.pow(1e7 / a.listeners, 0.2) + 0.4);
    const move = 0.03 * size * Math.tanh(total / 2); // ±3% for a big artist, up to ±9% for the smallest
    for (const { i, r } of rated) {
      rows.push({
        ticker, headline: i.headline.slice(0, 400), url: i.url, source: i.source, feed: i.feed, published_at: i.published_at,
        relevant: r.relevant, score: r.score, rated_by: ratedBy,
        impact: total && r.relevant ? +(move * r.score * weight(i) / total).toFixed(6) : 0,
      });
    }
  }
  const { error } = await db.from("news").upsert(rows, { onConflict: "url", ignoreDuplicates: true });
  if (error) errors.push(`save: ${error.message}`);

  return json({
    new: rows.length,
    relevant: rows.filter((r) => r.relevant).length,
    rated_by: ratedBy,
    moves: Object.fromEntries(
      [...Map.groupBy(rows, (r) => r.ticker)].map(([t, rs]) => [t, `${(rs.reduce((m, r) => m + r.impact, 0) * 100).toFixed(2)}%`]),
    ),
    errors,
  });
}));
