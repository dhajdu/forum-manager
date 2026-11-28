#!/usr/bin/env bash
# Writes starter/starter.sql from constitution.md and forum-protocol.md, so the
# Markdown files stay the one source. build.sh runs this before each export.
# In an installed copy it lives in scripts/ and writes supabase/starter.sql
# from docs/starter/.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$HERE/../docs/starter/constitution.md" ]; then
  cd "$HERE/../docs/starter"; OUT="$HERE/../supabase/starter.sql"
else
  cd "$HERE"; OUT="$HERE/starter.sql"
fi
for f in constitution.md forum-protocol.md; do
  if grep -q '\$md\$' "$f"; then echo "$f must not contain \$md\$" >&2; exit 1; fi
done
{
cat <<'SQL'
-- Forum Manager starter content. Run once, after schema.sql, as one transaction.
-- Content only: no people, no meetings, no kitty lines. Replace the
-- placeholders first (INSTALL.md walks the install assistant through it).
-- Every value sits inside $md$ ... $md$ quotes, so a name with an apostrophe
-- needs no escaping here.
--
--   __FORUM_NAME__        The Night Owls Forum
--   __FORUM_SHORT_NAME__  Night Owls
--   __SITE_URL__          https://nightowls.example.com (no trailing slash)
--   __FORUM_ORG__         EO or YPO
--   __CURRENCY__          three-letter ISO code: USD, EUR, SGD ...
--   __DUES_PER_FORUM__    whole number, for example 250
--   __FINE_LATE__         whole number, for example 50
--   __FINE_ABSENT__       whole number, for example 250
--   __TIME_ZONE__         IANA time zone, for example Europe/Lisbon

-- 1. The constitution, version 1. Members sign it at their first login.
--    sha256 is over the exact text, as the app computes it.
with body as (
  select btrim($md$
SQL
cat constitution.md
cat <<'SQL'
$md$, E'\n') as md
)
insert into public.constitution_versions (version, body_md, sha256, change_note)
select 1, md, encode(sha256(convert_to(md, 'UTF8')), 'hex'), 'First version.'
from body
where not exists (select 1 from public.constitution_versions);

-- The library copy (resources list, Ask AI, AI connector), kept in step with
-- the signed text the way the app does it.
insert into public.library_docs (slug, title, body_md, audience, sort)
select 'constitution', 'Approved Constitution', E'# Approved Constitution\n\n' || v.body_md, 'all', 10
from public.constitution_versions v where v.version = 1
on conflict (slug) do nothing;

-- 2. The forum protocol, a resource page every member can read.
insert into public.library_docs (slug, title, body_md, audience, sort)
values ('forum-protocol', 'Forum protocol', btrim($md$
SQL
cat forum-protocol.md
cat <<'SQL'
$md$, E'\n'), 'all', 20)
on conflict (slug) do nothing;

-- 3. The kitty's settings: dues per forum. No treasurer until the moderator
--    picks one in the app, and no kitty lines.
insert into public.kitty_settings (id, dues_vnd)
values (true, $md$__DUES_PER_FORUM__$md$::bigint)
on conflict (id) do update set dues_vnd = excluded.dues_vnd;

-- 4. The forum's settings: one row the app reads for its name, currency,
--    dues, time zone and address. Admins change it later under Profile.
insert into public.forum_settings (id, name, short_name, organisation, currency, dues_per_forum, time_zone, site_url)
values (true, $md$__FORUM_NAME__$md$, $md$__FORUM_SHORT_NAME__$md$, $md$__FORUM_ORG__$md$, $md$__CURRENCY__$md$,
        $md$__DUES_PER_FORUM__$md$::numeric, $md$__TIME_ZONE__$md$, $md$__SITE_URL__$md$)
on conflict (id) do update set
  name = excluded.name, short_name = excluded.short_name, organisation = excluded.organisation,
  currency = excluded.currency, dues_per_forum = excluded.dues_per_forum,
  time_zone = excluded.time_zone, site_url = excluded.site_url;

-- 5. A first season: the current calendar quarter, with no contest yet. The
--    moderator renames it or adds a contest in the app.
insert into public.seasons (slug, name, starts_on, ends_on, metric, ladder)
select to_char(q, 'YYYY') || '-q' || to_char(q, 'Q'),
       'Q' || to_char(q, 'Q') || ' ' || to_char(q, 'YYYY'),
       q::date, (q + interval '3 months' - interval '1 day')::date, null, null
from (select date_trunc('quarter', now() at time zone $md$__TIME_ZONE__$md$) as q) s
where not exists (select 1 from public.seasons);
SQL
} > "$OUT"
echo "starter.sql written"
