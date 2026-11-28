-- The Night Owls Forum: fictional demo data for the public Forum Manager demo.
--
-- Run by demo/reset.sh, never by hand and never against a real forum. It
-- empties the forum's records and loads a made-up forum year: eight fictional
-- members, monthly forums Jan to Dec 2026 and a retreat, agendas with themes,
-- run sheets and the Parking Lot, chat, the kitty, constitution signatures and
-- the Q4 2026 goal contest "Race to the retreat". Then it makes the shared demo
-- sign-in (Leo Marchetti) read-only in the database itself.
--
-- Every person, company, place and number here is invented.
--
-- reset.sh creates the eight sign-ins first, with the ids below.

\set ON_ERROR_STOP on
set client_min_messages = warning;
begin;

-- ── Guard: only the demo forum ──────────────────────────────────────────────
do $$
begin
  if (select count(*) from public.forum_settings
       where name = 'The Night Owls Forum' and site_url = 'https://forum-manager-demo.vercel.app') <> 1 then
    raise exception 'not the Night Owls demo forum: refusing to reset';
  end if;
  if exists (select 1 from public.profiles p
              where p.forum_joined_on is not null
                and p.id::text not like '0a1e0000-0000-4000-8000-00000000000_') then
    raise exception 'this database has members who are not demo members: refusing to reset';
  end if;
end $$;

-- ── Members ──────────────────────────────────────────────────────────────────
create temp table dm (k text primary key, id uuid not null, name text not null, joined date, founding boolean) on commit drop;
insert into dm values
  ('amara',  '0a1e0000-0000-4000-8000-000000000001', 'Amara Okafor',    '2026-01-01', true),
  ('mateo', '0a1e0000-0000-4000-8000-000000000002', 'Mateo Reyes',    '2026-01-01', true),
  ('meilin', '0a1e0000-0000-4000-8000-000000000003', 'Mei Lin Tan',     '2026-01-01', true),
  ('rohan',  '0a1e0000-0000-4000-8000-000000000004', 'Rohan Mehta',     '2026-01-01', true),
  ('sofia',  '0a1e0000-0000-4000-8000-000000000005', 'Sofia Lindqvist', '2026-01-01', true),
  ('kwame',  '0a1e0000-0000-4000-8000-000000000006', 'Kwame Mensah',    '2026-01-01', true),
  ('leo',    '0a1e0000-0000-4000-8000-000000000007', 'Leo Marchetti',   '2026-01-01', true),  -- the shared demo sign-in
  ('hana',   '0a1e0000-0000-4000-8000-000000000008', 'Hana Sato',       '2026-07-01', false); -- joined mid-year

do $$
begin
  if (select count(*) from public.profiles p join dm on dm.id = p.id) <> 8 then
    raise exception 'the eight demo sign-ins are missing: run demo/reset.sh, not this file';
  end if;
end $$;

create function pg_temp.m(member text) returns uuid language sql stable as $$ select id from dm where k = member $$;

-- ── Empty the forum's records (settings, constitution text and library stay) ─
truncate table
  public.meetings, public.meeting_agenda_items, public.meeting_presentations, public.meeting_planners,
  public.meeting_doc_sources, public.meeting_chunks, public.forum_messages, public.forum_read_marks,
  public.chat_reports, public.member_blocks, public.kitty_entries, public.constitution_signatures,
  public.goals, public.goal_checkins, public.goal_progress, public.coaching_notes, public.contest_fines,
  public.penalties, public.personal_goals, public.standings_snapshots, public.forum_roles,
  public.chat_messages, public.gallery_photos, public.journal_analyses, public.uploads,
  public.whoop_days, public.whoop_connections, public.whoop_journal, public.whoop_oauth_states,
  public.push_devices, public.signup_attempts, public.seasons
  cascade;
delete from public.library_docs where slug = 'home';

update public.profiles p
   set full_name = dm.name, forum_joined_on = dm.joined, is_founding = dm.founding,
       is_admin = (dm.k = 'amara'), is_coach = false, forum_left_on = null, avatar_url = null,
       last_seen_at = now() - (random() * interval '3 days')
  from dm where dm.id = p.id;

-- ── Settings, roles, vision ──────────────────────────────────────────────────
update public.kitty_settings set treasurer_id = pg_temp.m('mateo'), dues_vnd = 250;
update public.forum_settings set whoop_enabled = false, coaches = jsonb_build_object(
  pg_temp.m('amara'),  pg_temp.m('meilin'), pg_temp.m('mateo'), pg_temp.m('kwame'),
  pg_temp.m('meilin'), pg_temp.m('amara'),  pg_temp.m('rohan'),  pg_temp.m('leo'),
  pg_temp.m('sofia'),  pg_temp.m('hana'),   pg_temp.m('kwame'),  pg_temp.m('mateo'),
  pg_temp.m('leo'),    pg_temp.m('rohan'),  pg_temp.m('hana'),   pg_temp.m('sofia'));

