import { type Fields, fields, flag, number, rows, text } from "./read";

export type Source = { folder: string; title: string; date: string };
export type Message = { id: number; role: "user" | "assistant" | "failure"; text: string; sources: Source[] };
export type SessionInfo = { turns: number; characters: number; reset: boolean };
export type Reply = { answer: string; sources: Source[]; session?: SessionInfo | undefined };

function readSource(row: Fields): Source {
  return {
    folder: text(row["folder"]) ?? "",
    title: text(row["title"]) ?? "",
    date: text(row["date"]) ?? "",
  };
}

export function readReply(value: unknown): Reply {
  const reply = fields(value);
  const session = fields(reply["session"]);
  const turns = number(session["turns"]);
  return {
    answer: text(reply["answer"]) ?? "",
    sources: rows(reply["sources"]).map(readSource),
    session:
      turns === undefined
        ? undefined
        : { turns, characters: number(session["context_chars"]) ?? 0, reset: flag(session["reset"]) },
  };
}

export function shortCount(count: number): string {
  if (count >= 1_000_000) return `${(count / 1_000_000).toFixed(1)}M`;
  return count >= 1000 ? `${(count / 1000).toFixed(1)}k` : String(count);
}
