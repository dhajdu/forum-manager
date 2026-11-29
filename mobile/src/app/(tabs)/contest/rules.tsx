import { View } from "react-native";
import { contestName, FORMULA, ordinal, STALE_DAYS } from "@shared/contest";
import { periodWord, rhythmLabel } from "@shared/goal-points";
import { ContestShell } from "@/components/ContestShell";
import { Banner, Body, Card, Empty, Loading, Row } from "@/components/ui";
import * as data from "@/data";
import type { Contest } from "@/lib/contest";
import { useMoney } from "@/lib/forum";
import { long } from "@/lib/format";
import { useLoad } from "@/lib/useLoad";
import { color, fs } from "@/theme/tokens";

const WORDS = ["no one", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"];

// /contest/rules — the season's rules and stakes, from its row (seasons, migration 0034), as on the website.
export default function RulesPage() {
  return <ContestShell gate={false}>{(c) => (c ? <Rules contest={c} /> : <Empty>No season is running, so there are no contest rules yet.</Empty>)}</ContestShell>;
}

function Rules({ contest }: { contest: Contest }) {
  const { season, rules, tracks } = contest;
  const money = useMoney();
  const stake = (n: number) => money.coded(n);
  const { data: riders, error, loading } = useLoad(async () => (tracks.whoop ? (await data.standings()).length : 0), [tracks.whoop]);
  if (loading && riders === undefined) return <Loading />;
  if (error) return <Banner tone={color.red}>{error}</Banner>;
  const n = riders ?? 0;
  const agreed = n > 0 && n < WORDS.length ? `the ${WORDS[n]}` : "the forum";
  const name = contestName(season);
  const word = periodWord(rules.checkinDays);
  const amt = (a: number) => <Body style={{ color: a === 0 ? color.amber : color.red, fontWeight: "800" }}>{a === 0 ? "0" : stake(a)}</Body>;
  const pts = (p: string) => <Body style={{ fontWeight: "800" }}>{p}</Body>;
  let k = 0;
  const h = (title: string) => `${++k} · ${title}`;

  return (
    <>
      <Body muted>
        {season.name} · Agreed by {agreed}. Amounts in {money.currency}.
      </Body>
      <Card title={h("Business goal")}>
        {rules.missedGoalFine || rules.coachShareFine ? (
          <Body>
            Each rider commits to one business goal for the season. Hit it and you pay nothing. Miss it and
            {rules.missedGoalFine ? ` ${stake(rules.missedGoalFine)} is owed by the rider` : ""}
            {rules.missedGoalFine && rules.coachShareFine ? " and another" : ""}
            {rules.coachShareFine ? ` ${stake(rules.coachShareFine)} by their coach` : ""}: skin in the game on both sides of the 1-on-1.
          </Body>
        ) : (
          <Body>Each member commits to one business goal for {season.name}, with a measure and a target, and a coach.</Body>
        )}
      </Card>
      {tracks.goals ? (
        <Card title={h(`${name} · points for checking in`)}>
          <Body>
            {rhythmLabel(rules.checkinDays)}, check in on your goal: this {word}&apos;s number and a note. Your newest check-in in each {word} counts:
          </Body>
          <View style={{ gap: 6 }}>
            <Row title="Checking in" right={pts(String(rules.pointsCheckin))} />
            <Row title="Progress: your number against your target (half way earns half)" right={pts(`up to ${rules.pointsProgress}`)} />
            <Row title={`Streak: you checked in the ${word} before too`} right={pts(`+${rules.pointsStreak}`)} />
            <Row title="Hitting your goal (once)" right={pts(String(rules.pointsGoal))} />
            {tracks.whoop ? <Row title={`WHOOP: your average WHOOP score, each ${word} (a score of 100 earns it all)`} right={pts(`up to ${rules.pointsProgress}`)} /> : null}
          </View>
          <Body muted style={{ fontSize: fs.sm }}>
            Most points leads.{" "}
            {rules.missedCheckinFine
              ? `A ${word} with no check-in adds ${stake(rules.missedCheckinFine)} to the kitty.`
              : "A missed check-in costs no money this season, only the points and the streak."}
          </Body>
        </Card>
      ) : null}
      {rules.ladder.length > 0 ? (
        <Card title={h(tracks.goals ? "Payment by position" : name)}>
          {tracks.goals ? (
            <Body>Final standings rank on total points when the season ends. Where you finish, you pay:</Body>
          ) : (
            <>
              <Body>
                Final standings rank on your average daily WHOOP score, a blend of Recovery, Sleep performance and Strain. Only days from the contest start count. A day scores once WHOOP has
                recorded all three numbers; your newest day counts with what it has and is updated on your next upload.
              </Body>
              <Body muted style={{ fontSize: fs.sm }}>
                {FORMULA}
              </Body>
            </>
          )}
          <View style={{ gap: 6 }}>
            {rules.ladder.map((a, i) => (
              <Row key={i} title={`${ordinal(i + 1)}${i === 0 ? " (winner)" : ""}`} right={amt(a)} />
            ))}
          </View>
        </Card>
      ) : null}
      {tracks.whoop ? (
        <Card title={h("Keep your data current")}>
          <Body>Connect WHOOP or upload your export regularly. You&apos;ll get a weekly nudge. A red ! marks anyone whose newest data is more than {STALE_DAYS} days old.</Body>
        </Card>
      ) : null}
      <Card title={h("The window")}>
        <Body>
          The {tracks.goals ? "contest" : "race"} starts {long(season.starts_on)} and runs through {long(season.ends_on)}, then the kitty settles.
        </Body>
      </Card>
      <Card title={h("Monthly coaching call")}>
        <Body>It&apos;s the coach&apos;s responsibility to schedule the monthly 1-on-1 call with their rider: a live rep at high-performance coaching.</Body>
      </Card>
    </>
  );
}