insert into public.forum_roles (year, role, member_id) values
  (2026, 'moderator', pg_temp.m('amara')), (2026, 'moderator_elect', pg_temp.m('meilin')),
  (2026, 'treasurer', pg_temp.m('mateo')), (2026, 'retreat_planner', pg_temp.m('kwame'));

insert into public.library_docs (slug, title, body_md, audience, sort) values ('home', 'Our vision', $md$
# Night Owls is

> Eight founders who meet once a month to tell each other the truth about work, family and the rest of life, and who leave every forum lighter than they came.

# Our ambition

> That every one of us can say, ten years from now, that this room changed a decision that mattered.

## How we got here

The forum formed in January 2026. We wrote our constitution together at the first meeting and signed it in the app the same night.
$md$, 'all', 0);

-- ── Seasons and the Q4 contest ───────────────────────────────────────────────
insert into public.seasons (slug, name, starts_on, ends_on) values
  ('2026-q3', 'Q3 2026', '2026-07-01', '2026-09-30');
insert into public.seasons (slug, name, starts_on, ends_on, contest_name, scoring, checkin_days,
                            points_checkin, points_progress, points_streak, points_goal) values
  ('2026-q4', 'Q4 2026', '2026-10-01', '2026-12-31', 'Race to the retreat', 'goals', 7, 10, 50, 10, 100);

