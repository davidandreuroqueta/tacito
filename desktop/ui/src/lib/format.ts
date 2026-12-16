import { language, t } from "./l10n";

export function duration(seconds: number): string {
  const total = Math.max(0, Math.trunc(seconds));
  const pad = (value: number) => String(value).padStart(2, "0");
  const minutes = Math.trunc((total % 3600) / 60);
  if (total >= 3600) return `${Math.trunc(total / 3600)}:${pad(minutes)}:${pad(total % 60)}`;
  return `${minutes}:${pad(total % 60)}`;
}

function locale(): string {
  return language() === "es" ? "es-ES" : "en-US";
}

export function clock(date: Date): string {
  return date.toLocaleTimeString(locale(), { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
}

export function longDay(date: Date): string {
  const day = date.toLocaleDateString(locale(), { weekday: "long", day: "numeric", month: "long" });
  return capitalized(day);
}

export function mediumDay(date: Date): string {
  return date.toLocaleDateString(locale(), { day: "numeric", month: "short", year: "numeric" });
}

export function capitalized(text: string): string {
  return text.slice(0, 1).toUpperCase() + text.slice(1);
}

function months(): string[] {
  return [
    t("Jan"),
    t("Feb"),
    t("Mar"),
    t("Apr"),
    t("May"),
    t("Jun"),
    t("Jul"),
    t("Aug"),
    t("Sep"),
    t("Oct"),
    t("Nov"),
    t("Dec"),
  ];
}

export function shortDate(iso: string | null | undefined): string | undefined {
  const parts = /^(\d{4})-(\d{2})-(\d{2})/.exec(iso ?? "");
  const month = months()[Number(parts?.[2]) - 1];
  return parts && month ? `${Number(parts[3])} ${month}` : undefined;
}

export function dayKey(date: Date): string {
  const pad = (value: number) => String(value).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
}

export function joined(parts: (string | null | undefined | false)[], separator = " · "): string {
  return parts.filter((part) => Boolean(part)).join(separator);
}
