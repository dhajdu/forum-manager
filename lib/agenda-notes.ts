// The agenda notes editor (server only): forum admins change a meeting's agenda
// text in meeting_doc_sources, then that meeting's search chunks are rebuilt.
// Used by the meeting page (app/(app)/forum/[date]/actions.ts) and the MCP
// connector (POST /api/forum/agenda).
//
// Writes go through the admin's own session, so RLS (migration 0040) decides.
// Members, admins included, read agendas through the meeting_docs view, which
// leaves out Parking Lot topics from before their first forum. An admin who
// joined late must not wipe those topics by saving the text they see, so the
// edits are made on the whole text with the service role, once the database has
// confirmed an admin on their own session, and the whole-text editor is only
// offered when nothing in it is hidden from them.
import type { Db } from "@/app/_data/types";
import { createAdminClient } from "@/lib/supabase/admin";
import { reindexMeeting } from "@/lib/chunks";
import { parseRecap } from "@/app/_data/recap";
import { addParkingTopic, parkingSection, setLearnings, setPurpose, topicName } from "@/lib/agenda-md";

export type AgendaEdit =
  | { kind: "purpose"; text: string }
  | { kind: "learnings"; items: string[] }
  | { kind: "topic"; member: string; topic: string } // member: id or name
  | { kind: "markdown"; body: string };

export type AgendaEditResult = { ok: true; indexed: boolean; body_md: string | null } | { ok: false; error: string };

export type AgendaEditorData = {
  docs: number; // agenda documents on this meeting; the editor changes the first
  title: string | null;
  purpose: string;
  learnings: string[];
  /** The whole text, or null when some of it is hidden from this admin. */
  markdown: string | null;
};

export const ADMINS_ONLY = "Only a forum admin can change agenda notes.";
const MAX_MD = 100_000;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

type Source = { meeting: { id: string; held_on: string }; doc: { id: string; title: string; body_md: string } | null; docs: number; whole: boolean };

async function source(db: Db, meetingId: string): Promise<Source | string> {
  if (!UUID.test(meetingId)) return "No such forum.";
  const { data: admin } = await db.rpc("is_forum_admin");
  if (admin !== true) return ADMINS_ONLY;
  // the meeting as the admin sees it: one before their time is not there
  const { data: meeting } = await db.from("meetings").select("id, held_on").eq("id", meetingId).maybeSingle();
  if (!meeting) return "No such forum.";
  const { data: docs, error } = await createAdminClient()
    .from("meeting_doc_sources")
    .select("id, title, body_md")
    .eq("meeting_id", meetingId)
    .order("created_at");
  if (error) return "Could not read the agenda. Try again.";
  const doc = docs?.[0] ?? null;
  let whole = true;
  if (doc) {
    const { data: seen } = await db.from("meeting_docs").select("body_md").eq("id", doc.id).maybeSingle();
    whole = seen?.body_md === doc.body_md;
  }
  return { meeting, doc, docs: docs?.length ?? 0, whole };
}

/** What the editor shows an admin; null for anyone else or a forum they cannot see. */
export async function agendaEditorData(db: Db, meetingId: string): Promise<AgendaEditorData | null> {
  const s = await source(db, meetingId);
  if (typeof s === "string") return null;
  const recap = s.doc ? parseRecap(s.doc.body_md, s.meeting.held_on) : null;
  return {
    docs: s.docs,
    title: s.doc?.title ?? null,
    purpose: recap?.purpose ?? "",
    learnings: recap?.learnings ?? [],
    markdown: s.whole ? s.doc?.body_md ?? "" : null,
  };
}

/** Apply one edit to the meeting's agenda and rebuild its search chunks. */
export async function editAgenda(db: Db, meetingId: string, edit: AgendaEdit): Promise<AgendaEditResult> {
  const s = await source(db, meetingId);
  if (typeof s === "string") return { ok: false, error: s };
  // A forum's first notes start from the running Parking Lot of the forum before, as every
  // imported agenda did; each topic keeps its date, so the join-date rule still applies.
  const before = s.doc?.body_md ?? (edit.kind === "markdown" ? "" : await carriedParking(s.meeting.held_on));
  let body: string;
  try {
    switch (edit.kind) {
      case "purpose":
        body = setPurpose(before, edit.text);
        break;
      case "learnings":
        body = setLearnings(before, edit.items);
        break;
      case "topic": {
        const who = await memberName(db, edit.member);
        if (!who) return { ok: false, error: "Pick the member who raised the topic." };
        if (!edit.topic.trim()) return { ok: false, error: "Write the topic." };
        body = addParkingTopic(before, s.meeting.held_on, who, edit.topic);
        break;
      }
      case "markdown":
        if (!s.whole) return { ok: false, error: "Some Parking Lot topics here are from before your first forum, so the whole text can't be replaced. Use the fields instead." };
        body = edit.body.replace(/\r\n/g, "\n");
        if (body.length > MAX_MD) return { ok: false, error: "That agenda is too long." };
        break;
    }
  } catch (e) {
    return { ok: false, error: (e as Error).message };
  }
  if (body === before) return { ok: true, indexed: false, body_md: s.whole ? body : null };

  const now = new Date().toISOString();
  const write = s.doc
    ? await db.from("meeting_doc_sources").update({ body_md: body, source_updated_at: now }).eq("id", s.doc.id).select("id")
    : await db.from("meeting_doc_sources").insert({ meeting_id: s.meeting.id, title: "Agenda", body_md: body, source_updated_at: now }).select("id");
  if (write.error || !write.data?.length) return { ok: false, error: write.error?.code === "42501" || !write.error ? ADMINS_ONLY : "Could not save. Try again." };

  // Search and Ask read the chunks; GET /api/cron/chunks catches up if this fails.
  let indexed = true;
  try {
    await reindexMeeting(createAdminClient(), s.meeting.id);
  } catch {
    indexed = false;
  }
  return { ok: true, indexed, body_md: s.whole ? body : null };
}

/** The Parking Lot of the newest earlier agenda that has one (service role, whole text). */
async function carriedParking(heldOn: string): Promise<string> {
  const { data } = await createAdminClient()
    .from("meetings")
    .select("held_on, meeting_doc_sources(body_md, created_at)")
    .lt("held_on", heldOn)
    .order("held_on", { ascending: false })
    .limit(12);
  for (const m of data ?? []) {
    const docs = [...(m.meeting_doc_sources ?? [])].sort((a, b) => a.created_at.localeCompare(b.created_at));
    for (const d of docs) {
      const p = parkingSection(d.body_md);
      if (p) return p;
    }
  }
  return "";
}

/** A member's first name for a Parking Lot line, from their id or (part of) their name. */
async function memberName(db: Db, who: string): Promise<string | null> {
  const q = who.trim();
  if (!q) return null;
  const { data } = await db.from("profiles").select("id, full_name");
  const people = (data ?? []) as { id: string; full_name: string }[];
  const match = UUID.test(q) ? people.filter((p) => p.id === q) : people.filter((p) => p.full_name.toLowerCase().includes(q.toLowerCase()));
  return match.length === 1 ? topicName(match[0].full_name) : null;
}