-- ── Meetings ─────────────────────────────────────────────────────────────────
create temp table dmeet (
  n int primary key, held_on date, kind text, ends_on date, host text, theme text, purpose text,
  place text, address text, presenter text, coach text, talk text, starters text[], after_activity text,
  topic1 text, topic2 text, learn1 text, learn2 text
) on commit drop;
insert into dmeet values
  (1, '2026-01-14', 'forum', null, 'amara', 'Setting the year''s intentions', 'To agree how we will be together this year and what each of us wants from it',
   'Amara''s home', '12 Orchid Lane', 'amara', 'meilin', 'Why I started a second company',
   array['What do you want people to say about your 2026?', 'What are you most afraid to admit at this table?'], 'Dinner at Lantern House',
   'rohan|Whether to take outside money for the platform|Two term sheets, both with board seats',
   'sofia|Moving the family closer to my parents|School year starts in August',
   'We wrote the constitution together and signed it the same night.', 'Arriving on time matters more than we thought.'),
  (2, '2026-02-11', 'forum', null, 'mateo', 'Hard conversations', 'To practise the conversations we keep putting off',
   'Mateo''s office', 'Level 9, 40 Harbour Road', 'mateo', 'kwame', 'Letting go of my co-founder',
   array['Which conversation have you avoided the longest?', 'Who taught you how to disagree?'], 'Late supper at the harbour',
   'kwame|Second store: lease or wait a year|Landlord wants an answer by April',
   'meilin|Pricing for the enterprise tier|Sales team wants a discount floor',
   'Saying the hard thing early is kinder than saying it late.', 'Practising out loud helps.'),
  (3, '2026-03-11', 'forum', null, 'meilin', 'Family and business', 'To look at where the business and the family pull against each other',
   'A meeting room at The Commons', '3 Market Street', 'meilin', 'amara', 'My father''s company and my own',
   array['What did your parents believe about work?', 'When did the family last come first?'], 'Dumplings around the corner',
   'leo|Stepping back from day-to-day operations|New COO starts in May',
   'mateo|Month-end close takes nine days|Too much is still in spreadsheets',
   'Most of us run the company the way our parents ran the house.', 'Family time needs a calendar slot, not leftovers.'),
  (4, '2026-04-08', 'forum', null, 'rohan', 'Money and meaning', 'To talk about what money is for, now that we have some',
   'Rohan''s rooftop', '88 Banyan Avenue', 'rohan', 'leo', 'Raising a Series B I am not sure I want',
   array['What was your first big purchase and how did it feel?', 'What would you do with a year off?'], 'Barbecue on the roof',
   'amara|Giving: a family foundation or one cause|Kids want a say',
   'rohan|Hiring a head of engineering|Two finalists, very different',
   'Enough is a number worth writing down.', 'Money questions are usually identity questions.'),
  (5, '2026-05-13', 'forum', null, 'sofia', 'Health and energy', 'To be honest about our bodies and our energy',
   'Sofia''s studio', '5 Linden Walk', 'sofia', 'hana', 'Burnout, and what came after',
   array['When did you last sleep eight hours?', 'What gives you energy that you have stopped doing?'], 'Walk in the gardens, then dinner',
   'sofia|Training for a marathon at 45|Knee is the question',
   'meilin|Sleep: four kids between us and a red-eye a week|',
   'Energy is a leadership tool, not a luxury.', 'Several of us are running on fumes and calling it drive.'),
  (6, '2026-06-10', 'forum', null, 'kwame', 'Halfway', 'To look back at January''s intentions at the halfway mark',
   'Kwame''s flagship store, after hours', '21 Coral Street', 'kwame', 'mateo', 'The second store, six months on',
   array['Which January intention surprised you?', 'What do you want the second half to feel like?'], 'Tasting menu at Fennel',
   'kwame|Bringing my brother into the business|He has asked twice',
   'leo|Selling the logistics arm|An offer came in unasked',
   'Half of our intentions changed, and that is fine.', 'Writing them down is what made the review possible.'),
  (7, '2026-07-08', 'forum', null, 'leo', 'Our stories', 'To welcome Hana and tell the stories that brought each of us here',
   'Leo''s home', '7 Willow Close', 'hana', 'sofia', 'Hana''s lifeline',
   array['What is a moment that changed your direction?', 'What do you hope Hana learns about us early?'], 'Long dinner in the garden',
   'hana|Wholesale or direct to customer|Margins versus control',
   'mateo|Bringing in a finance partner|',
   'A new member changes the room for the better.', 'Lifelines are worth repeating every year.'),
  (8, '2026-08-12', 'forum', null, 'hana', 'Leading through change', 'To share how we lead people through change we did not choose',
   'Hana''s showroom', '14 Silk Road', 'leo', 'rohan', 'Restructuring the team after the merger',
   array['What change did you resist and later welcome?', 'Who do you call first when things break?'], 'Ramen and karaoke',
   'meilin|Opening an office abroad|Visa timeline is the bottleneck',
   'sofia|Board seat offer from a client|Conflict of interest to check',
   'People forgive change; they do not forgive surprise.', 'Over-communicate, then do it again.'),
  (9, '2026-09-09', 'forum', null, 'amara', 'Failure we learned from', 'To tell the story of a failure we are still learning from',
   'Amara''s home', '12 Orchid Lane', 'rohan', 'meilin', 'The product we shut down',
   array['What failure are you secretly proud of?', 'What did you lose that you would not want back?'], 'Pizza oven in the yard',
   'rohan|Nine open engineering roles|Recruiter fees are eating the budget',
   'amara|Series A timing|Lead investor wants Q4',
   'Our worst years taught us the most.', 'Shame shrinks when it is spoken.'),
  (10, '2026-10-14', 'forum', null, 'mateo', 'Legacy', 'To ask what we are building that will outlast us',
   'Mateo''s office', 'Level 9, 40 Harbour Road', 'kwame', 'mateo', 'What I want my children to inherit',
   array['What will people remember you for?', 'What are you building that you will never see finished?'], 'Supper by the water',
   'leo|Reading more, working less|Twelve books before the year ends',
   'kwame|Second store launch date|December or January',
   'Legacy is decided in ordinary weeks.', 'Goals for the race should be ones we would chase anyway.'),
  (11, '2026-11-11', 'forum', null, 'meilin', 'Gratitude', 'To thank the people behind us, out loud',
   'A meeting room at The Commons', '3 Market Street', 'sofia', 'amara', 'The coach who changed my career',
   array['Who have you never properly thanked?', 'What are you grateful for this month?'], 'Hotpot',
   'hana|Hiring my first general manager|Two internal candidates',
   'mateo|Year-end bonus pool|How transparent to be',
   'Gratitude said out loud lands differently from gratitude felt.', 'Several of us wrote a thank-you note that night.'),
  (12, '2026-12-02', 'forum', null, 'kwame', 'Year in review', 'To look back at our forum year and set up the next one',
   'Kwame''s flagship store, after hours', '21 Coral Street', 'meilin', 'leo', 'Taking over as moderator',
   array['What was your best forum moment this year?', 'What should the forum keep, stop and start?'], 'Rooftop dinner if the weather holds',
   null, null, null, null),
  (13, '2026-12-11', 'retreat', '2026-12-13', 'kwame', 'The next chapter', 'To step away for three days and plan the year ahead together',
   'Pine Ridge Lodge', 'Ridge Road, km 14', 'amara', 'kwame', 'Ten years from now',
   array['Where will you be on this weekend in 2036?', 'What do you need from this forum next year?'], 'Bonfire on the last night',
   null, null, null, null),
  -- Next year is already planned: hosts, themes, presenters and coaches.
  (14, '2027-01-14', 'forum', null, 'sofia', 'Fresh starts', 'To set our intentions for 2027 with the new moderator',
   'Sofia''s studio', '5 Linden Walk', 'leo', 'meilin', 'Stepping back without stepping away',
   array['What will you stop doing in 2027?', 'Who do you want to be by next December?'], 'Dinner at Lantern House',
   null, null, null, null),
  (15, '2027-02-10', 'forum', null, 'rohan', 'Trust', 'To look at where trust is built and broken in our companies and families',
   'Rohan''s rooftop', '88 Banyan Avenue', 'mateo', 'hana', 'Rebuilding trust with my team after the restructure',
   array['Who do you trust without question, and why?', 'When did you last say sorry at work?'], 'Barbecue on the roof',
   null, null, null, null);

