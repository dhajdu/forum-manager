import { DEFAULT_FORUM_SETTINGS } from "@shared/forum-settings";

// The forum's time zone (forum_settings.time_zone), set when the settings load (lib/forum.tsx).
let tz = DEFAULT_FORUM_SETTINGS.timeZone;
export const setTimeZone = (zone: string) => {
  tz = zone;
};
const at = (day: string) => new Date(`${day}T12:00:00Z`);

/** "Nov 25" */
export const short = (day: string) => at(day).toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });
/** "Wed 23 Dec" */
export const weekday = (day: string) =>
  at(day).toLocaleDateString("en-GB", { weekday: "short", day: "numeric", month: "short", timeZone: "UTC" }).replace(",", "");
/** "22 Dec" */
export const dayMonth = (day: string) => at(day).toLocaleDateString("en-GB", { day: "numeric", month: "short", timeZone: "UTC" });
/** "28 Jul 2026" */
export const long = (day: string) => at(day).toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric", timeZone: "UTC" });
/** "6:00 pm" in the forum's time zone */
export const time = (iso: string) =>
  new Date(iso).toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit", timeZone: tz }).toLowerCase();
/** Today as YYYY-MM-DD in the forum's time zone (the website's todayIn) */
export const forumToday = () => new Date().toLocaleDateString("en-CA", { timeZone: tz });
/** The hour now (0–23) in the forum's time zone */
export const hourNow = () => Number(new Date().toLocaleString("en-US", { hour: "numeric", hour12: false, timeZone: tz }));
/** "TUE 25 NOV 2026" */
export const stamp = (day: string) =>
  at(day).toLocaleDateString("en-GB", { weekday: "short", day: "numeric", month: "short", year: "numeric", timeZone: "UTC" }).replace(",", "").toUpperCase();

export function ago(iso: string, now = Date.now()): string {
  const min = Math.round((now - Date.parse(iso)) / 60000);
  if (min < 60) return `${Math.max(1, min)} min ago`;
  const h = Math.round(min / 60);
  if (h < 48) return `${h} hour${h === 1 ? "" : "s"} ago`;
  return `${Math.round(h / 24)} days ago`;
}
