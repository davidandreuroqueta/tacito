import { duration, joined } from "./format";
import { t } from "./l10n";
import { type Fields, fields, flag, number, rows, text } from "./read";

export type LiveMode = "summary" | "minute" | "five" | "questions" | "free";
export const SHORTCUTS: LiveMode[] = ["summary", "minute", "five", "questions"];
export const NAMING_DURATION_MS = 60_000;

export type LiveAnswer = {
  mode: string;
  question?: string | undefined;
  answer: string;
  at?: number | undefined;
  time?: string | undefined;
  covered?: number | undefined;
  seconds?: number | undefined;
};

export type PanelGroup = "decisions" | "tasks" | "questions";
export const GROUPS: PanelGroup[] = ["decisions", "tasks", "questions"];
export type PanelItem = { text: string; at?: number | undefined; owner?: string | undefined };
export type LivePanel = Record<PanelGroup, PanelItem[]> & { covered: number; isNew: boolean };
export type Mention = { at: number; text: string; reason: string };

export function modeTitle(mode: string): string {
  switch (mode) {
    case "summary":
      return t("Where are we?");
    case "minute":
      return t("Last minute");
    case "five":
      return t("Last 5 min");
    case "questions":
      return t("What should I ask?");
    case "free":
      return t("Question");
    default:
      return mode;
  }
}

export function readAnswer(value: unknown): LiveAnswer | undefined {
  const row = fields(value);
  const answer = text(row["answer"]);
  const mode = text(row["mode"]);
  if (answer === undefined || mode === undefined) return undefined;
  return {
    mode,
    answer,
    question: text(row["question"]),
    at: number(row["at_s"]),
    time: text(row["time"]),
    covered: number(row["covered_until"]),
    seconds: number(row["seconds"]),
  };
}

export function readAnswers(value: unknown): LiveAnswer[] {
  const answers = rows(value).map(readAnswer);
  return answers.filter((answer): answer is LiveAnswer => answer !== undefined).reverse();
}

export function answerKey(answer: LiveAnswer): string {
  return JSON.stringify([answer.mode, answer.question, answer.answer, answer.time, answer.at]);
}

export function answerTitle(answer: LiveAnswer): string {
  const question = answer.question?.trim();
  return question ? t("“%@”", question) : modeTitle(answer.mode);
}

export function answerMeta(answer: LiveAnswer): string {
  const covered = answer.covered ?? answer.at;
  return joined([
    answer.time,
    covered === undefined ? undefined : t("up to %@", duration(covered)),
    answer.seconds === undefined ? undefined : t("in %lld s", Math.round(answer.seconds)),
  ]);
}

export function quoteAnswer(answer: LiveAnswer): string {
  const time = answer.at === undefined ? "" : ` · ${duration(answer.at)}`;
  const body = answer.answer
    .split(/\r\n|\n/)
    .map((line) => line.trim())
    .filter(Boolean);
  return [`> **${answerTitle(answer)}**${time}`, ...body.map((line) => `> ${line}`)].join("\n");
}

export function insertion(quote: string, after: string): string {
  if (!after) return `${quote}\n`;
  if (!after.endsWith("\n")) return `\n\n${quote}\n`;
  return `${after.endsWith("\n\n") ? "" : "\n"}${quote}\n`;
}

function items(value: unknown): PanelItem[] {
  return rows(value).flatMap((row) => {
    const said = text(row["text"]);
    if (said === undefined) return [];
    return [{ text: said, at: number(row["at_s"]), owner: text(row["owner"]) }];
  });
}

export function readPanel(value: unknown): LivePanel | undefined {
  const row = fields(value);
  if (!GROUPS.some((group) => Array.isArray(row[group]))) return undefined;
  return {
    decisions: items(row["decisions"]),
    tasks: items(row["tasks"]),
    questions: items(row["questions"]),
    covered: number(row["covered_until"]) ?? 0,
    isNew: row["new"] === undefined || flag(row["new"]),
  };
}

export function panelIsEmpty(panel: LivePanel | undefined): boolean {
  return !panel || GROUPS.every((group) => panel[group].length === 0);
}

export function nextPanel(
  previous: LivePanel | undefined,
  panel: LivePanel | undefined,
): LivePanel | undefined {
  return panel && (panel.isNew || !previous) ? panel : previous;
}

export function groupTitle(group: PanelGroup): string {
  return { decisions: t("Decisions"), tasks: t("Tasks"), questions: t("Questions") }[group];
}

export function groupSingular(group: PanelGroup): string {
  return { decisions: t("Decision"), tasks: t("Task"), questions: t("Question") }[group];
}

export function itemLine(item: PanelItem): string {
  const owner = item.owner?.trim();
  return owner ? `${owner}: ${item.text}` : item.text;
}

export function itemKey(item: PanelItem, group: PanelGroup): string {
  return `${group}·${item.at ?? -1}·${item.text}`;
}

export function quoteItem(item: PanelItem, group: PanelGroup): string {
  const time = item.at === undefined ? "" : ` · ${duration(item.at)}`;
  return `> **${groupSingular(group)}**${time}\n> ${itemLine(item).replaceAll("\n", " ")}`;
}

export function panelSummary(panel: LivePanel): string {
  const part = (group: PanelGroup) => {
    const count = panel[group].length;
    return `${count} ${(count === 1 ? groupSingular(group) : groupTitle(group)).toLowerCase()}`;
  };
  return GROUPS.map(part).join(" · ");
}

export function readMentions(value: unknown): Mention[] {
  return rows(value).map((row: Fields) => ({
    at: number(row["at_s"]) ?? 0,
    text: text(row["text"]) ?? "",
    reason: text(row["reason"]) ?? "name",
  }));
}

export function latestMention(mentions: Mention[]): Mention | undefined {
  return mentions.reduce<Mention | undefined>(
    (latest, mention) => (latest && latest.at >= mention.at ? latest : mention),
    undefined,
  );
}

export function mentionChip(mention: Mention): string {
  return t("You were mentioned · %@", duration(mention.at));
}
