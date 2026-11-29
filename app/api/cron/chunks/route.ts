import { NextResponse, type NextRequest } from "next/server";
import { createAdminClient } from "@/lib/supabase/admin";
import { isAuthorizedCron } from "@/lib/cron";
import { reindexStale } from "@/lib/chunks";

export const dynamic = "force-dynamic";
export const maxDuration = 60;

/** Rebuild the agenda search chunks for meetings whose docs changed. Runs daily (vercel.json) as a safety net: the agenda editor rebuilds a meeting's chunks on save, and an import should call this after it. */
export async function GET(req: NextRequest) {
  if (!isAuthorizedCron(req)) {
    return NextResponse.json({ error: "unauthorized" }, { status: 401 });
  }
  try {
    return NextResponse.json({ ok: true, ...(await reindexStale(createAdminClient())) });
  } catch (e) {
    return NextResponse.json({ ok: false, error: (e as Error).message }, { status: 500 });
  }
}
