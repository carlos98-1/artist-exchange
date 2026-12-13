-- The 28 listed artists. Listener counts are Spotify monthly listeners checked
-- 12-13 December 2026; starting price is the square root of listeners divided by 20.
insert into public.artists
  (ticker, name, deezer_id, spotify_id, lastfm_name, news_query, gdelt_phrase, listeners, base, fair, price, open, prev_close)
select t, n, dz, sp, lf, nq, gp, l, p, p, p, p, p
from (values
  ('DRKE', 'Drake', 246791, '3TVXtAsR1Inumwj472S9r4', 'Drake', '"Drake" rapper', null, 96083061),
  ('YE', 'Kanye West', 230, '5K4W6rqBFWDnAN6FQUkS6x', 'Kanye West', '"Kanye West" OR "Ye"', 'Kanye West', 72267621),
  ('TRAV', 'Travis Scott', 4495513, '0Y5tJX1MQlPlqiwlOH1tJY', 'Travis Scott', '"Travis Scott"', 'Travis Scott', 68461124),
  ('FRNK', 'Frank Ocean', 1350335, '2h93pZq0e7k5yf4dywlkpM', 'Frank Ocean', '"Frank Ocean"', 'Frank Ocean', 39131298),
  ('TYLR', 'Tyler, The Creator', 1194083, '4V8LLVI7PbaPR0K2TGSxFF', 'Tyler, The Creator', '"Tyler, The Creator"', 'Tyler The Creator', 38421710),
  ('LACY', 'Steve Lacy', 65574, '57vWImR43h4CaDao012Ofp', 'Steve Lacy', '"Steve Lacy"', 'Steve Lacy', 37347518),
  ('SKEP', 'Skepta', 432022, '2p1fiYHYiXz9qi0JJyxBzN', 'Skepta', '"Skepta"', 'Skepta', 17051969),
  ('MINK', 'fakemink', 264541262, '0qc4BFxcwRFZfevTck4fOi', 'fakemink', '"fakemink"', 'fakemink', 8391832),
  ('DIJN', 'Dijon', 145894, null, 'Dijon', '"Dijon" singer OR musician OR album', null, 4355940),
  ('BLNT', 'Dean Blunt', 4101237, null, 'Dean Blunt', '"Dean Blunt"', 'Dean Blunt', 3401553),
  ('PZ', 'Pz’', 325176011, null, 'Pz’', '"Pz''" rapper OR music', null, 2482281),
  ('FIMI', 'Fimiguerrero', 67328722, null, 'Fimiguerrero', '"Fimiguerrero"', 'Fimiguerrero', 2172452),
  ('MKGE', 'Mk.gee', 10522875, null, 'Mk.gee', '"Mk.gee" OR "Mk gee"', null, 1603574),
  ('TEZZ', 'Tezzus', 14244529, null, 'Tezzus', '"Tezzus"', 'Tezzus', 1299762),
  ('DMND', 'diamond*', 169042987, null, 'diamond*', '"diamond*" rapper OR music', null, 853801),
  ('HLLS', 'H.LLS', 268778592, null, 'H.LLS', '"H.LLS" music', null, 847705),
  ('JIML', 'Jim Legxacy', 51366592, null, 'Jim Legxacy', '"Jim Legxacy"', 'Jim Legxacy', 824959),
  ('MESA', 'Junior Mesa', 14826485, null, 'Junior Mesa', '"Junior Mesa" music', null, 696837),
  ('NIPA', 'Nippa', 1037034, null, 'Nippa', '"Nippa" rapper OR music', null, 500592),
  ('SINR', 'SINN6R', 77546302, null, 'SINN6R', '"SINN6R"', 'SINN6R', 491377),
  ('LOUK', 'Loukeman', 73968302, null, 'Loukeman', '"Loukeman"', 'Loukeman', 249653),
  ('HAWS', 'Hawsa', 69050632, null, 'Hawsa', '"Hawsa" music', null, 209467),
  ('ZUKO', 'Zukovstheworld', 287915201, null, 'Zukovstheworld', '"Zukovstheworld"', 'Zukovstheworld', 198125),
  ('SAMB', 'Samba Jean-Baptiste', 156883952, null, 'Samba Jean-Baptiste', '"Samba Jean-Baptiste"', 'Samba Jean-Baptiste', 193520),
  ('EMAN', 'Young Eman', 54509062, null, 'Young Eman', '"Young Eman" music', null, 91900),
  ('KWES', 'kwes e', 65320542, null, 'kwes e', '"kwes e" music', null, 89893),
  ('SVN4', 'svn4vr', 269897282, null, 'svn4vr', '"svn4vr"', 'svn4vr', 65358),
  ('KIRA', 'BABYKIRA', 268371712, null, 'BABYKIRA', '"BABYKIRA"', 'BABYKIRA', 47000)
) as v(t, n, dz, sp, lf, nq, gp, l)
cross join lateral (select round((sqrt(l) / 20)::numeric, 4) as p) as price
on conflict (ticker) do nothing;