insert into public.meetings (id, held_on, ends_on, starts_at, place, address, title, kind, status, host_id, theme, after_activity, conversation_starters)
select ('0a1e0000-0000-4000-9000-' || lpad(n::text, 12, '0'))::uuid, held_on, ends_on,
       (held_on + time '18:00') at time zone 'Asia/Singapore',
       place, address,
       case when kind = 'retreat' then 'Forum retreat' else 'Forum' end,
       kind, case when held_on < date '2026-11-28' then 'held' else 'planned' end,
       pg_temp.m(host), theme, after_activity, starters
from dmeet;

create function pg_temp.mid(n int) returns uuid language sql immutable as
  $$ select ('0a1e0000-0000-4000-9000-' || lpad(n::text, 12, '0'))::uuid $$;

insert into public.meeting_presentations (meeting_id, presenter_id, coach_id, kind)
select pg_temp.mid(n), pg_temp.m(presenter), pg_temp.m(coach), 'planned' from dmeet;

insert into public.meeting_planners (meeting_id, member_id)
select pg_temp.mid(n), pg_temp.m(host) from dmeet
union select pg_temp.mid(n), pg_temp.m('amara') from dmeet;

-- Run sheets
insert into public.meeting_agenda_items (meeting_id, position, starts_at, minutes, kind, title, owner_id, details)
select pg_temp.mid(d.n), i.pos, i.t::time, i.mins, i.kind, i.title,
       case i.who when 'host' then pg_temp.m(d.host) when 'mod' then pg_temp.m('amara') when 'presenter' then pg_temp.m(d.presenter) end,
       case i.kind when 'starters' then array_to_string(d.starters, E'\n')
                   when 'presentation' then d.talk
                   when 'meal' then d.after_activity end
from dmeet d
cross join (values
  (1, '17:45', 15, 'arrival',      'Arrive and settle in',                'host'),
  (2, '18:00', 10, 'welcome',      'Opening and confidentiality',         'mod'),
  (3, '18:10', 15, 'starters',     'Communication starter',               'mod'),
  (4, '18:25', 60, 'updates',      'Monthly updates: work, family, personal', 'mod'),
  (5, '19:25', 15, 'break',        'Break',                               null),
  (6, '19:40', 75, 'presentation', 'Presentation',                        'presenter'),
  (7, '20:55', 15, 'close',        'Closing: one sentence each',          'mod'),
  (8, '21:15', 90, 'meal',         'Dinner',                              'host')
) as i(pos, t, mins, kind, title, who)
where d.kind = 'forum';

insert into public.meeting_agenda_items (meeting_id, position, day, starts_at, minutes, kind, title, owner_id, details) values
  (pg_temp.mid(13), 1, '2026-12-11', '11:00', 120, 'travel',       'Drive up to Pine Ridge Lodge', pg_temp.m('kwame'), 'Cars leave the city at 11. Airport pickups for Sofia and Hana at 11:40.'),
  (pg_temp.mid(13), 2, '2026-12-11', '14:00', 60,  'hotel',        'Check in',                     null, null),
  (pg_temp.mid(13), 3, '2026-12-11', '15:30', 30,  'welcome',      'Opening and confidentiality',  pg_temp.m('amara'), null),
  (pg_temp.mid(13), 4, '2026-12-11', '16:00', 120, 'updates',      'Deep updates: the year behind us', pg_temp.m('amara'), '15 minutes each.'),
  (pg_temp.mid(13), 5, '2026-12-11', '19:00', 120, 'meal',         'Dinner at the lodge',          pg_temp.m('kwame'), null),
  (pg_temp.mid(13), 6, '2026-12-12', '07:00', 90,  'activity',     'Sunrise hike to the ridge',    pg_temp.m('sofia'), null),
  (pg_temp.mid(13), 7, '2026-12-12', '10:00', 120, 'presentation', 'Ten years from now',           pg_temp.m('amara'), null),
  (pg_temp.mid(13), 8, '2026-12-12', '13:00', 180, 'free',         'Free afternoon',               null, null),
  (pg_temp.mid(13), 9, '2026-12-12', '17:00', 90,  'goals',        'Race to the retreat: results and next year''s goals', pg_temp.m('amara'), null),
  (pg_temp.mid(13), 10, '2026-12-12', '20:00', 120, 'activity',    'Bonfire',                      pg_temp.m('kwame'), null),
  (pg_temp.mid(13), 11, '2026-12-13', '10:00', 60, 'close',        'Closing and handover to the moderator-elect', pg_temp.m('meilin'), null),
  (pg_temp.mid(13), 12, '2026-12-13', '12:00', 120, 'travel',      'Drive home',                   null, null);

