// Forum settings (public.forum_settings, one row): types, the fallback values and
// the row mapping, shared by the website (lib/forum-config.ts) and mobile/.

export type Organisation = "EO" | "YPO" | "other";

export type ForumSettings = {
  name: string; // e.g. "The Night Owls Forum"
  shortName: string; // e.g. "Night Owls"
  organisation: Organisation;
  currency: string; // ISO 4217, e.g. "VND"
  duesPerForum: number; // per member per forum, in whole units of currency
  timeZone: string; // IANA, e.g. "Asia/Singapore"
  siteUrl: string; // no trailing slash
  whoopEnabled: boolean;
  /** Rider's profile id → coach's profile id (never names: members edit their own). */
  coaches: Record<string, string>;
  /** Display names of everyone on the roster, by profile id. Filled only by getForumSettings (server). */
  rosterNames: Record<string, string>;
};

/** What the browser may see (everything but the coach roster). */
export type PublicForumSettings = Omit<ForumSettings, "coaches" | "rosterNames">;

/** Used only when the row cannot be read (no keys at build time, database down). Neutral on purpose: each forum's own values live in its forum_settings row. */
export const DEFAULT_FORUM_SETTINGS: ForumSettings = {
  name: "Our Forum",
  shortName: "Forum",
  organisation: "EO",
  currency: "USD",
  duesPerForum: 0,
  timeZone: "UTC",
  siteUrl: "http://localhost:3000", // must be a valid URL: metadata and calendar links parse it
  whoopEnabled: true,
  coaches: {},
  rosterNames: {},
};

export function publicSettings(s: ForumSettings): PublicForumSettings {
  const { coaches, rosterNames, ...rest } = s;
  void coaches;
  void rosterNames;
  return rest;
}

/** "Night Owls Forum" → "night-owls-forum": the MCP server name and file names. */
export const forumSlug = (s: Pick<ForumSettings, "shortName">) =>
  s.shortName.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") || "forum";

export type ForumSettingsRow = {
  name: string;
  short_name: string;
  organisation: Organisation;
  currency: string;
  dues_per_forum: number | string;
  time_zone: string;
  site_url: string;
  whoop_enabled: boolean;
  coaches: Record<string, string> | null;
};

export const FORUM_SETTINGS_COLUMNS = "name, short_name, organisation, currency, dues_per_forum, time_zone, site_url, whoop_enabled, coaches";

export function fromRow(r: ForumSettingsRow): ForumSettings {
  return {
    name: r.name,
    shortName: r.short_name,
    organisation: r.organisation,
    currency: r.currency,
    duesPerForum: Number(r.dues_per_forum),
    timeZone: r.time_zone,
    siteUrl: r.site_url.replace(/\/+$/, ""),
    whoopEnabled: r.whoop_enabled,
    coaches: r.coaches ?? {},
    rosterNames: {},
  };
}
