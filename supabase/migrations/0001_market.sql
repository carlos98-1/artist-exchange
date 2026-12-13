-- Artist exchange: a shared live market.
-- Prices move when players trade, when real listening data changes (applied at each open),
-- and when real news about an artist is rated good or bad.
-- Trading hours: Monday to Friday, 08:00 to 16:30 UK time.

create extension if not exists pg_cron;
create extension if not exists pg_net;
create extension if not exists pgcrypto;

-------------------------------------------------------------------------------
-- Tables
-------------------------------------------------------------------------------

create table public.artists (
  ticker      text primary key,
  name        text not null,
  deezer_id   bigint,
  spotify_id  text,                 -- used to find the artist on kworb's listener table
  lastfm_name text,
  news_query  text not null,        -- words used to search for news
  gdelt_phrase text,                -- exact phrase for GDELT (null: too short or ambiguous, use Google News)
  listeners   bigint not null,      -- latest known Spotify monthly listeners
  base        numeric not null,     -- price when the exchange opened
  fair        numeric not null,     -- value supported by real data and news
  price       numeric not null,
  open        numeric not null,     -- this session's opening price
  prev_close  numeric not null,
  depth       numeric not null default 8000,  -- buying this many shares multiplies the price by e (about 2.7x)
  updated_at  timestamptz not null default now()
);

-- One row per artist per day of real data, and the price move it implies.
create table public.artist_metrics (
  ticker            text not null references public.artists on delete cascade,
  day               date not null,
  spotify_listeners bigint,
  deezer_fans       bigint,
  lastfm_listeners  bigint,
  lastfm_plays      bigint,
  data_return       numeric not null default 0,  -- log change in value implied by the data
  detail            jsonb,
  applied_at        timestamptz,                 -- set when the move is applied at a market open
  primary key (ticker, day)
);

create table public.daily_prices (
  ticker text not null references public.artists on delete cascade,
  day    date not null,
  open   numeric not null,
  high   numeric not null,
  low    numeric not null,
  close  numeric not null,
  primary key (ticker, day)
);

-- Intraday points for today's chart: written at the open, on every trade and on news.
create table public.price_points (
  id     bigserial primary key,
  ticker text not null references public.artists on delete cascade,
  ts     timestamptz not null default now(),
  price  numeric not null,
  cause  text not null   -- open, trade, news, close
);
create index price_points_ticker_ts on public.price_points (ticker, ts);

create table public.news (
  id           bigserial primary key,
  ticker       text not null references public.artists on delete cascade,
  headline     text not null,
  url          text not null unique,
  source       text,
  feed         text not null,          -- gdelt or google
  published_at timestamptz,
  relevant     boolean not null default true,
  score        smallint not null default 0 check (score between -2 and 2),
  rated_by     text not null,          -- gemini or keywords
  impact       numeric not null default 0,  -- log price move this headline causes
  applied_at   timestamptz,
  created_at   timestamptz not null default now()
);
create index news_ticker_created on public.news (ticker, created_at desc);
create index news_pending on public.news (applied_at) where applied_at is null;

create table public.players (
  id         uuid primary key references auth.users on delete cascade,
  name       text not null unique check (name ~ '^[A-Za-z0-9_.-]{3,20}$'),
  cash       numeric not null default 10000 check (cash >= 0),
  created_at timestamptz not null default now()
);
create unique index players_name_ci on public.players (lower(name));

create table public.holdings (
  player_id uuid not null references public.players on delete cascade,
  ticker    text not null references public.artists on delete cascade,
  qty       integer not null check (qty > 0),
  cost      numeric not null,
  primary key (player_id, ticker)
);

create table public.trades (
  id          bigserial primary key,
  player_id   uuid not null references public.players on delete cascade,
  ticker      text not null references public.artists on delete cascade,
  qty         integer not null,        -- positive buy, negative sell
  value       numeric not null,        -- cash paid (buy) or received (sell)
  price_after numeric not null,
  ts          timestamptz not null default now()
);
create index trades_player on public.trades (player_id, ts desc);

create table public.market_sessions (
  day       date primary key,
  opened_at timestamptz,
  closed_at timestamptz
);

-------------------------------------------------------------------------------
-- Row level security: everyone can read the market; players read only their own
-- account. Every write goes through the functions below.
-------------------------------------------------------------------------------

alter table public.artists         enable row level security;
alter table public.artist_metrics  enable row level security;
alter table public.daily_prices    enable row level security;
alter table public.price_points    enable row level security;
alter table public.news            enable row level security;
alter table public.players         enable row level security;
alter table public.holdings        enable row level security;
alter table public.trades          enable row level security;
alter table public.market_sessions enable row level security;