-- Agendas (Markdown, as an import would store them). Each carries the running
-- Parking Lot: topics raised at the last six forums, grouped by forum date.
create function pg_temp.who(spec text) returns text language sql stable as
  $$ select regexp_replace(name, '\s+\S+$', '') from dm where k = split_part(spec, '|', 1) $$;

insert into public.meeting_doc_sources (meeting_id, title, body_md, source_updated_at)
select pg_temp.mid(d.n),
       'Agenda · ' || to_char(d.held_on, 'FMDD Mon YYYY'),
       concat_ws(E'\n',
         '## Purpose', d.purpose || '.', '',
         '## Location', d.place || ' - ' || d.address, '',
         '## Opening and confidentiality (10 min)', '- ' || pg_temp.who(d.host) || ' welcomes the forum. Amara reads the confidentiality reminder and each member confirms it.', '',
         '## Communication starter (15 min)', (select string_agg('- ' || q, E'\n') from unnest(d.starters) q), '',
         '## Monthly updates (60 min)', '- Work, family, personal: the high, the low and what is coming. Five minutes each, no comments.', '',
         '## Presentation (75 min)', '- ' || pg_temp.who(d.presenter) || ' presents, coached by ' || pg_temp.who(d.coach) || ': ' || d.talk || '.',
           '- Clarifying questions only, then experiences, no advice.', '',
         '## Closing (15 min)', '- One sentence each: what I take away.',
           coalesce('- Next forum: ' || (select to_char(x.held_on, 'FMDD Mon') || ', hosted by ' || pg_temp.who(x.host) from dmeet x where x.n = d.n + 1) || '.', '- Next forum: to be set.'), '',
         '## Parking Lot', '',
         (select string_agg(
                   '**' || to_char(p.held_on, 'Mon FMDD') || '**' || E'\n' ||
                   concat_ws(E'\n',
                     '- ' || pg_temp.who(p.topic1) || ' - ' || split_part(p.topic1, '|', 2)
                       || case when p.n = d.n - 1 then ' - next forum' else '' end,
                     nullif('  - ' || split_part(p.topic1, '|', 3), '  - '),
                     '- ' || pg_temp.who(p.topic2) || ' - ' || split_part(p.topic2, '|', 2),
                     nullif('  - ' || split_part(p.topic2, '|', 3), '  - ')),
                   E'\n\n' order by p.held_on)
            from dmeet p
           where p.topic1 is not null and p.n <= least(d.n, 11) and p.n > least(d.n, 11) - 6), '',
         case when d.learn1 is not null and d.held_on < date '2026-11-28'
              then concat_ws(E'\n', '# Learnings', '', '- ' || d.learn1, '- ' || d.learn2) end),
       (d.held_on - 7)::timestamptz
from dmeet d
where d.kind = 'forum';

-- Agenda search for Ask AI, the way the app's indexer splits it (lib/chunks.ts).
insert into public.meeting_chunks (meeting_id, content, visible_from)
select s.meeting_id,
       case when p.visible_from is not null then s.title || E'\n\n## Parking Lot\n\n' || p.body
            else s.title || E'\n\n' || regexp_replace(p.body, '^##\s+Parking Lot\s*$', '', 'gmi') end,
       p.visible_from
from public.meeting_doc_sources s
join public.meetings mt on mt.id = s.meeting_id
cross join lateral public.agenda_parts(s.body_md, mt.held_on) p
where btrim(p.body, E' \n') <> '';

-- ── The constitution: everyone signed version 1 ─────────────────────────────
update public.constitution_versions set published_at = '2026-01-14 20:45+08', published_by = pg_temp.m('amara') where version = 1;
insert into public.constitution_signatures (version_id, user_id, typed_name, consent, sha256_shown, ip, user_agent, signed_at)
select v.id, dm.id, dm.name,
       format('I have read the Constitution of %s (version %s) and I agree to it. I understand that typing my name is my signature.',
              (select name from public.forum_settings), v.version),
       v.sha256, '203.0.113.' || (10 + row_number() over (order by dm.k))::text, 'Mozilla/5.0 (demo)',
       case when dm.founding then timestamptz '2026-01-14 21:05+08' + (row_number() over (order by dm.k)) * interval '3 minutes'
            else timestamptz '2026-07-01 09:12+08' end
