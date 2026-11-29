import { NextResponse, type NextRequest } from "next/server";
import { revalidatePath } from "next/cache";
import { requireMember } from "@/lib/api";
import { ADMINS_ONLY, editAgenda, type AgendaEdit } from "@/lib/agenda-notes";

export const dynamic = "force-dynamic";

/**
 * POST { meeting_id, purpose? | learnings? | topic?: { member, topic } | body_md? }: one edit to a
 * forum's agenda notes, for forum admins (the MCP connector calls it with the member's token).
 * The meeting page uses the same editAgenda through its server action.
 */
export async function POST(req: NextRequest) {
  const gate = await requireMember(req);
  if (!gate.ok) return gate.res;
  const b = (await req.json().catch(() => ({}))) as Record<string, unknown>;
  const s = (v: unknown) => (typeof v === "string" ? v : "");
  const t = (b.topic ?? null) as { member?: unknown; topic?: unknown } | null;
  const edit: AgendaEdit | null =
    t && typeof t === "object" ? { kind: "topic", member: s(t.member), topic: s(t.topic) }
    : typeof b.purpose === "string" ? { kind: "purpose", text: b.purpose }
    : Array.isArray(b.learnings) ? { kind: "learnings", items: b.learnings.map(s) }
    : typeof b.body_md === "string" ? { kind: "markdown", body: b.body_md }
    : null;
  if (!edit) return NextResponse.json({ error: "Send purpose, learnings, topic or body_md." }, { status: 400 });

  const r = await editAgenda(gate.auth.supabase, s(b.meeting_id), edit);
  if (!r.ok) return NextResponse.json({ error: r.error }, { status: r.error === ADMINS_ONLY ? 403 : 400 });
  revalidatePath("/forum", "layout");
  return NextResponse.json({ ok: true, indexed: r.indexed });
}
