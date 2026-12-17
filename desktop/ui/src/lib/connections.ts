import { type Fields, fields, flag, number, rows, text } from "./read";

export type Connection = {
  id: string;
  name?: string | undefined;
  state: "connected" | "configured" | "missing" | "unknown";
  last?: Date | undefined;
  sessions: number;
  questions: number;
};
export type Connections = { clients: Connection[]; others: Connection[] };

const ACTIVE_MS = 600_000;

function state(row: Fields): Connection["state"] {
  if (flag(row["connected"])) return "connected";
  if (typeof row["configured"] !== "boolean") return "unknown";
  return row["configured"] ? "configured" : "missing";
}

function readConnection(row: Fields): Connection {
  const last = new Date(text(row["last_seen"]) ?? "");
  return {
    id: text(row["id"]) || (text(row["name"]) ?? "?"),
    name: text(row["name"]),
    state: state(row),
    last: Number.isNaN(last.getTime()) ? undefined : last,
    sessions: number(row["sessions"]) ?? 0,
    questions: number(row["calls"]) ?? 0,
  };
}

export function readConnections(value: unknown): Connections {
  const read = fields(value);
  return {
    clients: rows(read["clients"]).map(readConnection),
    others: rows(read["unknown"]).map((row) => readConnection({ ...row, connected: true })),
  };
}

export function connected(clients: Connection[]): Connection[] {
  const seen = (client: Connection) => client.last?.getTime() ?? 0;
  return clients
    .filter((client) => client.state === "connected")
    .sort((first, second) => seen(second) - seen(first));
}

export function isActive(client: Connection, now: Date): boolean {
  return client.last !== undefined && now.getTime() - client.last.getTime() <= ACTIVE_MS;
}
