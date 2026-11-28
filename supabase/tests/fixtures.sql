-- Test-only rows for the leak suite: the two seasons leak.test.ts expects.
-- Never applied to a forum's database.
insert into public.seasons (slug, name, starts_on, ends_on, metric, ladder) values
  ('2026-q4', 'Q4 2026', date '2026-09-23', date '2026-12-22', 'whoop_score', '[0, 2, 3, 4, 5]'::jsonb),
  ('2027-q1', 'Q1 2027', date '2027-01-01', date '2027-03-31', null, null)
on conflict (slug) do nothing;
