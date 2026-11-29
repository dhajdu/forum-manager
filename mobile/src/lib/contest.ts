// Today's season and its contest rules, the way the website's contest layout picks them:
// the latest visible season that has started (in the forum's time zone), its rules from its
// row (shared/goal-points.ts), and which tracks run given forum_settings.whoop_enabled.
import { seasonForDay, type ContestSeason } from "@shared/contest";
import { contestTracks, rulesOf, type ContestRules } from "@shared/goal-points";

export type Contest = {
  season: ContestSeason;
  rules: ContestRules;
  tracks: { goals: boolean; whoop: boolean };
  /** The app shows the WHOOP race board: a WHOOP-scored season with WHOOP switched on. Goal points are on the website. */
  race: boolean;
  today: string; // YYYY-MM-DD, forum time zone
};

export function contestOf(seasons: ContestSeason[], whoopEnabled: boolean, today: string): Contest | null {
  const season = seasonForDay(seasons, today);
  if (!season) return null;
  const rules = rulesOf(season);
  const tracks = contestTracks(rules, whoopEnabled);
  return { season, rules, tracks, race: tracks.whoop && !tracks.goals, today };
}

/** The next season the member can see that hasn't started yet, soonest first. */
export const nextSeason = (seasons: ContestSeason[], today: string) =>
  seasons.filter((s) => s.starts_on > today).sort((a, b) => a.starts_on.localeCompare(b.starts_on))[0] ?? null;
