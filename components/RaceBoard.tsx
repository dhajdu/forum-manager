import Link from "next/link";
import { STALE_DAYS, type Standing } from "@/lib/standings";
import { moneyShort } from "@/app/_data/kitty";
import type { GoalStatus } from "@/lib/database.types";
import styles from "./RaceBoard.module.css";

const RUNNER = (
  <svg viewBox="0 0 18 26" aria-hidden>
    <circle cx="9" cy="4" r="3" />
    <path d="M9 7.4c-2.1 0-3.4 1.3-3.4 3.3v5.2l-1.9 5.6 2.1.8 2-5.6h.4l2 5.6 2.1-.8-1.9-5.6v-5.2c0-2-1.3-3.3-3.5-3.3z" />
  </svg>
);

const STATUS_LABEL: Record<GoalStatus, string> = {
  on_track: "on track",
  at_risk: "at risk",
  behind: "behind",
  hit: "hit",
};

export type RaceRow = Standing & {
  goal: { title: string; status: GoalStatus } | null;
  coach: string | null;
};

// One standings table — each rider appears once: place, name (+ goal & coach), lane, avg, days, owes.
// stakes: the season's placement ladder in whole units of the forum's currency;
// goalStakes: what a missed business goal costs the rider and the coach (null: nothing).
export function RaceBoard({
  rows,
  stakes,
  currency,
  goalStakes,
}: {
  rows: RaceRow[];
  stakes: number[];
  currency: string;
  goalStakes: { rider: number | null; coach: number | null };
}) {
  const paid = stakes.filter((x) => x > 0);
  const m = (n: number) => moneyShort(n, currency);
  const pot = paid.length
    ? ` · pot: 1st pays ${m(stakes[0] ?? 0)}, then ${paid.length > 1 ? `${m(Math.min(...paid))}–${m(Math.max(...paid))}` : m(paid[0])}`
    : "";
  const goal = [goalStakes.rider && `${m(goalStakes.rider)} rider`, goalStakes.coach && `${m(goalStakes.coach)} coach`].filter(Boolean).join(" + ");
  const max = Math.max(100, ...rows.map((s) => s.avg));

  return (
    <div className="board">
      <div className="board-head">
        <h2>Standings</h2>
        <span className="lanelbl-r">highest score leads</span>
      </div>
      <div className={styles.head}>
        <span />
        <span>Rider</span>
        <span className={styles.lanes}>
          <span>◐ the light</span>
          <span>the shadow ●</span>
        </span>
        <span className={styles.r}>Avg</span>
        <span className={styles.r}>Days</span>
        <span className={styles.r}>Owes</span>
      </div>

      <div className={styles.rows}>
        {rows.map((s, i) => {
          const pos = max > 0 ? (s.avg / max) * 100 : 0;
          const owes = stakes.length ? stakes[Math.min(i, stakes.length - 1)] : 0;
          return (
            <div key={s.user_id} className={`lane p${i + 1} ${styles.row}`}>
              <div className={`medal ${styles.medal}`}>{i + 1}</div>
              <div className={`rname ${styles.name}`}>
                <Link href={`/contest/rider/${s.user_id}`}>{s.full_name}</Link>
                {s.stale && (
                  <span className="stale" title={`No WHOOP data in over ${STALE_DAYS} days`} aria-label="No recent WHOOP data">
                    !
                  </span>
                )}
                <small>
                  Goal{" "}
                  {s.goal ? (
                    <span className={`chip ${s.goal.status} ${styles.chip}`} title={s.goal.title}>
                      {STATUS_LABEL[s.goal.status]}
                    </span>
                  ) : (
                    "not set"
                  )}
                  {s.coach && <> · coach {s.coach}</>}
                </small>
              </div>
              {s.days > 0 ? (
                <div className={`track ${styles.track}`}>
                  <div className="trail" style={{ width: `${pos}%` }} />
                  <div className="runner" style={{ left: `${pos}%` }}>
                    {RUNNER}
                  </div>
                  <div className="finish" />
                </div>
              ) : (
                <div className={styles.pending}>No WHOOP data yet</div>
              )}
              <div className={`score ${styles.avg}`}>
                {s.avg || "—"}
                <small>avg</small>
              </div>
              <div className={styles.days} title="Days scored · contest days WHOOP didn't record">
                {s.days}
                <small>{s.missed} missed</small>
              </div>
              <div className={`${styles.owes} ${owes === 0 ? styles.free : styles.owe}`}>
                {owes === 0 ? "0" : moneyShort(owes, currency)}
                <small>owes</small>
              </div>
            </div>
          );
        })}
      </div>

      <div className="board-foot">
        A rider&apos;s silhouette sits at their average WHOOP score, from the lowest score to the highest{pot}
        {goal ? ` · business goal miss = ${goal}, settled at year end` : ""}.
      </div>
    </div>
  );
}
