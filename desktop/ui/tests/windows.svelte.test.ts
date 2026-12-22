import { flushSync } from "svelte";
import { describe, expect, it } from "vitest";
import { type Answer, useBackend } from "../src/lib/bridge";
import { desktop } from "../src/lib/desktop.svelte";
import { Workspace } from "../src/main/workspace.svelte";
import { type Editor, Notebook } from "../src/notes/notebook.svelte";

type Call = { method: string; params: Record<string, unknown> };

function answering(answer: (call: Call) => Promise<Answer> | Answer): Call[] {
  const calls: Call[] = [];
  useBackend({
    call: async (method, params) => {
      calls.push({ method, params });
      return answer({ method, params });
    },
    picture: () => Promise.resolve(""),
    chooseCalendar: () => Promise.resolve(null),
    close: () => undefined,
    fit: () => undefined,
  });
  return calls;
}

describe("the main window", () => {
  it("lets the user leave the section it was opened on", () => {
    answering(() => null);
    const workspace = new Workspace();
    const stop = $effect.root(() => {
      $effect(() => workspace.arrive(desktop.opened));
    });
    desktop.opened = { section: "settings", page: "general" };
    flushSync();
    expect(workspace.section).toBe("settings");
    workspace.go("people");
    flushSync();
    expect(workspace.section).toBe("people");
    desktop.opened = { section: "settings", page: "general" };
    flushSync();
    expect(workspace.section).toBe("settings");
    stop();
  });

  it("lets the user close the meeting it was opened on", () => {
    answering(() => ({}));
    const workspace = new Workspace();
    const stop = $effect.root(() => {
      $effect(() => workspace.arrive(desktop.opened));
    });
    desktop.opened = { meeting: "/meetings/budget-review" };
    flushSync();
    expect(workspace.opened).toBe("/meetings/budget-review");
    workspace.close();
    flushSync();
    expect(workspace.opened).toBeUndefined();
    stop();
  });
});

describe("the notes window", () => {
  function editor(): Editor & { shown: string } {
    return {
      shown: "",
      load(content) {
        this.shown = content;
      },
      append: () => undefined,
      insertPicture: () => undefined,
      content: () => "",
      focus: () => undefined,
    };
  }

  it("saves what is on the screen as the note it was read from", async () => {
    let arrives: (read: Answer) => void = () => undefined;
    let reads = 0;
    const calls = answering(({ method }) => {
      if (method !== "notes.read") return {};
      reads += 1;
      if (reads === 1) return { generation: 1, text: "first note", times: [] };
      return new Promise<Answer>((resolve) => (arrives = resolve));
    });
    const notebook = new Notebook();
    const shown = editor();
    notebook.attach(shown);
    await notebook.receive({ generation: 1, folder: "/meetings/first" });
    expect(shown.shown).toBe("first note");

    const second = notebook.receive({ generation: 2, folder: "/meetings/second" });
    await notebook.changed("first note, one more line");
    arrives({ generation: 2, text: "second note", times: [] });
    await second;
    await notebook.changed("second note, one more line");

    const written = calls.filter((call) => call.method === "notes.write").map((call) => call.params);
    expect(written).toEqual([
      { generation: 1, text: "first note, one more line" },
      { generation: 2, text: "second note, one more line" },
    ]);
  });
});
