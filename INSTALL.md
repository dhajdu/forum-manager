# Install Forum Manager

Forum Manager is a private app for one EO or YPO forum: agendas, the Parking Lot, a signed constitution, the kitty, chat, goals and contests, and Ask AI. Built with Next.js and Supabase, hosted on Vercel.

## How to install

Open an AI coding assistant that can run commands on your computer (Claude Code, Codex, Cursor or similar) in an empty folder, give it this file, and say: **"Install Forum Manager for my forum."** It asks you a few questions and does the rest.

You need three free accounts before you start: [GitHub](https://github.com), [Supabase](https://supabase.com) and [Vercel](https://vercel.com). For Ask AI you also need an [Anthropic](https://console.anthropic.com) API key. Allow 20 to 45 minutes.

---

## Instructions for the AI assistant

You are installing this application for a forum moderator who is probably not technical. Work through the steps in order. Do the work yourself wherever you can; stop only at the items marked **ASK**, and explain each pause in one plain sentence. Never print a secret key or password back to the user, never commit `.env.local`, and never insert example or placeholder people, meetings, messages or kitty lines into the database.

### Step 0. Check the machine

Confirm `git`, `node` (version 20 or newer), `npm`, `curl` and `openssl` are installed. If one is missing, tell the user what to install and stop. `psql` is needed in Step 6; if it is missing, use any Postgres client library from Node instead (for example the `postgres` package in a scratch folder outside the repository), never the Supabase SQL editor for the whole file.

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
| Moderator's name and email | (theirs) | first admin, `FORUM_MODERATOR_NAME`, `FORUM_CONTACT_EMAIL` |
| Website address, or "none yet" | https://nightowls.example.com | `__SITE_URL__`, `NEXT_PUBLIC_SITE_URL` |

Also ask:

- **Where the data should live.** Suggest the Supabase region nearest the forum (for example Frankfurt for Europe, Singapore for Southeast Asia, N. Virginia for the US East Coast). Explain that it cannot be changed later and that some members' local law may require their data to stay in a region (for example the GDPR in the EU).
- **Whether the forum already has a constitution.** If it does, ask them to paste it. In Step 5 you will rewrite it into the two-column table format of `docs/starter/constitution.md` (one row per section, `<br/>` between sentences that belong on separate lines) and show them the result before using it. If not, the starter constitution is used and the forum edits it later in the app.

### Step 2. ASK the user to secure their accounts

Before anything is created, ask the user to confirm that **two-factor sign-in is on** for their GitHub, Supabase and Vercel accounts, and for anyone else who will have access to them. Give the settings links: github.com/settings/security, supabase.com/dashboard/account/security, vercel.com/account/security. Do not continue until they confirm.

### Step 3. Get the code

Ask the user to click **Use this template** on the Forum Manager GitHub page and create their own **private** repository (Include all branches: off). Clone it and work inside it. Confirm `.env.example` is there (`ls -a`); if it is missing, stop: the copy is incomplete. Run `npm ci`.

### Step 4. ASK the user to create a Supabase project

Have them create a new project at supabase.com: any name, the region agreed in Step 1, and a strong database password that they save in their password manager.

Secrets never go through this chat. Copy `.env.example` to `.env.local` yourself (confirm with `git check-ignore .env.local` that git ignores it), then ask the user to open `.env.local` in a text editor and paste in, from the Supabase dashboard:

- `NEXT_PUBLIC_SUPABASE_URL`: Project Settings > Data API > Project URL
- `NEXT_PUBLIC_SUPABASE_ANON_KEY`: Project Settings > API Keys > the `anon` key
- `SUPABASE_SERVICE_ROLE_KEY`: the `service_role` key on the same page
- `SUPABASE_DB_PASSWORD`: the database password (uncomment the line)

Ask them to paste here only the **Session pooler** connection string (Connect > Session pooler), which has no password in it. Its host differs between projects (`aws-0-…` or `aws-1-…`), so use it exactly as shown, never a guessed one. Then check, without printing any value, that the four lines are filled: `grep -cE '^(NEXT_PUBLIC_SUPABASE_URL|NEXT_PUBLIC_SUPABASE_ANON_KEY|SUPABASE_SERVICE_ROLE_KEY|SUPABASE_DB_PASSWORD)=.+' .env.local` must print 4.

### Step 5. Write `.env.local` and fill in the placeholders

1. In `.env.local`, fill in `NEXT_PUBLIC_SITE_URL` (if the user has no address yet, use `https://<forum-slug>.vercel.app`, pick the Vercel project name to match in Step 8, and update it after Step 8 if Vercel gives a different address). Generate `CRON_SECRET` with `openssl rand -hex 32` and a `SIGNUP_ACCESS_CODE` of three short words joined by dashes, writing both straight into the file without printing them. Set `FORUM_MODERATOR_NAME` and `FORUM_CONTACT_EMAIL` to the moderator's name and email: the privacy, terms and support pages show them. Leave the optional sections commented out.
2. If the user gave you their own constitution, replace the table in `docs/starter/constitution.md` with your rewrite (it may use the same `__…__` placeholders), then run `bash scripts/make-starter.sh` to rebuild `supabase/starter.sql` from it.
3. Replace every `__…__` placeholder in `supabase/schema.sql` and `supabase/starter.sql` with the Step 1 values. Commit the filled files to the forum's own private repository; they are its record of what was installed.
   - In `schema.sql` the values sit inside single quotes: double any apostrophe (`The Founders'' Forum`).
   - In `starter.sql` the values sit inside `$md$` quotes: use them exactly as given, no escaping.
4. Confirm with `grep -c "__[A-Z_]*__" supabase/schema.sql supabase/starter.sql` that both files report 0.
5. Set `"regions"` in `vercel.json` to the Vercel region nearest the Supabase region (for example `fra1` for Frankfurt, `sin1` for Singapore, `iad1` for N. Virginia).

### Step 6. Create the database

1. Apply `supabase/schema.sql`, then `supabase/starter.sql`, to the new project over the Session pooler connection from Step 4 (user `postgres.<project-ref>`, port 5432, SSL required), with the password from `SUPABASE_DB_PASSWORD` passed in the environment (`PGPASSWORD`), never on the command line. Use `psql` if present or any Postgres client library otherwise. Run each file as a single transaction (`psql -v ON_ERROR_STOP=1 --single-transaction -f …`) and stop on the first error. Two notices that `pgcrypto` and `uuid-ossp` already exist are normal.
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

3. Configure Supabase Authentication (dashboard, or the Management API `PATCH /v1/projects/<ref>/config/auth` if the user has given you an access token):
   - **Sign In / Providers > Allow new users to sign up: off.** Members join only through the app's sign-up code, which creates their account on the server; with public sign-ups on, anyone holding the public anon key could create an account without the code.
   - **URL Configuration:** Site URL = the site address; redirect URLs `<site>/**` and, for Step 7 only, `http://localhost:3000/**`.
   - **Passkeys** (the landing page offers "Sign in with passkey"): turn on, with relying party ID = the site's host name (for example `nightowls.example.com`, no `https://`), display name = the forum name, origin = the site address.
   - **OAuth Server** (members' own AI assistants connect through it): turn on, authorization path `/oauth/consent`, and allow dynamic client registration.
   - Leave email confirmation on. Supabase's built-in email sender allows only a few emails an hour (password resets); for more, add the forum's own SMTP under Authentication > Emails.

   Check that public sign-up is refused: `curl -s -o /dev/null -w '%{http_code}\n' "$NEXT_PUBLIC_SUPABASE_URL/auth/v1/signup" -H "apikey: <anon key>" -H 'Content-Type: application/json' -d '{"email":"probe@example.com","password":"probe-password-1"}'` must print 422 (read the key from `.env.local` into a variable; do not echo it).

### Step 7. Run it locally and check

Run `npm run typecheck`, `npm run build`, then `npm run dev`. Open `http://localhost:3000` and confirm the home page loads without an error. Fix anything that fails before moving on. An empty forum is correct; a crash is not. Then remove `http://localhost:3000/**` from the Supabase redirect URLs.

### Step 8. ASK before going live on Vercel

Ask the user whether to go live now. If yes: push the repository to their private GitHub repository and have them import it at vercel.com/new (the free Hobby plan is enough). Before the first deployment finishes, add every filled-in line of `.env.local` **except `SUPABASE_DB_PASSWORD`** as a Vercel environment variable for **Production only**, marked Sensitive (with the Vercel CLI: `printf '%s' "$value" | vercel env add NAME production`, reading each value from the file so it is never printed). Preview deployments get no secrets; leave Vercel's Deployment Protection on for them. Variables starting with `NEXT_PUBLIC_`, and the moderator's name and email on the legal pages, are built into the site, so after any change push a commit to `main` to rebuild. From then on every push to `main` deploys automatically; never deploy from the command line. If the site address changed, update `NEXT_PUBLIC_SITE_URL` in both places, the site address in the app's forum settings, and the Supabase URL Configuration and passkey settings.

### Step 9. Make the moderator the first admin

Tell the moderator the sign-up code **privately** and ask them to create their account on the live site with **Have an access code? Join** (this works with public sign-ups off). Then run:

```sql
update public.profiles
   set is_admin = true, is_founding = true, forum_joined_on = current_date
 where lower(email) = lower('<moderator email>');
```

Confirm it updated one row. Do not choose or handle a password for them. At their next page the app asks them to sign the starter constitution; that is expected.

### Step 10. ASK the user to confirm the security checklist

Show this list and ask them to confirm each item:

- [ ] Two-factor sign-in is on for GitHub, Supabase and Vercel, for everyone with access.
- [ ] The database is in the region nearest the forum (or where members' law requires).
- [ ] The GitHub repository is private.
- [ ] Public sign-ups are off in Supabase (Step 6.3), and `localhost` is no longer a redirect URL.
- [ ] Vercel holds the secrets for Production only, and the database password is not in Vercel.
- [ ] The sign-up code will be shared with each member privately, never in a group chat, and changed (in Vercel, `SIGNUP_ACCESS_CODE`) once everyone has joined.
- [ ] Only the moderator is an admin. When a member leaves, an admin sets their leaving date in the app the same day.
- [ ] The database password is in a password manager and nowhere else.

### Step 11. Offer the optional features

List these and set up only what the user asks for. Each is switched on by uncommenting its lines in `.env.local` and adding the same values in Vercel.

| Feature | Needs |
| --- | --- |
| Ask AI and the AI assistant | An Anthropic API key (`ANTHROPIC_API_KEY`), from a workspace with a monthly spending limit the forum is happy with. Anthropic's [commercial terms](https://www.anthropic.com/legal/commercial-terms) say API data isn't used for training. |
| Email notices | A Resend account and a verified sending domain (`RESEND_API_KEY`, `EMAIL_FROM`) |
| WHOOP health track | A WHOOP developer app; set the `WHOOP_*` values and register `<site>/api/whoop/callback` |
| The phone app (iPhone and Android) | The forum's own Apple developer account (and a Google Play developer account for Android) and an Expo account. Follow **The phone app** below. Members can use the website on any phone without it. |

### Step 12. Hand over

Finish with a short summary: the live address, the moderator's login email, the region, which optional features are on, and where the code lives. Then tell the moderator what to do next:

1. Read the starter constitution under **Forum > Constitution**, change what the forum wants (amounts, attendance, amendments), and publish it. Every member signs at their first login.
2. Pick a treasurer in the kitty settings.
3. Invite members one at a time with the sign-up code, and set each one's first forum date.
4. Plan the first forum.

`DEVELOPERS.md` explains how to change colors, art and code, and how to apply database changes safely.

## The phone app (optional)

The website works on every phone, so the app is optional. It adds push notifications, home-screen widgets and sharing a WHOOP export from the phone. It lives in `mobile/` (Expo, React Native) and is built in Expo's cloud, so nobody needs Xcode or Android Studio. It publishes under the forum's own developer accounts, never someone else's.

Instructions for the AI assistant. Do these only when the user asks for the app, after the website is live.

1. **ASK** the user to sign up for an [Expo](https://expo.dev) account and the [Apple Developer Program](https://developer.apple.com/programs/) (US$99 a year, in the name of the person or company that will own the app). For Android, also a [Google Play developer account](https://play.google.com/console/signup) (US$25 once). Apple's enrolment can take a day or two.
2. Pick a reverse-domain app ID the forum owns, e.g. `com.nightowlsforum.app`. Replace `com.example.forummanager` with it everywhere it appears: `mobile/app.json`, `mobile/targets/widget/`, `mobile/src/lib/widget.ts` and `public/.well-known/`. In `mobile/app.json`, set `name` to the forum's name and replace `forum.example.com` with the website's domain. Add the Apple team ID (Apple Developer → Membership) as `ios.appleTeamId` in `mobile/app.json`, and put it in place of `YOUR_TEAM_ID` in `public/.well-known/apple-app-site-association`.
3. In `mobile/`, run `npx eas-cli@latest init` while signed in to the forum's Expo account. That adds the Expo owner and project ID to `app.json`. Then run `npx eas-cli@latest update:configure`.
4. In expo.dev → the project → Environment variables, set the values in `mobile/.env.example` for the `preview` and `production` environments. For local runs, copy that file to `mobile/.env.local`.
5. In the GitHub repository, add the secret `EXPO_TOKEN` (an Expo robot token). Builds then run from **Actions → EAS mobile → Run workflow**: `build` for a new app binary, `update` for a JavaScript-only fix.
6. **ASK** the user to set up push. They upload an Apple push key to Expo (expo.dev → project → Credentials). Then set `EXPO_ACCESS_TOKEN` and `MOBILE_APP_SCHEME` in Vercel (see `.env.example`).
7. For Android: Android push uses Firebase. The user creates a Firebase project with an Android app under the same app ID, downloads `google-services.json`, and stores it in expo.dev as a secret file variable named `GOOGLE_SERVICES_JSON`. It is never committed; without it Android push stays off. They also upload the Firebase service-account key to Expo (Credentials → Android → FCM V1). Once the first Android build is signed, put the signing certificate's SHA-256 fingerprint (expo.dev → Credentials → Android) in place of `YOUR_SHA256_CERT_FINGERPRINT` in `public/.well-known/assetlinks.json`, so website links open the app.
8. For TestFlight and the App Store, the user creates the app in App Store Connect. Fill in `submit.production.ios` in `mobile/eas.json` (`ascAppId`, `appleTeamId`, and the App Store Connect API key's ID and issuer). Store the key itself as the GitHub secret `ASC_API_KEY_P8`, never in the repository. Run the workflow with `build`, profile `production` and `submit` ticked.
9. Commit the changed files and push. The website redeploys with the app-link files.

---

## What is in the box

- `app/`, `components/`, `lib/`, `shared/`: the application
- `mobile/`: the optional phone app (Expo), and `.github/workflows/eas-mobile.yml`, which builds it in Expo's cloud
- `supabase/schema.sql`: the full database structure, with row-level security on every table, storage buckets and their access rules
- `supabase/starter.sql`: starter content only: the constitution as version 1, the forum protocol page, dues and a first season
- `docs/starter/`: the starter constitution and forum protocol as Markdown
- `supabase/tests/`: the access (leak) tests
- `demo/`: the public demo's fictional forum, its reset script, and `demo/phone/`, the page that frames the phone app's web demo. Only for the demo; the reset script refuses to run anywhere else

No member, meeting, message, kitty or signature data from any forum is included.
