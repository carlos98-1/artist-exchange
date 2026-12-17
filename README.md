# Artist Marketplace

A shared fantasy stock market for music artists. Every player starts with £10,000 of pretend money and
trades shares in 50 artists. There's one market for everyone, open Monday to Friday, 08:00 to 16:30 UK time.

Prices move for three real reasons only:

1. **Players' trades.** Buying pushes a price up and selling pushes it down. The price follows
   `price × e^(shares ÷ 8,000)`, so a trade costs the area under that curve and buying then
   immediately selling the same shares returns the same money. The same number of shares moves every
   artist by the same percentage, but small artists are cheaper, so less money moves them.
2. **Real listening data, every morning.** Before the open, the server collects:
   - Spotify monthly listeners from [kworb.net](https://kworb.net/spotify/listeners.html) (only for artists in its top 2,500);
   - fan counts from the [Deezer API](https://developers.deezer.com/api);
   - play counts from the [Last.fm API](https://www.last.fm/api);
   - channel views and subscribers from the [YouTube Data API](https://developers.google.com/youtube/v3);
   - follower counts from the [Instagram Graph API](https://developers.facebook.com/docs/instagram-platform)
     (Business Discovery, so only artists with Business or Creator accounts).

   The change since the previous day moves each artist's value at the open:

   | Signal | Weight |
   |---|---|
   | Spotify listeners | 35% |
   | YouTube view momentum | 20% |
   | Last.fm play momentum | 15% |
   | Deezer fans | 10% |
   | Instagram followers | 10% |
   | YouTube subscribers | 10% |

   Small fan, follower and subscriber counts count for less. If a source fails or an artist isn't on it,
   the others carry on, but an artist with only one or two sources moves less.
3. **Real news, every hour.** Headlines come from [GDELT](https://www.gdeltproject.org/), with Google News
   as a fallback for artists GDELT has nothing on. Google's free Gemini API (Flash-Lite) judges whether
   each headline is really about the musician and rates it from very bad (−2) to very good (+2).
   If Gemini isn't available, simple keyword rules take over. News moves smaller artists more than big ones.
   Posts from Instagram music news pages (RapTV, GRM Daily, Link Up TV and others, listed in the
   `social_sources` table) that name an artist are rated the same way and count half as much as headlines.

Each morning prices also drift 15% of the way back towards the value the real data supports, so
players can't hold a price up forever. Starting prices are √(Spotify monthly listeners on the day an artist was listed) ÷ 20.

## How it's built

| Part | What it does |
|---|---|
| `index.html` | The app: market, portfolio, news and leaderboard. Live prices over Supabase Realtime |
| `sw.js`, `manifest.webmanifest`, `icons/`, `fonts/` | Installable app (PWA), opens offline with the last prices seen |
| `vendor/supabase-2.120.0.js` | Supabase JS client (MIT), bundled so the app needs no CDN |
| `supabase/migrations/0001_market.sql` | Tables, row level security, trading hours, `trade`, `join_game`, `leaderboard`, daily open and close |
| `supabase/migrations/0002_seed.sql` | The first 28 artists and their IDs on each data source |
| `supabase/migrations/0006_more_artists.sql` | 22 more artists, added 17 December 2026 |
| `supabase/migrations/0003_schedule.sql` | pg_cron jobs: market tick every minute, data at 06:05 UTC, news at 10 past each hour |
| `supabase/migrations/0004_social.sql` | YouTube and Instagram columns, and the `social_sources` list of Instagram news pages |
| `supabase/functions/daily-data` | Collects listening data and works out each artist's move for the next open |
| `supabase/functions/news` | Finds and rates headlines |

Players sign in anonymously and pick a username, so an account lives on one device. All trades are
checked and applied in the database, and players can only read their own account.

## Setting up your own copy

Everything runs on free tiers.

1. Create a Supabase project and turn on **Anonymous sign-ins** (Authentication → Providers).
2. Run the SQL in `supabase/migrations` in order. Before `0003`, store the project URL in Vault:
   `select vault.create_secret('https://<project-ref>.supabase.co', 'project_url');`
3. Deploy the functions without JWT checks (they check their own secret):
   `supabase functions deploy daily-data --no-verify-jwt` and the same for `news`.
4. Add these Edge Function secrets:
   - `GEMINI_API_KEY`, from [Google AI Studio](https://aistudio.google.com/apikey);
   - `LASTFM_API_KEY`, from [Last.fm](https://www.last.fm/api/account/create);
   - `YOUTUBE_API_KEY`, from Google Cloud with the YouTube Data API v3 enabled;
   - `META_ACCESS_TOKEN` and `IG_USER_ID`: a System User token from Meta Business Suite for a Meta app with the
     Instagram Graph API, and the ID of your own Instagram professional account (linked to a Facebook Page).

   Each source switches on once its secret exists; the market runs without any of them.

   Optionally set `GEMINI_MODEL`; the default is `gemini-flash-lite-latest`.
5. Put the project URL and anon key at the top of the script in `index.html`, then host the folder on any HTTPS static host.

## Limits

- No TikTok: TikTok has no official way to get sound-usage counts, and scraping breaks its terms.
- Instagram can only be read for Business and Creator accounts, so some artists have no follower data,
  and news pages must be professional accounts too.
- kworb only lists the top 2,500 Spotify artists, so 23 of the 50 get Spotify listener updates.
  The rest rely on Deezer and Last.fm.
- Small underground acts often have no news coverage, so they mostly move on trades and listening data.
- Google News is only a fallback, and its feed's terms describe personal use.
- UK bank holidays aren't excluded from trading hours.
- Accounts are anonymous and tied to one device.

## Updating

`index.html` is fetched fresh whenever the app is online. If you change any other file, bump `VERSION`
in `sw.js` so installed apps pick it up. The live site is served from the `gh-pages` branch.