from dm cross join public.constitution_versions v where v.version = 1;

-- ── Kitty ────────────────────────────────────────────────────────────────────
-- Dues: 250 per member for each forum held, booked by the treasurer after the
-- forum. Hana from her first forum in July.
insert into public.kitty_entries (entry_on, direction, amount_vnd, category, member_id, meeting_id, note, created_by, created_at)
select d.held_on, 'in', 250, 'dues', dm.id, pg_temp.mid(d.n), null, pg_temp.m('mateo'),
       d.held_on::timestamptz + interval '14 hours' + row_number() over (partition by d.n order by dm.k) * interval '1 minute'
from dm cross join dmeet d
where d.kind = 'forum' and d.held_on < date '2026-11-28' and d.held_on >= dm.joined;

insert into public.kitty_entries (entry_on, direction, amount_vnd, category, member_id, meeting_id, note, created_by, created_at) values
  ('2026-03-11', 'in',   50, 'fine',  pg_temp.m('rohan'),  pg_temp.mid(3),  'Late arrival',                     pg_temp.m('mateo'), '2026-03-11 21:30+08'),
  ('2026-05-13', 'in',  250, 'fine',  pg_temp.m('kwame'),  pg_temp.mid(5),  'Absence without 48 hours'' notice', pg_temp.m('mateo'), '2026-05-13 21:30+08'),
  ('2026-06-10', 'in',   50, 'fine',  pg_temp.m('mateo'), pg_temp.mid(6),  'Phone in the room (self-reported)', pg_temp.m('mateo'), '2026-06-10 21:30+08'),
  ('2026-08-12', 'in',   50, 'fine',  pg_temp.m('sofia'),  pg_temp.mid(8),  'Late arrival',                     pg_temp.m('mateo'), '2026-08-12 21:30+08'),
  ('2026-02-11', 'out', 420, 'after_forum',  null, pg_temp.mid(2),  'Late supper at the harbour',  pg_temp.m('mateo'), '2026-02-12 09:00+08'),
  ('2026-03-11', 'out', 180, 'space_rental', null, pg_temp.mid(3),  'Meeting room at The Commons', pg_temp.m('mateo'), '2026-03-12 09:00+08'),
  ('2026-06-10', 'out', 510, 'after_forum',  null, pg_temp.mid(6),  'Tasting menu at Fennel',      pg_temp.m('mateo'), '2026-06-11 09:00+08'),
  ('2026-09-09', 'out', 465, 'after_forum',  null, pg_temp.mid(9),  'Pizza night supplies',        pg_temp.m('mateo'), '2026-09-10 09:00+08'),
  ('2026-10-20', 'out', 1500, 'retreat',     null, pg_temp.mid(13), 'Pine Ridge Lodge deposit',    pg_temp.m('mateo'), '2026-10-20 10:00+08'),
  ('2026-11-11', 'out', 180, 'space_rental', null, pg_temp.mid(11), 'Meeting room at The Commons', pg_temp.m('mateo'), '2026-11-12 09:00+08'),
  ('2026-11-11', 'out', 380, 'after_forum',  null, pg_temp.mid(11), 'Hotpot',                      pg_temp.m('mateo'), '2026-11-12 09:05+08');

-- ── Goals ────────────────────────────────────────────────────────────────────
-- Q3: a quiet season without a contest.
insert into public.goals (id, user_id, title, measure, unit, target_value, current_value, current_progress, current_status, target_date, coach_id, season_id, created_at)
select gen_random_uuid(), pg_temp.m(k), title, measure, unit, target, val, least(100, round(val / target * 100))::int, status, '2026-09-30',
       pg_temp.m(coach), (select id from public.seasons where slug = '2026-q3'), '2026-07-03 10:00+08'
from (values
  ('amara',  'Close the bridge round',           'Committed, as a share of the round', '%',       100, 100, 'hit',      'meilin'),
  ('rohan',  'Ship the new onboarding',          'Milestones shipped',                 'milestones', 5,   5, 'hit',      'leo'),
  ('sofia',  'Run three times a week',           'Weeks at three runs',                'weeks',    13,  11, 'behind',   'hana'),
  ('kwame',  'Sign the second store lease',      'Steps done',                         'steps',     4,   4, 'hit',      'mateo')
) g(k, title, measure, unit, target, val, status, coach);

