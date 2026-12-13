-- Social media signals: YouTube channel views and subscribers, Instagram followers,
-- and posts from Instagram music news pages (rated like news headlines).

alter table public.artists
  add column if not exists youtube_channel_id text,   -- official channel, e.g. UC...
  add column if not exists instagram_username text;   -- only Business/Creator accounts can be read

alter table public.artist_metrics
  add column if not exists youtube_views bigint,
  add column if not exists youtube_subs bigint,
  add column if not exists instagram_followers bigint;

-- Instagram news pages whose posts can move prices. Edit this table to add or remove pages.
create table if not exists public.social_sources (
  username text primary key,
  platform text not null default 'instagram',
  enabled  boolean not null default true,
  last_ok  timestamptz,          -- last time the page was read successfully
  last_error text
);
alter table public.social_sources enable row level security;
create policy "sources are public" on public.social_sources for select using (true);

insert into public.social_sources (username) values
  ('raptv'), ('grmdaily'), ('linkuptv'), ('mixtapemadness'), ('complexmusic'),
  ('xxl'), ('thefader'), ('pitchfork'), ('lyricallemonade'), ('hotnewhiphop')
on conflict do nothing;
