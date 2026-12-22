import { afterEach, describe, expect, it, vi } from "vitest";
import { Clipboard } from "../src/lib/clipboard.svelte";
import { desktop } from "../src/lib/desktop.svelte";

afterEach(() => vi.unstubAllGlobals());

describe("copying", () => {
  it("says when the text was copied", async () => {
    const writeText = vi.fn(() => Promise.resolve());
    vi.stubGlobal("navigator", { clipboard: { writeText } });
    const clipboard = new Clipboard();
    await clipboard.copy("a notice");
    expect(writeText).toHaveBeenCalledWith("a notice");
    expect([clipboard.copied, clipboard.error]).toEqual([true, ""]);
    clipboard.forget();
    expect(clipboard.copied).toBe(false);
  });

  it("explains why the text was not copied", async () => {
    vi.stubGlobal("navigator", {
      clipboard: { writeText: () => Promise.reject(new Error("permission denied")) },
    });
    const clipboard = new Clipboard();
    await clipboard.copy("a notice");
    expect(clipboard.copied).toBe(false);
    expect(clipboard.error).toContain("permission denied");
  });
});

describe("the screen", () => {
  it("is offered unless the check says that it cannot be recorded", () => {
    desktop.raw = { checks: [{ id: "screen", state: "allowed" }] };
    expect(desktop.recordsScreen).toBe(true);
    desktop.raw = { checks: [{ id: "screen", state: "denied" }] };
    expect(desktop.recordsScreen).toBe(false);
  });
});