-- Q4: Race to the retreat, scored on weekly check-ins.
create temp table dgoal (k text primary key, gid uuid, title text, measure text, unit text, target numeric, coach text, status text, vals numeric[]) on commit drop;
-- vals: the value checked in each week (Oct 7, 14, 21, 28, Nov 4, 11, 18, 25; null = missed), then this week's
insert into dgoal values
  ('amara',  gen_random_uuid(), 'Close the Series A',                  'Committed, as a share of the round', '%',      100, 'meilin', 'on_track', array[10,20,25,40,55,60,70,80,85]),
  ('mateo', gen_random_uuid(), 'Automate month-end: save 40 hours',   'Hours saved per close',              'hours',   40, 'kwame',  'at_risk',  array[2,null,6,8,null,12,null,16,null]),
  ('meilin', gen_random_uuid(), 'Sign 12 new enterprise clients',      'Contracts signed',                   'clients', 12, 'amara',  'on_track', array[1,2,2,4,5,6,7,8,9]),
  ('rohan',  gen_random_uuid(), 'Hire 9 senior engineers',             'Offers accepted',                    'hires',    9, 'leo',    'on_track', array[0,1,1,2,3,4,5,6,null]),
  ('sofia',  gen_random_uuid(), 'Run 300 km before the retreat',       'Kilometres run since 1 Oct',         'km',     300, 'hana',   'on_track', array[22,48,70,95,121,150,176,203,null]),
  ('kwame',  gen_random_uuid(), 'Open the second store',               'Launch plan done',                   '%',      100, 'mateo', 'behind',   array[10,null,25,30,null,45,52,60,null]),
  ('leo',    gen_random_uuid(), 'Read 12 books by the retreat',        'Books finished',                     'books',   12, 'rohan',  'on_track', array[1,2,3,4,4,5,6,7,8]),
  ('hana',   gen_random_uuid(), 'Online sales at 50k a month',         'Online sales last 30 days, thousands', 'k',     50, 'sofia',  'on_track', array[28,29,31,null,34,36,37,39,40]);

insert into public.goals (id, user_id, title, measure, unit, target_value, current_value, current_progress, current_status, target_date, coach_id, season_id, created_at)
select gid, pg_temp.m(k), title, measure, unit, target, 0, 0, status, '2026-12-11', pg_temp.m(coach),
       (select id from public.seasons where slug = '2026-q4'), '2026-10-02 09:00+08'
from dgoal;

insert into public.goal_checkins (goal_id, user_id, checked_on, value, note, created_at)
select g.gid, pg_temp.m(g.k), w.on_, g.vals[w.i],
       case when w.i = 9 then 'This week so far' end,
       w.on_::timestamptz + interval '20 hours'
from dgoal g
cross join (values (1, '2026-10-07'::date), (2, '2026-10-14'), (3, '2026-10-21'), (4, '2026-10-28'),
                   (5, '2026-11-04'), (6, '2026-11-11'), (7, '2026-11-18'), (8, '2026-11-25'), (9, '2026-11-27')) w(i, on_)
where g.vals[w.i] is not null
order by w.on_;

insert into public.goal_progress (goal_id, progress, status, note, created_at)
select gid, least(100, round(vals[4] / target * 100))::int, 'on_track', 'End of October', '2026-10-31 18:00+08' from dgoal where vals[4] is not null;

insert into public.personal_goals (user_id, title, unit, target_value, current_value, season_id, created_at) values
  (pg_temp.m('leo'), 'Phone-free dinners at home', 'dinners', 40, 29, (select id from public.seasons where slug = '2026-q4'), '2026-10-02 09:10+08'),
  (pg_temp.m('leo'), 'Morning swims', 'swims', 24, 15, (select id from public.seasons where slug = '2026-q4'), '2026-10-02 09:12+08');

-- ── Chat ─────────────────────────────────────────────────────────────────────
create temp table dmsg (n int primary key, k text, reply int, at timestamptz, body text) on commit drop;
insert into dmsg values
  (1,  'kwame',  null, '2026-11-18 08:40+08', 'Retreat update: Pine Ridge Lodge is booked for 11 to 13 December. The deposit is paid from the kitty. Who needs a ride from the airport?'),
  (2,  'sofia',  1,    '2026-11-18 09:02+08', 'Me please. Landing Friday 11:40.'),
  (3,  'hana',   1,    '2026-11-18 09:15+08', 'Me too, I think I''m on the same flight as Sofia.'),
  (4,  'rohan',  1,    '2026-11-18 10:30+08', 'Driving up myself, I can take two more.'),
  (5,  'amara',  null, '2026-11-20 19:05+08', 'Reminder: our December forum is at Kwame''s store on Wednesday 2 December, 6 pm. Theme: year in review. Bring one photo from your year.'),
  (6,  'kwame',  5,    '2026-11-20 19:20+08', 'Parking is in the basement, level B2. Dinner after is on the roof if the weather holds.'),
  (7,  'meilin', 5,    '2026-11-20 20:11+08', 'I may be ten minutes late, my flight lands at 5:20. Fine accepted in advance.'),
  (8,  'mateo', 5,    '2026-11-20 20:14+08', 'Noted. The kitty thanks you.'),
  (9,  'rohan',  null, '2026-11-25 21:10+08', 'Week 8 check-in done: six of nine hires signed. Thank you Leo for the intro last week.'),
  (10, 'leo',    9,    '2026-11-25 21:22+08', 'Glad it worked. The top of the Race to the retreat is getting tight.'),
  (11, 'amara',  9,    '2026-11-25 21:40+08', 'Four of us within a few points. Two more check-ins before the retreat.'),
  (12, 'hana',   null, '2026-11-26 07:55+08', 'Thank you all for Sunday''s call. It helped more than you know.'),
  (13, 'sofia',  12,   '2026-11-26 08:10+08', 'Any time. That is what we are for.'),
  (14, 'mateo', null, '2026-11-27 18:30+08', 'Kitty is up to date through November. Q4 dues are in from everyone, and the balance is on the Kitty page.'),
  (15, 'meilin', null, '2026-11-28 08:05+08', 'Starters for the 2nd are in the agenda. Have a look before Wednesday.');

