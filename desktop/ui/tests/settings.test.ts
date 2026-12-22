import { expect, it } from "vitest";
import { duration, shortDate } from "../src/lib/format";
import { firstModel, needsModel, presetOf, readModels, readSettings, readUsage } from "../src/lib/settings";

function model(provider: string, url = "") {
  return readSettings({ settings: { llm: { provider, openai_compatible: { base_url: url } } } })?.model;
}

it("recognizes the service behind the saved address", () => {
  const presets = [
    model("claude-code"),
    model("openai-compatible", "http://localhost:11434/v1/"),
    model("openai-compatible", "https://models.example.com/v1"),
  ].map((saved) => saved && presetOf(saved).id);
  expect(presets).toEqual(["claude-code", "ollama", "custom"]);
});

it("only gives a model without asking to a free local server", () => {
  const offered = readModels({ models: ["llama3.1", "qwen3"], suggested: "llama3.1" });
  const [local, paid] = ["http://localhost:11434/v1", "https://api.openai.com/v1"].map((url) =>
    model("openai-compatible", url),
  );
  if (!local || !paid) throw new Error("no settings");
  expect([needsModel(local), firstModel(local, offered), firstModel(paid, offered)]).toEqual([
    true,
    "llama3.1",
    undefined,
  ]);
  const chosen = { ...local, effective: { summary: "qwen3" } };
  expect([needsModel(chosen), firstModel(chosen, offered)]).toEqual([false, undefined]);
});

it("does not show settings the pipeline did not send", () => {
  expect(readSettings({})).toBeUndefined();
  expect(readSettings({ settings: { me: "Sam" } })).toBeUndefined();
});

it("puts the most used role first and leaves unknown costs empty", () => {
  const usage = readUsage({
    calls: 5,
    by_role: { live: { calls: 1 }, summary: { calls: 4, input_tokens: 2, output_tokens: 3 } },
  });
  expect(usage.roles.map((role) => [role.role, role.totals.tokens])).toEqual([
    ["summary", 5],
    ["live", undefined],
  ]);
  expect([usage.total.calls, usage.total.cost]).toEqual([5, undefined]);
});

it("writes times and dates the way the panels show them", () => {
  expect([0, 65, 3661, -4].map(duration)).toEqual(["0:00", "1:05", "1:01:01", "0:00"]);
  expect([shortDate("2026-03-09"), shortDate("soon"), shortDate(null)]).toEqual([
    "9 Mar",
    undefined,
    undefined,
  ]);
});
