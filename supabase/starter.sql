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
| **Purpose** | __FORUM_NAME__ is a forum of __FORUM_ORG__ members who meet every month to learn from each other's experience in business, family and personal life.<br/>We come to be honest, to listen, and to grow. We do not come to sell, recruit or give advice. |
|---|---|
| **Confidentiality** | What is said in the forum stays in the forum, for life, including after a member leaves.<br/>We do not share who said what, or what was said, with anyone: not partners, family, colleagues or other __FORUM_ORG__ members.<br/>A member may share their own story anywhere. They never share someone else's.<br/>If anyone is at risk of serious harm, the moderator may break confidentiality after speaking with the member, and only as far as needed. |
| **Forum Data** | The forum keeps its agendas, updates, Parking Lot, chat, goals, kitty and signatures in its own app, on accounts the forum owns.<br/>The app is part of the room: the confidentiality rule applies to everything in it.<br/>No screenshots, forwards, exports or copies of another member's words, photos or files.<br/>A new member sees the forum's records from the day they join, not before.<br/>A member who leaves loses access the day they leave. Their own words stay in the forum's records unless they ask the moderator to remove them.<br/>Ask AI and any AI assistant connected to the app read only what the member using it may already see. Members do not paste forum content into other AI tools. |
| **Attendance** | Every member attends every meeting and the annual retreat, in person.<br/>A member who will miss a meeting tells the moderator at least 48 hours before. Emergencies are understood.<br/>Missing more than two meetings in a forum year, or two in a row, means a conversation with the moderator about the member's commitment. |
| **Punctuality** | Meetings start on time. A member who arrives after the start pays the late fine.<br/>Phones are off and away from the opening until the close, except during agreed breaks. |
| **Fines** | Late arrival: __FINE_LATE__ __CURRENCY__.<br/>Absence without 48 hours' notice: __FINE_ABSENT__ __CURRENCY__.<br/>Phone use in the room: __FINE_LATE__ __CURRENCY__.<br/>Fines are recorded in the kitty the same day, and every member can see them. |
| **Kitty** | Each member pays __DUES_PER_FORUM__ __CURRENCY__ in dues for each forum meeting.<br/>The kitty pays for meeting costs, the retreat and anything else the forum agrees.<br/>The treasurer records every payment, fine and expense in the app. The balance is visible to all members.<br/>Any expense not already agreed needs the forum's approval before it is paid. |
| **Meetings** | The forum meets once a month for about four hours, plus an annual retreat.<br/>Hosting rotates. The host chooses the place, the meal and the theme.<br/>A standard meeting: opening and confidentiality reminder, monthly updates, Parking Lot, one or two presentations, and a closing round of what each member takes away.<br/>No alcohol until the meeting has closed. |
| **Communication** | We share experiences, not advice: "In my experience..." rather than "You should...".<br/>We speak for ourselves, listen without interrupting, and do not judge.<br/>Disagreement is welcome. It is raised in the room, not around it. |
| **Moderator and roles** | The forum elects a moderator for one forum year. They run the meetings, keep the constitution and hold the admin role in the app.<br/>The forum also elects a moderator-elect, a treasurer and a retreat chair. A member may hold more than one role.<br/>Roles are reviewed at the end of each forum year. |
| **New members** | Any member may propose a candidate, who must be a member of __FORUM_ORG__ in good standing.<br/>The moderator arranges an interview with at least two members. A candidate joins only with the agreement of every current member.<br/>A new member signs this constitution before their first meeting. |
| **Conflicts of interest** | Members do not sell to, invest with or employ each other, or each other's family, without telling the forum first.<br/>If a business or personal matter between two members affects the forum, they raise it with the moderator. |
| **Leaving the forum** | A member may leave at any time by telling the moderator. A farewell at the next meeting is encouraged.<br/>The forum may ask a member to leave, by agreement of every other member, after a conversation with the moderator.<br/>Confidentiality continues for life. Dues already paid are not refunded. |
| **Amendments** | Any member may propose an amendment. It is discussed at one meeting and decided at the next.<br/>An amendment needs the agreement of at least two thirds of members, and every member present must have had the chance to speak.<br/>Each amendment is published in the app as a new version. Every member signs it again before using the rest of the app. |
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
# Forum protocol

How __FORUM_NAME__ runs a meeting. The moderator keeps it; any member can suggest a change.

## The ground rules

- **Confidentiality.** What is said here stays here, in the room and in the app.
- **Share experiences, not advice.** Say what happened to you and what you learned. Avoid "you should".
- **Speak for yourself.** Use "I", not "we" or "people".
- **Be present.** Phones off and away. Arrive on time.
- **No judging, no fixing.** Listen to understand. A member chooses what to do with what they hear.

## A standard meeting

| Time | Part | What happens |
|---|---|---|
| 0:00 | Opening | The moderator opens, reads the confidentiality reminder and asks each member to confirm it. |
| 0:10 | Communication starter | A short question everyone answers, to bring the room together. |
| 0:25 | Monthly updates | Each member gives a short update on work, family and personal life: the high, the low, and what is coming. Others listen without comment. |
| 1:30 | Parking Lot | The forum looks at the topics members parked during updates and agrees which to explore today. |
| 1:45 | Break | |
| 2:00 | Presentation | One member presents an issue or opportunity that matters to them. The forum asks questions to understand, then shares experiences. |
| 3:30 | Closing | Each member says in one sentence what they take away. The moderator closes and confirms the next meeting and host. |

## Monthly updates

Prepare before the meeting. Pick the strongest moments of the month in three areas: work, family and personal. For each one, say what happened, how you felt, and why it matters. Name anything you want to explore further; the moderator adds it to the Parking Lot.

Keep to your time. The timekeeper signals at the limit.

## Presentations

A presentation is the deepest part of the meeting. The presenter:

1. Prepares with the moderator or a coach a week ahead, and states the issue in one sentence.
2. Gives the background, what they have tried, and what they want from the forum.
3. Takes clarifying questions only, to help everyone understand.
4. Listens while members share their own related experiences, without advice.
5. Closes by saying what they heard and what they will do next.

At the next meeting the presenter gives a short follow-up.

## The Parking Lot

Topics raised during updates that need more time go in the Parking Lot in the app. The forum chooses from it each month. A topic stays until it has been discussed or the member who raised it withdraws it.

## Between meetings

Use the forum chat in the app, not other messaging apps, for anything about the forum. The same confidentiality applies. A member in difficulty can call any other member at any time.

## The kitty

Dues and fines are recorded by the treasurer in the app on the day they arise. Every member can see the balance and every line.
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
