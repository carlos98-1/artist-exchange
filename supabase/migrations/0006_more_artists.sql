-- 22 more artists, added 17 December 2026: ten big names and twelve from the same scene as the
-- first 28. Starting price follows the same rule: the square root of Spotify monthly listeners
-- divided by 20. Listener counts for artists with a Spotify ID come from kworb.net on
-- 17 December 2026; kworb updates them every morning. The seven without one are below kworb's
-- top 2,500, so their counts are the latest figure on their Spotify page or Chartmetric
-- (December 2026, Little Simz from 30 September 2026) and they move on Deezer and Last.fm data.
insert into public.artists
  (ticker, name, deezer_id, spotify_id, lastfm_name, news_query, gdelt_phrase, listeners, base, fair, price, open, prev_close)
select t, n, dz, sp, lf, nq, gp, l, p, p, p, p, p
from (values
  ('KDOT', 'Kendrick Lamar', 525046, '2YZyLoL8N0Wb9xBt1NhZWg', 'Kendrick Lamar', '"Kendrick Lamar"', 'Kendrick Lamar', 69331714),
  ('SZA', 'SZA', 5531258, '7tYKF4w9nC0nq9CsPZTHyP', 'SZA', '"SZA" singer', null, 86296097),
  ('CRTI', 'Playboi Carti', 10002824, '699OTQXzgjhIYAHMy9RyPD', 'Playboi Carti', '"Playboi Carti"', 'Playboi Carti', 43707776),
  ('CNTC', 'Central Cee', 12096038, '5H4yInM5zmHqpKIoMNAx4r', 'Central Cee', '"Central Cee"', 'Central Cee', 21073898),
  ('DAVE', 'Dave', 11256100, '6Ip8FS7vWT1uKkJSweANQK', 'Dave', '"Dave" rapper Santan OR UK', null, 29030513),
  ('CAES', 'Daniel Caesar', 5245183, '20wkVLutqVOYrc0kxFs7rA', 'Daniel Caesar', '"Daniel Caesar"', 'Daniel Caesar', 41177432),
  ('BRNA', 'Burna Boy', 4338602, '3wcj11K77LjEY1PkEazffa', 'Burna Boy', '"Burna Boy"', 'Burna Boy', 40875439),
  ('TEMS', 'Tems', 13905711, '687cZJR45JO7jhk1LHIbgq', 'Tems', '"Tems" singer', null, 32860388),
  ('DOEC', 'Doechii', 51965252, '4E2rKHVDssGJm2SCDOMMJB', 'Doechii', '"Doechii"', 'Doechii', 23393081),
  ('PINK', 'PinkPantheress', 122602052, '78rUTD7y6Cy67W1RVzYs7t', 'PinkPantheress', '"PinkPantheress"', 'PinkPantheress', 30575441),
  ('LEAN', 'Yung Lean', 5097674, '67lytN32YpUxiSeWlKfHJ3', 'Yung Lean', '"Yung Lean"', 'Yung Lean', 14499849),
  ('JID', 'JID', 8409650, '6U3ybJ9UHNKEdsH7ktGBZ7', 'JID', '"JID" rapper', null, 15255312),
  ('NMZZ', 'Nemzzz', 50619722, '3DHtfeD4PsmR9YGhCP4VF7', 'Nemzzz', '"Nemzzz"', 'Nemzzz', 8274450),
  ('DENZ', 'Denzel Curry', 5131091, '6fxyWrfmjcbj5d12gXeiNV', 'Denzel Curry', '"Denzel Curry"', 'Denzel Curry', 8152618),
  ('KENC', 'Ken Carson', 2568121, '3gBZUcNeVumkeeJ19CY2sX', 'Ken Carson', '"Ken Carson" rapper', 'Ken Carson', 6775132),
  ('SIMZ', 'Little Simz', 4578590, null, 'Little Simz', '"Little Simz"', 'Little Simz', 4300000),
  ('LONE', 'Destroy Lonely', 14063641, null, 'Destroy Lonely', '"Destroy Lonely"', 'Destroy Lonely', 3955472),
  ('EARL', 'Earl Sweatshirt', 4073450, null, 'Earl Sweatshirt', '"Earl Sweatshirt"', 'Earl Sweatshirt', 2000000),
  ('KNUX', 'Knucks', 7230722, null, 'Knucks', '"Knucks" rapper', null, 1961526),
  ('NETT', 'Nettspend', 195353567, null, 'Nettspend', '"Nettspend"', 'Nettspend', 1742729),
  ('BLDE', 'Bladee', 5804578, null, 'Bladee', '"Bladee"', 'Bladee', 1309491),
  ('LNCY', 'Lancey Foux', 10284448, null, 'Lancey Foux', '"Lancey Foux"', 'Lancey Foux', 976500)
) as v(t, n, dz, sp, lf, nq, gp, l)
cross join lateral (select round((sqrt(l) / 20)::numeric, 4) as p) as price
on conflict (ticker) do nothing;
