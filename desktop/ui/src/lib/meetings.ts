import { clock, dayKey, longDay, mediumDay } from "./format";
import { locale, t } from "./l10n";
import { type Fields, fields, number, rows, text, texts } from "./read";

export type Meeting = {
  folder: string;
  title: string;
  date: string;
  minutes?: number | undefined;
  app?: string | undefined;
  participants: string[];
  snippet?: string | undefined;
};
export type DayGroup = { day: string; meetings: Meeting[] };
export type MeetingHeader = {
  title: string;
  when?: string | undefined;
  participants: string[];
  minutes?: number | undefined;
  app?: string | undefined;
  transcribed: boolean;
};
export type Upcoming = { title: string; start: Date; end: Date; participants: string[] };

const DAY_MS = 86_400_000;

export function readMeetings(value: unknown): Meeting[] {
  return rows(value).flatMap((row) => {
    const folder = text(row["folder"]);
    if (folder === undefined) return [];
    return [
      {
        folder,
        title: text(row["title"]) ?? "",
        date: text(row["date"]) ?? "",
        minutes: number(row["duration_min"]),
        app: text(row["app"]),
        participants: texts(row["participants"]),
        snippet: text(row["snippet"]),
      },
    ];
  });
}

export function byDay(meetings: Meeting[]): DayGroup[] {
  const groups: DayGroup[] = [];
  for (const meeting of meetings) {
    const day = meeting.date.slice(0, 10);
    const last = groups.at(-1);
    if (last?.day === day) last.meetings.push(meeting);
    else groups.push({ day, meetings: [meeting] });
  }
  return groups;
}

export function dayTitle(day: string, now: Date): string {
  if (day === dayKey(now)) return t("Today");
  if (day === dayKey(new Date(now.getTime() - DAY_MS))) return t("Yesterday");
  const date = new Date(`${day}T12:00:00`);
  return Number.isNaN(date.getTime()) ? day : longDay(date);
}

export function greeting(name: string, now: Date): string {
  const first = name.split(" ")[0] ?? "";
  const hour = now.getHours();
  if (hour >= 5 && hour < 12) return first ? t("Good morning, %@", first) : t("Good morning");
  if (hour >= 12 && hour < 20) return first ? t("Good afternoon, %@", first) : t("Good afternoon");
  return first ? t("Good evening, %@", first) : t("Good evening");
}

function participants(meta: Fields): string[] {
  const own = texts(meta["participants"]);
  if (own.length > 0) return own;
  const event = fields(meta["event"]);
  const invited = texts(event["participants"]);
  if (invited.length > 0) return invited;
  return rows(event["attendees"]).flatMap((person) => text(person["name"]) ?? text(person["email"]) ?? []);
}

export function header(meta: Fields, name: string): MeetingHeader {
  const start = new Date(text(meta["start"]) ?? "");
  const seconds = number(meta["duration_s"]);
  return {
    title: text(meta["title"]) ?? name,
    when: Number.isNaN(start.getTime()) ? undefined : `${mediumDay(start)} · ${clock(start)}`,
    participants: participants(meta),
    minutes: seconds === undefined ? undefined : Math.round(seconds / 60),
    app: text(meta["app"]) || undefined,
    transcribed: meta["state"] === "transcribed",
  };
}

export function readUpcoming(events: Fields[]): Upcoming[] {
  return events.flatMap((event) => {
    const start = new Date(text(event["start"]) ?? "");
    const end = new Date(text(event["end"]) ?? "");
    if (Number.isNaN(start.getTime()) || Number.isNaN(end.getTime())) return [];
    return [{ title: text(event["title"]) ?? "", start, end, participants: texts(event["participants"]) }];
  });
}

export function relative(date: Date, now: Date): string {
  const seconds = (date.getTime() - now.getTime()) / 1000;
  const units: [Intl.RelativeTimeFormatUnit, number][] = [
    ["year", 31_536_000],
    ["month", 2_592_000],
    ["week", 604_800],
    ["day", 86_400],
    ["hour", 3600],
    ["minute", 60],
  ];
  const unit = units.find(([, size]) => Math.abs(seconds) >= size);
  const format = new Intl.RelativeTimeFormat(locale(), { numeric: unit ? "always" : "auto" });
  return unit ? format.format(Math.trunc(seconds / unit[1]), unit[0]) : format.format(0, "second");
}
