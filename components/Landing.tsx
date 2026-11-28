"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { createClient } from "@/lib/supabase/client";
import { signUpWithCode } from "@/app/actions/signup";
import { PasswordField } from "@/components/PasswordField";
import { useForumSettings } from "@/components/ForumSettingsProvider";
import { demoLogin } from "@/lib/demo";

type Mode = "signin" | "signup" | "forgot";

const DEMO = demoLogin(); // a public demo site only

/** Signs in to the demo's shared read-only account and opens Home. */
async function openDemo(): Promise<boolean> {
  if (!DEMO) return false;
  const { error } = await createClient().auth.signInWithPassword(DEMO);
  if (error) return false;
  window.location.assign("/");
  return true;
}

export function Landing() {
  const router = useRouter();
  const forum = useForumSettings();
  const supabase = createClient();
  const [mode, setMode] = useState<Mode>("signin");
  const [code, setCode] = useState("");
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ text: string; ok: boolean } | null>(null);

  // where to go after signing in: a same-site path from ?next= (the MCP consent page uses it)
  const [next, setNext] = useState("/");

  // /auth/confirm bounces here when a reset link is invalid or used up
  useEffect(() => {
    const q = new URLSearchParams(window.location.search);
    const n = q.get("next");
    if (n && n.startsWith("/") && !n.startsWith("//")) setNext(n);
    if (q.get("mode") === "signup") setMode("signup");
    if (q.has("demo")) void openDemo(); // a link to the demo opens it signed in
    if (q.get("reset") === "expired") {
      setMode("forgot");
      setMsg({ text: "That reset link has expired. Request a new one.", ok: false });
    }
  }, []);

  async function signInAsDemo() {
    setBusy(true);
    setMsg(null);
    if (await openDemo()) return;
    setMsg({ text: "The demo sign-in did not work. Try again in a minute.", ok: false });
    setBusy(false);
  }

  async function signInWithPasskey() {
    setBusy(true);
    setMsg(null);
    const { error } = await supabase.auth.signInWithPasskey();
    if (!error) {
      router.push(next);
      router.refresh();
      return;
    }
    // closing the Face ID / Touch ID prompt is not an error worth showing
    if (!("code" in error && error.code === "ERROR_CEREMONY_ABORTED")) {
      setMsg({ text: error.message, ok: false });
    }
    setBusy(false);
  }

  async function onSubmit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setMsg(null);

    if (mode === "forgot") {
      const { error } = await supabase.auth.resetPasswordForEmail(email, {
        redirectTo: `${window.location.origin}/auth/confirm?next=/reset-password`,
      });
      if (error) setMsg({ text: error.message, ok: false });
      else setMsg({ text: "If that email has an account, a reset link is on its way.", ok: true });
    } else if (mode === "signin") {
      const { error } = await supabase.auth.signInWithPassword({ email, password });
      if (error) setMsg({ text: error.message, ok: false });
      else {
        router.push(next);
        router.refresh();
      }
    } else {
      const form = new FormData();
      form.set("code", code);
      form.set("name", name);
      form.set("email", email);
      form.set("password", password);
      const res = await signUpWithCode(form);
      if (res.error) {
        setMsg({ text: res.error, ok: false });
      } else {
        router.push("/welcome");
        router.refresh();
      }
    }
    setBusy(false);
  }

  return (
    <main className="wrap">
      <div className="hero" />
      <div aria-hidden className="landing-bg" />
      <div className="scrim" />

      <section className="panel">
        <div className="eyebrow">By invitation only</div>
        <h1 className="title">{forum.name}</h1>
        <p className="tagline">What is said here stays here</p>

        {DEMO && mode === "signin" && (
          <div className="demo-entry">
            <button className="btn" type="button" onClick={signInAsDemo} disabled={busy}>
              {busy ? "…" : "View the demo"}
            </button>
            <p className="demo-note">
              A made-up forum with fictional members. One click signs you in as a member, read-only. Or sign in
              below: {DEMO.email} · password {DEMO.password}
            </p>
          </div>
        )}

        <form onSubmit={onSubmit}>
          {mode === "signup" && (
            <>
              <input
                className="field"
                type="text"
                placeholder="Access code"
                autoComplete="off"
                required
                value={code}
                onChange={(e) => setCode(e.target.value)}
              />
              <input
                className="field"
                type="text"
                placeholder="Full name"
                autoComplete="name"
                required
                value={name}
                onChange={(e) => setName(e.target.value)}
              />
            </>
          )}
          <input
            className="field"
            type="email"
            placeholder="Email"
            autoComplete="email"
            required
            value={email}
            onChange={(e) => setEmail(e.target.value)}
          />
          {mode !== "forgot" && (
            <PasswordField
              placeholder="Password"
              autoComplete={mode === "signin" ? "current-password" : "new-password"}
              required
              minLength={6}
              value={password}
              onChange={(e) => setPassword(e.target.value)}
            />
          )}
          <button className="btn" type="submit" disabled={busy}>
            {busy ? "…" : mode === "signin" ? "Enter" : mode === "forgot" ? "Send reset link" : "Join the Forum"}
          </button>
          {mode === "signin" && (
            <button className="btn-ghost" type="button" onClick={signInWithPasskey} disabled={busy}>
              Sign in with passkey
            </button>
          )}
        </form>

        {msg && <div className={`msg ${msg.ok ? "ok" : "err"}`}>{msg.text}</div>}

        <div className="toggle">
          {mode === "signup" ? (
            <>
              Already inside?{" "}
              <button onClick={() => { setMode("signin"); setMsg(null); }}>
                Sign in
              </button>
            </>
          ) : mode === "forgot" ? (
            <>
              Remembered it?{" "}
              <button onClick={() => { setMode("signin"); setMsg(null); }}>
                Sign in
              </button>
            </>
          ) : (
            <>
              <button onClick={() => { setMode("forgot"); setMsg(null); }}>
                Forgot password?
              </button>
              <br />
              Have an access code?{" "}
              <button onClick={() => { setMode("signup"); setMsg(null); }}>
                Join
              </button>
            </>
          )}
        </div>
      </section>

      <div className="footer">
        {forum.name} · <Link href="/privacy">Privacy</Link> · <Link href="/terms">Terms</Link> · <Link href="/support">Support</Link>
      </div>
    </main>
  );
}