create policy "market is public" on public.artists         for select using (true);
create policy "market is public" on public.artist_metrics  for select using (true);
create policy "market is public" on public.daily_prices    for select using (true);
create policy "market is public" on public.price_points    for select using (true);
create policy "market is public" on public.market_sessions for select using (true);
create policy "relevant news is public" on public.news     for select using (relevant);
create policy "own account" on public.players  for select using (id = auth.uid());
create policy "own holdings" on public.holdings for select using (player_id = auth.uid());
create policy "own trades" on public.trades    for select using (player_id = auth.uid());

-------------------------------------------------------------------------------
-- Market clock
-------------------------------------------------------------------------------

create or replace function public.london_now() returns timestamp
language sql stable as $$ select now() at time zone 'Europe/London' $$;

-- True during trading hours (bank holidays are not excluded).
create or replace function public.in_trading_hours() returns boolean
language sql stable as $$
  select extract(isodow from public.london_now()) between 1 and 5
     and public.london_now()::time >= time '08:00'
     and public.london_now()::time <  time '16:30'
$$;

create or replace function public.log_point(p_ticker text, p_price numeric, p_cause text) returns void
language sql security definer set search_path = public as $$
  insert into price_points (ticker, price, cause) values (p_ticker, p_price, p_cause);
  update daily_prices
     set high = greatest(high, p_price), low = least(low, p_price), close = p_price
   where ticker = p_ticker and day = london_now()::date;
$$;

-- Opens today's session once: applies real data moves, overnight news, and a gentle
-- pull back towards the value the data supports. Safe to call any number of times.
create or replace function public.ensure_open() returns boolean
language plpgsql security definer set search_path = public as $$
declare
  d date := london_now()::date;
  a record;
  r numeric;
  n numeric;
  p numeric;
  f numeric;
begin
  if not in_trading_hours() then return false; end if;
  insert into market_sessions (day, opened_at) values (d, now()) on conflict (day) do nothing;
  if not found then return true; end if;   -- already open

  for a in select * from artists for update loop
    -- real data: everything collected since the last open
    select coalesce(sum(data_return), 0) into r
      from artist_metrics where ticker = a.ticker and applied_at is null;
    update artist_metrics set applied_at = now() where ticker = a.ticker and applied_at is null;
    -- news that arrived while the market was closed
    select coalesce(sum(impact), 0) into n
      from news where ticker = a.ticker and applied_at is null and relevant;
    update news set applied_at = now() where ticker = a.ticker and applied_at is null;

    f := a.fair * exp(r + n);
    p := a.price * exp(r + n);
    -- close 15% of the gap between price and fair value each morning
    p := p * exp(0.15 * ln(f / p));
    p := greatest(round(p, 8), 0.01);
    f := round(f, 8);

    update artists
       set prev_close = a.price, fair = f, price = p, open = p, updated_at = now()
     where ticker = a.ticker;
    insert into daily_prices (ticker, day, open, high, low, close)
    values (a.ticker, d, p, p, p, p)
    on conflict (ticker, day) do update set open = excluded.open, high = excluded.high,
      low = excluded.low, close = excluded.close;
    insert into price_points (ticker, price, cause) values (a.ticker, p, 'open');
  end loop;
  return true;
end $$;

-- Applies news rated while the market is open.
create or replace function public.apply_news() returns integer
language plpgsql security definer set search_path = public as $$
declare
  a record;
  cnt integer := 0;
  p numeric;
begin
  if not ensure_open() then return 0; end if;
  for a in
    select n.ticker, sum(n.impact) as impact
      from news n where n.applied_at is null and n.relevant
     group by n.ticker
  loop
    update artists
       set price = greatest(round(price * exp(a.impact), 8), 0.01),
           fair = round(fair * exp(a.impact), 8),
           updated_at = now()
     where ticker = a.ticker
     returning price into p;
    perform log_point(a.ticker, p, 'news');
    cnt := cnt + 1;
  end loop;
  update news set applied_at = now() where applied_at is null;
  return cnt;
end $$;

create or replace function public.ensure_closed() returns void
language plpgsql security definer set search_path = public as $$
declare a record;
begin
  if in_trading_hours() then return; end if;
  for a in
    update market_sessions set closed_at = now()
     where opened_at is not null and closed_at is null
    returning day
  loop
    insert into price_points (ticker, price, cause) select ticker, price, 'close' from artists;
  end loop;
end $$;

-- Run every minute by pg_cron.
create or replace function public.market_tick() returns void
language plpgsql security definer set search_path = public as $$
begin
  perform ensure_open();
  perform apply_news();
  perform ensure_closed();
  delete from price_points where ts < now() - interval '14 days';
end $$;

-------------------------------------------------------------------------------
-- Players and trading
-------------------------------------------------------------------------------

