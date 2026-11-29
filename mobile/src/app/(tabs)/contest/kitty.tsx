import { Text } from "react-native";
import { ordinal, ranked } from "@shared/contest";
import { ladderStake } from "@shared/goal-points";
import { ContestShell } from "@/components/ContestShell";
import { Banner, Big, Body, Card, Chip, Loading, Row } from "@/components/ui";
import * as data from "@/data";
import type { Contest } from "@/lib/contest";
import { useMoney } from "@/lib/forum";
import { dayMonth } from "@/lib/format";
import { useLoad } from "@/lib/useLoad";
import { color, fs } from "@/theme/tokens";

// /contest/kitty — Penalties: the contest's provisional money, final once the season ends and then
// paid into the forum Kitty. Called Penalties in the app so it isn't confused with the Kitty ledger.
// Stakes come from the season's rules, as on the website's /contest/kitty.
export default function PenaltiesPage() {
  return <ContestShell>{(c) => <Penalties contest={c} />}</ContestShell>;
}

function Penalties({ contest }: { contest: Contest }) {
  const { season, rules } = contest;
  const money = useMoney();
  const m = (n: number) => money.short(n);
  const { data: d, error, loading } = useLoad(async () => {
    const [me, standings, goals] = await Promise.all([data.uid(), data.standings(), data.goalSummaries()]);
    return { me, rows: ranked(standings), goals: new Map(goals.map((g) => [g.user_id, g])) };
  });
  if (loading && !d) return <Loading />;
  if (error || !d) return <Banner tone={color.red}>{error ?? "Nothing to show."}</Banner>;
  const pot = rules.ladder.slice(0, d.rows.length).reduce((a, b) => a + b, 0);
  const goalStake = (rules.missedGoalFine ?? 0) + (rules.coachShareFine ?? 0);
  const owes = (n: number) => <Text style={{ color: n === 0 ? color.amber : color.red, fontWeight: "800", fontSize: fs.base, fontVariant: ["tabular-nums"] }}>{n === 0 ? "0" : m(n)}</Text>;
  return (
    <>
      <Card title="Provisional penalties">
        <Big tone={color.amber}>{money.coded(pot)}</Big>
        <Body muted>
          Final after {dayMonth(season.ends_on)}
          {goalStake > 0 ? ` · goals decide up to ${m(goalStake)} more per missed goal` : ""}
        </Body>
      </Card>
      {rules.ladder.length > 0 ? (
        <Card title="Placement">
          {d.rows.map((r, i) => (
            <Row key={r.user_id} title={`${ordinal(i + 1)} · ${r.user_id === d.me ? "You" : r.full_name}`} right={owes(ladderStake(rules, i))} />
          ))}
        </Card>
      ) : null}
      {goalStake > 0 ? (
        <Card title="Business goals">
          <Body muted style={{ fontSize: fs.sm }}>
            Settled after {dayMonth(season.ends_on)}: a missed goal costs
            {rules.missedGoalFine ? ` the rider ${m(rules.missedGoalFine)}` : ""}
            {rules.missedGoalFine && rules.coachShareFine ? " and" : ""}
            {rules.coachShareFine ? ` their coach ${m(rules.coachShareFine)}` : ""}.
          </Body>
          {d.rows.map((r) => {
            const g = d.goals.get(r.user_id);
            return <Row key={r.user_id} title={r.user_id === d.me ? "You" : r.full_name} detail={g?.title ?? "Goal not set"} right={g ? <Chip status={g.current_status} /> : null} />;
          })}
        </Card>
      ) : null}
    </>
  );
}
