import type { Meeting } from "@/meetings/meta";
import { longClock } from "@/meetings/names";
import type { Turn } from "@/meetings/transcript";

const MAX_NAME = 120;
const START = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})/;
const FORBIDDEN = new Set('"*:<>?/\\|');

const stripped = (text: string): string => text.replace(/^[ .]+|[ .]+$/g, "");

const isForbidden = (letter: string): boolean => {
  const code = letter.codePointAt(0) ?? 0;
  return code < 32 || code === 127 || FORBIDDEN.has(letter);
};

export function safeName(text: string): string {
  const letters = Array.from(text.replace(/\s+/g, " "), (letter) => (isForbidden(letter) ? "-" : letter));
  return stripped(
    Array.from(stripped(letters.join("")))
      .slice(0, MAX_NAME)
      .join(""),
  );
}

export type Destination = { person: string; month: string; file: string };

export function destinationOf(meeting: Meeting, person: string): Destination {
  const found = START.exec(meeting.start);
  const title = safeName(meeting.title);
  if (!found) return { person: safeName(person), month: "undated", file: `${title}.md` };
  const [, year, month, day, hour, minute] = found;
  return {
    person: safeName(person),
    month: `${year}-${month}`,
    file: `${safeName(`${year}-${month}-${day} ${hour}${minute} ${title}`)}.md`,
  };
}

export function pathOf({ person, month, file }: Destination): string {
  return `${person}/${month}/${file}`;
}

const quoted = (value: string): string => JSON.stringify(value);

export function markdownOf(meeting: Meeting, turns: Turn[], person: string): string {
  const head = [
    `title: ${quoted(meeting.title)}`,
    `start: ${quoted(meeting.start)}`,
    `app: ${quoted("In person")}`,
    `participants: [${meeting.participants.map(quoted).join(", ")}]`,
    `project: ${meeting.project ? quoted(meeting.project) : "null"}`,
    `recorded_by: ${quoted(person)}`,
    `meeting_id: ${quoted(meeting.folder)}`,
  ];
  const lines = turns.map((turn) => {
    const text = turn.text.split(/\s+/).filter(Boolean).join(" ");
    return text ? `[${longClock(turn.start)}] ${turn.speaker.trim() || "?"}: ${text}\n` : "";
  });
  return `---\n${head.join("\n")}\n---\n\n${lines.join("")}`;
}
