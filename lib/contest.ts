// Contest season helpers shared across the app.
//
// Seasons live in the seasons table: dates, and since 0034 the contest rules
// (name, scoring, check-in rhythm, points, stakes). Scoring and rules are in
// lib/goal-points.ts; this file is about which season and which day. The code
// lives in shared/contest.ts so the Expo app reads seasons the same way.
export {
  contestName,
  dayOfSeason,
  hasContest,
  newestSeason,
  seasonForDay,
  seasonLadder,
  seasonLength,
  seasonPenalty,
  seasonPhase,
  type ContestSeason,
} from "@/shared/contest";
