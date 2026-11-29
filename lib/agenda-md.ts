// Edits to an agenda's Markdown in the shapes app/_data/recap.ts (parseRecap) and
// Postgres agenda_parts() read: "## Purpose", the "## Parking Lot" with topic
// groups dated "**Nov 25**" and "- Name - topic" lines, then "# Learnings".
// Pure functions; the agenda editor (lib/agenda-notes.ts) uses them.

const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
const DATE_LINE = /^([A-Za-z]{3,9})\.?\s+(\d{1,2})(st|nd|rd|th)?:?$/;
const PARKING = /^##\s+parking lot/i;
const PURPOSE = /^##\s+purpose/i;
const LEARNINGS = /^#\s*learnings/i;
const HEADING = /^#{1,2}\s/;
const LEARNINGS_LINE = /^#?\s*learnings:?$/i; // "Learnings:" inside the Parking Lot starts them too

/** A forum date as its Parking Lot group label: 2026-11-25 → "Nov 25". */
export function parkingLabel(heldOn: string): string {
  const [, m, d] = heldOn.split("-").map(Number);
  return `${MONTHS[m - 1]} ${d}`;
}

/**
 * The name a Parking Lot line starts with: a member's first name, as one capitalised word
 * (the parser takes at most two capitalised words before " - "). Null when nothing usable is left.
 */
