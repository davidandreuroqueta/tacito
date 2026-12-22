import { asList, asNumber, asObject, asText } from "@/files/files";

export type Turn = { start: number; end: number; speaker: string; text: string; track: "room" };

export type Passage = { start: number; end: number; text: string };

const LONGEST_TURN = 320;
const SENTENCE_END = /(?<=[.!?…]["»”)]*)\s+/;

function sentences(text: string): string[] {
  return text.trim().split(SENTENCE_END).filter(Boolean);
}

function timed(passage: Passage): Passage[] {
  const parts = sentences(passage.text);
  const letters = parts.reduce((sum, part) => sum + part.length, 0);
  let start = passage.start;
  return parts.map((text) => {
    const end = start + ((passage.end - passage.start) * text.length) / letters;
    const part = { start, end, text };
    start = end;
    return part;
  });
}

const rounded = (seconds: number): number => Math.round(seconds * 10) / 10;

export function turnsOf(passages: Passage[], speaker: string): Turn[] {
  const turns: Turn[] = [];
  for (const part of passages.flatMap(timed)) {
    const last = turns.at(-1);
    const joined = last ? `${last.text} ${part.text}` : "";
    if (last && joined.length <= LONGEST_TURN) {
      turns[turns.length - 1] = { ...last, end: rounded(part.end), text: joined };
    } else {
      turns.push({
        start: rounded(part.start),
        end: rounded(part.end),
        speaker,
        text: part.text,
        track: "room",
      });
    }
  }
  return turns;
}

export function turnsIn(value: unknown): Turn[] {
  return asList(value)
    .map(asObject)
    .filter((turn) => asText(turn.text))
    .map((turn) => ({
      start: asNumber(turn.start),
      end: asNumber(turn.end),
      speaker: asText(turn.speaker),
      text: asText(turn.text),
      track: "room",
    }));
}

export function turnAt(turns: Turn[], seconds: number): number {
  return turns.findLastIndex((turn) => turn.start <= seconds);
}

export function wordsIn(turns: Turn[]): number {
  return turns.reduce((sum, turn) => sum + turn.text.split(/\s+/).filter(Boolean).length, 0);
}
