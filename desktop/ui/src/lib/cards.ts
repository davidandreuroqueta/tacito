import { number, rows, text } from "./read";

export type Card = {
  plugin: string;
  event: string;
  id: string;
  title?: string | undefined;
  subtitle?: string | undefined;
  fields: { label: string; value: string }[];
  url?: string | undefined;
  state: "ok" | "pending" | "error";
  at?: number | undefined;
};

function state(value: unknown): Card["state"] {
  return value === "pending" || value === "error" ? value : "ok";
}

export function webAddress(value: unknown, schemes = ["https:", "http:"]): string | undefined {
  const address = text(value);
  if (!address || !URL.canParse(address)) return undefined;
  return schemes.includes(new URL(address).protocol) ? address : undefined;
}

export function readCards(value: unknown): Card[] {
  return rows(value).map((row) => ({
    plugin: text(row["plugin"]) ?? "",
    event: text(row["event"]) ?? "",
    id: text(row["id"]) ?? "",
    title: text(row["title"]),
    subtitle: text(row["subtitle"]),
    fields: rows(row["fields"]).map((field) => ({
      label: text(field["label"]) ?? "",
      value: text(field["value"]) ?? "",
    })),
    url: webAddress(row["url"]),
    state: state(row["state"]),
    at: number(row["at_s"]),
  }));
}

export function cardKey(card: Card): string {
  return `${card.plugin}/${card.event}/${card.id}`;
}
