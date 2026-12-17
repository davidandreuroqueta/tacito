import { duration } from "./format";
import { t } from "./l10n";
import { folded } from "./people";
import { number, rows, text } from "./read";

export type Segment = { speaker: string; start: number; end: number; text: string };
export type SpeakerFilter = "all" | "me" | "others";
export type Range = [number, number];
export type Match = { segment: number; range: Range };
export type Turn = {
  speaker: string;
  start: number;
  end: number;
  text: string;
  own: boolean;
  track?: string | undefined;
  index: number;
};
export type Cue = { file: string; start: number; seconds: number };

const MOST_SEGMENTS = 6000;
const OVERLAP = 30;
const LEAD = 0.3;
const TAIL = 0.6;
const MARGIN = 5;
export type AudioFiles = Record<string, string>;

export function filterTitle(filter: SpeakerFilter): string {
  return { all: t("All"), me: t("Me"), others: t("Others") }[filter];
}

export function readSegments(value: unknown): Segment[] {
  return rows(value).flatMap((row) => {
    const start = number(row["start"]);
    if (start === undefined) return [];
    return [
      {
        speaker: text(row["speaker"]) ?? "others",
        start,
        end: number(row["end"]) ?? start,
        text: text(row["text"]) ?? "",
      },
    ];
  });
}

export function nextSince(covered: number): number {
  return Math.max(0, covered - OVERLAP);
}

export function merge(previous: Segment[], added: Segment[]): Segment[] {
  const key = (segment: Segment) => `${segment.speaker} ${segment.start}`;
  const known = new Map(added.concat(previous).map((segment) => [key(segment), segment]));
  const all = [...known.values()].sort(
    (first, second) => first.start - second.start || first.speaker.localeCompare(second.speaker),
  );
  return all.slice(-MOST_SEGMENTS);
}

export function spokenBy(segments: Segment[], filter: SpeakerFilter): Segment[] {
  if (filter === "all") return segments;
  return segments.filter((segment) => (segment.speaker === "me") === (filter === "me"));
}

export function ranges(query: string, said: string): Range[] {
  const needle = folded(query.trim());
  if (!needle) return [];
  const letters = Array.from(said.matchAll(/\P{M}\p{M}*/gu), (letter) => ({
    at: letter.index,
    folded: folded(letter[0]),
  }));
  const origins = letters.flatMap((letter) => Array.from(letter.folded, () => letter.at));
  const searched = letters.map((letter) => letter.folded).join("");
  const found: Range[] = [];
  let from = searched.indexOf(needle);
  while (from >= 0) {
    const until = from + needle.length;
    found.push([origins[from] ?? 0, origins[until] ?? said.length]);
    from = searched.indexOf(needle, until);
  }
  return found;
}

export function matches(segments: Segment[], query: string): Match[] {
  return segments.flatMap((segment, index) =>
    ranges(query, segment.text).map((range) => ({ segment: index, range })),
  );
}

export function matchCount(active: number, total: number): string {
  if (total === 0) return "0";
  return t("%lld of %lld", Math.min(Math.max(active, 0), total - 1) + 1, total);
}

export function delay(seconds: number, covered: number): string {
  return duration(Math.max(0, Math.round(seconds - covered)));
}

export function readLines(value: unknown, me: string): Turn[] {
  return rows(value).flatMap((row) => {
    const start = number(row["start"]);
    const said = text(row["text"]);
    if (start === undefined || said === undefined) return [];
    const name = (text(row["speaker"]) ?? "").trim();
    return [
      {
        speaker: name || (text(row["voice"]) ?? ""),
        start,
        end: Math.max(number(row["end"]) ?? start, start),
        text: said.trim(),
        own: name === me,
        track: text(row["track"]),
        index: 0,
      },
    ];
  });
}

export function turns(lines: Turn[]): Turn[] {
  const merged: Turn[] = [];
  for (const line of lines.filter((line) => line.text)) {
    const last = merged.at(-1);
    if (last?.speaker === line.speaker && last.track === line.track) {
      last.text = `${last.text} ${line.text}`;
      last.end = Math.max(last.end, line.end);
    } else {
      merged.push({ ...line, index: merged.length });
    }
  }
  return merged;
}

export function matchingTurns(all: Turn[], query: string): Turn[] {
  if (!query.trim()) return all;
  return all.filter((turn) => ranges(query, turn.text).length > 0 || ranges(query, turn.speaker).length > 0);
}

export function cueOf(turn: Turn, files: AudioFiles): Cue | undefined {
  const usual = turn.own ? ["me", "room", "others"] : ["others", "room", "me"];
  const order = turn.track ? [turn.track, ...usual] : usual;
  const file = order.map((track) => files[track]).find(Boolean);
  if (!file) return undefined;
  const start = Math.max(0, turn.start - LEAD);
  return { file, start, seconds: Math.max(turn.end + TAIL - start, 1) };
}

export function audioStart(seconds: number): number {
  return Math.max(0, seconds - MARGIN);
}

export function lineAt(seconds: number, lines: Turn[]): Turn | undefined {
  const spoken = lines.filter((line) => line.text);
  const inside = spoken.filter((line) => line.start <= seconds && seconds <= line.end);
  if (inside.length > 0) return inside.reduce((last, line) => (line.start > last.start ? line : last));
  const distance = (line: Turn) => Math.abs(line.start - seconds);
  return spoken.reduce<Turn | undefined>(
    (nearest, line) => (nearest && distance(nearest) <= distance(line) ? nearest : line),
    undefined,
  );
}
