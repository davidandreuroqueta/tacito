import { fixture } from "../lib/l10n";
import type { Fields } from "../lib/read";

export const NOW = new Date(2026, 11, 2, 10, 40, 12);
export const RECORDED = 40 * 60 + 12;
export const FOLDER = "/missing/meeting";

function json(start: string): Fields {
  return JSON.parse(fixture(start)) as Fields;
}

function list(start: string): Fields[] {
  return JSON.parse(fixture(start)) as Fields[];
}

export const samples = {
  title: () => fixture("Acme product committee"),
  looseTitle: () => fixture("Note 11:20"),
  looseNotes: () => fixture("# Ideas for the pilot"),
  notes: () => fixture("# Acme product committee\n"),
  summaryMarkdown: () => fixture("## According to your notes"),
  summaryAnswer: () => json('{"ok":true,"mode":"summary"'),
  minuteAnswer: () => json('{"ok":true,"mode":"minute"'),
  brief: () => json('{"ok": true, "brief_md"'),
  summary: () => json('{"template": "client"'),
  panel: () => json('{"decisions"'),
  cards: () => list('[{"plugin": "issue-keys", "event": "live.segments"'),
  processedCards: () => list('[{"plugin": "issue-keys", "event": "meeting.processed"'),
  email: () => fixture("Subject: Acme product committee"),
  mention: () => fixture("Sam, can you show us"),
  query: () => fixture("hosting"),
  playing: () => fixture("p760.0").replace("p760.0", "p760"),
};

const SPOKEN: [string, number, number, string][] = [
  ["others", 2148, 2160, "For us dark mode is a condition."],
  ["me", 2170, 2185, "Right. So the question is who bears that hosting fee"],
  ["others", 2191, 2200, "I would put it in the price, but I need to check"],
  ["others", 2222, 2240, "From finance: if it is in the price"],
  ["me", 2260, 2270, "We list the license and the hosting separately"],
  ["others", 2395, 2400, "Perfect. Can you show us how it would look"],
];

export function segments(): Fields {
  const rows = SPOKEN.map(([speaker, start, end, text]) => ({ speaker, start, end, text: fixture(text) }));
  return { segments: rows, covered_until: RECORDED - 64 };
}

export function times(notes: string): number[] {
  let time = 130;
  return notes.split("\n").map((line) => {
    if (line === "") return -1;
    time += 95;
    return time;
  });
}

export function event(since: number, until: number): Fields {
  const at = (minutes: number) => new Date(NOW.getTime() + minutes * 60_000).toISOString();
  return {
    id: "capture",
    title: samples.title(),
    start: at(-since),
    end: at(until),
    attendees: [
      { name: "Alice Martin", email: "alice.martin@globex.example" },
      { name: "Bob Chen", email: "bob.chen@acme.example" },
      { name: "Sam Taylor", email: "sam.taylor@acme.example" },
    ],
  };
}
