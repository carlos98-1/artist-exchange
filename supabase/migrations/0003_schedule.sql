-- Scheduled jobs. Before running this, store the project's URL in Vault once:
--   select vault.create_secret('https://<project-ref>.supabase.co', 'project_url');

-- A random secret that only pg_cron and the functions know.
select vault.create_secret(replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''), 'cron_secret')
where not exists (select 1 from vault.secrets where name = 'cron_secret');

create or replace function public.cron_secret() returns text
language sql security definer set search_path = public as $$
  select decrypted_secret from vault.decrypted_secrets where name = 'cron_secret'
$$;
revoke all on function public.cron_secret() from public, anon, authenticated;
grant execute on function public.cron_secret() to service_role;

create or replace function public.call_function(fn text) returns bigint
language sql security definer set search_path = public as $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url') || '/functions/v1/' || fn,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-cron-secret', public.cron_secret()),
    body := '{}'::jsonb,
    timeout_milliseconds := 150000
  )
$$;
revoke all on function public.call_function(text) from public, anon, authenticated;

-- Opens and closes the market and applies rated news, every minute.
select cron.schedule('market-tick', '* * * * *', $$select public.market_tick()$$);
-- Real listening data, every morning before the open (06:05 UTC is 06:05 or 07:05 in London).
select cron.schedule('daily-data', '5 6 * * *', $$select public.call_function('daily-data')$$);
-- New headlines, every hour.
select cron.schedule('news', '10 * * * *', $$select public.call_function('news')$$);
