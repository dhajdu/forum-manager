// Forum settings types, the fallback values and a reader that takes any client.
// The types, fallback and row mapping live in shared/forum-settings.ts (the app uses
// them too). Safe to import anywhere (client components too); the cached server
// loader is lib/forum-settings.ts.
import type { SupabaseClient } from "@supabase/supabase-js";
import { DEFAULT_FORUM_SETTINGS, FORUM_SETTINGS_COLUMNS, fromRow, type ForumSettings, type ForumSettingsRow } from "@/shared/forum-settings";

export * from "@/shared/forum-settings";

/** Read the row with the given client. Throws if it cannot (e.g. RLS: not an active member). */
export async function readForumSettingsOrThrow(db: unknown): Promise<ForumSettings> {
  const { data, error } = await (db as SupabaseClient).from("forum_settings").select(FORUM_SETTINGS_COLUMNS).maybeSingle();
  if (error || !data) throw new Error(error?.message ?? "forum_settings row missing");
  return fromRow(data as ForumSettingsRow);
}

/**
 * Read the row on a member's own session (Ask and MCP, which never use the
 * service role). Falls back to DEFAULT_FORUM_SETTINGS.
 */
export async function readForumSettings(db: unknown): Promise<ForumSettings> {
  return readForumSettingsOrThrow(db).catch(() => DEFAULT_FORUM_SETTINGS);
}
