import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { addParkingTopic, oneLine, parkingLabel, parkingSection, setLearnings, setPurpose, topicName } from "./agenda-md";
import { parseRecap, visibleAgendaMd } from "@/app/_data/recap";

const NOV = "2026-11-25";
const AGENDA = `# Forum, Nov 25

## Purpose

To slow down.

## Conversation starters (20 min)

- What surprised you?

## Parking Lot

**Aug 24**

- Noah - hiring a COO
  - ask Mia first

# Learnings

- Listen longer
`;

describe("agenda Markdown helpers", () => {
  it("labels a forum date the way the Parking Lot does", () => {
    assert.equal(parkingLabel("2026-11-25"), "Nov 25");
    assert.equal(parkingLabel("2027-01-05"), "Jan 5");
  });

  it("names a member by one capitalised first name the parser accepts", () => {
    assert.equal(topicName("Noah Reyes"), "Noah");
    assert.equal(topicName("  mia archer "), "Mia");
    assert.equal(topicName("Đông Phạm"), "Dong");
    assert.equal(topicName("123"), null);
    assert.equal(oneLine("  - **big**\nidea  "), "big idea");
  });

  it("adds a topic to the forum's own dated group, after the older ones", () => {
    const md = addParkingTopic(AGENDA, NOV, "Mia Archer", "pricing the new line");
    const r = parseRecap(md, NOV);
    assert.deepEqual(r.parking.map((g) => [g.date, g.topics.map((t) => [t.who, t.topic])]), [
      ["2026-08-24", [["Noah", "hiring a COO"]]],
      ["2026-11-25", [["Mia", "pricing the new line"]]],
    ]);
    assert.deepEqual(r.parking[0].topics[0].details, ["ask Mia first"]);
    assert.deepEqual(r.learnings, ["Listen longer"]);
    assert.equal(r.purpose, "To slow down.");
    assert.equal(r.sections.length, 1);
  });

  it("adds a second topic to the same group", () => {
    const md = addParkingTopic(addParkingTopic(AGENDA, NOV, "Mia", "one"), NOV, "Diego", "two");
    const g = parseRecap(md, NOV).parking.find((x) => x.date === NOV)!;
    assert.deepEqual(g.topics.map((t) => [t.who, t.topic, t.details]), [["Mia", "one", []], ["Diego", "two", []]]);
    assert.equal((md.match(/\*\*Nov 25\*\*/g) ?? []).length, 1);
  });

  it("finds an existing group written another way (November 25th)", () => {
    const md = addParkingTopic("## Parking Lot\n\n**November 25th**\n\n- Noah - a\n", NOV, "Mia", "b");
    const r = parseRecap(md, NOV);
    assert.equal(r.parking.length, 1);
    assert.deepEqual(r.parking[0].topics.map((t) => t.who), ["Noah", "Mia"]);
  });

  it("opens the Parking Lot in an empty agenda, and in one with only learnings", () => {
    const empty = addParkingTopic("", NOV, "Mia", "first topic");
    assert.deepEqual(parseRecap(empty, NOV).parking, [{ date: NOV, label: "Nov 25", topics: [{ who: "Mia", topic: "first topic", details: [], nextForum: false }] }]);
    const plain = addParkingTopic("## Welcome (10 min)\n\nHello", NOV, "Mia", "x");
    assert.equal(parseRecap(plain, NOV).sections[0].body, "Hello");
    assert.equal(parseRecap(plain, NOV).parking[0].topics[0].topic, "x");
  });

  it("refuses a topic without a member or text", () => {
    assert.throws(() => addParkingTopic(AGENDA, NOV, "", "x"));
    assert.throws(() => addParkingTopic(AGENDA, NOV, "Mia", "  "));
  });

  it("keeps topics added for a forum before a member joined out of their view", () => {
    // the August agenda's group, carried into November's, plus a November topic
    const md = addParkingTopic(AGENDA, NOV, "Mia", "novword");
    const late = visibleAgendaMd(md, NOV, "2026-11-25", false);
    assert.match(late, /novword/);
    assert.doesNotMatch(late, /hiring a COO/);
    assert.match(visibleAgendaMd(md, NOV, "2026-01-01", true), /hiring a COO/);
  });

  it("sets, replaces and removes the purpose", () => {
    assert.equal(parseRecap(setPurpose(AGENDA, "To go deeper"), NOV).purpose, "To go deeper");
    const added = setPurpose("## Welcome (10 min)\n\nHi\n", "To begin");
    assert.equal(parseRecap(added, NOV).purpose, "To begin");
    assert.ok(added.startsWith("## Purpose"));
    const gone = setPurpose(AGENDA, "");
    assert.equal(parseRecap(gone, NOV).purpose, null);
    assert.equal(parseRecap(gone, NOV).sections.length, 1);
  });

  it("sets, replaces and removes the learnings", () => {
    const md = setLearnings(AGENDA, ["Ask, then wait", " - Breathe "]);
    const r = parseRecap(md, NOV);
    assert.deepEqual(r.learnings, ["Ask, then wait", "Breathe"]);
    assert.equal(r.parking[0].topics[0].topic, "hiring a COO");
    assert.deepEqual(parseRecap(setLearnings(AGENDA, []), NOV).learnings, []);
    assert.deepEqual(parseRecap(setLearnings("## Purpose\n\nTo x\n", ["One"]), NOV).learnings, ["One"]);
    const withTopics = setLearnings("## Parking Lot\n\n**Nov 25**\n\n- Mia - a\n\n## After (10 min)\n\nb", ["L"]);
    const w = parseRecap(withTopics, NOV);
    assert.deepEqual([w.learnings, w.parking[0].topics.length, w.sections[0].title], [["L"], 1, "After"]);
  });

  it("a topic added after learnings exist stays a topic", () => {
    const md = addParkingTopic(setLearnings("", ["Only learning"]), NOV, "Mia", "late topic");
    const r = parseRecap(md, NOV);
    assert.deepEqual(r.learnings, ["Only learning"]);
    assert.equal(r.parking[0].topics[0].topic, "late topic");
  });

  it("carries the running Parking Lot, without learnings, into the next agenda", () => {
    const carried = parkingSection(AGENDA)!;
    assert.doesNotMatch(carried, /Learnings|slow down/);
    const next = addParkingTopic(carried, "2027-01-20", "Diego", "janword");
    const r = parseRecap(next, "2027-01-20");
    assert.deepEqual(r.parking.map((g) => g.date), ["2026-08-24", "2027-01-20"]);
    assert.deepEqual(r.learnings, []);
    assert.equal(parkingSection("## Purpose\n\nTo x"), null);
    assert.equal(parkingSection("## Parking Lot\n\n# Learnings\n\n- y"), null);
  });
});
