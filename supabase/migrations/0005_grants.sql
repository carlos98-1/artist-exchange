-- Newer Supabase projects don't grant table access to the API roles automatically, so
-- grant it explicitly. Row level security policies still decide which rows each role sees:
-- players read the market and only their own account, and change things only through
-- the trade and join_game functions.
grant usage on schema public to anon, authenticated, service_role;

grant select on all tables in schema public to anon, authenticated;
grant select, insert, update, delete on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to service_role;

alter default privileges in schema public grant select on tables to anon, authenticated;
alter default privileges in schema public grant select, insert, update, delete on tables to service_role;
alter default privileges in schema public grant usage, select on sequences to service_role;

-- Players never need these, so take them away (the API can't use them, but be strict).
revoke truncate, trigger, references on all tables in schema public from anon, authenticated;
alter default privileges in schema public revoke truncate, trigger, references on tables from anon, authenticated;
