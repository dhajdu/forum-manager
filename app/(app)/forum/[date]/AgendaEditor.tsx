"use client";

import { useActionState } from "react";
import type { AgendaEditorData } from "@/lib/agenda-notes";
import { saveAgenda, type AgendaState } from "./actions";
import s from "./editor.module.css";

const START: AgendaState = { ok: false, error: null, message: null };

/** One small form per kind of edit, each with its own save and message. */
function EditForm({ meetingId, kind, submit, children }: { meetingId: string; kind: string; submit: string; children: React.ReactNode }) {
  const [state, action, pending] = useActionState(saveAgenda, START);
  return (
    <form action={action} className={s.form}>
      <input type="hidden" name="meeting_id" value={meetingId} />
      <input type="hidden" name="kind" value={kind} />
      {children}
      <div className="actions-row">
        <button className="btn inline" type="submit" disabled={pending}>{pending ? "Saving…" : submit}</button>
        {state.error && <span className="msg err" role="alert">{state.error}</span>}
        {state.ok && state.message && <span className="msg ok" role="status">{state.message}</span>}
      </div>
    </form>
  );
}

/** Admins: write a forum's notes and Parking Lot here instead of importing them. */
export function AgendaEditor({ meetingId, label, data, members }: {
  meetingId: string;
  label: string; // the forum's Parking Lot date, "Nov 25"
  data: AgendaEditorData;
  members: { id: string; name: string }[];
}) {
  return (
    <details className={s.editor}>
      <summary>Edit notes and topics</summary>
      <p className="note-line">
        Admins only. Members see these notes on this page, in Topics and in Ask AI.
        {data.docs > 1 ? ` This forum has ${data.docs} agenda documents; these fields change the first, "${data.title}".` : ""}
      </p>

      <EditForm meetingId={meetingId} kind="topic" submit="Add topic">
        <h3 className={s.label}>Add a Parking Lot topic · raised {label}</h3>
        <div className={s.pair}>
          <label className={s.field}>
            Member
            <select className="field" name="member" required defaultValue="">
              <option value="" disabled>Who raised it</option>
              {members.map((m) => <option key={m.id} value={m.id}>{m.name}</option>)}
            </select>
          </label>
          <label className={s.field}>
            Topic
            <input className="field" name="topic" maxLength={300} required placeholder="What they want to bring back" />
          </label>
        </div>
      </EditForm>

      <EditForm meetingId={meetingId} kind="purpose" submit="Save purpose">
        <label className={s.field}>
          <span className={s.label}>Purpose</span>
          <input className="field" name="purpose" maxLength={600} defaultValue={data.purpose} placeholder="To …" />
        </label>
      </EditForm>

      <EditForm meetingId={meetingId} kind="learnings" submit="Save learnings">
        <label className={s.field}>
          <span className={s.label}>Learnings, one per line</span>
          <textarea className="field" name="learnings" rows={4} defaultValue={data.learnings.join("\n")} />
        </label>
      </EditForm>

      {data.markdown == null ? (
        <p className="note-line">
          The full text editor is off: some Parking Lot topics on this agenda are from before your first forum. Use the fields above.
        </p>
      ) : (
        <EditForm meetingId={meetingId} kind="markdown" submit="Save text">
          <label className={s.field}>
            <span className={s.label}>Full text (Markdown)</span>
            <textarea className={`field ${s.md}`} name="body_md" rows={16} defaultValue={data.markdown} spellCheck={false} />
          </label>
          <p className="note-line">
            Sections are &quot;## Title (20 min)&quot;. The Parking Lot is &quot;## Parking Lot&quot;, then a date line like &quot;**{label}**&quot; and
            &quot;- Name - topic&quot; lines; &quot;# Learnings&quot; follows it.
          </p>
        </EditForm>
      )}
    </details>
  );
}