export function topicName(fullName: string): string | null {
  let first = fullName.trim().split(/\s+/)[0]?.replace(/[^\p{L}.'’]/gu, "") ?? "";
  first = first.charAt(0).toUpperCase() + first.slice(1);
  // the parser wants an A-Z capital first: "Đông" → "Dong"
  if (!/^[A-Z]/.test(first)) first = first.normalize("NFD").replace(/\p{M}/gu, "").replace(/đ/g, "d").replace(/Đ/g, "D");
  return /^[A-Z][\p{L}.'’]*$/u.test(first) ? first : null;
}

/** One line of text: no Markdown emphasis, line breaks or leading list marks. */
export function oneLine(s: string, max = 300): string {
  return s
    .replace(/\*\*/g, "")
    .replace(/\s+/g, " ")
    .trim()
    .replace(/^(--|[-*+#>]+)\s*/, "")
    .slice(0, max)
    .trim();
}

const text = (line: string) => line.replace(/\*\*/g, "").replace(/^\s*(--|[-*+])\s*(\[[ xX]\]\s*)?/, "").trim();
const isGroupLine = (line: string) => DATE_LINE.test(text(line)) || (/^\s*\*\*/.test(line) && /^[A-Z][\p{L}.'’]*(\s[A-Z][\p{L}.'’]*)?$/u.test(text(line)));

/** Lines [start, end) of the Parking Lot's topics: after its heading, up to "# Learnings" or the next section. */
function parkingTopics(lines: string[]): { heading: number; end: number } | null {
  const heading = lines.findIndex((l) => PARKING.test(l));
  if (heading < 0) return null;
  let end = heading + 1;
  while (end < lines.length && !HEADING.test(lines[end].trim()) && !LEARNINGS_LINE.test(text(lines[end]))) end++;
  return { heading, end };
}

/** Trailing blank lines off, one newline at the end. */
const finish = (lines: string[]) => {
  while (lines.length && !lines[lines.length - 1].trim()) lines.pop();
  while (lines.length && !lines[0].trim()) lines.shift();
  return lines.length ? `${lines.join("\n")}\n` : "";
};

/**
 * Add "- Who - topic" to the Parking Lot group dated `heldOn` (the forum it was raised at),
 * opening that group after the others, and the Parking Lot itself, when they are missing.
 */
export function addParkingTopic(md: string, heldOn: string, who: string, topic: string): string {
  const name = topicName(who);
  const what = oneLine(topic);
  if (!name || !what) throw new Error("A Parking Lot topic needs a member and a topic.");
  const label = parkingLabel(heldOn);
  const line = `- ${name} - ${what}`;
  const lines = md.replace(/\r\n/g, "\n").split("\n");

  let at = parkingTopics(lines);
  if (!at) {
    // a new Parking Lot goes before "# Learnings" if there is one, else at the end
    const learn = lines.findIndex((l) => LEARNINGS.test(l.trim()));
    const head = ["## Parking Lot", ""];
    if (learn >= 0) lines.splice(learn, 0, ...head);
    else lines.push(...(lines.some((l) => l.trim()) ? ["", ...head] : head));
    at = parkingTopics(lines)!;
  }

  const sameDay = (l: string) => {
    const m = text(l).match(DATE_LINE);
    return !!m && `${m[1].slice(0, 3).toLowerCase()} ${Number(m[2])}` === label.toLowerCase();
  };
  const group = lines.findIndex((l, i) => i > at.heading && i < at.end && sameDay(l));
  if (group >= 0) {
    let next = group + 1;
    while (next < at.end && !isGroupLine(lines[next])) next++;
    let last = next - 1;
    while (last > group && !lines[last].trim()) last--;
    lines.splice(last + 1, 0, line);
  } else {
    let last = at.end - 1;
    while (last > at.heading && !lines[last].trim()) last--;
    const block = ["", `**${label}**`, "", line];
    if (at.end < lines.length) block.push("");
    lines.splice(last + 1, at.end - (last + 1), ...block);
  }
  return finish(lines);
}

/** Replace the "## Purpose" section's text (one paragraph); an empty purpose removes the section. */
export function setPurpose(md: string, purpose: string): string {
  const value = oneLine(purpose, 600);
  const lines = md.replace(/\r\n/g, "\n").split("\n");
  const at = lines.findIndex((l) => PURPOSE.test(l));
  const block = value ? ["## Purpose", "", value, ""] : [];
  if (at < 0) {
    // before the first section, so it reads first
    const first = lines.findIndex((l) => /^##\s/.test(l));
    lines.splice(first < 0 ? lines.length : first, 0, ...block);
    return finish(lines);
  }
  let end = at + 1;
  while (end < lines.length && !HEADING.test(lines[end].trim())) end++;
  lines.splice(at, end - at, ...block);
  return finish(lines);
}

/** Replace the learnings ("# Learnings" after the Parking Lot) with these, one per line; none removes them. */
export function setLearnings(md: string, items: string[]): string {
  const clean = items.map((l) => oneLine(l, 500)).filter(Boolean);
  const lines = md.replace(/\r\n/g, "\n").split("\n");
  const block = clean.length ? ["# Learnings", "", ...clean.map((l) => `- ${l}`), ""] : [];
  const parking = lines.findIndex((l) => PARKING.test(l));
  const at = lines.findIndex((l, i) => i > parking && parking >= 0 && (LEARNINGS.test(l.trim()) || LEARNINGS_LINE.test(text(l))));
  if (at >= 0) {
    let end = at + 1;
    while (end < lines.length && !HEADING.test(lines[end].trim())) end++;
    lines.splice(at, end - at, ...block);
    return finish(lines);
  }
  if (!clean.length) return finish(lines);
  // learnings belong to the Parking Lot section: open one when there is none
  if (parking < 0) return finish([...lines, "", "## Parking Lot", "", ...block]);
  const topics = parkingTopics(lines)!;
  let last = topics.end - 1;
  while (last > topics.heading && !lines[last].trim()) last--;
  lines.splice(last + 1, topics.end - (last + 1), "", ...block);
  return finish(lines);
}

/**
 * The Parking Lot's topics as their own Markdown ("## Parking Lot" and its dated groups, no
 * learnings), to carry the running list into the next forum's new agenda. Null when there are none.
 */
export function parkingSection(md: string): string | null {
  const lines = md.replace(/\r\n/g, "\n").split("\n");
  const at = parkingTopics(lines);
  if (!at) return null;
  const topics = lines.slice(at.heading + 1, at.end);
  return topics.some((l) => l.trim()) ? finish(["## Parking Lot", "", ...topics]) : null;
}
