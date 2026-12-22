import { t } from "./l10n";
import { fields, text, texts } from "./read";

export type Decision = { project: string | undefined; source: string };
export type Project = { decision: Decision | undefined; names: string[]; reason: string | undefined };

export function readDecision(value: unknown): Decision | undefined {
  const { project, source } = fields(value);
  return typeof source === "string" ? { project: text(project), source } : undefined;
}

export function readProject(value: unknown): Project {
  const { decision, names, reason } = fields(value);
  return { decision: readDecision(decision), names: texts(names), reason: text(reason) };
}

export function sameDecision(one: Decision | undefined, other: Decision | undefined): boolean {
  return one?.project === other?.project && one?.source === other?.source;
}

function position(names: string[], project: string): number {
  return names.findIndex((name) => name.toLowerCase() === project.toLowerCase());
}

export function projectNames({ decision, names }: Project): string[] {
  const current = decision?.project;
  return current && position(names, current) < 0 ? [current, ...names] : names;
}

export function selectedProject(project: Project): number | undefined {
  if (!project.decision) return undefined;
  const names = projectNames(project);
  return project.decision.project ? position(names, project.decision.project) : names.length;
}

export function choosing(project: Project, name: string | undefined): Project {
  const decision = { project: name, source: "you" };
  return { decision, names: projectNames(project), reason: undefined };
}

export function projectStatus({ decision, reason }: Project): string {
  if (decision?.source === "auto") return t("assigned automatically") + because(reason);
  return decision?.source === "suggested" ? t("suggested") + because(reason) : "";
}

function because(reason: string | undefined): string {
  switch (reason) {
    case "series":
      return t(", same calendar series");
    case "attendees":
      return t(", by the attendees");
    case "title":
      return t(", by the title");
    default:
      return "";
  }
}
