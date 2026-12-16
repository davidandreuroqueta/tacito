import { t } from "./l10n";

export type Tab = "before" | "notes" | "live" | "transcript" | "after";
export type TabFacts = {
  recording: boolean;
  hasAnswers: boolean;
  hasSummary: boolean;
  withEvent: boolean;
  transcript: boolean;
};

export function tabTitle(tab: Tab): string {
  return {
    before: t("Before"),
    notes: t("Notes"),
    live: t("Live"),
    transcript: t("Transcript"),
    after: t("After"),
  }[tab];
}

export function visibleTabs(facts: TabFacts): Tab[] {
  const tabs: Tab[] = facts.recording && facts.withEvent ? ["before", "notes"] : ["notes"];
  if (facts.recording || facts.hasAnswers) tabs.push("live");
  if (facts.recording && facts.transcript) tabs.push("transcript");
  if (facts.hasSummary) tabs.push("after");
  return tabs;
}

export function initialTab(recording: boolean, hasSummary: boolean): Tab {
  return !recording && hasSummary ? "after" : "notes";
}

export const SCREENSHOT = /!\[[^\]]*\]\(([\w-]+\/[^)\s/]+\.(?:png|jpe?g))\)/g;

export function hasContent(markdown: string | undefined): boolean {
  return Boolean(markdown?.trim());
}

export function normalized(content: string): string {
  return content.replace(/\r\n|\r|\u2028|\u2029/g, "\n");
}
