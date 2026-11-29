// The forum's settings (forum_settings: name, currency, time zone), loaded once per signed-in
// account. Signed-in screens wait for them, so amounts and times never show in the fallback first.
import { createContext, useContext, useEffect, useState, type ReactNode } from "react";
import { DEFAULT_FORUM_SETTINGS, type ForumSettings } from "@shared/forum-settings";
import { currencySymbol, moneyFull, moneyLabel, moneyShort, parseMoney } from "@shared/kitty";
import * as data from "@/data";
import { setTimeZone } from "./format";

const Ctx = createContext<ForumSettings>(DEFAULT_FORUM_SETTINGS);

/** `account` is the signed-in user (or the demo persona); null while signed out. */
export function ForumSettingsProvider({ account, fallback, children }: { account: string | null; fallback: ReactNode; children: ReactNode }) {
  const [loaded, setLoaded] = useState<{ account: string; settings: ForumSettings } | null>(null);
  useEffect(() => {
    if (!account) return;
    let live = true;
    data
      .forumSettings()
      .catch(() => DEFAULT_FORUM_SETTINGS)
      .then((settings) => {
        if (!live) return;
        setTimeZone(settings.timeZone);
        setLoaded({ account, settings });
      });
    return () => {
      live = false;
    };
  }, [account]);
  if (account && loaded?.account !== account) return fallback;
  return <Ctx.Provider value={account && loaded ? loaded.settings : DEFAULT_FORUM_SETTINGS}>{children}</Ctx.Provider>;
}

export const useForumSettings = () => useContext(Ctx);

/** Money in the forum's currency, with the shared helpers (shared/kitty.ts). */
export function useMoney() {
  const { currency } = useForumSettings();
  const symbol = currencySymbol(currency);
  return {
    currency,
    /** "₫12.5M", "$1,250"; "1,250 SGD" when the symbol is the code. */
    label: (n: number) => (symbol.length === 1 ? `${n < 0 ? "−" : ""}${symbol}${moneyShort(Math.abs(n), currency)}` : moneyLabel(n, currency)),
    /** "12.5M" / "1,250", no symbol. */
    short: (n: number) => moneyShort(n, currency),
    /** "5M VND" / "1,250 USD" (the contest rules). */
    coded: (n: number) => `${moneyShort(n, currency)} ${currency}`,
    /** "2,500,000 VND". */
    full: (n: number) => moneyFull(n, currency),
    parse: (s: string) => parseMoney(s, currency),
  };
}
