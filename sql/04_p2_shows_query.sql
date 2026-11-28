-- Parameters: theatre_id = 1, date = '2026-11-29'
SELECT
  m.movie_id,
  m.title,
  m.certificate,
  l.name                              AS language,
  f.name                              AS format,
  sc.name                             AS screen,
  s.show_id,
  TIME_FORMAT(s.start_time, '%h:%i %p') AS show_time
FROM movie_show s
JOIN screen      sc ON sc.screen_id   = s.screen_id
JOIN movie       m  ON m.movie_id     = s.movie_id
JOIN language    l  ON l.language_id  = s.language_id
JOIN show_format f  ON f.format_id    = s.format_id
WHERE sc.theatre_id = 1
  AND s.start_time >= '2026-11-29'                       -- sargable half-open range:
  AND s.start_time <  '2026-11-29' + INTERVAL 1 DAY      -- no DATE(start_time) wrapper
  AND s.status = 'SCHEDULED'
ORDER BY m.title, s.start_time;