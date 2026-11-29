# Forum Manager

The room, online: a secure, confidential home for an EO or YPO forum. Agendas, the Parking Lot, a signed constitution, the kitty, chat, goals and contests, and an AI that answers only from what each member may see.

Next.js · Supabase · Vercel. Free for any EO or YPO forum to run and change for its own forum; not for resale (see [Terms](#terms)). Built by a forum and shared with every forum.

**Not an official EO or YPO product.** It is software one forum built for itself. Your forum runs its own copy, on accounts it owns.

---

## The promise

A forum works because of one promise: what is said in the room stays in the room. Forum Manager keeps that promise between meetings too.

| | What Forum Manager does |
| --- | --- |
| **Secure** | Your forum runs its own copy: its own database (Supabase, Postgres on AWS, in the region you choose) and its own website (Vercel). Your forum's data lives in accounts your forum owns; the people who wrote this software never hold it. Ask AI (Anthropic), email (Resend, if you use it) and push notifications (Expo, only with the phone app) process only the parts they need. Access rules are enforced by the database itself, not just the app. Phone notifications never show message text. |
| **Confidential** | New members see forum records only from the day they join. A member who leaves loses access that day. Ask AI answers only from what the asking member may see, and each member's questions stay private. |
| **Compliant** | The constitution is e-signed (typed name, consent, a fingerprint of the exact text, time and IP), and every amendment asks everyone to sign again. Fines and dues are kitty lines every member can check. |
| **Organized** | Forum planning (host, theme, presenter and coach rotation, run sheet), agendas, a searchable Parking Lot, the kitty ledger, goals by season and a resources library, in one place. |
| **Modern** | A fast website that works on any phone, an optional iPhone and Android app published under your forum's own developer accounts, chat with threads to replace group chat apps, Ask AI with conversations, and a connection for members' own AI assistants that sees only what they may see. |
| **Fun** | Seasons with a contest: each member sets a goal, checks in, and climbs a live leaderboard. Stakes can land in the kitty. A WHOOP health track can be added. |

## Screenshots

_Screenshots from the demo forum, The Night Owls Forum, will go here._

Try the demo: [The Night Owls Forum](https://forum-manager-demo.vercel.app/?demo), a made-up forum you can look around in as a read-only member. Or tap through [the phone app](https://forum-manager-phone-demo.vercel.app/phone.html) with the same forum's sample data.

<!-- ![Home](docs/screenshots/home.png) ![Forum](docs/screenshots/forum.png) ![Kitty](docs/screenshots/kitty.png) ![Contest](docs/screenshots/contest.png) -->

## Install it for your forum

[INSTALL.md](INSTALL.md) is a runbook written for an AI coding assistant (Claude Code, Codex, Cursor or similar). Open the assistant in an empty folder and say:

> Follow INSTALL.md in this repository and set up Forum Manager for **The Night Owls Forum**. Give me the website link at the end.

The assistant asks about your forum (name, EO or YPO, currency, dues, time zone, moderator), creates the database, sets up the website and makes the moderator the first admin. You log in to three free accounts when it asks ([GitHub](https://github.com), [Supabase](https://supabase.com), [Vercel](https://vercel.com)), plus [Anthropic](https://console.anthropic.com) if you want Ask AI. Plan on 20 to 45 minutes.

Your forum then edits the starter constitution in the app, and every member signs it at their first login.

The phone app is optional. INSTALL.md's **The phone app** section sets it up under your forum's own Apple and Google developer accounts.

To change colors, art or code, see [DEVELOPERS.md](DEVELOPERS.md).

## Security

Forum Manager is **not a certified compliance product**. It has no SOC 2, ISO 27001 or similar certification, and using it does not make your forum compliant with any law or standard.

Its protections depend on your forum keeping its own accounts safe. The install sets up the basics, and you should keep them:

- Two-factor sign-in on GitHub, Supabase and Vercel, for everyone who has access.
- The database in the region nearest your forum, or where your members' local law requires it.
- The sign-up code shared privately, one member at a time, never in a group chat.
- As few admins as possible. Remove access the day someone leaves.

The access rules are tested: `npm run test:leak` checks what founding, new, future and former members and admins can and cannot see.

## Terms

Free for any EO or YPO forum to run and change for its own forum. Not for resale: you may not resell it, white-label it, or host it for other forums or organisations without written permission. The full terms are the PolyForm Internal Use License in [LICENSE](LICENSE).

The software comes as is, without warranty. Your forum is responsible for its own accounts, its data and how it uses the app.
