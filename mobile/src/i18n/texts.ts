import { getLocales } from "expo-localization";
import en from "@/i18n/en.json";
import es from "@/i18n/es.json";
import { localDay } from "@/meetings/names";

export type TextKey = keyof typeof en;

const SPANISH = getLocales()[0]?.languageCode === "es";
const LANGUAGE = SPANISH ? "es-ES" : "en-GB";
const TEXTS: Record<TextKey, string> = SPANISH ? es : en;
const DAY_MS = 86_400_000;

export function t(key: TextKey, values: Record<string, string | number> = {}): string {
  return TEXTS[key].replace(/\{(\w+)\}/g, (_, name: string) => String(values[name] ?? ""));
}

const capital = (text: string): string => text.charAt(0).toUpperCase() + text.slice(1);

export function greeting(name: string, now = new Date()): string {
  const hour = now.getHours();
  const day = hour < 13 ? t("goodMorning") : t("goodAfternoon");
  const hello = hour < 6 || hour >= 20 ? t("goodEvening") : day;
  const first = name.trim().split(/\s+/)[0];
  return first ? `${hello}, ${first}` : hello;
}

export function longDay(date: Date): string {
  return capital(
    new Intl.DateTimeFormat(LANGUAGE, { weekday: "long", day: "numeric", month: "long" }).format(date),
  );
}

export function dayTitle(start: string, now = new Date()): string {
  const date = new Date(start);
  const day = localDay(date);
  if (day === localDay(now)) return t("today");
  if (day === localDay(new Date(now.getTime() - DAY_MS))) return t("yesterday");
  return longDay(date);
}

export function timeOfDay(start: string): string {
  return new Intl.DateTimeFormat(LANGUAGE, { hour: "2-digit", minute: "2-digit" }).format(new Date(start));
}

export function dateAndTime(start: string): string {
  const day = new Intl.DateTimeFormat(LANGUAGE, { day: "numeric", month: "short", year: "numeric" });
  return `${day.format(new Date(start))} · ${timeOfDay(start)}`;
}

export function duration(seconds: number): string {
  return seconds < 60
    ? t("seconds", { n: Math.round(seconds) })
    : t("minutes", { n: Math.round(seconds / 60) });
}

export function megabytes(bytes: number): string {
  return `${Math.round(bytes / 1_000_000)} MB`;
}
