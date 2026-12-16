import { BookA, House, type IconNode, MessageSquareText, Settings, Users, Waypoints } from "lucide";
import { t } from "../lib/l10n";
import type { Section } from "./workspace.svelte";

export const NAVIGATION: Section[] = ["home", "meetings", "people", "dictionary"];

export function sectionTitle(section: Section): string {
  return {
    home: t("Home"),
    meetings: t("Meetings"),
    people: t("People"),
    dictionary: t("Dictionary"),
    settings: t("Settings"),
    connect: t("Connect your AI"),
  }[section];
}

export function sectionIcon(section: Section): IconNode {
  return {
    home: House,
    meetings: MessageSquareText,
    people: Users,
    dictionary: BookA,
    settings: Settings,
    connect: Waypoints,
  }[section];
}
