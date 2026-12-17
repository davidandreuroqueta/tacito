import { t } from "./l10n";
import { fields, flag, isFields, list, rows, text } from "./read";

export type Goal = { text: string; covered: boolean };
export type PreviousMeeting = { folder: string; date: string; title: string };
export type OpenTask = {
  text: string;
  owner?: string | undefined;
  date?: string | undefined;
  title?: string | undefined;
};
export type Brief = {
  markdown: string;
  goals: Goal[];
  ai: boolean;
  previous: PreviousMeeting[];
  openTasks: OpenTask[];
  warning?: string | undefined;
};
export type Timing = { start: Date; end: Date };

const MINUTE = 60_000;

function goal(value: unknown): Goal[] {
  if (typeof value === "string") return [{ text: value, covered: false }];
  const said = text(fields(value)["text"]);
  return said === undefined ? [] : [{ text: said, covered: flag(fields(value)["covered"]) }];
}

export function readGoals(value: unknown): Goal[] {
  return list(value).flatMap(goal);
}

export function readBrief(value: unknown): Brief | undefined {
  if (!isFields(value)) return undefined;
  return {
    markdown: text(value["brief_md"]) ?? "",
    goals: readGoals(value["goals"]),
    ai: flag(value["ai"]),
    previous: rows(value["previous"]).map((row) => ({
      folder: text(row["folder"]) ?? "",
      date: text(row["date"]) ?? "",
      title: text(row["title"]) ?? "",
    })),
    openTasks: rows(value["open_tasks"]).map((row) => ({
      text: text(row["text"]) ?? "",
      owner: text(row["owner"]),
      date: text(row["date"]),
      title: text(row["title"]),
    })),
    warning: text(value["warning"]),
  };
}

export function hasBrief(brief: Brief | undefined): boolean {
  return brief !== undefined && (brief.markdown !== "" || brief.previous.length > 0);
}

export function timing(start: unknown, end: unknown): Timing | undefined {
  const [from, until] = [new Date(text(start) ?? ""), new Date(text(end) ?? "")];
  return until > from ? { start: from, end: until } : undefined;
}

export function noticeMoment(timing: Timing): Date {
  const start = timing.start.getTime();
  return new Date(start + ((timing.end.getTime() - start) * 2) / 3);
}

export function minutesRemaining(timing: Timing, now: Date): number {
  return Math.ceil(Math.max(0, timing.end.getTime() - now.getTime()) / MINUTE);
}

export function progress(timing: Timing, now: Date): number {
  const start = timing.start.getTime();
  const part = (now.getTime() - start) / (timing.end.getTime() - start);
  return Math.min(1, Math.max(0, part));
}

export function remainingText(timing: Timing, now: Date): string {
  const left = timing.end.getTime() - now.getTime();
  if (left <= 0) return t("Time is up");
  if (left < MINUTE) return t("Less than 1 min left");
  return t("%lld min left", minutesRemaining(timing, now));
}

export class TwoThirdsNotice {
  visible = false;
  private used = false;

  review(now: Date, timing: Timing | undefined, pending: number): void {
    if (pending === 0) this.visible = false;
    if (this.used || !timing || pending === 0) return;
    if (now < noticeMoment(timing) || now >= timing.end) return;
    this.visible = true;
    this.used = true;
  }

  close(): void {
    this.visible = false;
    this.used = true;
  }
}
