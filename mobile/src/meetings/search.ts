import type { Library } from "@/meetings/library";
import type { Meeting } from "@/meetings/meta";

export type Match = { meeting: Meeting; said?: { text: string; at: number } };

type Said = { text: string; plain: string; at: number };

const AROUND = 60;
const LIST_MARK = /^\s*(?:[-*•]|\d+[.)])\s+/;

export const plain = (text: string): string =>
  text
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase();

const said = (text: string, at: number): Said => ({ text, plain: plain(text), at });

function excerpt(text: string, query: string): string {
  const at = plain(text.normalize("NFC")).indexOf(query);
  const from = Math.max(0, at - AROUND);
  const to = Math.min(text.length, at + query.length + AROUND);
  return `${from > 0 ? "…" : ""}${text.slice(from, to).trim()}${to < text.length ? "…" : ""}`;
}

export class Search {
  private spoken = new WeakMap<Meeting, Said[]>();

  constructor(private readonly library: Library) {}

  find(typed: string, meetings: Meeting[]): Match[] {
    const query = plain(typed.trim());
    if (!query) return meetings.map((meeting) => ({ meeting }));
    return meetings.map((meeting) => this.match(meeting, query)).filter((match) => match !== undefined);
  }

  private match(meeting: Meeting, query: string): Match | undefined {
    if (plain(`${meeting.title} ${meeting.project}`).includes(query)) return { meeting };
    const written = this.library
      .notes(meeting.folder)
      .map(({ t, text }) => said(text.replace(LIST_MARK, ""), t));
    const found = [...written, ...this.turns(meeting)].find((part) => part.plain.includes(query));
    return found && { meeting, said: { text: excerpt(found.text, query), at: found.at } };
  }

  private turns(meeting: Meeting): Said[] {
    const turns =
      this.spoken.get(meeting) ??
      this.library.turns(meeting.folder).map(({ start, text }) => said(text, start));
    this.spoken.set(meeting, turns);
    return turns;
  }
}
