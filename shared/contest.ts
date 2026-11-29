// Contest helpers shared by the website (lib/contest.ts re-exports the season part) and mobile/.
// Seasons live in the seasons table: dates, and since 0034 the contest rules (name, scoring,
// check-in rhythm, points, stakes), read with rulesOf (shared/goal-points.ts). The WHOOP race's
// scores are computed server-side; this only ranks and labels them.
import { rulesOf, type SeasonRuleColumns } from "./goal-points";

export const STALE_DAYS = 7;
export const STRAIN_MAX = 21;
export const FORMULA = "Day score = (Recovery % + Sleep % + Strain ÷ 21 × 100) ÷ 3";

export const today = (now = new Date()) => now.toISOString().slice(0, 10);

export function addDays(day: string, n: number): string {
  const d = new Date(`${day}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}

export function daysBetween(a: string, b: string): number {
  return Math.round((Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / 86_400_000);
}

// ── Seasons ─────────────────────────────────────────────
export type ContestSeason = SeasonRuleColumns & {
  id: string;
  slug: string;
  name: string;
  starts_on: string; // YYYY-MM-DD
  ends_on: string;
  metric?: string | null;
};

/** The season a day belongs to: the latest one that had started (same as public.season_of). */
export function seasonForDay<T extends Pick<ContestSeason, "starts_on">>(seasons: T[], day = today()): T | null {
  let best: T | null = null;
  for (const s of seasons) if (s.starts_on <= day && (!best || s.starts_on > best.starts_on)) best = s;
  return best;
}

/** The season to lock goals into: the newest one, started or not (e.g. Q1 2027 during December). */
export function newestSeason<T extends Pick<ContestSeason, "starts_on">>(seasons: T[]): T | null {
  return seasons.reduce<T | null>((a, s) => (!a || s.starts_on > a.starts_on ? s : a), null);
}

export function seasonLength(s: Pick<ContestSeason, "starts_on" | "ends_on">): number {
  return daysBetween(s.starts_on, s.ends_on) + 1;
}

/** 1-based day of the season, clamped to 0..length. `now` is a Date (its UTC day) or a YYYY-MM-DD day. */
export function dayOfSeason(s: Pick<ContestSeason, "starts_on" | "ends_on">, now: Date | string = new Date()): number {
  const day = daysBetween(s.starts_on, typeof now === "string" ? now : today(now)) + 1;
  return Math.max(0, Math.min(seasonLength(s), day));
}

export function seasonPhase(s: Pick<ContestSeason, "starts_on" | "ends_on">, now = new Date()): "upcoming" | "running" | "over" {
  const t = today(now);
  return t < s.starts_on ? "upcoming" : t > s.ends_on ? "over" : "running";
}

/** Placement stakes (whole units of the forum's currency) for the season, from its ladder. */
export function seasonLadder(s: Pick<ContestSeason, "ladder"> | null): number[] {
  return rulesOf(s).ladder;
}

/** Whether the season has a contest: the forum picked its scoring. A season has none until then. */
export function hasContest(s: Pick<ContestSeason, "scoring"> | null): boolean {
  return rulesOf(s).scoring != null;
}

/** Placement stake for a 0-based rank, in whole units. 0 without a ladder. */
export function seasonPenalty(s: Pick<ContestSeason, "ladder"> | null, rankIndex: number): number {
  const ladder = seasonLadder(s);
  return ladder.length ? ladder[Math.min(rankIndex, ladder.length - 1)] : 0;
}

/** The contest's name: the season's own, else "<season> contest". */
export const contestName = (s: Pick<ContestSeason, "name" | "contest_name">) => s.contest_name?.trim() || `${s.name} contest`;

// ── The WHOOP race ──────────────────────────────────────
export function isStale(lastDataDay: string | null, day = today()): boolean {
  return !lastDataDay || lastDataDay < addDays(day, -STALE_DAYS);
}

type Rankable = { full_name: string; contest_avg: number; contest_days: number };

/** Highest contest average first; riders with no scored days go last, by name. */
export function ranked<T extends Rankable>(rows: T[]): T[] {
  return [...rows].sort(
    (x, y) =>
      Number(y.contest_days > 0) - Number(x.contest_days > 0) ||
      y.contest_avg - x.contest_avg ||
      x.full_name.localeCompare(y.full_name),
  );
}

export function ordinal(n: number): string {
  if (n % 100 >= 11 && n % 100 <= 13) return `${n}th`;
  return `${n}${["th", "st", "nd", "rd"][n % 10] ?? "th"}`;
}

export const one = (x: number) => {
  const r = Math.round(x * 10) / 10;
  return Number.isInteger(r) ? String(r) : r.toFixed(1);
};

/** Score (0–100) → red ≤40, amber 65, blue ≥90, interpolated. Same stops as web and iOS. */
export function scoreColor(s: number): string {
  const stops: [number, [number, number, number]][] = [
    [40, [255, 67, 38]],
    [65, [245, 165, 36]],
    [90, [47, 125, 255]],
  ];
  const x = Math.max(40, Math.min(90, s));
  const i = x <= 65 ? 0 : 1;
  const [x0, c0] = stops[i];
  const [x1, c1] = stops[i + 1];
  const t = (x - x0) / (x1 - x0);
  const c = c0.map((v, k) => Math.round(v + (c1[k] - v) * t));
  return `rgb(${c[0]},${c[1]},${c[2]})`;
}
