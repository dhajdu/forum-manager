import type { Metadata } from "next";
import { Archivo, Caveat, Inter } from "next/font/google";
import { ForumSettingsProvider } from "@/components/ForumSettingsProvider";
import { getForumSettings, publicSettings } from "@/lib/forum-settings";
import { headers } from "next/headers";
import { DemoGuard } from "@/components/DemoGuard";
import { demoLogin, isDemoEmail } from "@/lib/demo";
import { USER_EMAIL_HEADER } from "@/lib/supabase/session";
import "./globals.css";

// Neon Noir type: Archivo (condensed, via its width axis) for display, Inter for text.
const display = Archivo({ subsets: ["latin"], axes: ["wdth"], variable: "--font-display", display: "swap" });
const body = Inter({ subsets: ["latin", "vietnamese"], variable: "--font-body", display: "swap" });
// Typed signatures (Constitution e-sign) show in a hand-written face.
const signature = Caveat({ subsets: ["latin", "latin-ext"], variable: "--font-signature", display: "swap" });

const DESCRIPTION = "A private home for the forum: agendas, Parking Lot, kitty, chat and goals. By invitation only.";

export async function generateMetadata(): Promise<Metadata> {
  const forum = await getForumSettings();
  const SITE_URL = process.env.NEXT_PUBLIC_SITE_URL || forum.siteUrl;
  const TITLE = forum.name;
  return {
    metadataBase: new URL(SITE_URL),
    title: TITLE,
    description: DESCRIPTION,
    openGraph: {
      title: TITLE,
      description: DESCRIPTION,
      url: SITE_URL,
      siteName: TITLE,
      type: "website",
      images: [{ url: "/og.jpg", width: 1200, height: 630, alt: `${TITLE}` }],
    },
    twitter: {
      card: "summary_large_image",
      title: TITLE,
      description: DESCRIPTION,
      images: ["/og.jpg"],
    },
  };
}

export default async function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  // the read-only demo account (public demo sites only): forms say so instead of saving
  const demo = demoLogin() ? isDemoEmail((await headers()).get(USER_EMAIL_HEADER)) : false;
  return (
    <html lang="en" className={`${display.variable} ${body.variable} ${signature.variable}`}>
      <body>
        <ForumSettingsProvider value={publicSettings(await getForumSettings())}>{children}</ForumSettingsProvider>
        {demo && <DemoGuard />}
      </body>
    </html>
  );
}