insert into public.forum_messages (id, author_id, body, reply_to, created_at, sent_on, notified_at)
select ('0a1e0000-0000-4000-a000-' || lpad(n::text, 12, '0'))::uuid, pg_temp.m(k), body,
       case when reply is not null then ('0a1e0000-0000-4000-a000-' || lpad(reply::text, 12, '0'))::uuid end,
       at, (at at time zone 'Asia/Singapore')::date, at
from dmsg order by n;

-- ── The shared demo sign-in is read-only, in the database too ───────────────
-- The app refuses its write requests (NEXT_PUBLIC_DEMO_LOGIN); these policies
-- also refuse writes sent straight to the database API with its token. Ask AI
-- may keep conversations, and the demo account sees only the last 30 minutes
-- of them, so visitors do not read each other's questions for long.
do $$
declare
  demo constant text := '0a1e0000-0000-4000-8000-000000000007';
  t text;
begin
  for t in select tablename from pg_tables where schemaname = 'public' loop
    execute format('drop policy if exists "demo read-only insert" on public.%I', t);
    execute format('drop policy if exists "demo read-only update" on public.%I', t);
    execute format('drop policy if exists "demo read-only delete" on public.%I', t);
    execute format('drop policy if exists "demo recent only" on public.%I', t);
    execute format('create policy "demo read-only update" on public.%I as restrictive for update to authenticated using ((select auth.uid()) is distinct from %L::uuid)', t, demo);
    if t = 'chat_messages' then
      execute format('create policy "demo recent only" on public.%I as restrictive for select to authenticated using ((select auth.uid()) is distinct from %L::uuid or created_at > now() - interval ''30 minutes'')', t, demo);
    else
      execute format('create policy "demo read-only insert" on public.%I as restrictive for insert to authenticated with check ((select auth.uid()) is distinct from %L::uuid)', t, demo);
      execute format('create policy "demo read-only delete" on public.%I as restrictive for delete to authenticated using ((select auth.uid()) is distinct from %L::uuid)', t, demo);
    end if;
  end loop;

  drop policy if exists "demo read-only insert" on storage.objects;
  drop policy if exists "demo read-only update" on storage.objects;
  drop policy if exists "demo read-only delete" on storage.objects;
  execute format('create policy "demo read-only insert" on storage.objects as restrictive for insert to authenticated with check ((select auth.uid()) is distinct from %L::uuid)', demo);
  execute format('create policy "demo read-only update" on storage.objects as restrictive for update to authenticated using ((select auth.uid()) is distinct from %L::uuid)', demo);
  execute format('create policy "demo read-only delete" on storage.objects as restrictive for delete to authenticated using ((select auth.uid()) is distinct from %L::uuid)', demo);
end $$;

-- Its password, email and account cannot be changed or deleted, even through
-- Supabase Auth directly. reset.sh drops this trigger while it sets the sign-ins.
create schema if not exists demo;
revoke all on schema demo from public;
create or replace function demo.lock_account() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.id = '0a1e0000-0000-4000-8000-000000000007'::uuid then
    if tg_op = 'DELETE' then
      raise exception 'the demo account cannot be deleted' using errcode = '42501';
    end if;
    if new.encrypted_password is distinct from old.encrypted_password
       or new.email is distinct from old.email
       or new.phone is distinct from old.phone
       or new.email_change is distinct from old.email_change
       or new.banned_until is distinct from old.banned_until then
      raise exception 'the demo account cannot be changed' using errcode = '42501';
    end if;
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
revoke all on function demo.lock_account() from public;
drop trigger if exists demo_lock on auth.users;
create trigger demo_lock before update or delete on auth.users for each row execute function demo.lock_account();

commit;
