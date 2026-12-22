import { expect, it } from "vitest";
import { eventText, originText, readPlugins, removalText, scopeText } from "../src/lib/plugins";
import sample from "../../../Tests/ContractSamples/stdout-plugins-list.json";

it("shows everything a plugin will do before it is approved", () => {
  const [linear] = readPlugins(sample.plugins, []);
  expect(linear?.installed?.approval).toEqual([
    { title: "Connects to", detail: "https://mcp.linear.app/mcp", isCode: true },
    { title: "Sends these headers", detail: "Authorization", isCode: true },
    { title: "Calls", detail: `save_issue\n${sample.plugins[0]?.hooks[0]?.input}`, isCode: true },
    {
      title: "Receives",
      detail: "Title, date and participants of the meeting\nThe tasks of the meeting",
      isCode: false,
    },
    { title: "When", detail: "When you send tasks from the Overview tab", isCode: false },
  ]);
});

it("shows a plugin with the name of a bundled one as what it is", () => {
  const catalog = [{ name: "linear", display_name: "Linear", author: "Tácito" }];
  const origin = (row: object) => {
    const [plugin] = readPlugins([{ name: "linear", ...row }], catalog);
    if (!plugin) throw new Error("no plugin");
    return [plugin.display.name, plugin.display.author, originText(plugin.display), removalText(plugin)];
  };
  expect(origin({ source: "custom", modified: true })).toEqual([
    "linear",
    undefined,
    "Differs from Tácito's",
    "This deletes its folder, with everything you changed in it, and the keys you saved for it.",
  ]);
  expect(origin({ source: "bundled", modified: false }).slice(2)).toEqual([
    "From Tácito",
    "This deletes its folder and the keys you saved for it.",
  ]);
  expect(origin({ source: "custom" })[2]).toBe("Custom");
});

it("shows the words a live hook looks for and the variables a process gets, once", () => {
  const plugin = {
    name: "keys",
    servers: [{ name: "keys", kind: "stdio", command: "uv run server.py", env: ["REGION", "TOKEN"] }],
    hooks: [
      { event: "live.segments", kind: "mcp_tool", tool: "look", match: "ACME-\\d+" },
      { event: "meeting.processed", kind: "command", command: "post", env: ["TOKEN"] },
    ],
  };
  const lines = readPlugins([plugin], [])[0]?.installed?.approval ?? [];
  expect(lines.map((line) => [line.title, line.detail])).toEqual([
    ["Runs", "uv run server.py"],
    ["Runs", "post"],
    ["Gets these environment variables", "REGION, TOKEN"],
    ["Calls", "look"],
    ["When someone says", "ACME-\\d+"],
    ["When", "Every few seconds while you record\nWhen a meeting has been processed"],
  ]);
});

it("keeps the identifier of a scope or an event it does not know", () => {
  expect([scopeText("new.scope"), eventText("new.event")]).toEqual(["new.scope", "new.event"]);
});
