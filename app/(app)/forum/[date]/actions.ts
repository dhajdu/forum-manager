"use server";

import { revalidatePath } from "next/cache";
import { getForumContext } from "@/app/_data/context";
import { ADMINS_ONLY, editAgenda, type AgendaEdit } from "@/lib/agenda-notes";

export type AgendaState = { ok: boolean; error: string | null; message: string | null };

// Admins only: the database checks it too (RLS "agenda docs admin", migration 0040).
export async function saveAgenda(_: AgendaState, form: FormData): Promise<AgendaState> {
  const { db, viewer } = await getForumContext();
  if (!viewer.is_admin) return { ok: false, error: ADMINS_ONLY, message: null };
  const field = (k: string) => String(form.get(k) ?? "");
  const kind = field("kind");
  const edit: AgendaEdit | null =
    kind === "purpose" ? { kind, text: field("purpose") }
    : kind === "learnings" ? { kind, items: field("learnings").split("\n") }
    : kind === "topic" ? { kind, member: field("member"), topic: field("topic") }
    : kind === "markdown" ? { kind, body: field("body_md") }
    : null;
  if (!edit) return { ok: false, error: "Nothing to save.", message: null };

  const r = await editAgenda(db, field("meeting_id"), edit);
  if (!r.ok) return { ok: false, error: r.error, message: null };
  revalidatePath("/forum", "layout");
  const saved = kind === "topic" ? "Topic added." : "Saved.";
  return { ok: true, error: null, message: r.indexed ? saved : `${saved} Search catches up within a day.` };
}
