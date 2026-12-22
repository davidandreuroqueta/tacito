import { beforeEach, describe, expect, it } from "vitest";
import { type Answer, useBackend } from "../src/lib/bridge";
import {
  type Project,
  projectNames,
  projectStatus,
  readDecision,
  readProject,
  selectedProject,
} from "../src/lib/projects";
import { ProjectPicker, pickerOf } from "../src/meeting/project.svelte";

const FOLDER = "/meetings/a";

function project(name: string | null | undefined, source = "you", reason?: string): Project {
  const decision = name === undefined ? null : { project: name, source };
  return readProject({ decision, names: ["Acme", "Northwind"], reason });
}

describe("the project of a meeting", () => {
  it("offers its name even when no other meeting has it", () => {
    expect(projectNames(project("Globex"))).toEqual(["Globex", "Acme", "Northwind"]);
    expect(projectNames(project("acme"))).toEqual(["Acme", "Northwind"]);
    expect(projectNames(project(null))).toEqual(["Acme", "Northwind"]);
  });

  it("is selected without looking at capitals, and nothing is selected until it is decided", () => {
    const names = ["northwind", "Globex", null, undefined];
    expect(names.map((name) => selectedProject(project(name)))).toEqual([1, 0, 2, undefined]);
  });

  it("says why it was filed there only when nobody chose it", () => {
    expect(projectStatus(project("Acme", "auto", "series"))).toBe(
      "assigned automatically, same calendar series",
    );
    expect(projectStatus(project(null, "suggested", "attendees"))).toBe("suggested, by the attendees");
    expect(projectStatus(project("Acme", "suggested", "title"))).toBe("suggested, by the title");
    expect(projectStatus(project("Acme", "auto"))).toBe("assigned automatically");
    expect(["you", "imported"].map((source) => projectStatus(project("Acme", source)))).toEqual(["", ""]);
  });

  it("is undecided without a source", () => {
    expect(readDecision({ project: "Acme" })).toBeUndefined();
    expect(readProject(null)).toEqual({ decision: undefined, names: [], reason: undefined });
  });
});

describe("the project picker", () => {
  const calls: [string, Record<string, unknown>][] = [];
  let answer: () => Promise<Answer>;

  beforeEach(() => {
    calls.length = 0;
    answer = () => Promise.resolve(null);
    useBackend({
      call: (method, params) => {
        calls.push([method, params]);
        return answer();
      },
      picture: () => Promise.resolve(""),
      chooseCalendar: () => Promise.resolve(null),
      close: () => undefined,
      fit: () => undefined,
    });
  });

  it("shows the choice at once and keeps what was saved", async () => {
    const picker = new ProjectPicker(FOLDER, project("Acme", "suggested", "title"));
    const saved = { decision: { project: "Northwind", source: "you" }, names: ["Northwind", "Acme"] };
    answer = () => Promise.resolve(saved);
    const choosing = picker.choose("Northwind");
    expect(picker.shown).toEqual({ ...project("Northwind"), reason: undefined });
    await choosing;
    expect(picker.shown).toEqual(readProject(saved));
    expect(calls).toEqual([["project.choose", { folder: FOLDER, project: "Northwind" }]]);
  });

  it("goes back to the saved project when the choice fails", async () => {
    const picker = new ProjectPicker(FOLDER, project("Acme", "auto", "series"));
    answer = () => Promise.reject(new Error("I could not save the project: disk full"));
    await picker.choose(undefined);
    expect(calls).toEqual([["project.choose", { folder: FOLDER, project: null }]]);
    expect([picker.shown, picker.error]).toEqual([
      project("Acme", "auto", "series"),
      "I could not save the project: disk full",
    ]);
  });

  it("creates a project only with a name", async () => {
    const picker = new ProjectPicker(FOLDER, project(undefined));
    picker.naming = true;
    await picker.create("  ");
    expect([picker.naming, calls]).toEqual([false, []]);
    answer = () => Promise.resolve({ decision: { project: "Globex", source: "you" }, names: ["Globex"] });
    await picker.create("Globex");
    expect(calls).toEqual([["project.create", { folder: FOLDER, name: "Globex" }]]);
    expect(picker.shown.decision?.project).toBe("Globex");
  });

  it("hears the choices made in other windows about its own meeting", () => {
    const picker = new ProjectPicker(FOLDER, project(undefined));
    picker.hear({ folder: "/meetings/b", project: { decision: { project: "Acme", source: "you" } } });
    expect(picker.shown).toEqual(project(undefined));
    picker.hear({ folder: FOLDER, project: { decision: { project: "Acme", source: "you" }, names: [] } });
    expect(picker.shown.decision).toEqual({ project: "Acme", source: "you" });
  });

  it("belongs to one meeting, reads its names once and is not for loose notes", async () => {
    answer = () => Promise.resolve(["Acme"]);
    const read = { folder: FOLDER, meta: {}, project: { project: "Acme", source: "auto" } };
    const picker = pickerOf(undefined, read);
    await Promise.resolve();
    await Promise.resolve();
    expect(picker?.shown.names).toEqual(["Acme"]);
    expect(pickerOf(picker, { ...read, project: { project: null, source: "you" } })).toBe(picker);
    expect(picker?.shown).toEqual({
      decision: { project: undefined, source: "you" },
      names: ["Acme"],
      reason: undefined,
    });
    expect(calls).toEqual([["project.names", { folder: FOLDER }]]);
    expect(pickerOf(picker, { ...read, folder: "/meetings/b" })).not.toBe(picker);
    expect(pickerOf(picker, { ...read, meta: { kind: "notes" } })).toBeUndefined();
  });
});
