"use client";

import { useEffect, useState } from "react";
import { DEMO_READ_ONLY } from "@/lib/demo";

/**
 * The read-only demo account (NEXT_PUBLIC_DEMO_LOGIN) only: every form submit is stopped before it
 * is sent and the visitor is told why, instead of waiting on a save the server refuses (middleware
 * still refuses it). GET forms and forms marked data-demo-allow (Ask AI) go through.
 */
export function DemoGuard() {
  const [shown, setShown] = useState(false);
  useEffect(() => {
    let timer: ReturnType<typeof setTimeout> | undefined;
    const stop = (e: SubmitEvent) => {
      const form = e.target instanceof HTMLFormElement ? e.target : null;
      if (!form || form.getAttribute("method")?.toLowerCase() === "get" || form.closest("[data-demo-allow]")) return;
      e.preventDefault();
      e.stopImmediatePropagation(); // capture phase on window: React never sees the submit
      setShown(true);
      clearTimeout(timer);
      timer = setTimeout(() => setShown(false), 6000);
    };
    window.addEventListener("submit", stop, true);
    return () => {
      window.removeEventListener("submit", stop, true);
      clearTimeout(timer);
    };
  }, []);
  return shown ? (
    <div className="demo-toast" role="alert" onClick={() => setShown(false)}>
      {DEMO_READ_ONLY}
    </div>
  ) : null;
}