create or replace function public.join_game(p_name text) returns public.players
language plpgsql security definer set search_path = public as $$
declare pl players;
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  p_name := btrim(p_name);
  if p_name !~ '^[A-Za-z0-9_.-]{3,20}$' then
    raise exception 'Usernames are 3 to 20 letters, numbers, dots, dashes or underscores';
  end if;
  if exists (select 1 from players where lower(name) = lower(p_name) and id <> auth.uid()) then
    raise exception 'That username is taken';
  end if;
  insert into players (id, name) values (auth.uid(), p_name)
  on conflict (id) do update set name = excluded.name
  returning * into pl;
  return pl;
end $$;

-- Price impact: the price follows price * e^(shares / depth). Buying n shares costs the
-- area under that curve, so buying and then selling the same shares returns the same money.
create or replace function public.quote(p_ticker text, p_qty integer) returns numeric
language sql stable as $$
  select case when p_qty > 0
    then round(price * depth * (exp(p_qty / depth) - 1), 2)
    else round(price * depth * (1 - exp(p_qty / depth)), 2) end
  from public.artists where ticker = p_ticker
$$;

create or replace function public.trade(p_ticker text, p_qty integer) returns json
language plpgsql security definer set search_path = public as $$
declare
  a artists;
  pl players;
  h holdings;
  v numeric;
  newp numeric;
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  if p_qty is null or p_qty = 0 or abs(p_qty) > 50000 then raise exception 'Choose between 1 and 50,000 shares'; end if;
  if not ensure_open() then raise exception 'The market is closed. It opens 08:00 to 16:30 UK time, Monday to Friday.'; end if;
  perform apply_news();

  select * into a from artists where ticker = p_ticker for update;
  if not found then raise exception 'Unknown artist'; end if;
  select * into pl from players where id = auth.uid() for update;
  if not found then raise exception 'Pick a username first'; end if;
  select * into h from holdings where player_id = pl.id and ticker = p_ticker for update;

  newp := greatest(round(a.price * exp(p_qty / a.depth), 8), 0.01);
  if p_qty > 0 then
    v := round(a.price * a.depth * (exp(p_qty / a.depth) - 1), 2);
    if v > pl.cash then raise exception 'Not enough cash: % shares cost £%', p_qty, to_char(v, 'FM999,999,990.00'); end if;
    update players set cash = cash - v where id = pl.id;
    insert into holdings (player_id, ticker, qty, cost) values (pl.id, p_ticker, p_qty, v)
    on conflict (player_id, ticker) do update set qty = holdings.qty + p_qty, cost = holdings.cost + v;
  else
    if h.qty is null or h.qty < -p_qty then raise exception 'You only own % shares', coalesce(h.qty, 0); end if;
    v := round(a.price * a.depth * (1 - exp(p_qty / a.depth)), 2);
    update players set cash = cash + v where id = pl.id;
    if h.qty = -p_qty then
      delete from holdings where player_id = pl.id and ticker = p_ticker;
    else
      update holdings set qty = qty + p_qty, cost = cost * (qty + p_qty)::numeric / qty
       where player_id = pl.id and ticker = p_ticker;
    end if;
  end if;

  update artists set price = newp, updated_at = now() where ticker = p_ticker;
  perform log_point(p_ticker, newp, 'trade');
  insert into trades (player_id, ticker, qty, value, price_after) values (pl.id, p_ticker, p_qty, v, newp);

  return json_build_object('ticker', p_ticker, 'qty', p_qty, 'value', v, 'price', newp,
    'cash', (select cash from players where id = pl.id));
end $$;

create or replace function public.leaderboard() returns table (rank bigint, name text, worth numeric, me boolean)
language sql stable security definer set search_path = public as $$
  with w as (
    select p.id, p.name,
           round(p.cash + coalesce(sum(h.qty * a.price), 0), 2) as worth
      from players p
      left join holdings h on h.player_id = p.id
      left join artists a on a.ticker = h.ticker
     group by p.id
  ), r as (
    select rank() over (order by worth desc) as rank, name, worth, id = auth.uid() as me from w
  )
  select * from r where rank <= 50 or me order by rank
$$;

create or replace function public.market_status() returns json
language sql stable as $$
  select json_build_object(
    'open', public.in_trading_hours(),
    'london', to_char(public.london_now(), 'YYYY-MM-DD"T"HH24:MI:SS'),
    'last_open', (select max(day) from public.market_sessions where opened_at is not null))
$$;

-------------------------------------------------------------------------------
-- Permissions: clients can only call these functions; tables stay read-only.
-------------------------------------------------------------------------------

revoke all on function public.ensure_open(), public.apply_news(), public.ensure_closed(),
  public.market_tick(), public.log_point(text, numeric, text) from public, anon, authenticated;
revoke all on function public.join_game(text), public.trade(text, integer) from public, anon;
grant execute on function public.join_game(text), public.trade(text, integer) to authenticated;
grant execute on function public.leaderboard(), public.market_status(), public.quote(text, integer)
  to anon, authenticated;

-- Live updates for prices and news.
alter publication supabase_realtime add table public.artists, public.news;
