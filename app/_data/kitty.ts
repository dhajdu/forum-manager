// The forum kitty: ledger lines, balance and treasurer, read on the member's own session.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Db } from "./types";
import type { Kitty, KittyEntry } from "@/shared/kitty";

/** The kitty. Dues per forum come from forum_settings (getForumSettings). */
export async function getKitty(db: Db, duesPerForum: number): Promise<Kitty> {
  const sb = db as unknown as SupabaseClient;
  const [bal, settings, rows] = await Promise.all([
    sb.rpc("kitty_balance"),
    sb.from("kitty_settings").select("treasurer_id").maybeSingle(),
    sb
      .from("kitty_entries")
      .select("id, entry_on, direction, amount_vnd, category, member_id, meeting_id, note, created_by, created_at, voided_at, voided_by")
      .order("entry_on", { ascending: false })
      .order("created_at", { ascending: false })
      .limit(500),
  ]);
  const s = settings.data as { treasurer_id: string | null } | null;
  return {
    balance: bal.error || bal.data == null ? null : Number(bal.data),
    treasurerId: s?.treasurer_id ?? null,
    dues: duesPerForum,
    entries: ((rows.data ?? []) as KittyEntry[]).map((e) => ({ ...e, amount_vnd: Number(e.amount_vnd) })),
  };
}
