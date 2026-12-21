import { call, reason } from "../lib/bridge";
import {
  type Decision,
  type Project,
  choosing,
  readDecision,
  readProject,
  sameDecision,
} from "../lib/projects";
import { type Fields, fields, text, texts } from "../lib/read";

export class ProjectPicker {
  shown = $state.raw<Project>({ decision: undefined, names: [], reason: undefined });
  error = $state("");
  naming = $state(false);

  constructor(
    readonly folder: string,
    private saved: Project,
  ) {
    this.shown = saved;
  }

  async loadNames(): Promise<void> {
    const names = texts(await call("project.names", { folder: this.folder }));
    this.saved = { ...this.saved, names };
    this.shown = { ...this.shown, names };
  }

  receive(project: Project): void {
    this.saved = project;
    this.shown = project;
    this.error = "";
  }

  hear(told: Fields): void {
    if (told["folder"] === this.folder) this.receive(readProject(told["project"]));
  }

  follow(decision: Decision | undefined): void {
    if (!sameDecision(decision, this.saved.decision))
      this.receive({ decision, names: this.saved.names, reason: undefined });
  }

  async choose(name: string | undefined): Promise<void> {
    this.shown = choosing(this.shown, name);
    await this.save("project.choose", { project: name ?? null });
  }

  async create(name: string): Promise<void> {
    this.naming = false;
    if (name.trim()) await this.save("project.create", { name });
  }

  private async save(method: string, given: Fields): Promise<void> {
    this.error = "";
    try {
      this.receive(readProject(await call(method, { folder: this.folder, ...given })));
    } catch (problem) {
      this.shown = this.saved;
      this.error = reason(problem);
    }
  }
}

export function pickerOf(current: ProjectPicker | undefined, read: Fields): ProjectPicker | undefined {
  const folder = text(read["folder"]);
  if (!folder || fields(read["meta"])["kind"] === "notes") return undefined;
  const decision = readDecision(read["project"]);
  if (current?.folder === folder) {
    current.follow(decision);
    return current;
  }
  const picker = new ProjectPicker(folder, { decision, names: [], reason: undefined });
  picker.loadNames().catch((problem: unknown) => console.error("project.names", problem));
  return picker;
}
