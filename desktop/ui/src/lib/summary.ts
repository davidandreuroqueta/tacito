import { webAddress } from "./cards";
import { fields, flag, isFields, number, rows, text, texts } from "./read";

export type SummaryPoint = { text: string; byHand: boolean; at?: number | undefined };
export type SummarySection = { title: string; points: SummaryPoint[] };
export type TaskLink = { ref: string; url?: string | undefined };
export type MeetingTask = {
  id: number;
  text: string;
  owner?: string | undefined;
  due?: string | undefined;
  at?: number | undefined;
  done: boolean;
  links: Record<string, TaskLink>;
};
export type MeetingSummary = {
  template?: string | undefined;
  sections: SummarySection[];
  tasks: MeetingTask[];
  untouchedGoals: string[];
};

function links(value: unknown): Record<string, TaskLink> {
  const found: Record<string, TaskLink> = {};
  for (const [plugin, link] of Object.entries(fields(value))) {
    const ref = text(fields(link)["ref"]);
    if (ref !== undefined) found[plugin] = { ref, url: webAddress(fields(link)["url"], ["https:"]) };
  }
  return found;
}

export function readTask(value: unknown): MeetingTask | undefined {
  const row = fields(value);
  const id = number(row["id"]);
  const said = text(row["text"]);
  if (id === undefined || said === undefined) return undefined;
  return {
    id,
    text: said,
    owner: text(row["owner"]),
    due: text(row["due"]),
    at: number(row["at_s"]),
    done: flag(row["done"]),
    links: links(row["links"]),
  };
}

export function readSummary(value: unknown): MeetingSummary | undefined {
  if (!isFields(value) || !(Array.isArray(value["sections"]) || Array.isArray(value["tasks"])))
    return undefined;
  return {
    template: text(value["template"]),
    sections: rows(value["sections"]).map((section) => ({
      title: text(section["title"]) ?? "",
      points: rows(section["points"]).map((point) => ({
        text: text(point["text"]) ?? "",
        byHand: point["author"] === "notes",
        at: number(point["at_s"]),
      })),
    })),
    tasks: rows(value["tasks"])
      .map(readTask)
      .filter((task): task is MeetingTask => task !== undefined),
    untouchedGoals: texts(value["untouched_goals"]),
  };
}

export function openCount(summary: MeetingSummary | undefined): number {
  return summary?.tasks.filter((task) => !task.done).length ?? 0;
}

export function pendingIds(summary: MeetingSummary, plugin: string): number[] {
  return summary.tasks.filter((task) => !task.done && !task.links[plugin]).map((task) => task.id);
}
