# Developer guide

For whoever changes your forum's copy of Forum Manager, by hand or with an AI coding assistant. Back to the [README](README.md).

## Project structure

| Path | What lives there |
| --- | --- |
| `app/(app)/` | The signed-in app, one folder per section: `forum` (agendas, Parking Lot, constitution, resources, planning), `kitty`, `chat`, `goals`, `contest`, `gallery`, `ask`, `me` (profile, members and access, settings) |
| `app/api/` | Server routes: Ask AI, the AI connector (`mcp`), sign-up, scheduled jobs (`cron`), WHOOP, push |
| `app/_data/` | Server-side data loading for the pages; every query runs as the signed-in member, so the database's access rules apply |
| `app/_home/`, `components/` | The home page and shared React components (`Markdown.tsx` renders the constitution and library pages) |
| `app/globals.css` | Design tokens (`:root`) and shared patterns. Page layout lives in a CSS module next to each page |
| `lib/` | Server helpers: Supabase clients, Ask AI, the AI connector, contests, notifications |
| `shared/` | Logic and types shared between the website and a phone app |
| `public/` | Banners, the home and landing art, the social preview image |
| `mobile/` | The optional phone app (Expo, React Native): routes in `mobile/src/app/` mirror the website's paths, data goes straight to Supabase under the same access rules, and settings come from `mobile/.env.example`. `mobile/AGENTS.md` has the rules for changing it. Built in Expo's cloud by `.github/workflows/eas-mobile.yml` |
| `supabase/schema.sql` | The full database structure, row-level security, storage buckets and their rules |
| `supabase/starter.sql` | Starter content: constitution version 1, the forum protocol page, dues, a first season |
| `supabase/tests/` | The access (leak) tests |
| `docs/design-system.md` | The design system: tokens, components and patterns |
| `docs/starter/` | The starter constitution and forum protocol in Markdown; `scripts/make-starter.sh` turns them into `starter.sql` |

## Local setup

You need Node.js 20 or newer. For the leak tests and schema work you also need Docker and the [Supabase CLI](https://supabase.com/docs/guides/cli).

```bash
npm ci
cp .env.example .env.local     # fill in the Supabase keys of a test project, never production
npm run dev                    # http://localhost:3000
```

`.env.example` lists every variable the app reads, with a one-line comment each. When you add a variable in code, add it to `.env.example` and to Vercel in the same change.

## Checks

Run these before every push to `main`:

```bash
npm run typecheck   # TypeScript
npm run lint        # ESLint
npm run build       # the production build (needs the Supabase values in .env.local)
npm run test:leak   # the access tests, against a local Supabase in Docker
```

`npm run test:leak` starts a local Supabase if needed, builds the database from `supabase/schema.sql` and `supabase/starter.sql` with test values, signs in as a founding member, a new member, a future member, a former member and an admin, and checks what each can and cannot read or change. It resets the local database afterwards. Run it after any change to the schema, a page's data loading, Ask AI or the AI connector.

## Changing the database safely

`supabase/schema.sql` is the starting point for a new forum. Changes after install are small numbered files:

1. Write the change as `supabase/migrations/0001_<what>.sql`, `0002_…` and so on. Make it safe to run twice (`create table if not exists`, `drop policy if exists` before `create policy`).
2. Every new table gets `enable row level security` and policies in the same file. A table with no policy is readable by no one, which is safe; a table with RLS off is readable by everyone, which is not.
3. Test it locally: `supabase start`, apply `schema.sql`, `starter.sql` and your migrations, run the app against it, then add a case to `supabase/tests/leak.test.ts` and run `npm run test:leak`.
4. Regenerate the types with `npm run types` and commit them with the migration.
5. Before applying to production, take a schema and data backup with `pg_dump` to a folder outside the repository, and agree a quiet time with the forum.
6. Apply with `psql -v ON_ERROR_STOP=1 --single-transaction -f supabase/migrations/<file>.sql` over the Session pooler connection. Then deploy the code that uses it by pushing to `main`.

Never paste data from production into a migration, a test or an issue.

## Make it your colors

Forum Manager ships with a dark "Neon Noir" theme: graphite backgrounds, a red neon on the left, a blue neon on the right and amber highlights. You can make it your forum's colors in a few minutes.

### Where the colors live

Every color is a token in the `:root` block at the top of `app/globals.css`. `docs/design-system.md` describes each token and the components that use it. The rule that makes this work: **components use tokens only, never their own hex values**, so changing a token changes it everywhere.

| What you see | Tokens |
| --- | --- |
| Accent: links, buttons, focus, the right-hand glow | `--blue`, `--blue-edge`, `--navy` |
| Second accent: the left-hand glow, alerts, fines | `--red`, `--orange` |
| Highlights: dates, current items, badges | `--amber`, `--gold` (first place) |
| Backgrounds | `--bg` (page), `--bg-2` (raised areas), `--surface`, `--surface-2`, `--well`, `--well-soft`, `--popover`, `--avatar-from`, `--avatar-to`, `--nav-on` |
| Text | `--ink` (main), `--ink-soft` (headings), `--muted` (secondary) |
| Lines | `--line`, `--line-soft` |
| Status | `--green` (success, live, up), `--red` (errors, down), `--amber` (warnings) |

### How to change them

1. Edit the hex values in `:root`. Keep the token names.
2. Keep text readable: `--ink` and `--muted` on `--bg` need a contrast ratio of at least 4.5:1 (check with any online contrast checker). If you choose a light background, flip the text tokens to dark at the same time.
3. Change related tokens together: `--blue-edge` is `--blue` at 60% opacity, and the translucent backgrounds are `--bg` with transparency.
4. Do not add hex values anywhere else. If a component needs a new color, add a token to `:root` and use it.
5. Check the home page, Forum, Kitty, Chat and Contest on a phone and a laptop.

### Replace the art

- **Page banners:** `public/banners/*.webp` (about 1800×1000). Each page shows one; the file names match the sections (`back` is Forum, `stances` is Contest, `front` is the gallery).
- **Home and landing art:** `public/hero.webp` and `public/landing.webp` (about 2000×1100).
- **Social preview:** `public/og.jpg` (1200×630), shown when the site link is shared.
- **Icons:** `app/icon.svg` (browser tab), `app/favicon.ico`, `app/apple-icon.png` (180×180, phone home screen).

Keep the same file names and sizes so nothing else needs to change. Use art your forum has the rights to. Think twice before using photos of members: the banners show on every phone that opens the app.

### Ask an AI assistant to do it

Open your coding assistant in the repository and say, for example:

> Change our accent to our forum's color #0E9F6E. Update the accent tokens in app/globals.css :root and anything derived from them, keep text contrast at 4.5:1 or better, don't add hex values outside :root, then run typecheck and lint.

Or:

> Replace the banners in public/banners with these images, keeping the same file names, converted to WebP at about 1800 pixels wide.

Review the change in `npm run dev`, then push to `main` to deploy.
