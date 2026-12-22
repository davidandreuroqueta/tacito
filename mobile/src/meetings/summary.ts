import { asList, asObject, asText } from "@/files/files";

export type Task = { what: string; who: string };

export type Summary = {
  title: string;
  overview: string;
  points: string[];
  decisions: string[];
  tasks: Task[];
};

const texts = (value: unknown): string[] =>
  asList(value)
    .map((item) => asText(item).trim())
    .filter(Boolean);

function tasksIn(value: unknown): Task[] {
  return asList(value)
    .map(asObject)
    .map((task) => ({ what: asText(task.what).trim(), who: asText(task.who).trim() }))
    .filter((task) => task.what);
}

export function summaryIn(value: unknown): Summary | undefined {
  const saved = asObject(value);
  const summary = {
    title: asText(saved.title).trim(),
    overview: asText(saved.overview).trim(),
    points: texts(saved.points),
    decisions: texts(saved.decisions),
    tasks: tasksIn(saved.tasks),
  };
  return summary.overview || summary.points.length > 0 ? summary : undefined;
}
