# Install Forum Manager

Forum Manager is a private app for one EO or YPO forum: agendas, the Parking Lot, a signed constitution, the kitty, chat, goals and contests, and Ask AI. Built with Next.js and Supabase, hosted on Vercel.

## How to install

Open an AI coding assistant that can run commands on your computer (Claude Code, Codex, Cursor or similar) in an empty folder, give it this file, and say: **"Install Forum Manager for my forum."** It asks you a few questions and does the rest.

You need three free accounts before you start: [GitHub](https://github.com), [Supabase](https://supabase.com) and [Vercel](https://vercel.com). For Ask AI you also need an [Anthropic](https://console.anthropic.com) API key. Allow under an hour.

---

## Instructions for the AI assistant

You are installing this application for a forum moderator who is probably not technical. Work through the steps in order. Do the work yourself wherever you can; stop only at the items marked **ASK**, and explain each pause in one plain sentence. Never print a secret key or password back to the user, never commit `.env.local`, and never insert example or placeholder people, meetings, messages or kitty lines into the database.

### Step 0. Check the machine

Confirm `git`, `node` (version 20 or newer) and `npm` are installed. If one is missing, tell the user what to install and stop. `psql` is useful but optional.

### Step 1. ASK for the forum's details

Ask for all of these in one message, offering the example as a suggestion where it helps:

| Value | Example | Used as |
| --- | --- | --- |
| Forum name, as members say it | The Night Owls Forum | `__FORUM_NAME__` |
| Short name for tight spaces | Night Owls | `__FORUM_SHORT_NAME__` |
| EO or YPO | EO | `__FORUM_ORG__` |
| Currency members pay in, three-letter code | USD | `__CURRENCY__` |
| Dues per forum meeting, a whole number | 250 | `__DUES_PER_FORUM__` |
| Late fine and absence fine, whole numbers | 50 and 250 (suggest a fifth of dues and the full dues) | `__FINE_LATE__`, `__FINE_ABSENT__` |
| Time zone (offer the IANA name you think fits) | Europe/Lisbon | `__TIME_ZONE__` |
| Moderator's name and email | (theirs) | first admin |
| Website address, or "none yet" | https://nightowls.example.com | `__SITE_URL__`, `NEXT_PUBLIC_SITE_URL` |

Also ask:

- **Where the data should live.** Suggest the Supabase region nearest the forum (for example Frankfurt for Europe, Singapore for Southeast Asia, N. Virginia for the US East Coast). Explain that it cannot be changed later and that some members' local law may require their data to stay in a region (for example the GDPR in the EU).
- **Whether the forum already has a constitution.** If it does, ask them to paste it. In Step 5 you will rewrite it into the two-column table format of `docs/starter/constitution.md` (one row per section, `<br/>` between sentences that belong on separate lines) and show them the result before using it. If not, the starter constitution is used and the forum edits it later in the app.

### Step 2. ASK the user to secure their accounts

Before anything is created, ask the user to confirm that **two-factor sign-in is on** for their GitHub, Supabase and Vercel accounts, and for anyone else who will have access to them. Give the settings links: github.com/settings/security, supabase.com/dashboard/account/security, vercel.com/account/security. Do not continue until they confirm.

### Step 3. Get the code

Ask the user to click **Use this template** on the Forum Manager GitHub page to create their own **private** repository, then clone it and work inside it. Run `npm ci`.

### Step 4. ASK the user to create a Supabase project

Have them create a new project at supabase.com: any name, the region agreed in Step 1, and a strong database password that they save in their password manager. Then ask them to paste, from Project Settings:

- Project URL
- Publishable (anon) key
- Secret (service role) key
- Database password
- The **Session pooler** connection string (Connect > Session pooler)

### Step 5. Write `.env.local` and fill in the placeholders

1. Copy `.env.example` to `.env.local`. Fill in the Supabase values and `NEXT_PUBLIC_SITE_URL` (if the user has no address yet, use `https://<forum-slug>.vercel.app` and update it after Step 8). Generate `CRON_SECRET` with `openssl rand -hex 32`. Generate a `SIGNUP_ACCESS_CODE` of three short words joined by dashes. Put the database password in `SUPABASE_DB_PASSWORD`. Leave the optional sections commented out.
2. If the user gave you their own constitution, replace the table in `docs/starter/constitution.md` with your rewrite (it may use the same `__…__` placeholders), then run `bash scripts/make-starter.sh` to rebuild `supabase/starter.sql` from it.
3. Replace every `__…__` placeholder in `supabase/schema.sql` and `supabase/starter.sql` with the Step 1 values.
   - In `schema.sql` the values sit inside single quotes: double any apostrophe (`The Founders'' Forum`).
   - In `starter.sql` the values sit inside `$md$` quotes: use them exactly as given, no escaping.
4. Confirm with `grep -c "__[A-Z_]*__" supabase/schema.sql supabase/starter.sql` that both files report 0.
5. Set `"regions"` in `vercel.json` to the Vercel region nearest the Supabase region (for example `fra1` for Frankfurt, `sin1` for Singapore, `iad1` for N. Virginia).

### Step 6. Create the database

1. Apply `supabase/schema.sql`, then `supabase/starter.sql`, to the new project as the `postgres` user over the Session pooler connection (port 5432, SSL required), using `psql` if present or any Postgres client library otherwise. Run each file as a single transaction (`psql -v ON_ERROR_STOP=1 --single-transaction -f …`) and stop on the first error.
2. Verify:

```sql
select count(*) from information_schema.tables where table_schema = 'public' and table_type = 'BASE TABLE'; -- same as: grep -c '^CREATE TABLE' supabase/schema.sql
select count(*) from pg_tables where schemaname = 'public' and not rowsecurity;                              -- 0
select version, change_note from public.constitution_versions;                                               -- 1, First version.
select slug from public.library_docs order by sort;                                                          -- constitution, forum-protocol
select id from storage.buckets order by id;                                                                  -- avatars, forum-resources, gallery, meeting-files, whoop
select name, currency, time_zone from public.forum_settings;                                                -- the Step 1 answers
select count(*) from public.profiles;                                                                        -- 0
-- Privileges: members must not be able to make themselves admin, and the
-- anonymous key must not reach the kitty. Every line must return false.
select has_column_privilege('authenticated', 'public.profiles', 'is_admin', 'UPDATE');                     -- false
select has_column_privilege('authenticated', 'public.profiles', 'forum_joined_on', 'UPDATE');              -- false
select has_table_privilege('authenticated', 'public.profiles', 'INSERT, UPDATE, DELETE');                  -- false
select has_function_privilege('anon', 'public.book_checkin_fine(uuid,uuid,date,date,text)', 'EXECUTE');    -- false
select has_function_privilege('authenticated', 'public.book_checkin_fine(uuid,uuid,date,date,text)', 'EXECUTE'); -- false
```

If any privilege line returns true, stop: `schema.sql` was applied without its `REVOKE ALL ... FROM anon, authenticated` block. Do not go live.

3. In Supabase under **Authentication > URL Configuration**, set the Site URL to the site address and add `<site>/**` and `http://localhost:3000/**` as redirect URLs.

### Step 7. Run it locally and check

Run `npm run typecheck`, `npm run build`, then `npm run dev`. Open `http://localhost:3000` and confirm the home page loads without an error. Fix anything that fails before moving on. An empty forum is correct; a crash is not.

### Step 8. ASK before going live on Vercel

Ask the user whether to go live now. If yes: push the repository to their private GitHub repository, have them import it at vercel.com/new, and add every filled-in line of `.env.local` **except `SUPABASE_DB_PASSWORD`** as a Vercel environment variable. From then on every push to `main` deploys automatically; never deploy from the command line. If the site address changed, update `NEXT_PUBLIC_SITE_URL` in both places, the site address in the app's forum settings, and the Supabase URL Configuration.

### Step 9. Make the moderator the first admin

Tell the moderator the sign-up code **privately** and ask them to create their account on the live site. Then run:

```sql
update public.profiles
   set is_admin = true, is_founding = true, forum_joined_on = current_date
 where lower(email) = lower('<moderator email>');
```

Confirm it updated one row. Do not choose or handle a password for them.

### Step 10. ASK the user to confirm the security checklist

Show this list and ask them to confirm each item:

- [ ] Two-factor sign-in is on for GitHub, Supabase and Vercel, for everyone with access.
- [ ] The database is in the region nearest the forum (or where members' law requires).
- [ ] The GitHub repository is private.
- [ ] The sign-up code will be shared with each member privately, never in a group chat, and changed (in Vercel, `SIGNUP_ACCESS_CODE`) once everyone has joined.
- [ ] Only the moderator is an admin. When a member leaves, an admin sets their leaving date in the app the same day.
- [ ] The database password is in a password manager and nowhere else.

### Step 11. Offer the optional features

List these and set up only what the user asks for. Each is switched on by uncommenting its lines in `.env.local` and adding the same values in Vercel.

| Feature | Needs |
| --- | --- |
| Ask AI and the AI assistant | An Anthropic API key (`ANTHROPIC_API_KEY`). The Anthropic API does not train on your data. |
| Email notices | A Resend account and a verified sending domain (`RESEND_API_KEY`, `EMAIL_FROM`) |
| WHOOP health track | A WHOOP developer app; set the `WHOOP_*` values and register `<site>/api/whoop/callback` |

### Step 12. Hand over

Finish with a short summary: the live address, the moderator's login email, the region, which optional features are on, and where the code lives. Then tell the moderator what to do next:

1. Read the starter constitution under **Forum > Constitution**, change what the forum wants (amounts, attendance, amendments), and publish it. Every member signs at their first login.
2. Pick a treasurer in the kitty settings.
3. Invite members one at a time with the sign-up code, and set each one's first forum date.
4. Plan the first forum.

`DEVELOPERS.md` explains how to change colors, art and code, and how to apply database changes safely.

---

## What is in the box

- `app/`, `components/`, `lib/`, `shared/`: the application
- `supabase/schema.sql`: the full database structure, with row-level security on every table, storage buckets and their access rules
- `supabase/starter.sql`: starter content only: the constitution as version 1, the forum protocol page, dues and a first season
- `docs/starter/`: the starter constitution and forum protocol as Markdown
- `supabase/tests/`: the access (leak) tests

No member, meeting, message, kitty or signature data from any forum is included.
