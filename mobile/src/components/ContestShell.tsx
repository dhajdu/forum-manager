// The Contest tab's frame: banner, title, section tabs and the season gate.
// The season list is what the database returned: a member who joined after the season sees none,
// and the tab opens on Goals and Rules instead of an empty board.
// The season and its rules come from its row (lib/contest.ts), as on the website. The app's boards
// show the WHOOP race; a season scored on goal check-ins points to the website's board.
import { router } from "expo-router";
import type { ReactNode } from "react";
import { Linking } from "react-native";
import { contestName } from "@shared/contest";
import { CONTEST_NAV, SubNav } from "@/components/SubNav";
import { Banner, Body, Button, Display, Loading, Screen, Small, type BannerName } from "@/components/ui";
import * as data from "@/data";
import { contestOf, nextSeason, type Contest } from "@/lib/contest";
import { useForumSettings } from "@/lib/forum";
import { forumToday, long } from "@/lib/format";
import { useLoad } from "@/lib/useLoad";
import { color } from "@/theme/tokens";

// Gated pages (the race, penalties, report) get a running WHOOP race; ungated ones (goals, rules) render without one.
type Props = { banner?: BannerName } & (
  | { gate?: true; children: (contest: Contest) => ReactNode }
  | { gate: false; children: (contest: Contest | null) => ReactNode }
);

export function ContestShell(props: Props) {
  const { banner = "stances" } = props;
  const forum = useForumSettings();
  const { data: seasons, error, loading } = useLoad(() => data.seasons());
  const today = forumToday();
  const contest = seasons ? contestOf(seasons, forum.whoopEnabled, today) : null;
  const season = contest?.season ?? null;
  const frame = (body: ReactNode) => (
    <Screen banner={banner} title="Contest" tabs={<SubNav items={CONTEST_NAV} />}>
      {season ? <Small tone={color.inkSoft}>{season.name}</Small> : null}
      {body}
    </Screen>
  );
  const goals = <Button label="Set your goals" onPress={() => router.replace("/contest/goals")} />;
  if (loading && !seasons) return frame(<Loading />);
  if (error) return frame(<Banner tone={color.red}>{error}</Banner>);
  if (props.gate === false) return frame(props.children(contest));
  if (!contest) {
    const next = nextSeason(seasons ?? [], today);
    return frame(
      <>
        <Display size={36}>No contest running</Display>
        <Body muted>
          {next ? `The next season, ${next.name}, starts ${long(next.starts_on)}. You'll be in it from day one.` : "The forum picks the next season together."}
          {forum.whoopEnabled ? " Connect WHOOP in Me to be ready." : ""}
        </Body>
        {goals}
      </>,
    );
  }
  const { rules, tracks } = contest;
  if (!rules.scoring || (!tracks.goals && !tracks.whoop))
    return frame(
      <>
        <Display size={36}>{rules.scoring ? "No contest running" : "No contest picked yet"}</Display>
        <Body muted>
          {rules.scoring
            ? "The race is scored on WHOOP data, which this forum has switched off. Lock in your goals for the quarter."
            : "The forum picks the next contest together. Until then, lock in your goals for the quarter."}
        </Body>
        {goals}
      </>,
    );
  if (!contest.race)
    return frame(
      <>
        <Display size={36}>{contestName(contest.season)}</Display>
        <Body muted>This season is scored on goal check-ins{tracks.whoop ? " and WHOOP" : ""}. Check in and see the board on the website; the rules are under Rules.</Body>
        <Button label="Open the board" onPress={() => Linking.openURL(`${forum.siteUrl}/contest`)} />
      </>,
    );
  return frame(props.children(contest));
}
